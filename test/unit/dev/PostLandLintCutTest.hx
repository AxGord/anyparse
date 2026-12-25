package unit.dev;

import dev.LintHeapLedger;
import dev.PhaseEnd;
import dev.PostLand;
import devkit.CpuMeter;
import devkit.ExecLedger;
import devkit.Lease.LeaseMode;
import devkit.Summary.Outcome;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

/**
 * A phase of a post-land run that was ended from outside before its report gave no verdict: it is not run, it runs once more, and
 * a commit left without a verdict is named with the reason and refuses no land. Only what the phase itself found or broke on is red.
 */
@:nullSafety(Strict) final class PostLandLintCutTest extends Test {

	/** Milliseconds a stand-in lint that never prints is given. */
	private static inline final LIMIT_MS: Int = 2000;

	@:pin('control')
	@:killer('M-PHASE-CUT-IS-JUDGED')
	public function testALintEndedByASignalWithNoReportIsNotRunAndNotRed(): Void {
		for (signal in ['TERM', 'KILL']) TempDir.with(dir -> {
			final verdict: Outcome = lintOf(dir, 'kill -$signal $$$$; sleep 5');
			Assert.isTrue(verdict.match(NotRun(_)), '$signal: got $verdict');
		});
	}

	/** A post-land run meters its phases with time(1), which has a failure status of its own for a program SIGKILL ended. */
	@:pin('control')
	@:killer('M-CPUMETER-SIGNAL-LOST')
	public function testAKilledLintOfAMeteredRunIsNotRunAndNotRed(): Void {
		TempDir.with(dir -> {
			final verdict: Outcome = metered(dir, () -> lintOf(dir, 'kill -KILL $$$$; sleep 5'));
			Assert.isTrue(verdict.match(NotRun(_)), 'the lint: got $verdict');
		});
		TempDir.with(dir -> {
			final path: String = dir.file('wf-run');
			File.saveContent(path, '#!/bin/sh\nwhile [ "$$1" != "--" ]; do shift; done\nshift\n"$$@"\nkill -KILL $$$$\n');
			js.node.Fs.chmodSync(path, '755');
			final tree: String = PostLandLintVerdictTest.tree(dir, 'true');
			final verdict: Outcome = metered(
				dir, () -> PostLand.wholeLint('/nonexistent', 'abc1234', dir.path, tree, Own(path, 1), null, LIMIT_MS)
			);
			Assert.isTrue(verdict.match(NotRun(_)), 'its lease wrapper: got $verdict');
		});
	}

	/** Half a report is none: a lint cut while it prints is not run either. */
	@:pin('control')
	@:killer('M-PHASE-CUT-IS-JUDGED')
	public function testALintCutAtItsLimitIsNotRunAndNotRed(): Void {
		for (printed in ['', 'echo "[{";']) TempDir.with(dir -> switch lintOf(dir, '$printed exec sleep 60', LIMIT_MS) {
			case NotRun(why): Assert.stringContains('timed out after $LIMIT_MS ms', why);
			case other: Assert.fail('got $other');
		});
	}

	@:pin('control')
	@:killer('M-POSTLAND-PHASE-NOT-RETRIED')
	public function testALintCutOnceRunsAgainAndItsSecondVerdictStands(): Void {
		TempDir.with(dir -> {
			final mark: String = dir.file('ran');
			final verdict: Outcome = PostLand.timed(
				dir.path, 'lint', _ -> lintOf(dir, 'if [ -e "$mark" ]; then echo "[]"; else touch "$mark"; kill -TERM $$$$; fi')
			);
			Assert.isTrue(verdict.match(Passed), 'got $verdict');
			Assert.equals(2, ExecLedger.under(dir.path).rows().length, 'each run is a row of its own');
		});
	}

	/** A lint queued for its lease past its whole limit still gets that limit once it is granted. */
	@:pin('control')
	@:killer('M-LEASE-CLOCK-FROM-SPAWN')
	public function testTheLimitOfTheLintCountsNoWaitForItsLease(): Void {
		TempDir.with(dir -> {
			final path: String = dir.file('wf-run');
			File.saveContent(path, '#!/bin/sh\nwhile [ "$$1" != "--" ]; do shift; done\nshift\nsleep 3\nexec "$$@"\n');
			js.node.Fs.chmodSync(path, '755');
			final tree: String = PostLandLintVerdictTest.tree(dir, 'echo "[]"');
			final verdict: Outcome = PostLand.wholeLint('/nonexistent', 'abc1234', dir.path, tree, Own(path, 1), null, LIMIT_MS);
			Assert.isTrue(verdict.match(Passed), 'got $verdict');
		});
	}

	@:pin('control')
	@:killer('M-POSTLAND-LINT-LIMIT-IGNORES-LEDGER')
	public function testTheWholeLintRunsUnderTheLimitItsLedgerGives(): Void {
		TempDir.with(dir -> {
			for (_ in 0...3) PhaseEndTest.wall(dir, LintHeapLedger.POST_LAND, PhaseEnd.TIMEOUT_MS);
			final notes: Array<String> = [];
			Assert.isTrue(lintOf(dir, 'echo "[]"', notes.push).match(Passed));
			Assert.stringContains('${PhaseEnd.lintLimit(dir.path) / 1000} s from its grant', notes[0]);
		});
	}

	@:pin('control')
	@:killer('M-POSTLAND-LOST-WITHOUT-REASON')
	public function testARunLeftWithoutAVerdictNamesWhyAndRefusesNoLand(): Void {
		TempDir.with(dir -> {
			FileSystem.createDirectory(dir.file('post-land'));
			PostLand.settle(dir.path, 'abc1234', NotRun('the whole lint was cut'));
			Assert.isNull(PostLand.refusal(dir.path));
			final lines: Array<String> = PostLand.statusLines(dir.path);
			Assert.equals(1, lines.length);
			Assert.stringContains('abc1234', lines[0]);
			Assert.stringContains('the whole lint was cut', lines[0]);
		});
	}

	@:pin('control')
	@:killer('M-PHASE-CUT-IS-JUDGED')
	@:killer('M-POSTLAND-GREEN-SUITE-IS-RED')
	@:killer('M-POSTLAND-SUITE-REASON')
	public function testAWholeSuiteKilledFromOutsideIsNotRunAndARedOneSaysItsVerdict(): Void {
		final totals: String =
			'console.log("--- suite-shard: 2 classes / 3 tests / 4 assertions / 1 failures / 0 errors in 1.000s across 2 shards ---");';
		Assert.isTrue(suiteOf('process.kill(process.pid, "SIGTERM"); setTimeout(() => {}, 5000);').match(NotRun(_)));
		Assert.isTrue(suiteOf('$totals console.log("suite-shard: PASS");').match(Passed));
		Assert.isTrue(
			suiteOf('$totals console.log("suite-shard: FAILED — red"); process.exit(1);').match(Failed('suite-shard: FAILED — red'))
		);
		Assert.isTrue(suiteOf('console.error("Error: no plan"); process.exit(1);').match(Failed('Error: no plan')));
	}

	/** The verdict of the whole lint of a tree whose `bin/apq` runs `script`, under no lease. */
	private static function lintOf(dir: TempDir, script: String, ?note: String -> Void, ?limitMs: Int): Outcome {
		return PostLand.wholeLint('/nonexistent', 'abc1234', dir.path, PostLandLintVerdictTest.tree(dir, script), Unpooled, note, limitMs);
	}

	/** The verdict of the whole suite of a tree whose `bin/dev.js` is `script`, under no lease. */
	private static function suiteOf(script: String): Outcome {
		return TempDir.with(dir -> {
			FileSystem.createDirectory(dir.file('bin'));
			File.saveContent(dir.file('bin/dev.js'), script);
			return PostLand.shardRun('/nonexistent', 'abc1234', dir.path, dir.path, Unpooled, _ -> {});
		});
	}

	/** What `body` answers while a meter in `dir` is active. */
	private static function metered(dir: TempDir, body: () -> Outcome): Outcome {
		var verdict: Outcome = Passed;
		CpuMeter.begin(dir.file('usage'));
		CliFixture.always(CpuMeter.end, () -> verdict = body());
		return verdict;
	}

}
