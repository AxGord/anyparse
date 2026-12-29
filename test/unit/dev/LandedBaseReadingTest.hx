package unit.dev;

import dev.BaseBranch;
import dev.BaseEngine;
import dev.BaseLint;
import dev.BaseSuite;
import dev.GateReuse;
import dev.GateTree;
import dev.LintScope;
import dev.PostLand;
import devkit.Cmd.cmd;
import devkit.Lease.LeaseMode;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

/**
 * The whole lint and the whole suite a land runs on a commit are the base readings of the next gate on that commit, and nothing
 * less than such a run is.
 */
@:nullSafety(Strict) final class LandedBaseReadingTest extends Test {

	/** An engine whose `sweep --file <a> --save <b>` copies `<a>` to `<b>`. */
	private static final COPYING_ENGINE: String =
		"const a=process.argv;require('fs').copyFileSync(a[a.indexOf('--file')+1],a[a.indexOf('--save')+1]);";

	/** Prints the totals `dev shard` ends its tally with. */
	private static final TOTALS: String =
		'console.log("--- suite-shard: 2 classes / 3 tests / 4 assertions / 0 failures / 0 errors in 1.000s across 2 shards ---");';

	@:pin('control')
	@:killer('M-BASE-LINT-OFFER-DROPPED')
	public function testTheWholeLintOfALandedCommitIsTheBaseLintOfTheNextGate(): Void {
		landed((dir, gate, tree) -> {
			final verdict: String = Std.string(PostLand.wholeLint(gate.tree, shortOf(gate), dir.file('cache'), tree));
			Assert.equals('Passed', verdict);
			if (BaseLint.plan(gate)) {
				Assert.fail('the gate starts a base-lint branch');
				return;
			}
			switch BaseLint.read(gate) {
				case Got(report): Assert.equals('[]\n', File.getContent(report));
				case NotGot(why): Assert.fail(why);
			}
		});
	}

	@:pin('control')
	@:killer('M-BASE-SUITE-OFFER-DROPPED')
	public function testTheWholeSuiteOfALandedCommitIsTheBaseSuiteOfTheNextGate(): Void {
		landed((dir, gate, tree) -> {
			File.saveContent(Path.join([tree, 'bin/dev.js']), TOTALS);
			final verdict: String = Std.string(PostLand.shardRun(gate.tree, shortOf(gate), dir.file('cache'), tree, Unpooled, _ -> {}));
			Assert.equals('Passed', verdict);
			if (BaseSuite.plan(gate, true)) {
				Assert.fail('the gate starts a base suite branch');
				return;
			}
			switch BaseSuite.read(gate, Unpooled) {
				case Read(reading):
					Assert.equals(3, reading.tests);
					Assert.equals(4, reading.assertions);
				case Unread(why): Assert.fail(why);
			}
		});
	}

	/** A land whose battery ran everything starts no whole suite after it, so the battery's own readings are the only ones. */
	@:pin('control')
	@:killer('M-BATTERY-WHOLE-LINT-NOT-OFFERED')
	@:killer('M-BATTERY-WHOLE-SUITE-NOT-OFFERED')
	public function testTheBatterysOwnWholeLintAndSuiteAreBaseReadingsToo(): Void {
		landed((dir, gate, tree) -> {
			final linted: String = CliFixture.captureStdout(() -> Assert.equals('passed', LintStandIn.battery(dir, tree, 'lint').outcome));
			Assert.stringContains('battery: base-lint: kept for the next gate', linted);
			Assert.isFalse(BaseLint.plan(gate), 'the gate starts a base-lint branch');
			File.saveContent(Path.join([tree, 'bin/test.js']), BatteryTest.GREEN_RUNNER);
			final said: String = CliFixture.captureStdout(() -> Assert.equals('passed', LintStandIn.battery(dir, tree, 'suite').outcome));
			Assert.stringContains('battery: base: kept for the next gate', said);
			Assert.isFalse(BaseSuite.plan(gate, true), 'the gate starts a base suite branch');
		});
	}

	/** The report of a scoped lint holds the base's findings, and an impact suite counts only the classes it ran. */
	@:pin('control')
	@:killer('M-BATTERY-CARRIED-LINT-OFFERED')
	@:killer('M-BATTERY-IMPACT-SUITE-RUN-WHOLE')
	public function testAScopedLintAndAnImpactSuiteAreNoBaseReadings(): Void {
		landed((dir, gate, tree) -> {
			File.saveContent(dir.file('cache/b1-${LintScope.snapshotName()}'), '[]');
			Assert.equals('passed', LintStandIn.battery(dir, tree, 'lint', { base: 'b1', lintScope: ['src/A.hx'] }).outcome);
			Assert.isTrue(BaseLint.plan(gate), 'a carried report is kept as the base lint');
			File.saveContent(Path.join([tree, 'bin/test.js']), BatteryTest.GREEN_RUNNER);
			Assert.equals('passed', LintStandIn.battery(dir, tree, 'suite', { only: ['unit.cli.ApqDxTier5CliTest'] }).outcome);
			Assert.isTrue(BaseSuite.plan(gate, true), 'an impact suite is kept as the base suite');
		});
	}

	/** A snapshot named for no scope was linted over fewer directories: nothing is carried from it, the land lints everything. */
	@:pin('control')
	@:killer('M-LINTSCOPE-SNAPSHOT-NAMES-NO-SCOPE')
	public function testASnapshotOfAnotherScopeIsNotCarried(): Void {
		landed((dir, gate, tree) -> {
			File.saveContent(dir.file('cache/b1-anyparse.json'), '[]');
			Assert.equals('passed', LintStandIn.battery(dir, tree, 'lint', { base: 'b1', lintScope: ['src/A.hx'] }).outcome);
			Assert.isFalse(BaseLint.plan(gate), 'the lint was scoped over a snapshot of another scope');
		});
	}

	@:pin('control')
	@:killer('M-BASE-BRANCH-OFFER-DIRTY-TREE')
	public function testATreeThatHoldsMoreThanItsCommitLeavesNoReading(): Void {
		landed((dir, gate, tree) -> {
			File.saveContent(Path.join([tree, 'Stray.hx']), 'class Stray {}\n');
			Assert.stringContains('not a clean checkout', offeredLint(dir, tree) ?? '');
			Assert.notNull(offeredLint(dir, dir.path), 'a directory that is no checkout has no commit');
			final linted: String = CliFixture.captureStdout(() -> Assert.equals('passed', LintStandIn.battery(dir, tree, 'lint').outcome));
			Assert.stringContains('battery: base-lint: not kept for the next gate', linted);
			Assert.isTrue(BaseLint.plan(gate));
			File.saveContent(Path.join([tree, 'bin/test.js']), BatteryTest.GREEN_RUNNER);
			final said: String = CliFixture.captureStdout(() -> Assert.equals('passed', LintStandIn.battery(dir, tree, 'suite').outcome));
			Assert.stringContains('battery: base: not kept for the next gate', said);
			Assert.isTrue(BaseSuite.plan(gate, true));
		});
	}

	@:pin('control')
	@:killer('M-BASE-LINT-OFFER-CUT-KEPT')
	public function testALintThatWasCutLeavesNoReading(): Void {
		landed((dir, gate, tree) -> {
			Assert.stringContains('no whole report', BaseLint.offer(tree, cmd('printf [{').run(), dir.file('cache')) ?? '');
			final timedOut: Result = new Result('lint', {
				status: null,
				out: '[]',
				err: '',
				failure: 'the command timed out after 5 ms',
				overflowed: false
			});
			Assert.stringContains('no whole report', BaseLint.offer(tree, timedOut, dir.file('cache')) ?? '');
			Assert.isTrue(BaseLint.plan(gate));
		});
	}

	/** A red suite whose totals were counted is a verdict on the commit, not what a gate may compare its counts with. */
	@:pin('control')
	@:killer('M-POSTLAND-RED-SUITE-OFFERED')
	public function testARedSuiteLeavesNoReading(): Void {
		landed((dir, gate, tree) -> {
			File.saveContent(Path.join([tree, 'bin/dev.js']), '$TOTALS process.exit(1);');
			Assert.isFalse(PostLand.shardRun(gate.tree, shortOf(gate), dir.file('cache'), tree, Unpooled, _ -> {}).match(Passed));
			File.saveContent(Path.join([tree, 'bin/test.js']), BaseSuiteTest.RED_RUNNER);
			Assert.equals('failed', LintStandIn.battery(dir, tree, 'suite').outcome);
			Assert.stringContains('counted no tests', BaseSuite.offer(tree, BaseSuite.corpusState(), 0, 0, dir.file('cache')) ?? '');
			Assert.isTrue(BaseSuite.plan(gate, true));
		});
	}

	/** With a corpus fork the reading holds the sweep the suite left; without that sweep, or once the fork moved, there is none. */
	@:pin('control')
	@:killer('M-BASE-SUITE-OFFER-WITHOUT-SWEEP')
	@:killer('M-BASE-SUITE-OFFER-MOVED-CORPUS')
	public function testASuiteOverACorpusIsAReadingOnlyWithItsSweepAndTheSameCorpus(): Void {
		landed((dir, gate, tree) -> {
			final fork: String = dir.file('fork');
			final cache: String = dir.file('cache');
			FileSystem.createDirectory(fork);
			Sys.putEnv(GateTree.FORK_VAR, fork);
			File.saveContent(Path.join([tree, 'bin/apq.js']), COPYING_ENGINE);
			final before: Null<String> = BaseSuite.corpusState();
			Assert.stringContains('no corpus snapshot', BaseSuite.offer(tree, before, 3, 4, cache) ?? '');
			File.saveContent(Path.join([tree, GateTree.SWEEP_SNAPSHOT]), '{"swept":1}');
			File.saveContent(Path.join([fork, 'A.hx']), 'class A {}\n');
			Assert.stringContains('corpus tree moved', BaseSuite.offer(tree, before, 3, 4, cache) ?? '');
			File.saveContent(Path.join([tree, 'bin/apq.js']), 'process.exit(1);');
			Assert.stringContains('was not written', BaseSuite.offer(tree, BaseSuite.corpusState(), 3, 4, cache) ?? '');
			Assert.isTrue(BaseSuite.plan(gate, true));
			File.saveContent(Path.join([tree, 'bin/apq.js']), COPYING_ENGINE);
			Assert.isNull(BaseSuite.offer(tree, BaseSuite.corpusState(), 3, 4, cache));
			switch BaseSuite.read(gate, Unpooled) {
				case Read(reading): Assert.equals('{"swept":1}', File.getContent(reading.sweep ?? ''));
				case Unread(why): Assert.fail(why);
			}
		});
	}

	/** The corpus is read before the run it is compared with: a fork that moves under the suite leaves no reading of either producer. */
	@:pin('control')
	@:killer('M-POSTLAND-CORPUS-READ-AFTER-THE-SUITE')
	@:killer('M-BATTERY-CORPUS-READ-AFTER-THE-SUITE')
	public function testAForkThatMovesUnderTheSuiteLeavesNoReading(): Void {
		landed((dir, gate, tree) -> {
			final fork: String = dir.file('fork');
			FileSystem.createDirectory(fork);
			Sys.putEnv(GateTree.FORK_VAR, fork);
			File.saveContent(Path.join([tree, 'bin/apq.js']), COPYING_ENGINE);
			final sweep: String = Path.join([tree, GateTree.SWEEP_SNAPSHOT]);
			final moves: String =
				'{const fs=require(\'fs\');fs.appendFileSync(\'$fork/A.hx\',\'class A {}\\n\');fs.writeFileSync(\'$sweep\',\'{}\');}';
			File.saveContent(Path.join([tree, 'bin/dev.js']), '$moves$TOTALS');
			File.saveContent(Path.join([tree, 'bin/test.js']), '$moves${BatteryTest.GREEN_RUNNER}');
			final landed: String = CliFixture.captureStdout(() ->
				Assert.equals('Passed', Std.string(PostLand.shardRun(gate.tree, shortOf(gate), dir.file('cache'), tree, Unpooled, _ -> {})))
			);
			Assert.stringContains('corpus tree moved', landed);
			Assert.isTrue(BaseSuite.plan(gate, true), 'the post-land suite is kept');
			final battery: String = CliFixture.captureStdout(() ->
				Assert.equals('passed', LintStandIn.battery(dir, tree, 'suite').outcome)
			);
			Assert.stringContains('corpus tree moved', battery);
			Assert.isTrue(BaseSuite.plan(gate, true), 'the battery\'s suite is kept');
		});
	}

	/** The land's verdict never hangs on the reading it offers: a cache that cannot be written is a why, not an exception. */
	@:pin('control')
	@:killer('M-BASE-BRANCH-OFFER-THROWS')
	public function testACacheThatCannotBeWrittenIsNamedAndThrowsNothing(): Void {
		landed((dir, gate, tree) -> {
			final file: String = dir.file('file');
			File.saveContent(file, '');
			Sys.putEnv(BaseLint.CACHE_VAR, '$file/cache');
			Assert.notNull(offeredLint(dir, tree));
		});
	}

	/** A reading made by another node is another reading: both programs are in the stamp. */
	@:pin('control')
	@:killer('M-BASE-BRANCH-RUNTIME-WITHOUT-NODE')
	public function testTheStampNamesTheCompilerAndTheNode(): Void {
		final runtime: String = BaseBranch.runtime();
		Assert.stringContains(BaseEngine.toolchain(), runtime);
		Assert.stringContains(GateReuse.nodeVersion(), runtime);
	}

	@:pin('guard')
	public function testTheLogSaysWhetherTheReadingWasKept(): Void {
		Assert.equals('base: kept for the next gate on this commit', BaseBranch.offered('base', null));
		Assert.equals('base: not kept for the next gate — why', BaseBranch.offered('base', 'why'));
	}

	/** The tests that drive the workflow engine assert nothing without one, so a suite run without it is another reading. */
	@:pin('control')
	@:killer('M-BASE-SUITE-STAMP-WITHOUT-ENGINE')
	public function testASuiteRunWithoutTheWorkflowEngineIsNoReadingOfAGateWithOne(): Void {
		landed((dir, gate, tree) -> {
			Assert.isNull(BaseSuite.offer(tree, BaseSuite.corpusState(), 3, 4, dir.file('cache')));
			Assert.isFalse(BaseSuite.plan(gate, true));
			Sys.putEnv('WF_PLUGIN_ROOT', '/engine');
			Assert.isTrue(BaseSuite.plan(gate, true));
		});
	}

	/**
	 * `body` with a rule-code gate and a checkout of its base as a land leaves it: a stand-in engine in the ignored `bin`, the
	 * shared caches in the same directory, no corpus fork and no workflow engine.
	 */
	public static function landed(body: (dir: TempDir, gate: GateTree, tree: String) -> Void): Void {
		TempDir.with(dir -> CliFixture.withEnvironment([
			BaseLint.CACHE_VAR => dir.file('base-lint'),
			BaseSuite.CACHE_VAR => dir.file('base-suite'),
			GateTree.FORK_VAR => null,
			'WF_PLUGIN_ROOT' => null
		], () -> {
			final gate: GateTree = BaseLintTest.gateOf(dir);
			final checkout: String = dir.file('landed');
			FileSystem.createDirectory(dir.file('cache'));
			File.saveContent(Path.join([gate.tree, '.git/info/exclude']), 'bin/\n');
			cmd('git -C ${gate.tree} worktree add -q --detach $checkout ${gate.base}').check();
			final tree: String = LintStandIn.engine(checkout, "echo '[]'\n");
			File.saveContent(Path.join([tree, 'bin/apq.js']), '');
			body(dir, gate, tree);
		}));
	}

	/** What `BaseLint.offer` says of an empty whole report over `tree`. */
	private static function offeredLint(dir: TempDir, tree: String): Null<String> {
		return BaseLint.offer(tree, cmd('printf []').run(), dir.file('cache'));
	}

	private static function shortOf(gate: GateTree): String {
		return gate.base.substr(0, 8);
	}

}
