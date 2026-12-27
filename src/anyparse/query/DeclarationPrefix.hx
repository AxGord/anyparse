package anyparse.query;

import anyparse.query.GrammarPlugin.RefShape;
import anyparse.runtime.Span;

using Lambda;

/** The part of a declaration's prefix another spelling of it takes over: its span, the offset it goes to, and its names. */
typedef CarriedPrefix = { final span: Span; final at: Int; final names: Array<String>; }

/**
 * One declaration's PREFIX, read off the tree: the one answer to "which annotations and modifiers stand in front of a
 * declaration's own keyword, the modifier its kind folds in (`final class`, `abstract class`, `enum abstract`, a local
 * `inline function`; `RefShape.foldedModifierPlainKinds`) and conditional regions included".
 * Annotations and modifiers are two halves, annotations first, so either half can be carried to another
 * spelling of the declaration alone.
 */
@:nullSafety(Strict) final class DeclarationPrefix {

	/** The declaration's kind; of a kind that folds a modifier in, the kind it has without the modifier. */
	public final kind: String;

	/** The annotations by name, a conditional region as its condition and the names under it. */
	public final annotations: Array<String>;

	/** The modifiers standing beside the declaration, in source order, regions as in `annotations`. */
	public final modifiers: Array<String>;

	/** The modifier the declaration's kind folds in, and those written after it. */
	public final folded: Array<String>;

	/** Where the declaration itself starts, the modifier its kind folds in included. */
	public final declarationFrom: Int;

	/** Where the declaration's own keyword starts, behind everything the prefix holds. */
	public final keywordFrom: Int;

	/** The declaration's own keyword (`class`, `function`); empty for a node that opens with none. */
	public final keyword: String;

	private final _from: Int;
	private final _modifiersFrom: Int;

	/** Whether every annotation stands before every modifier, so that a cut between the halves exists. */
	private final _separable: Bool;

	/** Whether a region contributes the keyword that makes the declaration what it is (`#if … enum #end abstract E`). */
	private final _makesKind: Bool;

	private function new(source: String, run: Array<QueryNode>, decl: QueryNode, span: Span, shape: RefShape) {
		final wrapped: Null<QueryNode> = decl.children.find(child -> ElementSpan.foldingWrapperOf(child, decl) != null);
		final plain: Null<String> = shape.foldedModifierPlainKinds?.get(wrapped?.kind ?? decl.kind);
		final word: Null<Span> = plain == null ? null : decl.tokenSpans()[0];
		final nested: Array<QueryNode> = word == null ? [] : decl.children.filter(ElementSpan.isDeclPrefixSibling);
		final ahead: Array<QueryNode> = run.filter(ElementSpan.isAnnotationElement);
		final beside: Array<QueryNode> = run.filter(entry -> !ElementSpan.isAnnotationElement(entry));
		kind = plain ?? decl.kind;
		annotations = ahead.map(entryName.bind(source));
		modifiers = beside.map(entryName.bind(source));
		folded = word == null ? [] : [source.substring(word.from, word.to)].concat(nested.map(entryName.bind(source)));
		declarationFrom = span.from;
		keywordFrom = word == null ? span.from : keywordAfter(decl, wrapped, nested[nested.length - 1]?.span?.from ?? word.from);
		keyword = tokenAt(source, wrapped ?? decl, keywordFrom);
		_from = run[0]?.span?.from ?? span.from;
		_modifiersFrom = beside[0]?.span?.from ?? span.from;
		_separable = beside.length == 0 || run.indexOf(beside[0]) == ahead.length;
		_makesKind = beside.exists(
			entry -> entry.children.exists(child -> MemberKinds.COND_DECL_PREFIX_KEYWORD_KINDS.contains(child.kind))
		);
	}

	/** Every name of the prefix: annotations, modifiers, then what the kind folds in. */
	public function names(): Array<String> {
		return annotations.concat(modifiers).concat(folded);
	}

	/**
	 * What of this prefix the spelling `written` of the declaration takes over: each half `written` spells nothing of.
	 * What only fits this kind of declaration is left behind when `sameKind` is false. Null when `written` answers for both
	 * halves, or when no cut separates the half it leaves out.
	 */
	public function carriedInto(written: DeclarationPrefix, sameKind: Bool): Null<CarriedPrefix> {
		if (_makesKind && !sameKind) return null;
		final end: Int = sameKind ? keywordFrom : declarationFrom;
		final keywords: Array<String> = sameKind ? modifiers.concat(folded) : modifiers;
		final noAnnotation: Bool = written.annotations.length == 0;
		final noModifier: Bool = written.modifiers.length + written.folded.length == 0;
		return if (noAnnotation && noModifier)
			{ span: new Span(_from, end), at: written.keywordFrom, names: annotations.concat(keywords) };
		else if (noAnnotation && _separable)
			{ span: new Span(_from, _modifiersFrom), at: written._from, names: annotations };
		else if (noModifier && _separable)
			{ span: new Span(_modifiersFrom, end), at: written.keywordFrom, names: keywords };
		else
			null;
	}

	/** The prefix of the declaration `siblings[index]`; null when it has no source span. */
	public static function of(source: String, siblings: Array<QueryNode>, index: Int, shape: RefShape): Null<DeclarationPrefix> {
		final decl: QueryNode = siblings[index];
		final span: Null<Span> = decl.span;
		var first: Int = index;
		while (first > 0 && ElementSpan.isDeclPrefixSibling(siblings[first - 1])) first--;
		return span == null ? null : new DeclarationPrefix(source, siblings.slice(first, index), decl, span, shape);
	}

	/**
	 * The prefix of every outermost declaration that starts in `window`, in source order; a conditional region around
	 * whole declarations is read through to them. A run left with no declaration behind it answers nothing.
	 */
	public static function allIn(source: String, root: QueryNode, window: Span, shape: RefShape): Array<DeclarationPrefix> {
		final found: Array<DeclarationPrefix> = [];
		for (index => child in root.children) {
			final span: Null<Span> = child.span;
			if (span == null || ElementSpan.isDeclPrefixSibling(child)) continue;
			final starts: Bool = span.from >= window.from && span.from < window.to;
			if (starts && child.kind != MemberKinds.CONDITIONAL_REGION_KIND) {
				final prefix: Null<DeclarationPrefix> = of(source, root.children, index, shape);
				if (prefix != null) found.push(prefix);
			} else {
				for (prefix in allIn(source, child, window, shape)) found.push(prefix);
			}
		}
		return found;
	}

	/** How a message names `entry`: an annotation without its arguments, a modifier as written, a region by its condition and entries. */
	private static function entryName(source: String, entry: QueryNode): String {
		final span: Null<Span> = entry.span;
		final head: Null<Span> = entry.children[0]?.span;
		return if (span == null)
			entry.name ?? entry.kind
		else if (entry.kind == MemberKinds.CONDITIONAL_REGION_KIND && head != null)
			[source.substring(span.from, head.from).trim()].concat(entry.children.map(entryName.bind(source))).join(' ')
		else if (MemberKinds.META_KINDS.contains(entry.kind))
			entry.name ?? entry.children[0]?.name ?? entry.kind
		else
			source.substring(span.from, span.to).trim();
	}

	/** Where `decl`'s own keyword starts behind the last folded modifier, which starts at `modifierFrom`. */
	private static function keywordAfter(decl: QueryNode, wrapped: Null<QueryNode>, modifierFrom: Int): Int {
		return wrapped?.span?.from ?? decl.tokenSpans().find(token -> token.from > modifierFrom)?.from ?? modifierFrom;
	}

	/** The token `node` itself matched at `at`; empty when it matched none there. */
	private static function tokenAt(source: String, node: QueryNode, at: Int): String {
		final token: Null<Span> = node.tokenSpans().find(span -> span.from == at);
		return token == null ? '' : source.substring(token.from, token.to);
	}

}
