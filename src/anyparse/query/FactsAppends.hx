package anyparse.query;

import anyparse.query.CompilerFacts.FactNode;
import anyparse.runtime.Span;

using Lambda;
using anyparse.util.Groups;

/**
 * The one answer to "what did the compiler type an array comprehension and the values it appends", over its facts: the
 * compiler writes a comprehension as an append of the body to an array, a call at the body's range on a receiver at the
 * whole comprehension's.
 */
@:nullSafety(Strict) final class FactsAppends {

	/**
	 * Every type the configurations gave the array that the comprehension at exactly `comprehension` of `file` builds out of
	 * its `body`; empty when the facts record none.
	 */
	public static function arraysAt(facts: CompilerFacts, file: String, comprehension: Span, body: Span): Array<String> {
		final types: Array<String> = [];
		for (c in facts.callsAt(file, body)) {
			final receiver: Null<String> = c.receiver;
			if (receiver != null && same(c.receiverAt?.span, comprehension)) types.pushUnique(receiver);
		}
		return types;
	}

	/**
	 * Every type the configurations gave the value at exactly `value` of `file`, one a comprehension appends:
	 * `CompilerFacts.valueTypesAt`, and for a value the facts type at no site — an indexed read — the type it was handed to
	 * the append at. That is its type after a conversion, so a value some call the text does not write converts has none.
	 */
	public static function valuesAt(facts: CompilerFacts, file: String, value: Span): Array<String> {
		final types: Array<String> = facts.valueTypesAt(file, value);
		final nodes: Array<FactNode> = facts.nodesAround(file, value);
		final key: String = facts.keyOf(file);
		if (!nodes.exists(converts.bind(_, key, value)))
			for (n in nodes)
				for (h in n.handed)
					if (h.at.file == key && same(h.at.span, value)) types.pushUnique(h.from);
		return types;
	}

	/** Whether `n` types code at `value` of the file keyed `key`, or an inlined call whose site holds it: what may convert it. */
	private static function converts(n: FactNode, key: String, value: Span): Bool {
		return FactText.typedSites(n, true).exists(s -> s.at?.file == key && same(s.at?.span, value)) || n.calls.exists(c -> {
			final site: Null<Span> = c.site?.span;
			c.site?.file == key && site != null && site.from <= value.from && value.to <= site.to;
		});
	}

	private static function same(at: Null<Span>, span: Span): Bool {
		return at?.from == span.from && at?.to == span.to;
	}

}
