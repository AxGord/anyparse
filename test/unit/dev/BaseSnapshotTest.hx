package unit.dev;

import dev.BaseSignal;
import dev.BaseSnapshot;
import dev.Battery;
import dev.BatteryPlan;
import dev.LintScope;
import devkit.Args.UsageError;
import devkit.BranchReportJson;
import devkit.Branches;
import devkit.Cmd.cmd;
import devkit.ExecLedger;
import devkit.Lease.LeaseMode;
import devkit.LeaseHistory;
import devkit.Result;
import devkit.StepRecord;
import devkit.Summary;
import haxe.Timer;
import haxe.io.Path;
import js.node.ChildProcess;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import unit.dev.LintStandIn.StandInLand;

using StringTools;

/**
 * A battery whose base's snapshot another run is still making: its rows start at once, each waits for the signal only where it
 * reads the base, and a base that never comes or has failed leaves them `not run` with the reason. The snapshot that arrives
 * late is brought by the pool command, which a waiting branch asks to take threads back: it comes after the wait began, whatever
 * the machine's load.
 */
@:nullSafety(Strict) @:access(dev.Battery) final class BaseSnapshotTest extends Test {

	/** A time no test reaches: the wait ends by the signal alone. */
	private static inline final LONG_MS: Float = 60000;

	/** A wait that is over before a second look. */
	private static inline final SHORT_MS: Float = 50;

	/** The lint report of a base: one finding, on a file the landing did not touch. */
	private static final BASE_REPORT: String = '[{"file":"src/B.hx","line":1,"rule":"r","message":"kept"}]';

	/** What a land whose lint is scoped to one file compares with: the base `b1`. */
	private static final SCOPED: Array<String> = ['src/A.hx'];

	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-LATE-LINTS-WHOLE', 'M-BASE-SNAPSHOT-WAIT-KEEPS-LEASE', 'M-BATTERY-THREADS-AFTER-BASE-WAIT')
	@:killer('M-SUMMARY-WAIT-UNSHOWN', 'M-BASE-SNAPSHOT-PLAN-WITHOUT-SIGNAL', 'M-BATTERY-BASE-WITHOUT-SIGNAL')
	public function testAScopedLintRunsBeforeItsBaseIsThereAndCarriesItOnceItComes(): Void {
		standing((dir, tree) -> {
			ready(dir, LintScope.snapshotName(), BASE_REPORT);
			final report: BranchReportJson = leased(dir, tree, ['lint', 'blast'], {
				base: 'b1',
				lintScope: SCOPED,
				arrival: signal(dir, LONG_MS),
				ownLease: true
			});
			Assert.same(['passed', 'passed'], report.steps.map(step -> step.outcome));
			final asked: Array<String> = linesOf(dir.file('engine.log'));
			Assert.equals('no base: lint --format json --all src/A.hx', asked[0]);
			Assert.stringContains('--old ${dir.file('cache/b1-${LintScope.snapshotName()}')}', asked[asked.length - 1]);
			Assert.stringContains('"kept"', File.getContent(dir.file('work/lint-anyparse.json')));
			Assert.same(['--shrink 1'], linesOf(dir.file('pool.log')));
			Assert.isTrue((report.steps[0].wait ?? 0) > 0, 'the wait is shown on the row that waited');
			Assert.isNull(report.steps[1].wait, 'the base had come: nothing to wait for');
			Assert.same([2, 1], report.steps.map(step -> step.threads), 'the blast runs on what the wait left');
		});
	}

	/** A branch under its caller's lease has none of its own to give back. */
	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-HELD-LEASE-SHRUNK')
	public function testABranchOfAHeldLeaseGivesNothingBackWhileItWaits(): Void {
		standing((dir, tree) -> {
			final report: BranchReportJson = leased(dir, tree, ['blast'], { base: 'b1', arrival: signal(dir, SHORT_MS) });
			Assert.equals('not run', report.steps[0].outcome);
			Assert.same([], linesOf(dir.file('pool.log')));
		});
	}

	/** The pool is asked to take threads back only by a process that leased some and is about to wait. */
	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-UNLEASED-ASKS', 'M-BASE-SNAPSHOT-EXPIRED-WAITS')
	public function testNoThreadsAreGivenBackWithoutALeaseOrAfterTheWaitIsOver(): Void {
		standing((dir, tree) -> {
			pooled(dir, () -> Assert.notNull(new BaseSnapshot(planOf(dir, signal(dir, SHORT_MS))).await(_ -> {})), '');
			pooled(
				dir,
				() -> Assert.notNull(new BaseSnapshot(planOf(dir, signal(dir, -1))).await(_ -> Assert.fail('the time of the wait is over')))
			);
			Assert.same([], linesOf(dir.file('pool.log')));
		});
	}

	/** The wait looks again until the signal stands, and ends with it. */
	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-WAIT-NOT-POLLED')
	public function testAWaitEndsWhenTheSignalComes(): Void {
		TempDir.with(dir -> {
			ChildProcess.exec('sleep 0.5 && : > "${dir.file('signal')}"', (_, _, _) -> {});
			var waited: Float = 0;
			pooled(dir, () -> Assert.isNull(new BaseSnapshot(planOf(dir, signal(dir, LONG_MS))).await(ms -> waited = ms)), '');
			Assert.isTrue(waited > 0 && waited < LONG_MS / 2, 'waited $waited ms');
		});
	}

	/**
	 * The last pause is the time left, not a whole look: one wait in time is enough, a busy machine may be late for the others.
	 */
	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-PAUSE-PAST-THE-BOUND')
	public function testAWaitEndsWithItsTimeNotAtTheNextLook(): Void {
		final bound: Float = 1400;
		final late: Float = 1950;
		TempDir.with(dir -> {
			var waited: Float = LONG_MS;
			pooled(dir, () -> for (_ in 0...3) if (waited >= late)
				Assert.notNull(new BaseSnapshot(planOf(dir, signal(dir, bound))).await(ms -> waited = ms)), '');
			Assert.isTrue(waited < late, 'waited $waited ms of $bound');
		});
	}

	/** A lint of the whole tree carries nothing, so it has nothing to wait for. */
	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-WHOLE-LINT-WAITS')
	public function testALintOfTheWholeTreeDoesNotWaitForTheBase(): Void {
		standing((dir, tree) -> {
			final row: StepRecord = LintStandIn.battery(dir, tree, 'lint', { base: 'b1', arrival: signal(dir, SHORT_MS) });
			Assert.equals('passed', row.outcome);
			Assert.isNull(row.wait);
		});
	}

	@:pin('control')
	@:killer('M-BATTERY-CORPUS-LATE-BASE-UNREAD')
	public function testTheCorpusIsComparedWithTheSweepOfACompleteBase(): Void {
		standing((dir, tree) -> {
			File.saveContent(dir.file('cache/b1-sweep.json'), '[]');
			BaseSnapshot.leave(dir.file('signal'));
			final report: BranchReportJson = LintStandIn.branch(
				dir, tree, ['suite', 'corpus'], { base: 'b1', arrival: signal(dir, LONG_MS) }
			);
			Assert.same(['passed', 'passed'], report.steps.map(step -> step.outcome));
			Assert.stringContains('--prev ${dir.file('cache/b1-sweep.json')}', linesOf(dir.file('engine.log')).join('\n'));
		});
	}

	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-EXPIRED-IS-COMPLETE', 'M-BATTERY-CORPUS-WITHOUT-BASE-PASSES', 'M-BATTERY-BLAST-WITHOUT-BASE-PASSES')
	@:killer('M-BATTERY-LINT-WITHOUT-BASE-PASSES')
	public function testABaseThatNeverComesLeavesItsRowsNotRun(): Void {
		standing((dir, tree) -> {
			final land: StandInLand = { base: 'b1', lintScope: SCOPED, arrival: signal(dir, SHORT_MS) };
			final rows: Array<StepRecord> = comparing(dir, tree, land);
			Assert.same(['corpus', 'lint', 'blast'], rows.map(row -> row.name));
			for (row in rows) {
				Assert.equals('not run', row.outcome, row.name);
				Assert.stringContains('the snapshot of the base b1 did not arrive in time', row.why);
			}
			Assert.isTrue(
				linesOf(dir.file('engine.log')).contains('no base: lint --format json --all src/A.hx'), 'the lint ran all the same'
			);
		});
	}

	/** What a failed run left of its snapshot is compared with by no row. */
	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-FAILED-IS-COMPLETE', 'M-BATTERY-CORPUS-READS-FAILED-BASE')
	public function testABaseReportedFailedLeavesItsRowsNotRunWithItsReason(): Void {
		standing((dir, tree) -> {
			final land: StandInLand = { base: 'b1', lintScope: SCOPED, arrival: signal(dir, LONG_MS) };
			for (name in ['sweep.json', LintScope.snapshotName()]) File.saveContent(dir.file('cache/b1-$name'), BASE_REPORT);
			BaseSnapshot.leave(dir.file('signal'), 'its build is red');
			for (row in comparing(dir, tree, land)) {
				Assert.equals('not run', row.outcome, row.name);
				Assert.stringContains('the base b1 has no snapshot: its build is red', row.why);
				Assert.isNull(row.wait, row.name);
			}
			final asked: String = linesOf(dir.file('engine.log')).join('\n');
			Assert.isFalse(asked.contains('--prev'), 'the corpus is not compared with a failed base');
			Assert.isFalse(asked.contains('lint-diff'));
		});
	}

	/** The red of the lint's own files is not lost behind the base's. */
	@:pin('control')
	@:killer('M-BATTERY-LINT-RED-UNSAID-WITHOUT-BASE')
	public function testARedScopedLintWithNoBaseToCarryNamesBothReasons(): Void {
		standing((dir, tree) -> {
			final red: String = LintStandIn.engine(tree, '${LintStandIn.HAXE_DEFAULT_DROPPED}echo "[]"\nexit 1\n');
			BaseSnapshot.leave(dir.file('signal'), 'its build is red');
			final row: StepRecord = LintStandIn.battery(dir, red, 'lint', { base: 'b1', lintScope: SCOPED, arrival: signal(dir, LONG_MS) });
			Assert.equals('not run', row.outcome);
			Assert.stringContains('exited 1', row.why);
			Assert.stringContains('the base b1 has no snapshot: its build is red', row.why);
		});
	}

	/** What the corpus of this run counted is its own, whatever became of the base. */
	@:pin('control')
	@:killer('M-BATTERY-CORPUS-FAILED-BASE-DROPS-READINGS')
	public function testTheCorpusOfARunWhoseBaseFailedKeepsItsReadings(): Void {
		standing((dir, tree) -> {
			BaseSnapshot.leave(dir.file('signal'), 'its build is red');
			final report: BranchReportJson = LintStandIn.branch(
				dir, tree, ['suite', 'corpus'], { base: 'b1', arrival: signal(dir, LONG_MS) }
			);
			Assert.equals('not run', report.steps[1].outcome);
			Assert.same([3], [ for (reading in report.readings) if (reading.name == Battery.SWEEP_PASS) reading.value ]);
		});
	}

	/** The report of a few files is never kept as the whole tree's, nor the lint passed on it. */
	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-NO-REPORT-CARRIED')
	public function testACompleteBaseWithoutALintReportLeavesTheScopedLintNotRun(): Void {
		standing((dir, tree) -> {
			BaseSnapshot.leave(dir.file('signal'));
			final report: BranchReportJson = LintStandIn.branch(
				dir, tree, ['lint'],
				{ base: 'b1', lintScope: SCOPED, arrival: signal(dir, LONG_MS) }
			);
			Assert.equals('not run', report.steps[0].outcome);
			Assert.stringContains('the base b1 holds no lint report to carry', report.steps[0].why);
			Assert.same([], report.readings.map(reading -> reading.name), 'no lint snapshot is kept from it');
		});
	}

	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-CLOSING-AT-START')
	public function testTheClosingCountsAreThoseOfTheBaseThatCame(): Void {
		standing((dir, tree) -> {
			ready(dir, 'suite.txt', '3 4\n');
			pooled(dir, () -> {
				var waited: Float = 0;
				final closing: ClosingBase = new BaseSnapshot(planOf(dir, signal(dir, LONG_MS))).closing(ms -> waited += ms);
				Assert.same([3, 4], closing.suite);
				Assert.isNull(closing.unread);
				Assert.isTrue(waited > 0);
			});
			BaseSnapshot.leave(dir.file('signal'), 'its build is red');
			final failed: ClosingBase = new BaseSnapshot(planOf(dir, signal(dir, LONG_MS))).closing(_ ->
				Assert.fail('nothing to wait for')
			);
			Assert.isNull(failed.suite, 'the counts of a failed base are not compared with');
			Assert.stringContains('its build is red', failed.unread ?? '');
		});
	}

	/** Without the option the counts are the plan's, read at the start: what the cache holds at the end is not looked at. */
	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-CLOSING-REREAD')
	public function testWithoutASignalTheClosingCountsAreThoseOfTheStart(): Void {
		TempDir.with(dir -> {
			final plan: BatteryPlan = planOf(dir, null);
			plan.baseSuite = [1, 2];
			FileSystem.createDirectory(plan.cache);
			File.saveContent(dir.file('cache/b1-suite.txt'), '3 4\n');
			final closing: ClosingBase = new BaseSnapshot(plan).closing(_ -> Assert.fail('nothing to wait for'));
			Assert.same([1, 2], closing.suite);
			Assert.isNull(BaseSnapshot.signalOf(null, null, 0), 'a run with no base and no signal is no error');
		});
	}

	/** The end of a run over a base that came: its counts, the real branch of a row that waited, and a snapshot of its own. */
	@:pin('control')
	@:killer('M-BATTERY-LEDGER-WITHOUT-BRANCHES')
	public function testARunEndsOnTheCountsOfTheBaseThatCame(): Void {
		ending(['tests' => 5, 'assertions' => 7], null, (dir, status, said, rows) -> {
			Assert.equals(0, status);
			Assert.stringContains('suite  5 tests / 7 assertions (base b1: 3 / 4, delta +2 / +3)\ncorpus not run\n\n', said);
			Assert.isFalse(said.contains('nothing compared'));
			Assert.same([null, 'oracle', null], rows.map(row -> row.branch));
			Assert.equals('5 7\n', File.getContent(dir.file('cache/h1-suite.txt')));
		});
	}

	@:pin('control')
	@:killer('M-BATTERY-NO-BASE-UNSAID')
	public function testAnImpactRunEndsWithoutASnapshotWhenItsBaseFailed(): Void {
		ending(['impact-classes' => 1], 'its build is red', (dir, status, said, _) -> {
			Assert.equals(1, status);
			final why: String = 'the base b1 has no snapshot: its build is red';
			Assert.stringContains('corpus not run\nbattery: nothing compared — $why\n\n', said);
			Assert.stringContains('battery: no snapshot — nothing to carry from the base b1: $why', said);
			Assert.isFalse(FileSystem.exists(dir.file('cache/h1-suite.txt')));
		});
	}

	/** A run stopped by its build waits for no base and leaves no snapshot; one not asked for a snapshot leaves none either. */
	@:pin('control')
	@:killer('M-BATTERY-STOPPED-RUN-KEPT')
	public function testARunStoppedByItsBuildKeepsNoSnapshot(): Void {
		TempDir.with(dir -> {
			final stopped: BatteryPlan = planOf(dir, signal(dir, SHORT_MS));
			stopped.snapshot = true;
			final unasked: BatteryPlan = planOf(dir, null);
			FileSystem.createDirectory(stopped.cache);
			final said: String = CliFixture.captureStdout(() -> {
				Assert.equals(0, new Battery(stopped, Unpooled).finish(Timer.stamp(), null));
				final plain: Battery = new Battery(unasked, Unpooled);
				plain._summary.add('oracle', Passed, 1);
				plain._summary.add('lint', Passed, 1);
				Assert.equals(0, plain.finish(Timer.stamp(), 1));
			});
			Assert.isFalse(said.contains('snapshot'), said);
			final rows: Array<LedgerRow> = ExecLedger.under(unasked.cache).rows();
			Assert.same(['span', 'oracle', 'lint', 'span'], rows.map(row -> row.row));
			for (row in rows) Assert.isNull(row.branch, 'without a signal the rows are filed as before');
		});
	}

	@:pin('control')
	@:killer('M-BASE-SNAPSHOT-SIGNAL-IN-PLACE', 'M-BASE-SNAPSHOT-REASONLESS-IS-COMPLETE')
	public function testASignalIsRenamedIntoPlaceAndAFailureAlwaysHasAReason(): Void {
		TempDir.with(dir -> {
			final file: String = dir.file('signal');
			function why(): Null<String> return new BaseSnapshot(planOf(dir, { file: file, by: 0 })).await(_ -> {});
			BaseSnapshot.leave(file);
			Assert.same(['signal'], FileSystem.readDirectory(dir.path).filter(name -> name.startsWith('signal')));
			Assert.isNull(why());
			BaseSnapshot.leave(file, ' ');
			Assert.stringContains('no reason given', why() ?? '');
		});
	}

	@:pin('control')
	@:killer('M-BATTERY-NOTHING-TO-CARRY-KEPT')
	public function testAnImpactRunWhoseBaseFailedKeepsNoSnapshotOfItsOwn(): Void {
		TempDir.with(dir -> {
			File.saveContent(dir.file('b1-suite.txt'), '3 4\n');
			final noSweep: String -> Result = _ -> cmd('false').run();
			final refused: Null<String> = Battery.keepSnapshot(
				dir.path, 'h1', dir.path, ['impact-classes' => 1], noSweep, 'b1', 'it failed'
			);
			Assert.stringContains('nothing to carry from the base b1: it failed', refused ?? '');
			Assert.isFalse(FileSystem.exists(dir.file('h1-suite.txt')));
		});
	}

	/** A whole run carries nothing from its base, so a base that failed costs it nothing. */
	@:pin('control')
	@:killer('M-BATTERY-WHOLE-RUN-NEEDS-BASE')
	public function testAWholeRunWhoseBaseFailedKeepsItsOwnSnapshot(): Void {
		TempDir.with(dir -> {
			final noSweep: String -> Result = _ -> cmd('false').run();
			Assert.isNull(
				Battery.keepSnapshot(dir.path, 'h1', dir.path, [Battery.TESTS => 5, Battery.ASSERTIONS => 7], noSweep, 'b1', 'it failed')
			);
			Assert.equals('5 7\n', File.getContent(dir.file('h1-suite.txt')));
		});
	}

	/** The option reaches the plan: a run over a tree that cannot build says what it was going to wait for, and waits for nothing. */
	@:pin('control')
	@:killer('M-BATTERY-LATE-BASE-READS-MISSING', 'M-BATTERY-SIGNAL-NOT-PLANNED', 'M-BASE-SNAPSHOT-SIGNAL-WITHOUT-BASE')
	@:killer('M-BATTERY-DRIVE-DROPS-SIGNAL')
	public function testTheOptionNamesTheSignalTheRunWaitsFor(): Void {
		TempDir.with(dir -> {
			final tree: String = dir.file('tree');
			FileSystem.createDirectory(tree);
			File.saveContent(Path.join([tree, 'keep']), '');
			cmd('git init -q -b main').at(tree).check();
			cmd('git add -A').at(tree).check();
			cmd('git -c user.name=t -c user.email=t@t commit -q -m base').at(tree).check();
			final words: Array<String> = [
				'--repo',
				tree,
				'--cache',
				dir.file('cache'),
				'--no-client',
				'--quick',
				'--base-signal',
				dir.file('signal')
			];
			CliFixture.withEnvironment([
				'ANYPARSE_HXFORMAT_FORK' => dir.path,
				'TMPDIR' => dir.path,
				'WF_PLUGIN_ROOT' => null,
				'WF_THREADS' => null
			], () -> {
				final said: String = CliFixture.captureStdout(() -> Assert.equals(1, Battery.main(words.concat(['--base', 'b1']))));
				Assert.stringContains('comparing against b1 once ${dir.file('signal')} says its snapshot is complete', said);
				Assert.raises(() -> Battery.main(words.concat(['--no-base'])), UsageError);
			});
		});
	}

	@:pin('control')
	@:killer('M-SUMMARY-WAIT-IN-STEP-TIME', 'M-SUMMARY-WAIT-STALE')
	public function testAWaitInsideAStepIsNoneOfItsOwnTime(): Void {
		final summary: Summary = new Summary();
		Assert.same(
			Passed, summary.time('lint', () -> {
				summary.waited(LONG_MS);
				return Passed;
			})
		);
		Assert.same(Passed, summary.time('blast', () -> Passed));
		final steps: Array<Step> = summary.steps();
		Assert.equals(0.0, steps[0].ms);
		Assert.equals(LONG_MS, steps[0].wait);
		Assert.isNull(steps[1].wait);
		Assert.stringContains('waited 60s', summary.table());
	}

	/** A wait inside a branch starts no branch of its own in the ledger, and is no time of the size the branch ran on. */
	@:pin('control')
	@:killer('M-EXECLEDGER-OFBATTERY-BRANCHES', 'M-BRANCHES-RECORD-COUNTS-WAIT')
	public function testAWaitInsideABranchIsNeitherABranchNorItsTime(): Void {
		final waiting: Summary = new Summary();
		waiting.add('oracle', Passed, 1);
		waiting.addStep({
			name: 'lint',
			outcome: Passed,
			ms: 1,
			note: '',
			excerpt: [],
			wait: js.Node.process.uptime() * 1000 + LONG_MS,
			threads: 3
		});
		final rows: Array<LedgerRow> = ExecLedger.ofBattery(waiting.steps(), [], 1, Battery.branches());
		Assert.same([null, 'oracle'], rows.map(row -> row.branch));
		TempDir.with(dir -> {
			Branches.record(new LeaseHistory(dir.file('h.tsv')), 'battery', ['suite', 'corpus'], 2, waiting);
			Assert.isFalse(FileSystem.exists(dir.file('h.tsv')), 'a branch that only waited has no time to record');
		});
	}

	/** The corpus, lint and blast rows of `land` on `tree`, the corpus after a green suite. */
	private static function comparing(dir: TempDir, tree: String, land: StandInLand): Array<StepRecord> {
		final suite: BranchReportJson = LintStandIn.branch(dir, tree, ['suite', 'corpus'], land);
		Assert.equals('passed', suite.steps[0].outcome);
		return suite.steps.slice(1).concat(LintStandIn.branch(dir, tree, ['lint', 'blast'], land).steps);
	}

	/** The report of the branch `rows` of `land` on `tree`, under a lease of two threads. */
	private static function leased(dir: TempDir, tree: String, rows: Array<String>, land: StandInLand): BranchReportJson {
		var report: Null<BranchReportJson> = null;
		pooled(dir, () -> report = LintStandIn.branch(dir, tree, rows, land));
		return report ?? { steps: [], readings: [] };
	}

	/**
	 * `body` on what a run with the counts `readings` and a late base `b1` ends with, its exit status, its output and its ledger rows:
	 * the base is complete with the counts 3 and 4, or has `failed`, and the run is asked for a snapshot.
	 */
	private static function ending(
		readings: Map<String, Int>, failed: Null<String>, body: (dir: TempDir, status: Int, said: String, rows: Array<LedgerRow>) -> Void
	): Void {
		TempDir.with(dir -> {
			final plan: BatteryPlan = planOf(dir, signal(dir, LONG_MS));
			plan.snapshot = true;
			FileSystem.createDirectory(plan.cache);
			File.saveContent(dir.file('cache/b1-suite.txt'), '3 4\n');
			BaseSnapshot.leave(dir.file('signal'), failed);
			final battery: Battery = new Battery(plan, Unpooled);
			for (name => value in readings) battery._readings[name] = value;
			for (name in ['oracle', 'lint']) battery._summary.add(name, Passed, 1);
			var status: Int = -1;
			final said: String = CliFixture.captureStdout(() -> status = battery.finish(Timer.stamp(), 1));
			body(dir, status, said, ExecLedger.under(plan.cache).rows());
		});
	}

	/**
	 * `body` under a lease of `threads` (empty: none), whose pool command writes down what it is asked and brings what `ready` prepared. A
	 * wait under no `pooled` asks the real pool to shrink the lease the suite itself runs under.
	 */
	private static function pooled(dir: TempDir, body: () -> Void, threads: String = '2'): Void {
		final root: String = dir.file('plugin');
		final script: String = Path.join([root, 'scripts/wf-run']);
		FileSystem.createDirectory(Path.directory(script));
		File.saveContent(script, [
			'#!/bin/sh',
			'cd "${dir.path}"',
			'echo "$$*" >> pool.log',
			'[ -d ready ] && mv ready/* cache/ && : > signal',
			'exit 0'
		].join('\n'));
		js.node.Fs.chmodSync(script, '755');
		CliFixture.withEnvironment(['WF_PLUGIN_ROOT' => root, 'WF_LEASE_ID' => 'lease-7', 'WF_THREADS' => threads], body);
	}

	/** Prepare the file `name` of the base's snapshot for the pool command to bring. */
	private static function ready(dir: TempDir, name: String, text: String): Void {
		FileSystem.createDirectory(dir.file('ready'));
		File.saveContent(dir.file('ready/b1-$name'), text);
	}

	/** The signal of this test's base, waited for at most `ms`. */
	private static function signal(dir: TempDir, ms: Float): BaseSignal {
		return { file: dir.file('signal'), by: Date.now().getTime() + ms };
	}

	private static function planOf(dir: TempDir, arrival: Null<BaseSignal>): BatteryPlan {
		return {
			repo: dir.path,
			work: dir.path,
			cache: dir.file('cache'),
			head: 'h1',
			base: 'b1',
			arrival: arrival,
			shards: 1,
			quick: true,
			snapshot: false,
			allowBlast: false,
			allow: [],
			jvmOff: true,
			jvmFull: false,
			run: 'r',
			ownLease: true
		};
	}

	private static function linesOf(file: String): Array<String> {
		return FileSystem.exists(file) ? File.getContent(file).split('\n').filter(line -> line != '') : [];
	}

	/** `body` over a tree whose engine writes down each call, saying whether the base's lint report was there. */
	private static function standing(body: (dir: TempDir, tree: String) -> Void): Void {
		TempDir.with(dir -> {
			final stub: String = LintStandIn.HAXE_DEFAULT_DROPPED
				+ 'base="no base"; [ -e "${dir.file('cache/b1-${LintScope.snapshotName()}')}" ] && base="base"\n'
				+ 'echo "$$base: $$*" >> "${dir.file('engine.log')}"\n'
				+ 'case "$$1" in lint) echo "[]";; sweep) echo "3 pass / 0 fail / 0 skip-parse";; esac\n';
			final tree: String = LintStandIn.engine(dir.file('tree'), stub);
			FileSystem.createDirectory(Path.join([tree, 'src']));
			FileSystem.createDirectory(dir.file('cache'));
			for (name in ['A', 'B']) File.saveContent(Path.join([tree, 'src/$name.hx']), 'class $name {}\n');
			File.saveContent(Path.join([tree, 'bin/test.js']), BatteryTest.GREEN_RUNNER);
			body(dir, tree);
		});
	}

}
