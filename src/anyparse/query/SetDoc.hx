package anyparse.query;

import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.RefactorSupport.TypeDeclMatch;
import anyparse.query.SourceComments.CommentTok;
import anyparse.runtime.Span;

using Lambda;

/** Where a declaration's doc goes, or why the address has no such place. */
private enum DocSlot {

	/** `region` is what the new doc replaces; `further` the next doc block above it, if one stands there. */
	Slot(region: Span, further: Null<CommentTok>);

	Refused(message: String);

}

/**
 * Add or replace the doc-comment of the declaration at a cursor — the
 * member-doc counterpart of the writer-emit ops. `replace-node --with-doc`
 * rewrites a declaration AND its doc together (the whole declaration has to be
 * retyped); this edits ONLY the doc region, leaving the declaration untouched.
 *
 * The one answer to "which comment above a declaration is its doc": the nearest `/**` block that opens its own
 * line, with nothing but plain comments between the two (replaced where it stands), the proof the deleting ops
 * ask for as well. With none the doc region is empty and the new doc goes directly above the declaration, under
 * any comment there: a licence header or a section banner is never replaced, nor is a doc block that shares its
 * line with something before it. A doc block above the declaration's own documents something else: it stays, and
 * `furtherDocNote` says so.
 *
 * `text` is PLAIN prose: a continuation gutter the caller
 * wrote themselves is stripped (`RefactorSupport.ungutter`) rather than doubled, since this
 * op owns the gutter — supplying one produced ` * \t * text`, which the writer re-emits
 * verbatim, so no gate in this project could see it. It is then formatted into a
 * doc-comment block by `RefactorSupport.docComment` and the whole file is re-emitted +
 * re-parse-validated via `RefactorSupport.canonicalize` (canonical-gated unless
 * `reformat`) — so the spliced comment is re-indented and attached to the
 * declaration by the writer's own trivia rules.
 *
 * The source is never mutated; the caller decides whether to write the result.
 */
@:nullSafety(Strict) final class SetDoc {

	/**
	 * Set the doc-comment of the node at `line:col` (the `apq refs` column
	 * convention) to `docText`. The cursor node is lifted through single-child
	 * wrapper decls that start earlier (`final class` = FinalDecl around its
	 * ClassForm), so the doc lands before the whole declaration instead of being
	 * spliced into its interior and dropped by the writer. Returns `Ok(rewritten)`,
	 * or an `Err` when the doc could not be set — including a byte-identical
	 * result (the doc already matches, or the position cannot carry a doc).
	 */
	public static function setDoc(
		source: String, line: Int, col: Int, docText: String, reformat: Bool, plugin: GrammarPlugin, ?optsJson: String
	): EditResult {
		final docRegion: Span = switch slotAt(source, line, col, plugin) {
			case Refused(message): return Err(message);
			case Slot(region, _): region;
		};
		final edit: { span: Span, text: String } = { span: docRegion, text: '${SourceComments.docComment(docText)}\n' };
		final result: EditResult = CanonicalEdit.canonicalize(source, [edit], reformat, plugin, optsJson);
		// A result byte-identical to the NO-EDIT baseline is a silent no-op —
		// either the doc already matches verbatim or the splice position cannot
		// carry a doc (the writer dropped it). The baseline is the source as the
		// writer lays it out, so under `reformat` unrelated reflow noise cannot mask
		// a drop; without it the canonical gate has made the two one text.
		// Surface the no-op instead of reporting a successful write.
		return switch result {
			case Ok(text) if (text == canonicalBaseline(source, plugin, optsJson)):
				Err('the edit produced no change — the doc already matches, or this position cannot carry a doc');
			case _: result;
		}
	}

	/**
	 * The one-line note `set-doc` owes when a further doc block stands above the one it replaces:
	 * that block documents something else, so it is kept, and its first words say which it is.
	 * Null when none stands there or the position resolves to no declaration.
	 */
	public static function furtherDocNote(source: String, line: Int, col: Int, plugin: GrammarPlugin): Null<String> {
		return switch slotAt(source, line, col, plugin) {
			case Slot(_, further) if (further != null):
				final prose: String = SourceSlice.docProse(source, new Span(further.from, further.to));
				final words: String = SourceComments.excerptLine(prose, 0, prose.length, SourceText.REGION_EXCERPT_CHARS);
				'a further doc block stands above it, kept: "$words"';
			case _: null;
		};
	}

	/**
	 * The writer-canonical form of `source` with NO edit applied — the comparison
	 * baseline of the no-op guard: under `reformat` the edited result differs from
	 * the raw source by reflow noise alone even when the doc itself was
	 * dropped. An unparseable / un-canonicalizable source falls back to the
	 * raw source (the guard then degrades to plain byte-equality).
	 */
	private static function canonicalBaseline(source: String, plugin: GrammarPlugin, ?optsJson: String): String {
		return switch CanonicalEdit.canonicalize(source, [], true, plugin, optsJson) {
			case Ok(text): text;
			case Err(_): source;
		}
	}

	/**
	 * The doc slot of the declaration at `line:col`: its own doc block (`docAbove`), or the empty place directly
	 * above its first annotation or modifier when it has none. Only that nearest block is in the slot — a doc
	 * block above it documents something else.
	 */
	private static function slotAt(source: String, line: Int, col: Int, plugin: GrammarPlugin): DocSlot {
		final tree: QueryNode = switch ParseGate.parse(plugin, source, 'source') {
			case Unparsed(message): return Refused(message);
			case Parsed(parsed): parsed;
		};

		final cursor: Int = Span.offsetOf(source, line, col);
		final resolved: Null<QueryNode> = Engine.at(tree, cursor);
		if (resolved == null) return Refused('position $line:$col is not on a node');
		final resolvedSpan: Null<Span> = resolved.span;
		if (resolvedSpan == null) return Refused('the resolved ${resolved.kind} node has no source span');

		// A DECL WRAPPER whose identity is carried by the cursor node itself (a
		// `final class`'s FinalDecl around its ClassForm — `typeDeclOf(wrapper)`
		// names the inner node) owns the doc slot: a splice at the inner node's
		// start would fall INSIDE the wrapper (between `final` and `class`),
		// where the writer's canonical re-emit silently drops comment trivia.
		// Lift to the outermost such wrapper before computing the doc region.
		// The identity condition keeps every non-wrapper parent (a class over
		// its sole member, `Not` over its operand) un-lifted.
		var node: QueryNode = resolved;
		var span: Span = resolvedSpan;
		while (true) {
			final wrapper: Null<QueryNode> = TreePath.parentOf(tree, node);
			if (wrapper == null) break;
			final wrapperSpan: Null<Span> = wrapper.span;
			final decl: Null<TypeDeclMatch> = RefactorSupport.typeDeclOf(wrapper);
			if (wrapperSpan == null || decl == null || decl.nameNode != node || wrapperSpan.from >= span.from) break;
			node = wrapper;
			span = wrapperSpan;
		}

		// The slot ends at the RUN start, which is what `declRunStart` answers and
		// `declGroupSpan` does not for an annotation: addressed at the SECOND annotation of a
		// run, the group span begins between the two, and the block would land THERE — a second
		// doc under the first instead of its replacement.
		final runStart: Int = ElementSpan.declRunStart(node, TreePath.parentOf(tree, node), span);
		final tokens: Array<CommentTok> = SourceComments.collectCommentTokens(plugin.lexicalRegions(source));
		final region: Span = docAbove(source, tokens, runStart) ?? new Span(runStart, runStart);
		final further: Null<Span> = docAbove(source, tokens, region.from);
		return Slot(region, tokens.find(t -> t.from == further?.from && !SourceComments.blockCommentIsBlank(source, t)));
	}

	/**
	 * The doc block of what starts at `from`, with the whitespace under it: the nearest `/**` block that opens its
	 * own line and has nothing but plain comments between it and `from`. A plain comment is never a doc (a licence
	 * header, a section banner); a block sharing its line with code before it documents that code.
	 */
	private static function docAbove(source: String, tokens: Array<CommentTok>, from: Int): Null<Span> {
		final above: Null<CommentTok> = tokens.filter(t -> t.to <= from).pop();
		return if (above == null || source.substring(above.to, from).trim() != '')
			null
		else if (above.isLine || !SourceComments.isDocOpener(source, above.from))
			docAbove(source, tokens, above.from)
		else if (SourceText.startsItsLine(source, above.from))
			new Span(above.from, from)
		else
			null;
	}

}
