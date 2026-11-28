package anyparse.query;

import anyparse.runtime.Span;

using Lambda;

/**
 * The one answer to "how is a bracketed, separated list written again with other elements, laid the way the source laid
 * it": the opening, the narrowest separator and the closing are fragments copied from the list's own source by span, so a
 * packed list stays packed, a wrapped one stays wrapped at its indent and a trailing separator stays. A grammar's
 * `Constructs.arrayLike` builds on it and parses the result back.
 */
@:nullSafety(Strict)
final class ListLayout {

	/**
	 * `items` laid as `list`, a node of `source` holding at least one element, is: from the list's opening up to its first
	 * element, then `items` apart by the narrowest separator the list keeps between two elements, then what follows its last
	 * element. A list that shows no separator (one element, none after it) is joined by `written`, the separator token the grammar
	 * writes, followed by the gap that opens the list. Null when nothing is to be laid, when the list has no element or an element
	 * without a span, when anything but layout and the list's own tokens sits among its elements (a comment would be left behind
	 * or misplaced), or when no separator is known.
	 */
	public static function relaid(source: String, list: QueryNode, items: Array<String>, written: Null<String>): Null<String> {
		final span: Null<Span> = list.span;
		final tokens: Array<Span> = list.tokenSpans();
		if (span == null || items.length == 0 || list.children.length == 0 || tokens.length < 2) return null;
		final elements: Array<Span> = [];
		for (child in list.children) {
			final own: Null<Span> = child.span;
			if (own == null) return null;
			elements.push(own);
		}
		final open: Span = tokens[0];
		final close: Span = tokens[tokens.length - 1];
		final first: Span = elements[0];
		final last: Span = elements[elements.length - 1];
		if (open.from != span.from || close.to != span.to) return null;
		final gaps: Array<Span> = [new Span(span.from, first.from), new Span(last.to, span.to)];
		final between: Array<Span> = [ for (i in 1...elements.length) new Span(elements[i - 1].to, elements[i].from) ];
		for (gap in gaps.concat(between)) if (residue(source, gap, tokens).trim() != '') return null;
		var separator: Null<String> = null;
		for (gap in between) {
			final text: String = source.substring(gap.from, gap.to);
			if (separator == null || text.length < separator.length) separator = text;
		}
		if (separator == null) {
			final shown: Null<String> = tokens.length < 3 ? written : source.substring(tokens[1].from, tokens[1].to);
			if (shown == null) return null;
			separator = shown + source.substring(open.to, first.from);
		}
		return source.substring(span.from, first.from) + items.join(separator) + source.substring(last.to, span.to);
	}

	/** What of `gap` in `source` the `tokens` do not cover. */
	private static function residue(source: String, gap: Span, tokens: Array<Span>): String {
		final buf: StringBuf = new StringBuf();
		for (at in gap.from ... gap.to) if (!tokens.exists(t -> t.from <= at && at < t.to)) buf.addChar(source.fastCodeAt(at));
		return buf.toString();
	}

}
