package anyparse.query;

import anyparse.check.scan.CheckScan;
import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.DeclarationPrefix.CarriedPrefix;
import anyparse.query.ElementSpan.ElementHit;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.SourceComments.CommentTok;
import anyparse.runtime.Span;
import haxe.Exception;

using Lambda;

/**
 * How the node to replace is addressed. Modelled as a sum type so the
 * CLI passes one value and the operation resolves uniformly:
 *
 *  - `BySelector` reuses the `apq ast --select` resolver (kind /
 *    `Kind:name` / `A > B`); the selector MUST match exactly one node.
 *  - `ByPosition` reuses the `apq ast --at` resolver (innermost spanned
 *    node at the cursor), but interprets the column in the SAME
 *    convention `apq refs` prints — identical to `rename` / `add-param`,
 *    NOT the raw 1-indexed `ast --at` convention.
 */
enum ReplaceTarget {

	BySelector(selector: String);
	ByPosition(line: Int, col: Int);
	ByKindPosition(line: Int, col: Int, kind: String);

	/**
	 * A pre-resolved node — the CLI's shared address layer (`Address.resolve`)
	 * already picked it. The node MUST come from `plugin.parseFile(source)` of
	 * the SAME (caching) plugin instance the op receives, so the internal
	 * re-parse returns the identical tree and `RefactorSupport.parentOf`
	 * recognises the node by reference.
	 */
	ByNode(node: QueryNode);

}

/** A replacement's result, and what became of the prefix the new source spells otherwise; the note is null when nothing differs. */
typedef ReplaceOutcome = { final result: EditResult; final note: Null<String>; }

/** The prefix a replacement takes away, and whether it annotates an expression rather than prefixes a declaration. */
private typedef ReplacedPrefix = { final prefix: DeclarationPrefix; final annotatesOperand: Bool; }

/** The new source with the prefix it takes over, and the note on it. */
private typedef PrefixedSource = { final text: String; final note: Null<String>; }

/**
 * Outcome of resolving a `ReplaceTarget` to one node — shared by
 * `ReplaceNode.replace` and `Patch.patchNode` so the four addressing
 * modes behave identically in both ops.
 */
enum ResolvedTarget {
	Resolved(node: QueryNode);
	Failed(message: String);
}

/**
 * Replace the source span of a single AST node with new source text —
 * a structural REPLACE operation built on the query engine.
 *
 * Given a target (a `--select` selector OR a cursor position) and the
 * full source of a replacement, the operation resolves the target to
 * exactly one node, swaps its `[span.from, span.to)` range for the raw
 * replacement text, and finalizes through `RefactorSupport.canonicalize`
 * — so the replacement is WRITER-FORMATTED together with the whole file
 * (not spliced as-is) and re-parse-validated. The source is canonical-
 * gated unless `reformat` is set.
 *
 * The source is never mutated; the caller decides whether to write the
 * result.
 */
@:nullSafety(Strict) final class ReplaceNode {

	/**
	 * Replace the node addressed by `target` in `source` with `newSource`.
	 * `reformat` opts into a whole-file canonicalisation when the source is
	 * not already writer-canonical. `plugin` is the caller-owned grammar
	 * plugin. Returns `Ok(rewritten)` or an `Err` describing why the node
	 * could not be replaced.
	 *
	 * A declaration goes with the annotations and modifiers in front of its keyword, and `newSource` answers for them by
	 * halves: a half it spells nothing of stays as it stood, a half it spells is taken as written. The note names what
	 * stayed and what went, comments included, so nothing in front of the
	 * keyword is lost without a word; `set-modifier` takes a modifier off.
	 */
	public static function replace(
		source: String, target: ReplaceTarget, newSource: String, reformat: Bool, plugin: GrammarPlugin, withDoc: Bool = false,
		?optsJson: String
	): ReplaceOutcome {
		// A bare modifier keyword is never a valid whole-node replacement: the
		// resolved target is the co-starting wrapper spanning the ENTIRE
		// declaration, so `'public'` would silently drop the declaration body
		// (the orphan keyword attaches to the next decl and may still parse).
		// WHICH keywords those are is the grammar's answer, read through `RefShape.modifierKinds`
		// plus the `final` the grammar folds INTO a declaration rather than emitting as a sibling
		// (`finalModifierRankKind`). The nine-entry hand-copy that stood here was missing `abstract`
		// and `overload`, so the guard let through exactly the shape it exists to refuse.
		final shape: RefShape = plugin.refShape();
		final bareKeywords: Array<String> = CheckScan.modifierKinds(shape).map(kind -> kind.toLowerCase());
		final foldedKeyword: Null<String> = shape.finalModifierRankKind;
		if (foldedKeyword != null) bareKeywords.push(foldedKeyword.toLowerCase());
		final trimmedNew: String = newSource.trim();
		if (bareKeywords.contains(trimmedNew))
			return unnoted(Err(
				'newSource is the bare modifier keyword "$trimmedNew" — this would replace the WHOLE resolved node with it, '
				+ 'silently dropping the declaration body. Flip modifiers with `apq set-modifier`, '
				+ 'or pass the complete corrected declaration as newSource.'
			));
		final tree: QueryNode = switch ParseGate.parse(plugin, source, 'source') {
			case Unparsed(message): return unnoted(Err(message));
			case Parsed(parsed): parsed;
		};

		final node: QueryNode = switch resolveTarget(source, tree, target, plugin) {
			case Resolved(n): n;
			case Failed(message): return unnoted(Err(message));
		};

		final span: Null<Span> = node.span;
		if (span == null) return unnoted(Err('the resolved ${node.kind} node has no source span to replace'));

		// Fold a modifier-decorated declaration into one unit: `private static
		// function f` projects to `(Private)(Static)(FnMember)`, and a
		// `--select FnMember` / `--at` cursor resolves only the `function …`
		// node. Expand the replaced range to the whole `[@:meta modifiers…
		// decl]` group so the replacement answers for the full declaration
		// (`withPrefix` fills in the half it leaves out), not a fragment that would
		// duplicate the surviving modifier siblings. A non-decl node (expression, statement,
		// package) has no modifier run, so `declGroupSpan` returns it intact.
		final groupSpan: Span = ElementSpan.declEditSpan(source, tree, node, span, plugin.lexicalRegions.bind(source));
		// Replacing an element that fills its own lines by nothing is a deletion, so it takes the element
		// cut — the notes that belong to the element, the line and the separator — instead of leaving a
		// blank line, a welded `;` or a comment documenting the next sibling.
		if (trimmedNew == '') {
			final element: Null<QueryNode> = ElementSpan.wholeLinesElement(source, tree, node, plugin.lexicalRegions.bind(source));
			if (element != null) {
				final hit: ElementHit = ElementSpan.liftedElement(tree, element);
				return unnoted(ElementSpan.deleteNode(source, hit.node, hit.parent, reformat, plugin, true, optsJson));
			}
		}
		// `--with-doc` extends the replaced range back over the leading doc / block
		// comment run (trivia the grammar keeps outside the node span) so the new
		// source carries the declaration documentation. The same extension applies
		// when `newSource` itself opens with a block comment — replacing only the
		// declaration would otherwise stack the new doc above the surviving old one,
		// so the existing leading doc is absorbed rather than duplicated.
		final carriesDoc: Bool = withDoc || startsWithBlockComment(newSource);
		final finalSpan: Span = carriesDoc ? ElementSpan.docExtendedSpan(source, groupSpan, plugin.lexicalRegions(source)) : groupSpan;
		final filled: PrefixedSource = withPrefix(source, tree, node, finalSpan, newSource, plugin, withDoc);
		final edit: { span: Span, text: String } = { span: finalSpan, text: filled.text };
		return { result: CanonicalEdit.canonicalize(source, [edit], reformat, plugin, optsJson), note: filled.note };
	}

	/**
	 * Resolve `target` to exactly one node of `tree` — the four addressing
	 * modes (`--select` / pre-resolved / `--at` / `--at --kind`) shared by
	 * `replaceNode` and `Patch.patchNode`.
	 */
	public static function resolveTarget(source: String, tree: QueryNode, target: ReplaceTarget, plugin: GrammarPlugin): ResolvedTarget {
		return switch target {
			case BySelector(selectorExpr):
				final selector: Selector = try
					Selector.parse(selectorExpr)
				catch (exception: Exception)
					return Failed('malformed selector "$selectorExpr": ${exception.message}');
				final matches: Array<QueryNode> = Engine.select(tree, selector, plugin.selectKindEquivalence());
				if (matches.length == 0) return Failed('--select "$selectorExpr" matched no nodes');
				if (matches.length > 1)
					return Failed('--select "$selectorExpr" matched ${matches.length} nodes — ambiguous; narrow with Kind:name or A > B');
				Resolved(matches[0]);

			case ByNode(n):
				// Pre-resolved by the CLI's shared address layer (`Address`); the
				// caching plugin guarantees `n` belongs to the tree parsed above.
				Resolved(n);

			case ByPosition(line, col):
				// line:col is 1-based, as apq refs / ast --at / source print.
				final cursor: Int = Span.offsetOf(source, line, col);
				final hit: Null<QueryNode> = Engine.at(tree, cursor);
				hit == null ? Failed('position $line:$col is not on a node') : Resolved(hit);

			case ByKindPosition(line, col, kind):
				// `--at <l>:<c> --kind <Kind>`: the innermost node of `kind`
				// containing the cursor — reaches a co-starting wrapper / operator
				// node that plain `--at` (innermost overall) skips past to a child.
				final cursor: Int = Span.offsetOf(source, line, col);
				final hit: Null<QueryNode> = Engine.atKind(tree, cursor, kind, plugin.selectKindEquivalence());
				hit == null ? Failed('position $line:$col is not on a "$kind" node') : Resolved(hit);
		};
	}

	/** `replace` without its note, for a caller that reads only the text. */
	public static function replaceNode(
		source: String, target: ReplaceTarget, newSource: String, reformat: Bool, plugin: GrammarPlugin, withDoc: Bool = false,
		?optsJson: String
	): EditResult {
		return replace(source, target, newSource, reformat, plugin, withDoc, optsJson).result;
	}

	/** `result` with nothing to say about a prefix. */
	private static inline function unnoted(result: EditResult): ReplaceOutcome {
		return { result: result, note: null };
	}

	/** Whether `source`, ignoring leading whitespace, opens with a block comment (`/*`, including the `/**` doc form). */
	private static function startsWithBlockComment(source: String): Bool {
		return source.ltrim().startsWith('/*');
	}

	/**
	 * `newSource`, written over `span`, with what it takes over from the prefix of the declaration it replaces. What it
	 * spells itself is read off the tree of the spliced source, since a member is no source of its own. Several
	 * declarations take over nothing: none of them is the one replaced. So does the operand of an annotated expression,
	 * whose annotation could come to bind only the new source's left edge. A doc inside the prefix goes when `newSource`
	 * answers for the doc, by `withDoc` or by a doc of its own.
	 */
	private static function withPrefix(
		source: String, tree: QueryNode, node: QueryNode, span: Span, newSource: String, plugin: GrammarPlugin, withDoc: Bool
	): PrefixedSource {
		final untouched: PrefixedSource = { text: newSource, note: null };
		final shape: RefShape = plugin.refShape();
		// Nothing written is a deletion, which has no prefix to answer for.
		final replaced: Null<ReplacedPrefix> = newSource.trim() == '' ? null : prefixReplaced(source, tree, node, span, shape);
		if (replaced == null) return untouched;
		final old: DeclarationPrefix = replaced.prefix;
		final comments: Array<CommentTok> = commentsIn(source, new Span(span.from, old.keywordFrom), plugin);
		final spliced: String = CanonicalEdit.applyEdits(source, [{ span: span, text: newSource }]);
		final splicedTree: Null<QueryNode> = ParseGate.parseOrNull(plugin, spliced);
		if (splicedTree == null) return untouched;
		final window: Span = new Span(span.from, span.from + newSource.length);
		final written: Array<DeclarationPrefix> = DeclarationPrefix.allIn(spliced, splicedTree, window, shape);
		final brought: Array<CommentTok> = commentsIn(spliced, window, plugin);
		final ownDoc: Bool = written.exists(
			prefix -> brought.exists(tok -> tok.to <= prefix.keywordFrom && SourceComments.isDocBlock(spliced, tok))
		);
		final taken: Null<CarriedPrefix> = replaced.annotatesOperand || written.length != 1
			? null : old.carriedInto(written[0], plugin.selectKindEquivalence().equivalent(old.kind, written[0].kind));
		final carried: Array<CommentTok> = taken == null
			? []
			: comments.filter(tok -> tok.from >= taken.span.from && tok.to <= taken.span.to);
		final cut: Array<CommentTok> = withDoc || ownDoc ? carried.filter(SourceComments.isDocBlock.bind(source)) : [];
		final kept: Array<String> = taken?.names ?? [];
		final spelled: Array<String> = kept.concat(written.flatMap(prefix -> prefix.names().concat([prefix.keyword])));
		final respelled: Array<String> = brought.map(commentWords.bind(spliced));
		final lost: Array<CommentTok> = comments.filter(tok ->
			(!carried.contains(tok) || cut.contains(tok))
			&& !respelled.remove(commentWords(source, tok))
			&& !(ownDoc && SourceComments.isDocBlock(source, tok))
		);
		final docs: Int = lost.count(SourceComments.isDocBlock.bind(source));
		return {
			text: taken == null ? newSource : CanonicalEdit.applyEdits(newSource, [{
				span: new Span(taken.at - span.from, taken.at - span.from),
				text: withoutComments(source, taken.span, cut)
			}]),
			note: prefixNote(kept, old.names().filter(name -> !spelled.remove(name)), docs, lost.length - docs)
		};
	}

	/** The prefix `span` replaces together with `node`'s declaration, empty or not; null when `span` ends before the declaration. */
	private static function prefixReplaced(
		source: String, tree: QueryNode, node: QueryNode, span: Span, shape: RefShape
	): Null<ReplacedPrefix> {
		final parent: Null<QueryNode> = TreePath.parentOf(tree, node);
		if (parent == null) return null;
		final element: QueryNode = ElementSpan.foldingWrapperOf(node, parent) ?? node;
		final host: Null<QueryNode> = TreePath.parentOf(tree, element);
		if (host == null) return null;
		final decl: Null<QueryNode> = ElementSpan.declAfterPrefixRun(element, host);
		if (decl == null) return null;
		final prefix: Null<DeclarationPrefix> = DeclarationPrefix.of(source, host.children, host.children.indexOf(decl), shape);
		// An annotation addressed by itself is replaced alone: the declaration behind it lies past the span.
		return prefix == null || prefix.declarationFrom >= span.to
			? null
			: { prefix: prefix, annotatesOperand: shape.prefixAnnotationKinds?.contains(host.kind) ?? false };
	}

	/** The comments of `source` inside `window`, a run of line comments as one. */
	private static function commentsIn(source: String, window: Span, plugin: GrammarPlugin): Array<CommentTok> {
		return SourceComments.collectCommentUnits(source, plugin.lexicalRegions(source))
			.filter(tok -> tok.from >= window.from && tok.to <= window.to);
	}

	/** What `tok` says, whatever its indentation, so that a comment written again is known by its words. */
	private static function commentWords(source: String, tok: CommentTok): String {
		return SourceComments.normalizeCommentBody(SourceComments.commentText(source, tok), tok.isLine).text;
	}

	/** The text of `span` with the comments `cut` taken out, each with the line it fills. */
	private static function withoutComments(source: String, span: Span, cut: Array<CommentTok>): String {
		final edits: Array<{ span: Span, text: String }> = [ for (tok in cut) {
			final gone: Span = ElementSpan.lineDeletionSpan(source, new Span(tok.from, tok.to));
			{ span: new Span(gone.from - span.from, gone.to - span.from), text: '' };
		} ];
		return CanonicalEdit.applyEdits(source.substring(span.from, span.to), edits);
	}

	/** One line on the names that stayed, the names that went and the comments that went, docs apart; null when there is nothing to say. */
	private static function prefixNote(kept: Array<String>, dropped: Array<String>, docs: Int, notes: Int): Null<String> {
		final gone: Array<String> = dropped.length == 0 ? [] : [dropped.join(' ')];
		if (docs > 0) gone.push(ElementSpan.counted(docs, 'doc comment'));
		if (notes > 0) gone.push(ElementSpan.counted(notes, 'comment'));
		final parts: Array<String> = kept.length == 0 ? [] : ['kept ${kept.join(' ')}'];
		if (gone.length > 0) parts.push('dropped ${gone.join(' and ')}');
		return parts.length == 0 ? null : parts.join(', ');
	}

}
