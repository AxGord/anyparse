package unit.dev;

import dev.LintHeapLedger;
import dev.PhaseEnd;
import devkit.Result;
import devkit.Summary.Outcome;

/** What ends a post-land phase without a verdict, how often such a phase runs, and how long the longest one may take. */
@:nullSafety(Strict) final class PhaseEndTest extends Test {

	@:pin('control')
	@:killer('M-PHASE-CUT-IS-JUDGED')
	@:killer('M-PHASE-SIGNAL-STATUS-IS-JUDGED')
	public function testAPhaseCutAtItsLimitOrKilledFromOutsideIsNotRun(): Void {
		Assert.isTrue(verdictOf(null, '', null, 'lint timed out after 5 ms').match(NotRun(_)), 'cut at the limit');
		Assert.isTrue(verdictOf(null, '', 'SIGTERM').match(NotRun(_)), 'a signal the run names');
		for (signal in [1, 2, 9, 15]) Assert.isTrue(verdictOf(128 + signal, '').match(NotRun(_)), 'signal $signal');
	}

	@:pin('control')
	@:killer('M-PHASE-HEAP-DEATH-IS-NO-VERDICT')
	@:killer('M-PHASE-CRASH-IS-NO-VERDICT')
	public function testAPhaseThatFailedOrCrashedIsJudged(): Void {
		Assert.isTrue(verdictOf(1, 'lint exploded').match(Failed('judged')));
		for (crash in [134, 139]) Assert.isTrue(verdictOf(crash, '').match(Failed('judged')), 'exited $crash');
		Assert.isTrue(verdictOf(null, 'FATAL ERROR: JavaScript heap out of memory').match(Failed('judged')), 'the heap limit');
		Assert.isTrue(verdictOf(null, '', 'SIGSEGV').match(Failed('judged')), 'a crash the run names');
	}

	@:pin('control')
	@:killer('M-PHASE-NEVER-TWICE')
	public function testAPhaseThatWasNotRunRunsOnceMoreAndNoOtherDoes(): Void {
		final notes: Array<String> = [];
		Assert.same([2, 1, 1], [
			runsOf(NotRun('cut'), notes),
			runsOf(Passed, notes),
			runsOf(Failed('red'), notes)
		]);
		Assert.equals(1, notes.length);
		Assert.stringContains('cut', notes[0]);
	}

	@:pin('control')
	@:killer('M-PHASE-LINT-LIMIT-FIXED')
	@:killer('M-PHASE-LINT-LIMIT-NO-FLOOR')
	@:killer('M-LINT-HEAP-USUAL-WALL-ANY-SOURCE')
	public function testTheLimitOfTheWholeLintFollowsItsUsualWallAboveAFloor(): Void {
		TempDir.with(dir -> {
			Assert.equals(PhaseEnd.TIMEOUT_MS, PhaseEnd.lintLimit(dir.path), 'no record');
			wall(dir, LintHeapLedger.POST_LAND, 1000);
			Assert.equals(PhaseEnd.TIMEOUT_MS, PhaseEnd.lintLimit(dir.path), 'a short one');
			for (_ in 0...2) wall(dir, LintHeapLedger.POST_LAND, PhaseEnd.TIMEOUT_MS);
			for (_ in 0...6) wall(dir, LintHeapLedger.BATTERY, 1000);
			Assert.isTrue(PhaseEnd.lintLimit(dir.path) >= 2 * PhaseEnd.TIMEOUT_MS, 'a lint that usually takes the floor has room over it');
		});
	}

	/** Records a lint of `source` that took `wallMs`. */
	public static function wall(dir: TempDir, source: String, wallMs: Float): Void {
		LintHeapLedger.under(dir.path).record({
			at: 1,
			source: source,
			sha: 'abc1234',
			peakMiB: 100,
			budgetMiB: 1000,
			wallMs: wallMs,
			filed: false
		});
	}

	private static function verdictOf(status: Null<Int>, err: String, ?signal: String, failure: String = ''): Outcome {
		final run: Result = new Result('lint', {
			status: status,
			out: '',
			err: err,
			failure: failure,
			overflowed: false,
			signal: signal
		});
		return PhaseEnd.verdict(run, 'the lint', () -> Failed('judged'));
	}

	/** How many times a phase that always answers `outcome` runs. */
	private static function runsOf(outcome: Outcome, notes: Array<String>): Int {
		var runs: Int = 0;
		final last: Outcome = PhaseEnd.twice(() -> {
			runs++;
			return outcome;
		}, notes.push);
		Assert.same(outcome, last);
		return runs;
	}

}
