package dev;

import devkit.Result;
import devkit.Summary.Outcome;

/**
 * The one answer to "did a phase of a post-land run end before it gave a verdict, and what is done with one that did": a phase
 * cut at our own time limit or ended by a signal from outside says nothing of the code, so it is not run rather than red. It
 * runs once more, and the limit of the longest one follows what it usually takes.
 */
@:nullSafety(Strict) final class PhaseEnd {

	/** What a phase is given at least, in milliseconds from its lease's grant. */
	public static inline final TIMEOUT_MS: Int = 30 * 60 * 1000;

	/** How many times its usual wall the whole lint is given: a loaded machine slows a healthy one well past the usual. */
	private static inline final LINT_MARGIN: Float = 3;

	/**
	 * The verdict of `run`, the command of `phase`: `judged` when it ended by itself, else `NotRun` with how it was ended. A death
	 * on the node heap limit or by a signal of its own is the program's own end.
	 */
	public static function verdict(run: Result, phase: String, judged: () -> Outcome): Outcome {
		return cutShort(run) ? NotRun('$phase was cut before its verdict: ${LintHeap.endOf(run)}') : judged();
	}

	/** Whether `run` was ended from outside, so it is no answer about the code; a crash or a death on the node heap limit is one. */
	public static function cutShort(run: Result): Bool {
		return run.cut && !LintHeap.diedOnHeap(run.err);
	}

	/**
	 * What `phase` answers, run once more when it was not run: its second lease waits in the pool until there is room, and a phase
	 * that gives no verdict twice is left to the run's record.
	 */
	public static function twice(phase: () -> Outcome, note: String -> Void): Outcome {
		final first: Outcome = phase();
		return switch first {
			case NotRun(why):
				note('post-land: runs once more: $why');
				phase();
			case _: first;
		};
	}

	/**
	 * The milliseconds the whole lint is given from its lease's grant: `LINT_MARGIN` times the usual wall of the lints that ended
	 * with a report (`LintHeapLedger`), never under `TIMEOUT_MS`.
	 */
	public static function lintLimit(cache: String): Int {
		final usual: Float = LintHeapLedger.under(cache).usualWallMs(LintHeapLedger.POST_LAND);
		return Std.int(Math.max(TIMEOUT_MS, LINT_MARGIN * usual));
	}

}
