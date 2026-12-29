package anyparse.query;

import anyparse.query.GrammarPlugin.MetaShape;
import anyparse.runtime.Span;

/**
 * One annotation site discovered by `Meta.find`.
 *
 * `annotation` is the verbatim tag (e.g. `@:foo`), `args` the
 * per-argument source text (`[]` when the annotation takes none),
 * `argNodes` the argument nodes themselves — what a reader of an
 * argument's structure reads instead of re-parsing its text; empty for
 * the raw catch-all form, whose arguments the grammar left unparsed.
 * `declKind` / `declName` / `declSpan` describe the declaration the
 * annotation is attached to; `metaSpan` is the annotation node's own
 * span. Spans are `Null` for contract safety — in practice every
 * Haxe annotation and decl-host node carries one.
 */
typedef MetaHit = {
	var annotation: String;
	var args: Array<String>;
	var argNodes: Array<QueryNode>;
	var declKind: String;
	var declName: Null<String>;
	var declSpan: Null<Span>;
	var metaSpan: Null<Span>;
}

/**
 * Metadata-on-declaration walker for `apq meta`.
 *
 * Walks a `QueryNode` tree and collects every annotation node (`kind ∈ shape.metaKinds`), attributing each
 * to the declaration it sits on. Annotations precede their declaration in source, so the owner is the
 * decl-host sibling whose span starts immediately after the annotation — source order, NOT child-array
 * order. A sibling that is NOT itself a host contributes its own direct host CHILDREN as candidates
 * instead: a modifier WRAPPER carries the named declaration one level down (Haxe spells `final class X` as
 * `FinalDecl(ClassForm X …)`, and the wrapper has no name of its own), so without that descent the
 * annotation skips the declaration it sits on and lands on the next one in the module. The descent is
 * stated over ANY non-host sibling rather than a named wrapper list, so a conditional-compilation region
 * reaches its declarations too: a `@:generic` written above an `#if`-guarded class attributes to that class
 * rather than to nothing.
 *
 * The plugin's flattened child order is not guaranteed to match source order across
 * constructs (e.g. the Haxe top-level wrapper emits the decl before its metadata while
 * the member wrapper emits metadata first), but spans always reflect the source.
 *
 * When no following decl-host sibling exists the annotation falls back to the nearest
 * enclosing decl-host ancestor — the documented v1 behaviour for
 * expression-level metadata, which attributes to its enclosing
 * declaration rather than a finer expression target.
 *
 * Language-agnostic: every decision is a string-kind compare or a
 * structural property of `QueryNode` (children present, `name`
 * containing `(`). The walker never inspects grammar-specific types.
 *
 * Annotation tag and arguments are derived structurally:
 *  - tag = `metaNode.name` truncated at the first `(` (the paren-less
 *    and paren-bearing forms both carry the bare tag before any `(`;
 *    the raw catch-all form carries `tag(args)` inline).
 *  - args = source slices of the annotation node's children when it
 *    has any (the structured paren-bearing form); otherwise the raw
 *    text between the first `(` and the last `)` of `name` as a
 *    single entry (the raw catch-all form); otherwise `[]`.
 */
@:nullSafety(Strict) final class Meta {

	/**
	 * Walk `tree` and return every annotation hit per `shape`. Hits
	 * are returned in pre-order traversal. `source` is the parsed
	 * source string, used to slice argument text by child span.
	 */
	public static function find(tree: QueryNode, shape: MetaShape, source: String): Array<MetaHit> {
		final out: Array<MetaHit> = [];
		walk(tree, shape, source, null, out);
		return out;
	}

	/** `tag` without the sign its grammar opens it with (`MetaShape.nameLeads`), so the spellings of one annotation compare equal. */
	public static function bareName(tag: String, shape: MetaShape): String {
		final leads: Null<Array<String>> = shape.nameLeads;
		if (leads != null) for (lead in leads) if (tag.startsWith(lead)) return tag.substring(lead.length);
		return tag;
	}

	private static function walk(
		node: QueryNode, shape: MetaShape, source: String, ancestorDecl: Null<QueryNode>, out: Array<MetaHit>
	): Void {
		final children: Array<QueryNode> = node.children;
		for (child in children) if (shape.metaKinds.contains(child.kind)) {
			final owner: Null<QueryNode> = followingDeclHost(children, child, shape) ?? ancestorDecl;
			if (owner != null) out.push(makeHit(child, owner, source));
		}
		final nextAncestor: Null<QueryNode> = shape.declHostKinds.contains(node.kind) ? node : ancestorDecl;
		for (c in children) walk(c, shape, source, nextAncestor, out);
	}

	private static function followingDeclHost(siblings: Array<QueryNode>, meta: QueryNode, shape: MetaShape): Null<QueryNode> {
		final metaSpan: Null<Span> = meta.span;
		if (metaSpan == null) return null;
		final after: Int = metaSpan.from;
		var best: Null<QueryNode> = null;
		var bestFrom: Int = 0;
		inline function consider(n: QueryNode): Void {
			final ns: Null<Span> = n.span;
			if (ns != null && ns.from > after && (best == null || ns.from < bestFrom)) {
				best = n;
				bestFrom = ns.from;
			}
		}
		for (s in siblings)
			if (shape.declHostKinds.contains(s.kind))
				consider(s);
			else
				for (c in s.children) if (shape.declHostKinds.contains(c.kind)) consider(c);
		return best;
	}

	private static function makeHit(metaNode: QueryNode, owner: QueryNode, source: String): MetaHit {
		final rawName: String = metaNode.name ?? '';
		final parenIdx: Int = rawName.indexOf('(');
		final tag: String = StringTools.trim(parenIdx < 0 ? rawName : rawName.substring(0, parenIdx));

		final args: Array<String> = if (metaNode.children.length > 0) {
			metaNode.children.map(c -> sliceSpan(source, c.span).trim());
		} else if (parenIdx >= 0) {
			final closeIdx: Int = rawName.lastIndexOf(')');
			final raw: String = closeIdx > parenIdx ? rawName.substring(parenIdx + 1, closeIdx) : '';
			final trimmed: String = raw.trim();
			trimmed.length == 0 ? [] : [trimmed];
		} else {
			[];
		}
		return {
			annotation: tag,
			args: args,
			argNodes: metaNode.children,
			declKind: owner.kind,
			declName: owner.name,
			declSpan: owner.span,
			metaSpan: metaNode.span
		};
	}

	private static function sliceSpan(source: String, span: Null<Span>): String {
		if (span == null) return '';
		final from: Int = span.from < 0 ? 0 : span.from;
		final to: Int = span.to > source.length ? source.length : span.to;
		return from >= to ? '' : source.substring(from, to);
	}

}
