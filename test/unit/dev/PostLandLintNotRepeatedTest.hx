package unit.dev;

import dev.BaseLint;
import dev.Battery;
import dev.GateTree;
import dev.LintHeapLedger;
import dev.LintScope;
import dev.PostLand;
import devkit.Cmd.cmd;
import devkit.Lease.LeaseMode;
import devkit.Summary.Outcome;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * When a post-land run lints the landed commit: not when the battery of its land linted the whole tree of that very commit green, in
 * every other shape of a land.
 */
@:nullSafety(Strict) final class PostLandLintNotRepeatedTest extends Test {

	/** A lint's peak, in MiB, within the budget the stand-in probe reports. */
	private static inline final PEAK_WITHIN: Int = 500;

	/** A lint's peak, in MiB, over that budget. */
	private static inline final PEAK_OVER: Int = 2000;

	private static final CALLS: String = 'calls';

	/** The land's shape whose lint is known: nothing is linted, the log names the battery, the run stays green, the snapshot stands. */
	@:pin('control')
	@:killer('M-POSTLAND-GREEN-BATTERY-LINT-REPEATED')
	@:killer('M-POSTLAND-BATTERY-LINT-SOURCE-UNSAID')
	@:killer('M-POSTLAND-BATTERY-LINT-LEAVES-NO-SNAPSHOT')
	public function testAWholeGreenBatteryLintOfTheLandedCommitIsNotRepeated(): Void {
		LandedBaseReadingTest.landed((dir, gate, tree) -> {
			engine(dir, gate, tree);
			Assert.equals('passed', LintStandIn.battery(dir, tree, 'lint').outcome);
			Assert.equals(1, lintsOf(dir), 'the battery linted once');
			final notes: Array<String> = [];
			final verdict: Outcome = lintAfter(dir, gate, tree, notes.push);
			Assert.equals(1, lintsOf(dir), 'the post-land lint repeats the battery\'s');
			Assert.isTrue(verdict.match(Skipped(_)), 'got $verdict');
			Assert.isTrue(PostLand.runVerdict(verdict, Passed).match(Passed), 'a run without a lint of its own is not green');
			Assert.stringContains(BaseLint.sourceOf(shortOf(gate)), notes.join('\n'));
			Assert.equals('[]\n', File.getContent(dir.file('cache/${shortOf(gate)}-${LintScope.snapshotName()}')));
			Assert.same([LintHeapLedger.BATTERY], [ for (kept in LintHeapLedger.under(dir.file('cache')).records()) kept.source ]);
		});
	}

	/** The land's other shape: the battery's report carried the base's findings, so nothing has linted the whole commit yet. */
	@:pin('control')
	@:killer('M-BATTERY-CARRIED-LINT-OFFERED')
	public function testALandWhoseBatteryLintedAScopeIsLintedWhole(): Void {
		LandedBaseReadingTest.landed((dir, gate, tree) -> {
			engine(dir, gate, tree);
			File.saveContent(dir.file('cache/b1-${LintScope.snapshotName()}'), '[]');
			Assert.equals('passed', LintStandIn.battery(dir, tree, 'lint', { base: 'b1', lintScope: ['src/A.hx'] }).outcome);
			assertLinted(dir, gate, tree);
		});
	}

	/** A red lint row can be waived (`--allow lint`), so a land does not prove its battery's lint green. */
	@:pin('control')
	@:killer('M-BASE-LINT-RED-RUN-MARKED-GREEN')
	public function testALandWhoseBatteryLintEndedBadlyIsLintedAgain(): Void {
		LandedBaseReadingTest.landed((dir, gate, tree) -> {
			engine(dir, gate, tree, PEAK_WITHIN, 1);
			Assert.equals('failed', LintStandIn.battery(dir, tree, 'lint').outcome);
			assertLinted(dir, gate, tree);
		});
	}

	@:pin('control')
	@:killer('M-BATTERY-LINT-OVER-BUDGET-MARKED-GREEN')
	public function testALandWhoseBatteryLintWentOverTheHeapBudgetIsLintedAgain(): Void {
		LandedBaseReadingTest.landed((dir, gate, tree) -> {
			engine(dir, gate, tree, PEAK_OVER);
			Assert.equals('failed', LintStandIn.battery(dir, tree, 'lint').outcome);
			engine(dir, gate, tree);
			assertLinted(dir, gate, tree);
		});
	}

	/** The entry a gate or a warm run measures for a base says what the lint printed and judges nothing. */
	@:pin('control')
	@:killer('M-BASE-LINT-READING-IS-A-VERDICT')
	public function testAReadingNoBatteryJudgedIsNoVerdict(): Void {
		LandedBaseReadingTest.landed((dir, gate, tree) -> {
			engine(dir, gate, tree);
			Assert.isNull(BaseLint.offer(tree, cmd('printf []').run(), dir.file('cache')));
			assertLinted(dir, gate, tree);
		});
	}

	@:pin('control')
	@:killer('M-BASE-LINT-STAMP-WITHOUT-COMMIT')
	public function testTheVerdictOfAnotherCommitIsNotTaken(): Void {
		LandedBaseReadingTest.landed((dir, gate, tree) -> {
			engine(dir, gate, tree);
			Assert.equals('passed', LintStandIn.battery(dir, tree, 'lint').outcome);
			final git: Array<String> = ['-c', 'user.name=t', '-c', 'user.email=t@t'];
			cmd('git $git commit -q --allow-empty -m next').at(tree).check();
			assertLinted(dir, gate, tree);
		});
	}

	/** The run's log goes with a green run, so the land itself says whose lint verdict stands. */
	@:pin('control')
	@:killer('M-LAND-BATTERY-LINT-SOURCE-UNSAID')
	public function testTheLandSaysWhoseLintVerdictStands(): Void {
		LandedBaseReadingTest.landed((dir, gate, tree) -> {
			engine(dir, gate, tree);
			final source: String = BaseLint.sourceOf(shortOf(gate));
			Assert.isFalse(notesOf(dir, gate, tree, true).contains(source), 'no battery has linted yet');
			Assert.equals('passed', LintStandIn.battery(dir, tree, 'lint').outcome);
			Assert.isTrue(notesOf(dir, gate, tree, true).contains(source));
			Assert.isFalse(notesOf(dir, gate, tree, false).contains(source), 'the hxcpp-only run has no lint to spare');
		});
	}

	/** A report cut after it was kept could not stand as the snapshot the next land compares with. */
	@:pin('control')
	@:killer('M-BASE-LINT-GREEN-CUT-REPORT-TAKEN')
	public function testAGreenVerdictWhoseReportWasCutIsLintedAgain(): Void {
		LandedBaseReadingTest.landed((dir, gate, tree) -> {
			engine(dir, gate, tree);
			Assert.equals('passed', LintStandIn.battery(dir, tree, 'lint').outcome);
			final report: Null<String> = BaseLint.greenOf(gate.base, dir.file('cache'));
			if (report == null) {
				Assert.fail('the battery left no verdict');
				return;
			}
			File.saveContent(report, '[{');
			assertLinted(dir, gate, tree);
		});
	}

	/** The run holds no land lock, so the next land may be reading the old snapshot: it is replaced whole, never rewritten in place. */
	@:pin('control')
	@:killer('M-POSTLAND-BATTERY-LINT-REWRITES-SNAPSHOT')
	public function testTheSnapshotIsReplacedWholeUnderAReader(): Void {
		LandedBaseReadingTest.landed((dir, gate, tree) -> {
			engine(dir, gate, tree);
			Assert.equals('passed', LintStandIn.battery(dir, tree, 'lint').outcome);
			final snapshot: String = dir.file('cache/${shortOf(gate)}-${LintScope.snapshotName()}');
			final held: String = dir.file('held');
			File.saveContent(snapshot, '[ ]');
			js.node.Fs.linkSync(snapshot, held);
			final verdict: Outcome = lintAfter(dir, gate, tree, _ -> {});
			Assert.isTrue(verdict.match(Skipped(_)), 'got $verdict');
			Assert.equals('[ ]', File.getContent(held), 'the file a reader holds was rewritten');
			Assert.equals('[]\n', File.getContent(snapshot));
		});
	}

	/** What a land of the commit `tree` stands at notes when it starts the run after it. */
	private static function notesOf(dir: TempDir, gate: GateTree, tree: String, impacted: Bool): Array<String> {
		final notes: Array<String> = [];
		final started: Outcome = PostLand.afterwards(
			(_, _, _, _) -> Passed, impacted, tree, gate.base, dir.file('cache'), ['src/A.hx'], notes.push
		);
		Assert.isTrue(started.match(Passed), 'got $started');
		return notes;
	}

	/** The post-land lint of `tree` runs the engine once more, whatever the battery left. */
	private static function assertLinted(dir: TempDir, gate: GateTree, tree: String): Void {
		final before: Int = lintsOf(dir);
		final verdict: Outcome = lintAfter(dir, gate, tree, _ -> {});
		Assert.isFalse(verdict.match(Skipped(_)), 'got $verdict');
		Assert.equals(before + 1, lintsOf(dir));
	}

	private static function lintAfter(dir: TempDir, gate: GateTree, tree: String, note: String -> Void): Outcome {
		return PostLand.wholeLint(gate.tree, shortOf(gate), dir.file('cache'), tree, Unpooled, note);
	}

	private static function shortOf(gate: GateTree): String {
		return gate.base.substr(0, Battery.KEY_LENGTH);
	}

	/**
	 * An engine in `tree` that prints an empty report, leaves `peakMiB` as its lint's heap, ends with `status` and adds a line per
	 * call to `CALLS` in `dir`.
	 */
	private static function engine(dir: TempDir, gate: GateTree, tree: String, peakMiB: Int = PEAK_WITHIN, status: Int = 0): Void {
		final logged: String = 'echo "$$*" >> \'${dir.file(CALLS)}\'\n';
		LintStandIn.heapEngine(tree, '$logged${LintStandIn.heapStub(peakMiB)}echo \'[]\'\nexit $status\n');
		// the stand-in's own files are no change of the commit
		File.saveContent(Path.join([gate.tree, '.git/info/exclude']), 'bin/\ntools/\n');
	}

	/** How many of the calls of the engine in `dir` linted, its rule listing apart. */
	private static function lintsOf(dir: TempDir): Int {
		final calls: String = dir.file(CALLS);
		return FileSystem.exists(calls) ? File.getContent(calls).split('\n').filter(line -> line.contains('--all')).length : 0;
	}

}
