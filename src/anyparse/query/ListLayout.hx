package anyparse.query;

import anyparse.check.Check.FixEdit;
import anyparse.runtime.Span;

using Lambda;

/**
 * The one answer to "how is a bracketed, separated list written again with other elements, laid the way the source laid
 * it": the opening, the narrowest separator and the closing are fragments copied from the list's own source by span, so a
 * packed list stays packed, a wrapped one stays wrapped at its indent and a trailing separator stays. A grammar's
 * `Constructs.arrayLike` builds on it and parses the result back.
 */
@:nullSafety(Strict) final class ListLayout {

	/**
	 * `items` laid as `list`, a node of `source` holding at least one element, is: from the list's opening up to its first
	 * element, then `items` apart by the narrowest separator the list keeps between two elements, then what follows its last
	 * element. A list that shows no separator (one element, none after it) is joined by `written`, the separator token the grammar
	 * writes, followed by the gap that opens the list. Null when nothing is to be laid, when the list has no element or an element
	 * without a span, when anything but layout and the list's own tokens sits among its elements (a comment would be left behind
	 * or misplaced), or when no separator is known.
	 */
	public static function relaid(source: String, list: QueryNode, items: Array<String>, written: Null<String>): Null<String> {
		final separator: Null<String> = items.length == 0 ? null : separatorOf(source, list, written);
		final span: Null<Span> = list.span;
		final elements: Array<Span> = elementsOf(source, list) ?? [];
		final first: Null<Span> = elements[0];
		final last: Null<Span> = elements[elements.length - 1];
		return separator == null || span == null || first == null || last == null
			? null
			: source.substring(span.from, first.from) + items.join(separator) + source.substring(last.to, span.to);
	}

	/**
	 * The insert putting `items` after the last element of `list`, a node of `source`, each led by the separator `relaid` lays
	 * between two elements; the elements already there and a trailing separator stay as written. Null when there is nothing to
	 * put, and on every list `relaid` refuses.
	 */
	public static function appended(source: String, list: QueryNode, items: Array<String>, written: Null<String>): Null<FixEdit> {
		final separator: Null<String> = items.length == 0 ? null : separatorOf(source, list, written);
		final elements: Array<Span> = elementsOf(source, list) ?? [];
		final last: Null<Span> = elements[elements.length - 1];
		return separator == null || last == null
			? null
			: { span: new Span(last.to, last.to), text: items.map(item -> separator + item).join('') };
	}

	/**
	 * `appended` of the first `count` elements of `probe`, a list like `list` the grammar laid in `written` (its spans offset by
	 * `base`), each copied from it by span. The separator token `probe` shows stands in where `list` shows none; a probe that
	 * shows none ends each element on its own terminator. Null when `probe` holds no element past the `count`th, and on every
	 * list `relaid` refuses.
	 */
	public static function appendedFrom(
		source: String, list: QueryNode, written: String, base: Int, probe: QueryNode, count: Int
	): Null<FixEdit> {
		final tokens: Array<Span> = probe.tokenSpans();
		final elements: Array<Span> = elementsOf(written, probe, base) ?? [];
		if (elements.length <= count || tokens.length < 2) return null;
		final items: Array<String> = elements.slice(0, count).map(element -> written.substring(element.from, element.to));
		final separator: String = tokens.length < 3 ? '' : written.substring(tokens[1].from - base, tokens[1].to - base);
		return appended(source, list, items, separator);
	}

	/** What of `gap` in `source` the `tokens` do not cover. */
	private static function residue(source: String, gap: Span, tokens: Array<Span>): String {
		final buf: StringBuf = new StringBuf();
		for (at in gap.from ... gap.to) if (!tokens.exists(t -> t.from <= at && at < t.to)) buf.addChar(source.fastCodeAt(at));
		return buf.toString();
	}

	/**
	 * The separator `relaid` lays between two elements of `list`, a node of `source`: the narrowest the list keeps, or
	 * `written` and the gap opening the list when it shows none. Null on every list `relaid` refuses.
	 */
	private static function separatorOf(source: String, list: QueryNode, written: Null<String>): Null<String> {
		final span: Null<Span> = list.span;
		final tokens: Array<Span> = list.tokenSpans();
		final elements: Array<Span> = elementsOf(source, list) ?? [];
		if (span == null || elements.length == 0 || tokens.length < 2) return null;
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
		if (separator != null) return separator;
		final shown: Null<String> = tokens.length < 3 ? written : source.substring(tokens[1].from, tokens[1].to);
		return shown == null ? null : shown + source.substring(open.to, first.from);
	}

	/**
	 * The span of each element of `list`, a node of `source` whose spans are offset by `base`, ending where its own text ends: a
	 * node's span may run on over the layout that follows it, which belongs to the gap before the next element or the closing.
	 * Null when an element has no span.
	 */
	private static function elementsOf(source: String, list: QueryNode, base: Int = 0): Null<Array<Span>> {
		final out: Array<Span> = [];
		for (child in list.children) {
			final own: Null<Span> = child.span;
			if (own == null) return null;
			final from: Int = own.from - base;
			out.push(new Span(from, from + source.substring(from, own.to - base).rtrim().length));
		}
		return out;
	}

}
