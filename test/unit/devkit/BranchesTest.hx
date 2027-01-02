package unit.devkit;

import devkit.Branches;
import devkit.Command;
import devkit.Lease;
import devkit.Pool;
import devkit.Result;
import devkit.Summary;
import haxe.io.Path;
import sys.io.File;

using Lambda;

/** `devkit.Branches`: a branch report survives its round trip, a lease is shared, and a branch that left no report fails its steps. */
@:nullSafety(Strict) final class BranchesTest extends Test {

	/** Ends a branch the silence cut missed: a test of that cut must fail, never wait. */
	private static inline final CUT_BY_MS: Int = 60000;

	public function testAReportRoundTripsEveryOutcome(): Void {
		final summary: Summary = new Summary();
		summary.add('a', Passed, 1, 'note');
		summary.add('b', Failed('why b'));
		summary.add('c', NotRun('why c'));
		summary.add('d', Skipped('why d'));
		final read: BranchReport = Branches.decode(Branches.encode('r1', summary.steps(), ['tests' => 3]));
		Assert.equals('r1', read.run);
		Assert.same(summary.steps(), read.steps);
		Assert.equals(3, read.readings['tests']);
	}

	public function testAnExcerptSurvivesTheRoundTripAndAnOlderReportHasNone(): Void {
		final summary: Summary = new Summary();
		summary.add('lint', Failed('1 new'), 1, '', ['+ a.hx  r  new']);
		final read: BranchReport = Branches.decode(Branches.encode('r1', summary.steps(), []));
		Assert.same(['+ a.hx  r  new'], read.steps[0].excerpt);
		final older: BranchReport = Branches.decode(
			'{"run": "r0", "steps": [{"name": "a", "outcome": "failed", "why": "w", "ms": 1, "note": ""}], "readings": []}'
		);
		Assert.same([], older.steps[0].excerpt);
	}

	@:pin('control')
	@:killer('M-BRANCHES-SHARE-WHOLE')
	public function testTheHeavyRowsShareWhatTheLeaseLeaves(): Void {
		Assert.equals(6, Branches.share(10, 4));
		Assert.equals(1, Branches.share(3, 5));
		Assert.isNull(Branches.share(null, 4));
	}

	@:pin('control')
	@:killer('M-BRANCHES-LIGHT-NONE')
	public function testEachBranchTakesItsOwnLeaseAndTheHeavyOneItsShareOfTheBudget(): Void {
		final branches: Array<Array<String>> = [['heavy', 'next'], ['lint'], ['short'], ['skipped']];
		final demand: Array<String> -> Null<Int> = rows -> {
			switch rows[0] {
				case 'heavy': null;
				case 'lint': 2;
				case 'short': 1;
				case _: 0;
			}
		};
		final command: Array<String> -> Command = rows -> Command.of(['node', 'dev.js', rows.join(',')]);
		final threadsOf: (LeaseMode, Array<String>) -> String = (mode, rows) -> {
			final argv: Array<String> = Branches.leased(mode, branches, demand, command, 'gate')(rows).argv;
			return argv[0] == 'node' ? 'none' : argv[argv.indexOf('--threads') + 1];
		};
		final pool: LeaseMode = Own('/p/scripts/wf-run', 10);
		Assert.equals(3, Branches.light(branches, demand));
		Assert.equals('2-4', threadsOf(pool, ['heavy', 'next']), 'up to the fan-out knee, whatever the light ones hold');
		Assert.equals('2', threadsOf(pool, ['lint']));
		Assert.equals('1', threadsOf(pool, ['short']));
		Assert.equals('none', threadsOf(pool, ['skipped']), 'a branch whose rows skip takes no lease');
		Assert.equals('1', threadsOf(Own('/p/scripts/wf-run', 1), ['heavy', 'next']), 'the heavy branch never takes less than one');
		Assert.equals('none', threadsOf(Held(10), ['heavy', 'next']), 'a held lease is split by the caller');
		Assert.equals('none', threadsOf(Unpooled, ['lint']));
	}

	@:pin('control')
	@:killer('M-BRANCHES-FOREIGN-REPORT')
	public function testAReportOfAnotherRunIsNone(): Void {
		TempDir.with(dir -> {
			final file: String = dir.file('a.json');
			sys.io.File.saveContent(file, Branches.encode('old', [], []));
			Assert.isNull(Branches.reportOf(file, 'new'));
			Assert.notNull(Branches.reportOf(file, 'old'));
			sys.io.File.saveContent(file, '{"steps": [], "readings": []}');
			Assert.isNull(Branches.reportOf(file, 'new'));
		});
	}

	public function testABranchWithoutAReportFailsItsSteps(): Void {
		TempDir.with(dir -> {
			final report: Array<String> -> String = names -> Path.join([dir.path, '${names[0]}.json']);
			final summary: Summary = new Summary();
			final left: String = Branches.encode('r1', [{
				name: 'a',
				outcome: Passed,
				ms: 0,
				note: '',
				excerpt: []
			}], ['n' => 1]);
			final readings: Map<String, Int> = Branches.run(
				'r1', [['a'], ['b']], ['b', 'a'],
				names ->
					names[0] == 'a'
						? Command.of([
							'node',
							'-e',
							'require("fs").writeFileSync(process.argv[1], process.argv[2])',
							report(names),
							left
						])
						: Command.of(['node', '-e', 'console.error("boom: it broke"); process.exitCode = 3']),
				report, summary
			);
			Assert.equals(1, readings['n']);
			Assert.stringContains('b:\n  boom: it broke', summary.excerpts(), 'the dead branch\'s own last words stand in for its report');
			Assert.same(['b', 'a'], summary.steps().map(step -> step.name));
			Assert.isTrue(summary.steps()[0].outcome.match(NotRun(_)));
			Assert.isTrue(summary.steps()[1].outcome.match(Passed));
		});
	}

	/**
	 * A branch cut for silence under a lease wrapper names the row it stood in: the wrapper's own stderr line and its long path
	 * must not stand in for how the process failed.
	 */
	public function testACutBranchNamesItsRowBehindAWrappersLongPath(): Void {
		TempDir.with(dir -> {
			final wrapperDir: String = dir.file('a-directory-long-enough-to-push-the-row-past-the-width-of-a-cut'.rpad('-', 240));
			sys.FileSystem.createDirectory(wrapperDir);
			final wrapper: String = Path.join([wrapperDir, 'wf-run']);
			final script: Array<String> = [
				'#!/bin/sh',
				'echo "wf-run: waiting for 1 threads - held 6/10 by slice-gate SOME-SLICE kits (2), slice-gate OTHER lint (1)" >&2',
				'printf lint > "$$1"',
				'exec node -e "setInterval(() => {}, 1000)"',
				''
			];
			sys.io.File.saveContent(wrapper, script.join('\n'));
			js.Syntax.code("require('fs').chmodSync({0}, 0o755)", wrapper);
			final progress: String = dir.file('lint.json.progress');
			final summary: Summary = new Summary();
			final readings: Map<String, Int> = Branches.run(
				'r1', [['lint']], ['lint'],
				names -> Command.of([wrapper, progress]).timeout(CUT_BY_MS).watched(1000, progress, true), names -> dir.file('lint.json'),
				summary
			);
			Assert.isFalse(readings.keys().hasNext(), 'a cut branch read nothing');
			final outcome: Outcome = summary.steps()[0].outcome;
			switch outcome {
				case NotRun(why):
					Assert.stringContains('last started: lint', why);
					Assert.isFalse(why.contains('a-directory'), 'the reason is bounded: $why');
				case _: Assert.fail('$outcome');
			}
		});
	}

	/** A branch that began after its pool lease shows the seconds on its first row and in the total; an immediate grant shows none. */
	public function testALeaseWaitIsShownOnTheRowAndInTheTotalButAnImmediateGrantIsNot(): Void {
		TempDir.with(dir -> {
			final steps: Array<Step> = [{
				name: 'a',
				outcome: Passed,
				ms: 0,
				note: '',
				excerpt: []
			}];
			final now: Float = Date.now().getTime();
			final run: (Float) -> Summary = began -> {
				final report: String = dir.file('${Std.int(began - now)}.json');
				final left: String = Branches.encode('r1', steps, [], began);
				final script: String = 'require("fs").writeFileSync(process.argv[1], process.argv[2])';
				final summary: Summary = new Summary();
				final readings: Map<String, Int> = Branches.run(
					'r1', [['a']], ['a'],
					names -> Command.of(['node', '-e', script, report, left]), names -> report, summary
				);
				Assert.isFalse(readings.keys().hasNext());
				summary;
			};
			final delayed: Summary = run(now + 2400);
			Assert.stringContains('waited 2s', delayed.table());
			Assert.equals('waited 2s', delayed.waitedTotal());
			final immediate: Summary = run(now);
			Assert.isFalse(immediate.table().contains('waited'), immediate.table());
			Assert.equals('', immediate.waitedTotal());
		});
	}

	/** Two branches that wait at once cost the run the longer wait, never the sum of both. */
	public function testConcurrentBranchesTotalTheirLongestWait(): Void {
		TempDir.with(dir -> {
			final now: Float = Date.now().getTime();
			final script: String = 'require("fs").writeFileSync(process.argv[1], process.argv[2])';
			final report: String -> String = name -> dir.file('$name.json');
			final left: String -> String = name -> Branches.encode('r1', [{
				name: name,
				outcome: Passed,
				ms: 0,
				note: '',
				excerpt: []
			}], [], now + 2400);
			final summary: Summary = new Summary();
			final readings: Map<String, Int> = Branches.run(
				'r1', [['a'], ['b']], ['a', 'b'],
				names -> Command.of(['node', '-e', script, report(names[0]), left(names[0])]), names -> report(names[0]), summary
			);
			Assert.isFalse(readings.keys().hasNext());
			Assert.stringContains('waited 2s', summary.table());
			Assert.equals('waited 2s', summary.waitedTotal());
		});
	}

	/** The stamp a branch leaves is its process start: not after now, and no earlier than the process's uptime reaches. */
	public function testLeaveStampsTheProcessStart(): Void {
		TempDir.with(dir -> {
			final file: String = dir.file('r.json');
			final earliest: Float = Date.now().getTime() - js.Node.process.uptime() * 1000 - 1000;
			Branches.leave(file, 'r1', new Summary(), []);
			final started: Null<Float> = Branches.decode(sys.io.File.getContent(file)).started;
			Assert.notNull(started);
			if (started != null) {
				Assert.isTrue(started >= earliest, 'start $started before $earliest');
				final latest: Float = Date.now().getTime() - js.Node.process.uptime() * 1000 + 250;
				Assert.isTrue(started <= latest, 'start $started is the leave time, not the process start');
			}
		});
	}

	/** A report names when its branch began, and an older report names none. */
	public function testAReportKeepsWhenItsBranchBegan(): Void {
		Assert.equals(5.0, Branches.decode(Branches.encode('r1', [], [], 5)).started);
		Assert.isNull(Branches.decode('{"run": "r0", "steps": [], "readings": []}').started);
		Assert.equals(0.0, Branches.waitedMs(10, 4));
	}

	/** A branch cut in its second row keeps the result of its first: the report it left names only that row, which stays passed. */
	public function testACutBranchKeepsTheRowsItFinished(): Void {
		TempDir.with(dir -> {
			final report: String = dir.file('a.json');
			final progress: String = '$report.progress';
			final left: String = Branches.encode('r1', [{
				name: 'a',
				outcome: Passed,
				ms: 0,
				note: '',
				excerpt: []
			}], []);
			final script: String = 'const fs = require("fs"); fs.writeFileSync(process.argv[1], process.argv[2]); '
				+ 'fs.writeFileSync(process.argv[3], "b"); setInterval(() => {}, 1000)';
			final summary: Summary = new Summary();
			final readings: Map<String, Int> = Branches.run(
				'r1', [['a', 'b']], ['a', 'b'],
				names -> Command.of(['node', '-e', script, report, left, progress]).timeout(CUT_BY_MS).watched(1000, progress, true),
				names -> report, summary
			);
			Assert.isFalse(readings.keys().hasNext());
			Assert.same(['a', 'b'], summary.steps().map(step -> step.name));
			Assert.isTrue(summary.steps()[0].outcome.match(Passed), 'the finished row keeps its result');
			switch summary.steps()[1].outcome {
				case NotRun(why): Assert.stringContains('last started: b', why);
				case other: Assert.fail('$other');
			}
		});
	}

	/** A light branch queues a priority step ahead of the caller's own; the heavy one at the caller's own. */
	@:pin('control')
	@:killer('M-BRANCHES-LIGHT-NOT-AHEAD')
	public function testTheLightBranchesQueueAheadOfTheHeavyOne(): Void {
		final leased: Array<String> -> Command = Branches.leased(
			Own('/p/scripts/wf-run', 10), [['heavy'], ['light']],
			rows -> rows[0] == 'heavy' ? null : 2, rows -> Command.of(['node', rows[0]]), 'gate'
		);
		Assert.contains('--priority=${Lease.ahead()}', leased(['light']).argv);
		Assert.isFalse(leased(['heavy']).argv.exists(a -> a.startsWith('--priority')), 'the heavy one queues at the caller\'s own');
	}

	/**
	 * On a busy pool the heavy branch waits for its whole share with every free thread closed behind it: its light sibling,
	 * which fits in what is free, is granted at once, not once the pool drains. Runs the workflow engine's own `wf-run` over a
	 * pool of its own, the heavy branch arriving first; passes as skipped outside a workflow.
	 */
	public function testOnABusyPoolTheLightBranchIsNotHeldBehindTheHeavyOne(): Void {
		final root: String = Sys.getEnv('WF_PLUGIN_ROOT') ?? '';
		final wfRun: String = Path.join([root, 'scripts/wf-run']);
		if (root == '' || !sys.FileSystem.exists(wfRun)) {
			Assert.pass('no workflow engine to run a pool — skipped');
			return;
		}
		TempDir.with(dir -> {
			sys.io.File.saveContent(dir.file('config.yaml'), 'budget: 6\nload_threshold: 1000\n');
			final stamp: String = 'console.log(Date.now())';
			final held: String = dir.file('held');
			final once: String -> Command -> Command = (condition, command) -> command.under([
				'sh',
				'-c',
				'seq 400 | { while read n; do if $condition; then exit 0; fi; sleep 0.05; done; exit 1; } || '
				+ '{ echo "gave up waiting: $condition" >&2; exit 1; }; exec "$$@"',
				'sh'
			]);
			final leased: Array<String> -> Command = Branches.leased(
				Own(wfRun, 6), [['heavy'], ['light']],
				rows -> rows[0] == 'heavy' ? null : 2, rows -> Command.of(['node', '-e', stamp]), 'busy'
			);
			final holder: Command = Command.of([
				wfRun,
				'--threads',
				'3',
				'--label',
				'holder',
				'--',
				'sh',
				'-c',
				'touch $held; sleep 6; node -e "$stamp"'
			]);
			final runs: Array<Result> = Pool.of(3).run([
				holder.env('WF_POOL_DIR', dir.path),
				once('[ -e $held ]', leased(['heavy'])).env('WF_POOL_DIR', dir.path),
				once('grep -qs "busy heavy" ${dir.file('pool.json')}', leased(['light'])).env('WF_POOL_DIR', dir.path)
			]);
			final released: Float = Std.parseFloat(runs[0].out.trim());
			final heavy: Float = Std.parseFloat(runs[1].out.trim());
			final light: Float = Std.parseFloat(runs[2].out.trim());
			Assert.isFalse(Math.isNaN(released), 'the holder printed no stamp: ${runs[0].out}${runs[0].err}');
			Assert.isFalse(Math.isNaN(heavy), 'the heavy branch printed no stamp: ${runs[1].out}${runs[1].err}');
			Assert.isFalse(Math.isNaN(light), 'the light branch printed no stamp: ${runs[2].out}${runs[2].err}');
			Assert.isTrue(light < released, 'the light branch ran while the holder still held its threads: ${runs[2].out}${runs[2].err}');
			Assert.isTrue(heavy >= released, 'the heavy one waited for the holder to release: ${runs[1].out}${runs[1].err}');
		});
	}

	/** Two heavy branches split what the budget leaves beside the light ones, each at least one thread; one heavy branch takes it whole. */
	@:pin('control')
	@:killer('M-BRANCHES-HEAVY-NOT-SPLIT')
	public function testTwoHeavyBranchesSplitWhatTheLightOnesLeave(): Void {
		final demand: Array<String> -> Null<Int> = rows -> rows[0] == 'lint' ? 2 : null;
		final two: Array<Array<String>> = [['suite'], ['base'], ['lint']];
		Assert.equals(4, Branches.perHeavy(10, two, demand));
		Assert.equals(1, Branches.perHeavy(3, two, demand));
		Assert.isNull(Branches.perHeavy(null, two, demand));
		Assert.equals(8, Branches.perHeavy(10, [['suite'], ['lint']], demand));
		final pool: LeaseMode = Own('/p/scripts/wf-run', 10);
		final argv: Array<String> = Branches.leased(pool, two, demand, rows -> Command.of(['node', rows[0]]), 'gate')(['base']).argv;
		Assert.equals('2-4', argv[argv.indexOf('--threads') + 1], 'the base branch asks for its half, not the whole rest');
	}

	/** A step's lease wait, cpu seconds and threads survive the round trip, and a report an older tool left reads them as absent. */
	@:pin('control')
	@:killer('M-BRANCHES-READINGS-ENCODED')
	public function testAStepKeepsItsReadingsAcrossTheRoundTrip(): Void {
		final summary: Summary = new Summary();
		summary.addStep({
			name: 'a',
			outcome: Passed,
			ms: 1,
			note: '',
			excerpt: [],
			wait: 2500,
			cpu: 1.5,
			threads: 3
		});
		final read: Array<Step> = Branches.decode(Branches.encode('r1', summary.steps(), [])).steps;
		Assert.equals(2500.0, read[0].wait);
		Assert.equals(1.5, read[0].cpu);
		Assert.equals(3, read[0].threads);
		final older: Array<Step> = Branches.decode(
			'{"run": "r0", "steps": [{"name": "a", "outcome": "passed", "why": "", "ms": 1, "note": ""}], "readings": []}'
		)
			.steps;
		Assert.isNull(older[0].wait);
		Assert.isNull(older[0].cpu);
		Assert.isNull(older[0].threads);
	}

	/** The wait of a branch is on its first step only, so the table shows it once per branch, not on every row. */
	@:pin('control')
	@:killer('M-BRANCHES-WAIT-FIRST-STEP')
	public function testTheWaitOfABranchIsOnItsFirstStepOnly(): Void {
		TempDir.with(dir -> {
			final now: Float = Date.now().getTime();
			final script: String = 'require("fs").writeFileSync(process.argv[1], process.argv[2])';
			final report: String = dir.file('a.json');
			final left: String = Branches.encode('r1', [
				{
					name: 'a',
					outcome: Passed,
					ms: 0,
					note: '',
					excerpt: []
				},
				{
					name: 'b',
					outcome: Passed,
					ms: 0,
					note: '',
					excerpt: []
				}
			], [], now + 2400);
			final summary: Summary = new Summary();
			final readings: Map<String, Int> = Branches.run(
				'r1', [['a', 'b']], ['a', 'b'],
				names -> Command.of(['node', '-e', script, report, left]), names -> report, summary
			);
			Assert.isFalse(readings.keys().hasNext());
			final steps: Array<Step> = summary.steps();
			Assert.isTrue((steps[0].wait ?? 0) >= 2000, 'the first step carries the wait');
			Assert.isNull(steps[1].wait);
			Assert.equals(1, summary.table().split('waited').length - 1, summary.table());
		});
	}

	/**
	 * A metered branch's cpu is the whole process tree's, on the branch's first step only;
	 * a branch that left no usage has none, whatever an earlier run left.
	 */
	@:pin('control')
	@:killer('M-BRANCHES-CPU-FIRST-STEP')
	@:killer('M-BRANCHES-CPU-STALE')
	@:killer('M-BRANCHES-METERED-OFF')
	public function testTheCpuOfAMeteredBranchIsOnItsFirstStepOnly(): Void {
		TempDir.with(dir -> {
			final report: String = dir.file('a.json');
			final left: String = Branches.encode('r1', [ for (name in ['a', 'b']) {
				name: name,
				outcome: Passed,
				ms: 0,
				note: '',
				excerpt: []
			} ], []);
			final spin: String = 'const used = () => { const u = process.cpuUsage(); return u.user + u.system; }; while (used() '
				+ '< 400000) {} require("fs").writeFileSync(process.argv[1], process.argv[2])';
			final run: Command -> Array<Step> = command -> {
				final summary: Summary = new Summary();
				Assert.isFalse(Branches.run('r1', [['a', 'b']], ['a', 'b'], names -> command, names -> report, summary).keys().hasNext());
				summary.steps();
			};
			final metered: Array<Step> = run(Branches.metered(Command.of(['node', '-e', spin, report, left]), report));
			if (Sys.systemName() == 'Mac')
				Assert.isTrue((metered[0].cpu ?? 0) >= 0.3, 'the child spun 0.4 s of cpu: ${metered[0].cpu}')
			else
				Assert.isNull(metered[0].cpu, 'only macOS time(1) meters');
			Assert.isNull(metered[1].cpu, 'the second row shares the first row\'s process and reading');
			File.saveContent(Branches.usageFile(report), '        1,00 real         5,00 user         1,00 sys\n');
			final unmetered: Array<Step> = run(Command.of(['node', '-e', spin, report, left]));
			Assert.isNull(unmetered[0].cpu, 'an earlier run\'s usage is not this branch\'s');
			final leave: String = 'const fs = require("fs"), [report, steps, usage] '
				+ '= process.argv.slice(1); fs.writeFileSync(report, steps); fs.writeFileSync(usage, "1.00 real 5.00 user 1.00 sys")';
			final written: Array<Step> = run(Command.of(['node', '-e', leave, report, left, Branches.usageFile(report)]));
			Assert.same([6.0, null], written.map(step -> step.cpu), 'the usage the branch left is its first step\'s alone');
		});
	}

	/**
	 * time(1) prints its decimals with the locale's mark; cpu is user plus system,
	 * and an empty report (a time killed with its branch) holds none.
	 */
	@:pin('control')
	@:killer('M-BRANCHES-CPU-COMMA')
	public function testTheCpuOfATimeReportIsUserPlusSystemInEitherDecimalMark(): Void {
		final comma: String = '        1,53 real         2,99 user         0,03 sys\n  45629440  maximum resident set size';
		Assert.floatEquals(3.02, Branches.cpuSeconds(comma) ?? -1);
		Assert.floatEquals(3.02, Branches.cpuSeconds(comma.replace(',', '.')) ?? -1);
		Assert.isNull(Branches.cpuSeconds(''));
	}

	@:pin('control')
	@:killer('M-BRANCHES-CORES-UNASKED')
	public function testALightBranchLeasesTheCpusOfItsProcessesAndTheHeavyOneUpToTheKnee(): Void {
		final branches: Array<Array<String>> = [['heavy'], ['lint'], ['short']];
		final demand: Array<String> -> Null<Int> = rows -> {
			switch rows[0] {
				case 'heavy': null;
				case 'lint': 2;
				case _: 1;
			}
		};
		final cores: Array<String> -> Int = rows -> rows[0] == 'lint' ? 2 : 1;
		final command: Array<String> -> Command = rows -> Command.of(['node', 'dev.js', rows.join(',')]);
		final threadsOf: Array<String> -> String = rows -> {
			final argv: Array<String> = Branches.leased(
				Own('/p/scripts/wf-run', 10), branches, demand, command, 'gate', null, { cores: cores }
			)(rows).argv;
			return argv[argv.indexOf('--threads') + 1];
		};
		Assert.equals('4', threadsOf(['lint']));
		Assert.equals('1', threadsOf(['short']));
		Assert.equals('2-4', threadsOf(['heavy']), 'the heavy branch asks up to the fan-out knee, whatever the light ones lease');
	}

	/**
	 * A branch with no line in the caller's table leaves its step for the
	 * ledger, with the wait and cpu of its branch, and none in the table.
	 */
	@:pin('control')
	@:killer('M-BRANCHES-UNLISTED-DROPPED')
	public function testABranchBesideTheTableLeavesItsStepForTheLedger(): Void {
		TempDir.with(dir -> {
			final report: Array<String> -> String = names -> Path.join([dir.path, '${names[0]}.json']);
			final summary: Summary = new Summary();
			final left: String = Branches.encode('r1', [{
				name: 'base-lint',
				outcome: Passed,
				ms: 5,
				note: '',
				excerpt: [],
				threads: 1
			}], []);
			Assert.isFalse(
				Branches.run(
					'r1', [['base-lint']],
					[],
					names -> Command.of([
						'node',
						'-e',
						'require("fs").writeFileSync(process.argv[1], process.argv[2])',
						report(names),
						left
					]),
					report, summary
				)
					.keys()
					.hasNext()
			);
			Assert.same([], summary.steps(), 'it is no line of the table');
			Assert.same(['base-lint'], summary.ledgerSteps().map(step -> step.name));
			Assert.equals(1, summary.ledgerSteps()[0].threads);
		});
	}

	/** Where memory is bounded a heavy branch leases what holds each of its processes, a light one what holds it whole. */
	@:pin('control')
	@:killer('M-BRANCHES-HEAVY-MEMORY-DROPPED')
	@:killer('M-BRANCHES-LIGHT-MEMORY-DROPPED')
	public function testABranchLeasesTheThreadsThatHoldItsMemory(): Void {
		final branches: Array<Array<String>> = [['heavy'], ['light']];
		final threadsAt: (Int, Int, String) -> String = (mib, budget, row) -> {
			final argv: Array<String> = DeclaredMemory.with(mib, () -> {
				return Branches.leased(
					Own('/p/scripts/wf-run', budget), branches, rows -> rows[0] == 'heavy' ? null : 1,
					rows -> Command.of(['node', rows[0]]), 'gate', null, { memory: _ -> 5000 }
				)([row]).argv;
			});
			return argv[argv.indexOf('--threads') + 1];
		};
		Assert.equals('4', threadsAt(15360, 4, 'heavy'), 'two processes of two threads each');
		Assert.equals('2', threadsAt(15360, 4, 'light'));
		Assert.equals('2-4', threadsAt(0, 4, 'heavy'));
		Assert.equals('1', threadsAt(0, 4, 'light'));
	}

	/** A branch the kernel killed gives that as its reason, not what it left running. */
	@:pin('control')
	@:killer('M-BRANCHES-KILLED-UNNAMED')
	public function testAKilledBranchSaysSo(): Void {
		final why: String = Branches.reasonOf(new Result('node', {
			status: null,
			out: '',
			err: 'orphan left running: 7 haxe',
			failure: '',
			overflowed: false
		}));
		Assert.isTrue(why.startsWith('killed by a signal'), why);
		final failed: Result = new Result('node', {
			status: 1,
			out: '',
			err: 'error: no such row',
			failure: '',
			overflowed: false
		});
		Assert.equals('error: no such row', Branches.reasonOf(failed), 'a branch that exited by itself is quoted');
	}

	/** A heavy branch that names its knee asks up to it, and never past its part of the budget. */
	@:pin('control')
	@:killer('M-BRANCHES-KNEE-UNREAD')
	public function testAHeavyBranchAsksUpToItsOwnKnee(): Void {
		final asked: (Int, String) -> String = (budget, row) -> {
			final argv: Array<String> = Branches.leased(
				Own('/p/scripts/wf-run', budget), [['slots'], ['parses']],
				_ -> null, rows -> Command.of(['node', rows[0]]), 'gate', null, { knee: rows -> rows[0] == 'slots' ? 6 : 4 }
			)([row]).argv;
			return argv[argv.indexOf('--threads') + 1];
		};
		Assert.equals('2-6', asked(18, 'slots'));
		Assert.equals('2-4', asked(18, 'parses'));
		Assert.equals('2-5', asked(10, 'slots'), 'its part of a budget smaller than both knees');
	}

	/** What the process driver says is quoted whole up to the width of a cut, and only a longer one loses its head. */
	@:access(devkit.Branches)
	public function testAReasonAsLongAsACutIsQuotedWhole(): Void {
		final whyOf: String -> String = failure -> Branches.reasonOf(new Result('node', {
			status: null,
			out: '',
			err: '',
			failure: failure,
			overflowed: false
		}));
		final whole: String = ''.rpad('x', Branches.CUT_WIDTH);
		Assert.equals(whole, whyOf(whole));
		Assert.equals('…$whole', whyOf('head$whole'));
	}

}
