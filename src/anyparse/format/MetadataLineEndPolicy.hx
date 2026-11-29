package anyparse.format;

/**
 * Line-end policy for a metadata `@:tryparse` Star — controls
 * inter-element separator and the gap between the LAST metadata and
 * the next sibling field (modifier / member keyword).
 *
 * Only `None` reads the source layout; every other policy's output is a
 * function of the AST and the knob.
 *
 * `None` — no break is added: an inter-element separator is a single
 * space unless the source breaks there, where one line break stays (a
 * blank does not), and the gap after the last element follows the source.
 *
 * `After` — every inter-element separator becomes a hardline AND a
 * hardline fires after the last element: one metadata per line.
 *
 * `AfterLast` / `ForceAfterLast` — inter-element separator is a single
 * space AND a hardline fires after the last element: the
 * `@A @B @C\nfunction main()` shape.
 *
 * `Fit` — decided by width, from what the grammar's predicates read off each
 * element: one simple element stays on the declaration's line when that line
 * fits; in a run of several two short neighbours share a line, a long one
 * stands alone, and a short last one stays on the declaration's line; a run
 * of short ones only is one row that breaks one per line when it does not
 * fit; anything else is one per line. A grammar may name predicates over what
 * follows the run that send the lone or the last element to its own line all the same.
 * Under a weight cap a run one of whose joined lines would weigh more keeps its
 * source layout, as under `None` (`overweight`).
 *
 * Consumed by `@:fmt(metaLineEndPolicy('<optField>'))` and its
 * `metaLineEndIfCtor` / `metaLineEndChain` refinements, which name a
 * metadata site's knob (`anyparse.macro.WriterMetaLineEndLowering`).
 *
 * Format-neutral — lives in `anyparse.format` so grammars for other
 * languages that carry sequence-style annotations (decorators,
 * attributes) can reuse the same shape.
 */
enum abstract MetadataLineEndPolicy(Int) from Int to Int {

	final None = 0;
	final After = 1;
	final AfterLast = 2;
	final ForceAfterLast = 3;
	final Fit = 4;

	/**
	 * Whether a `Fit` run would join a line heavier than `max`, summing each element's `weights` over the lines it joins:
	 * a lone simple element (`fit` `1`) with `tail`, what the declaration carries on its line; in a run of several
	 * (`fit` `2`) each segment of `short` neighbours, the last one with `tail` when it keeps the declaration's line
	 * (`glues`). Any other run joins no line.
	 */
	public static function overweight(fit: Int, short: Array<Bool>, glues: Bool, weights: Array<Int>, tail: Int, max: Int): Bool {
		if (fit == 1) return weights[0] + tail > max;
		if (fit != 2) return false;
		final last: Int = weights.length - 1;
		var line: Int = 0;
		var count: Int = 0;
		for (i in 0...weights.length) if (short[i]) { // noqa: prefer-keyvalue-loop
			line += weights[i];
			count++;
			if (i < last && short[i + 1]) continue;
			final total: Int = i == last && glues ? line + tail : line;
			if ((count > 1 || (i == last && glues)) && total > max) return true;
			line = 0;
			count = 0;
		}
		return false;
	}

}
