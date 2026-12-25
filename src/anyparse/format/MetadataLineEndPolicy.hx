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
 * Under a weight cap a segment of short neighbours that weighs more breaks one
 * per line (`weighShort`), and a lone element or a last row keeps the declaration's
 * line only while it weighs no more with what that carries (`rowCarries`). Under a
 * cap on the run alone only the trailing short elements share a line (`tailShort`),
 * and a run whose lone or trailing ones weigh more goes one element per line.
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
	 * The `short` answers of a `Fit` run of several under the weight cap `max`, each element weighing its `weights`: a
	 * segment of short neighbours weighing more than `max` is no row, so its elements break one per line as a row past the
	 * width does. `0` is no cap.
	 */
	public static function weighShort(short: Array<Bool>, weights: Array<Int>, max: Int): Array<Bool> {
		if (max <= 0) return short;
		final weighed: Array<Bool> = short.copy();
		final last: Int = short.length - 1;
		var from: Int = 0;
		var line: Int = 0;
		for (i => isShort in short) {
			if (!isShort) {
				from = i + 1;
				continue;
			}
			line += weights[i];
			if (i < last && short[i + 1]) continue;
			if (line > max) for (j in from ... i + 1) weighed[j] = false;
			from = i + 1;
			line = 0;
		}
		return weighed;
	}

	/**
	 * Whether the row that closes a `Fit` run, the segment of `short` neighbours at its end, keeps the declaration's line
	 * under the weight cap `max`: the row's `weights` with `tail`, what the declaration carries on that line, weigh no more.
	 * A lone element is a run whose only element is short. `0` is no cap.
	 */
	public static function rowCarries(short: Array<Bool>, weights: Array<Int>, tail: Int, max: Int): Bool {
		if (max <= 0) return true;
		var line: Int = tail;
		var i: Int = short.length - 1;
		while (i >= 0 && short[i]) {
			line += weights[i];
			i--;
		}
		return line <= max;
	}

	/**
	 * The `short` answers of a `Fit` run of several under the run cap `runMax`: only the elements after the last one that is
	 * not short, the row the run joins to the declaration's line, may share a line. A row before that one is joined to
	 * nothing, so its elements go one per line whatever they weigh. `0` is no cap, and `short` stands as it is.
	 */
	public static function tailShort(short: Array<Bool>, runMax: Int): Array<Bool> {
		if (runMax <= 0) return short;
		final lastLong: Int = short.lastIndexOf(false);
		return [ for (i in 0...short.length) i > lastLong ];
	}

}
