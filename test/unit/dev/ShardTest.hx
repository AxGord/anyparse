package unit.dev;

import anyparse.util.Compare;
import dev.GateTree;
import dev.Shard;
import dev.ShardFilter;
import dev.ShardPlan;
import devkit.Args.UsageError;
import devkit.Cmd.cmd;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import testkit.TestRegistry;
import unit.cli.CliFixture;

using Lambda;
using StringTools;

/** What one fake `dev shard` run returned and said. */
private typedef Ran = {
	final status: Int;
	final printed: Array<String>;
	final warned: Array<String>;
	final signalled: Null<String>;
	final killed: Null<String>;
}

/**
 * `dev shard` end to end over a FAKE runner: a node script that lists the real registry, then answers each shard's
 * `APQ_TEST` with a transcript of one test per class — green, red on the shard holding the first class, or dying there
 * mid-run. What is pinned is the contract the battery reads: the aggregate line, the one verdict line, and that a red
 * or unfinished shard can never end on `PASS`.
 */
@:nullSafety(Strict) final class ShardTest extends Test {

	/**
	 * The fake runner. It counts a class once however it is sliced (only slice `0/k` counts), so a monolith run of it and
	 * any shard split of it agree; `mode` beside it picks how the shard holding
	 * the first class ends (`red-die` and `red-kill` end the others too,
	 * `mono-kill` the monolith run), and `runs` gets a
	 * `shard` or `mono` line per run it is started for (a monolith run has an empty `APQ_TEST`). It sets its exit
	 * status instead of calling `process.exit`, which would cut off output still queued for a pipe.
	 */
	private static final RUNNER: String = "const fs = require('fs'), path = require('path');
const classes = fs.readFileSync(path.join(__dirname, 'classes.txt'), 'utf8').split('\\n').filter(c => c);
(function () {
if (process.argv.includes('--list-classes')) return process.stdout.write(classes.join('\\n') + '\\n');
fs.appendFileSync(path.join(__dirname, 'runs'), (process.env.APQ_TEST ? 'shard' : 'mono') + '\\n');
if (process.env.APQ_TEST) fs.writeFileSync(path.join(__dirname, 'tokens'), process.env.APQ_TEST);
if (process.env.FAKE_SHARD_ENV) fs.appendFileSync(path.join(__dirname, 'env'), process.env.FAKE_SHARD_ENV + '\\n');
const mode = fs.readFileSync(path.join(__dirname, 'mode'), 'utf8').trim();
const tokens = (process.env.APQ_TEST || '').split(',').filter(t => t);
const run = tokens.length === 0 ? classes : tokens;
const counted = run.filter(t => !t.includes('#') || t.split('#')[1].startsWith('0/'));
const hit = run.some(t => t.split('#')[0] === classes[0]);
if (mode === 'orphan') {
  const c = require('child_process').spawn(process.execPath, ['-e', 'setTimeout(() => {}, 15000)'], { stdio: 'ignore' });
  c.unref(); fs.writeFileSync(path.join(__dirname, 'orphan.pid'), String(c.pid));
}
if (mode === 'long') Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 3000);
if (mode === 'stall' && hit) {
  fs.writeFileSync(process.env.APQ_TEST_PROGRESS, 'unit.Fake.testStuck');
  return setInterval(() => {}, 1000);
}
if (hit ? mode === 'die' : mode === 'red-die') { process.exitCode = 1; return process.stdout.write('  testA: OK .\\n'); }
if (hit ? mode === 'kill' : mode === 'red-kill') return process.kill(process.pid, 'SIGKILL');
if (mode === 'mono-kill' && tokens.length === 0) return process.kill(process.pid, 'SIGKILL');
if (mode === 'heap' && hit) fs.writeSync(2, 'FATAL ERROR: Reached heap limit Allocation failed - JavaScript heap out of memory\\n');
if (mode === 'heap' && hit) return process.kill(process.pid, 'SIGKILL');
if (mode === 'kill-crash') return process.kill(process.pid, hit ? 'SIGKILL' : 'SIGSEGV');
if (mode.startsWith('SIG') && hit) return process.kill(process.pid, mode);
if (process.env.APQ_TEST_TIMING) fs.writeFileSync(process.env.APQ_TEST_TIMING, run.map(t => '3\\t1\\t' + t.split('#')[0] + '\\n').join(''));
const failed = hit && mode.startsWith('red') ? 1 : 0;
const n = counted.length;
process.stdout.write((failed ? classes[0] + '\\n  testBroken: FAIL\\n    line: 1, nope\\n' : '') + 'tests executed: ' + n + '\\nassertations: ' + 2 * n
  + '\\nsuccesses: ' + (2 * n - failed) + '\\nerrors: 0\\nfailures: ' + failed + '\\nwarnings: 0\\nresults: (success: ' + (failed === 0) + ')\\n');
process.exitCode = failed;
})();
";

	/** The variable that keeps a run of the command line off the user's own fixture cache. */
	private static final NO_FIXTURE_CACHE: String = 'APQ_SUITE_NO_FIXTURE_CACHE';

	public function testExpectIsTwoCountsAndOneSlash(): Void {
		Assert.same({ tests: 12, assertions: 34 }, Shard.parseExpect('12/34'));
		for (bad in ['12', '1/2/3', 'a/1', '/1', '1/', '-1/2']) Assert.raises(() -> Shard.parseExpect(bad), UsageError, bad);
	}

	@:pin('control')
	@:killer('M-SHARD-COUNT-IGNORES-LEASE')
	public function testAShardRunThatNamesNoCountTakesTheThreadsOfItsLease(): Void {
		Assert.equals(3, Shard.shardCount(null, 3));
		Assert.equals(1, Shard.shardCount(null, 1), 'a grant of one runs one process');
		Assert.equals(Shard.DEFAULT_SHARDS, Shard.shardCount(null, null));
		Assert.equals(2, Shard.shardCount('2', 3));
		Assert.raises(Shard.shardCount.bind('0', 3), UsageError);
	}

	public function testTheFileCountTakesTestFilesInAPackageOnly(): Void {
		TempDir.with(dir -> {
			Assert.isNull(Shard.testFileCount(dir.file('test')), 'no test tree');
			FileSystem.createDirectory(dir.file('test/unit/deep'));
			for (file in [
				'RootTest.hx',
				'unit/ATest.hx',
				'unit/deep/BTest.hx',
				'unit/Helper.hx',
				'unit/ATestBase.hx',
				'unit/notes.txt'
			]) File.saveContent(dir.file('test/$file'), '');
			Assert.equals(2, Shard.testFileCount(dir.file('test')), 'a root-level file is an entry point, a helper is no test');
		});
	}

	public function testTimingsSumEachClassSlowestFirstThenByName(): Void {
		Assert.equals('9\t3\tb.B\n4\t1\ta.A\n4\t2\tc.C\n', Shard.mergeTimings('4\t2\tc.C\n5\t2\tb.B\nnoise\n4\t1\ta.A\n4\t1\tb.B\n\n'));
	}

	public function testAGreenRunVerifiedAgainstTheMonolithPasses(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'green', 3, true);
			Assert.equals(0, run.status, run.warned.join('\n'));
			final classes: Int = TestRegistry.classNames().length;
			Assert.isTrue(
				~/^--- suite-shard: \d+ classes \/ \d+ tests \/ \d+ assertions \/ 0 failures \/ 0 errors in \d+\.\d{3}s across 3 shards ---$/.match(
					run.printed.find(l -> l.startsWith('--- ')) ?? ''
				),
				run.printed.join('\n')
			);
			Assert.equals(
				'parity: counts verified against a monolith run ($classes tests / ${2 * classes} assertions)',
				run.printed[run.printed.length - 2]
			);
			Assert.equals(
				'suite-shard: PASS — $classes classes / $classes tests / ${2 * classes} assertions over 3 shards',
				run.printed[run.printed.length - 1]
			);
			Assert.isTrue(FileSystem.exists(dir.file('bin/.suite-timings.tsv')), 'a green run refreshes the weights');
			Assert.equals(File.getContent(dir.file('bin/.suite-timings.tsv')), File.getContent(dir.file('timings.tsv')));
		});
	}

	/** One shard under `--verify` is the one-process run already: node starts once, and the parity note says so. */
	public function testOneShardUnderVerifyStartsNodeOnce(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'green', 1, true);
			Assert.equals(0, run.status, run.warned.join('\n'));
			final classes: Int = TestRegistry.classNames().length;
			Assert.same(['shard'], runsOf(dir));
			Assert.equals(
				'parity: the one shard is the monolith run (all $classes classes whole, in registry order); no second run',
				run.printed[run.printed.length - 2]
			);
			Assert.equals(
				'suite-shard: PASS — $classes classes / $classes tests / ${2 * classes} assertions over 1 shards',
				run.printed[run.printed.length - 1]
			);
		});
	}

	/** A red one shard is red under `--verify` too: taking the shard for the monolith never turns its verdict green. */
	public function testARedOneShardUnderVerifyStaysRed(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'red', 1, true);
			Assert.equals(1, run.status);
			Assert.same(['shard'], runsOf(dir));
			Assert.stringContains('suite-shard: FAILED', run.printed[run.printed.length - 1]);
		});
	}

	/** Two shards under `--verify` still run the monolith after them: the class order differs between processes. */
	public function testTwoShardsUnderVerifyStillRunTheMonolith(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'green', 2, true);
			Assert.equals(0, run.status, run.warned.join('\n'));
			Assert.same(['mono', 'shard', 'shard'], runsOf(dir));
			Assert.stringContains('counts verified against a monolith run', run.printed[run.printed.length - 2]);
		});
	}

	public function testARedShardFailsTheRunAndNamesItsFirstFailure(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'red', 3, false);
			Assert.equals(1, run.status);
			final verdict: String = run.printed[run.printed.length - 1];
			Assert.isTrue(~/^suite-shard: FAILED — shard \d is red \(1 failures \/ 0 errors\)$/.match(verdict), verdict);
			Assert.isTrue(run.printed.exists(l -> ~/^  shard \d first failure: .*testBroken/.match(l)), run.printed.join('\n'));
			Assert.isFalse(FileSystem.exists(dir.file('bin/.suite-timings.tsv')), 'a red run leaves the weights alone');
		});
	}

	public function testAShardThatDiedIsPartialNeverGreen(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'die', 3, false);
			Assert.equals(1, run.status);
			Assert.stringContains('it did not finish', run.printed[run.printed.length - 1]);
			Assert.isTrue(
				run.printed.exists(l -> l.endsWith('(exit 1) in 0.0s  <-- did NOT finish: these counts are partial')),
				run.printed.join('\n')
			);
			Assert.isTrue(run.warned.exists(l -> l.contains('SUM OF WHAT RAN')), run.warned.join('\n'));
		});
	}

	/**
	 * A shard a signal ended is named with the signal and is the one reason of the run, which compares its partial counts with no
	 * monolith: such a run is no answer about the tree.
	 */
	@:pin('control')
	@:killer('M-SHARD-KILL-UNSEEN', 'M-SHARD-KILLED-RUN-COMPARED')
	public function testAKilledShardIsTheOneReasonOfTheRun(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'kill', 2, true);
			Assert.equals(1, run.status);
			final killed: String = run.killed ?? '';
			Assert.isTrue(~/^shard [01] was killed by SIGKILL$/.match(killed), killed);
			Assert.equals('suite-shard: FAILED — $killed', run.printed[run.printed.length - 1]);
			Assert.same(['shard', 'shard'], runsOf(dir));
		});
	}

	/** A killed shard beside a red one excuses nothing: the red tests are an answer about the tree. */
	@:pin('control')
	@:killer('M-SHARD-KILL-EXCUSES-RED')
	public function testAKilledShardBesideARedOneIsAnAnswer(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'red-kill', 2, false);
			Assert.isNull(run.killed);
			Assert.stringContains('was killed by SIGKILL', run.printed[run.printed.length - 1]);
		});
	}

	/** A monolith run a signal ended is named as a killed shard is, and is no parity failure. */
	@:pin('control')
	@:killer('M-SHARD-MONOLITH-KILL-UNSEEN')
	public function testAKilledMonolithRunIsNamed(): Void {
		TempDir.with(dir -> Assert.equals('the monolith run was killed by SIGKILL', runFake(dir, 'mono-kill', 2, true).killed));
	}

	/** A run that ended by itself, green or red, names no kill. */
	@:pin('guard')
	public function testARunThatEndedByItselfNamesNoKill(): Void {
		for (mode in ['green', 'red', 'die']) TempDir.with(dir -> Assert.isNull(runFake(dir, mode, 2, false).killed, mode));
	}

	public function testAProducerThatDisagreesWithTheTestFilesIsRefusedBeforeAnyShardRuns(): Void {
		TempDir.with(dir -> {
			FileSystem.createDirectory(dir.file('test/unit'));
			File.saveContent(dir.file('test/unit/OnlyOneTest.hx'), '');
			final run: Ran = runFake(dir, 'green', 2, false);
			Assert.equals(1, run.status);
			Assert.isTrue(run.warned.exists(l -> l.contains('the test tree holds 1 *Test.hx files.')), run.warned.join('\n'));
			Assert.equals(0, run.printed.length, 'no shard ran, so nothing was measured');
		});
	}

	@:pin('control')
	@:killer('M-SHARD-SUBSET-REFRESHES-WEIGHTS')
	public function testASubsetRunsOnlyItsClassesOverNoMoreShardsThanItHasAndLeavesTheWeights(): Void {
		TempDir.with(dir -> {
			FileSystem.createDirectory(dir.file('test/unit'));
			File.saveContent(dir.file('test/unit/OnlyOneTest.hx'), '');
			final names: Array<String> = TestRegistry.classNames().filter(n -> !ShardPlan.STICKY_CLASSES.contains(n)).slice(0, 2);
			final run: Ran = runFake(dir, 'green', 3, true, null, null, names.concat(['unit.NoSuchTest']));
			Assert.equals(0, run.status, run.warned.join('\n'));
			Assert.equals('suite-shard: PASS — 2 classes / 2 tests / 4 assertions over 2 shards', run.printed[run.printed.length - 1]);
			Assert.isTrue(run.printed.exists(l -> l.contains('a subset of ')), run.printed.join('\n'));
			Assert.isFalse(
				FileSystem.exists(dir.file('bin/.suite-timings.tsv')), 'a subset never rewrites the weights a whole run deals by'
			);
		});
	}

	public function testAnExpectThatDisagreesFailsTheRun(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'green', 2, false, { tests: 1, assertions: 2 });
			Assert.equals(1, run.status);
			Assert.stringContains('count parity FAILED — shards ', run.printed[run.printed.length - 1]);
			Assert.equals('parity: counts DIVERGED from --expect 1/2', run.printed[run.printed.length - 2]);
		});
	}

	/** A runner given `APQ_TEST_PROGRESS` leaves the test it started last in that file: the watchdog's sign of life. */
	public function testTheRunnerLeavesTheTestItStartedLast(): Void {
		TempDir.with(dir -> {
			final progress: String = dir.file('progress');
			final run: Result = cmd('${js.Node.process.execPath} ${js.Node.process.argv[1]}')
				.env('APQ_TEST', 'unit.devkit.TallyTest')
				.env('APQ_TEST_PROGRESS', progress)
				.run();
			Assert.equals(0, run.status, run.out + run.err);
			Assert.isTrue(File.getContent(progress).startsWith('unit.devkit.TallyTest.test'), File.getContent(progress));
		});
	}

	/** What a shard's process group left running is named in the run's warnings and killed. */
	public function testAnOrphanAShardLeftIsWarnedAbout(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'orphan', 1, false);
			final pid: String = File.getContent(dir.file('orphan.pid'));
			killQuietly(Std.parseInt(pid));
			Assert.equals(0, run.status, run.printed.join('\n'));
			Assert.isTrue(run.warned.exists(l -> l.startsWith('dev shard: shard 0: orphan left running: $pid ')), run.warned.join('\n'));
		});
	}

	/** A shard cut for making no progress fails the run, and the verdict says why and where it stood. */
	public function testAShardCutForSilenceFailsTheRunWithItsReason(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'stall', 1, false, null, 2000);
			Assert.equals(1, run.status);
			final verdict: String = run.printed[run.printed.length - 1];
			Assert.stringContains('suite-shard: FAILED', verdict);
			Assert.stringContains('shard 0: ', verdict);
			Assert.stringContains('made no progress for 2 s', verdict);
			Assert.stringContains('last started: unit.Fake.testStuck', verdict);
		});
	}

	/** A red run hands the job the failing tests as `Class.method`, a green one an empty list. */
	@:pin('control')
	@:killer('M-SHARD-FAILING-NOT-COLLECTED')
	@:killer('M-SHARD-FAILING-NOT-HANDED')
	public function testARedRunHandsItsFailingTestsToTheJob(): Void {
		final handed: Array<Array<String>> = [];
		TempDir.with(dir -> runFake(dir, 'red', 2, false, null, null, null, names -> handed.push(names)));
		Assert.same([['${TestRegistry.classNames()[0]}.testBroken']], handed);
		handed.resize(0);
		TempDir.with(dir -> runFake(dir, 'green', 2, false, null, null, null, names -> handed.push(names)));
		Assert.same([[]], handed);
	}

	/**
	 * A red shard's failing tests are the whole red, and one beside a shard that did not finish is not: its names still reach the
	 * job, but the job is told a reason no name carries made the run red too.
	 */
	@:pin('control')
	@:killer('M-SHARD-WHOLE-RED-NOT-HANDED')
	@:killer('M-SHARD-RED-SHARD-NOT-WHOLE')
	public function testAFailingTestBesideAShardThatDidNotFinishIsNotTheWholeRed(): Void {
		final handed: Array<Array<String>> = [];
		final whole: Array<Bool> = [];
		TempDir.with(dir -> runFake(dir, 'red', 2, false, null, null, null, null, named -> whole.push(named)));
		Assert.same([true], whole);
		whole.resize(0);
		TempDir.with(dir -> runFake(dir, 'red-die', 2, false, null, null, null, names -> handed.push(names), named -> whole.push(named)));
		Assert.same([['${TestRegistry.classNames()[0]}.testBroken']], handed);
		Assert.same([false], whole);
	}

	/** The variables a job names reach every shard it starts, beside the ones the shard sets itself. */
	@:pin('control')
	@:killer('M-SHARD-ENV-DROPPED')
	public function testTheJobsVariablesReachEveryShard(): Void {
		TempDir.with(dir -> {
			final ran: Ran = runFake(dir, 'green', 2, false, null, null, null, null, null, ['FAKE_SHARD_ENV' => 'seen']);
			Assert.equals(0, ran.status, ran.printed.concat(ran.warned).join('\n'));
			Assert.same(['seen', 'seen'], File.getContent(dir.file('env')).split('\n').filter(l -> l != ''));
		});
	}

	/**
	 * A private runner's engine sits beside it, and `dev shard --bin` pins it for the shards' own engine calls; never over a
	 * pin already given, never for the tree's own runner, never when no engine sits beside the runner.
	 */
	@:pin('control')
	@:killer('M-SHARD-PRIVATE-ENGINE-UNPINNED')
	public function testAPrivateRunnersEngineIsPinnedForTheShards(): Void {
		TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			FileSystem.createDirectory('$repo/bin');
			final privateDir: String = dir.file('private');
			FileSystem.createDirectory(privateDir);
			final bare: String = dir.file('bare');
			FileSystem.createDirectory(bare);
			// a runner that cannot list its classes ends the run before any shard starts
			for (runner in ['$repo/bin/test.js', '$privateDir/test.js', '$bare/test.js']) File.saveContent(runner, 'process.exit(1);\n');
			for (engine in ['$repo/bin/apq.js', '$privateDir/apq.js']) File.saveContent(engine, '');
			final saved: Null<String> = Sys.getEnv(GateTree.ENGINE_VAR);
			var transcript: String = '';
			function pinAfter(given: Null<String>, bin: String): Null<String> {
				Sys.putEnv(GateTree.ENGINE_VAR, given);
				transcript += CliFixture.captureStderr(() ->
					CliFixture.captureStdout(() -> Shard.main(['--repo', repo, '--bin', bin, '-n', '1']))
				);
				return Sys.getEnv(GateTree.ENGINE_VAR);
			}
			CliFixture.always(() -> Sys.putEnv(GateTree.ENGINE_VAR, saved), () -> {
				final sibling: String = Path.join([Path.directory(FileSystem.fullPath('$privateDir/test.js')), 'apq.js']);
				Assert.equals(sibling, pinAfter(null, '$privateDir/test.js'), 'the private runner\'s engine: $transcript');
				Assert.equals('/given/apq.js', pinAfter('/given/apq.js', '$privateDir/test.js'), 'a given pin stays');
				Assert.isNull(pinAfter(null, '${FileSystem.fullPath(repo)}/bin/test.js'), 'the tree\'s own runner pins nothing');
				Assert.isNull(pinAfter(null, '$bare/test.js'), 'no engine beside the runner');
			});
		});
	}

	/**
	 * The runs of every part of one plan, each on a machine of its own, together start each registered class exactly once, and
	 * each says which shard it was; no class weights of the tree are read, which would deal the machines different plans.
	 */
	@:pin('control')
	@:killer('M-SHARD-PART-IGNORED')
	@:killer('M-SHARD-PART-READS-WEIGHTS')
	public function testThePartsOfAPlanTogetherRunEveryClassOnce(): Void {
		final started: Array<String> = [];
		for (part in 0...3) TempDir.with(dir -> {
			FileSystem.createDirectory(dir.file('bin'));
			// weights that differ by machine, as each machine's own last run would leave them
			final heavy: String = TestRegistry.classNames()[part + 5];
			File.saveContent(dir.file('bin/.suite-timings.tsv'), '900000\t1\t$heavy\n');
			final run: Ran = runFake(dir, 'green', 3, false, null, null, null, null, null, null, part);
			Assert.equals(0, run.status, run.warned.join('\n'));
			Assert.stringContains(' over shard $part of 3', run.printed[run.printed.length - 1]);
			Assert.same(['shard'], runsOf(dir), 'one process for the one part');
			for (token in File.getContent(dir.file('tokens')).split(',')) started.push(token);
		});
		final owed: Map<String, Int> = [ for (name in TestRegistry.classNames()) name => 1 ];
		for (token in started) {
			final read: ShardToken = ShardFilter.parse(token);
			// a slice names how many there are, so the first one seen says what the class still owes
			if (read.parts > 1 && owed[read.cls] == 1 && !started.exists(t -> t == read.cls)) owed[read.cls] = read.parts;
		}
		for (token in started) {
			final cls: String = ShardFilter.parse(token).cls;
			owed[cls] = (owed[cls] ?? 0) - 1;
		}
		Assert.equals(started.length, [ for (token in started) token => true ].count(), 'no token runs twice');
		Assert.same([], [ for (name => left in owed) if (left != 0) '$name: $left' ], 'every class ran whole, once');
	}

	/** A green part is one shard of the suite: the weights a whole run deals by stay as they are. */
	@:pin('control')
	@:killer('M-SHARD-PART-REFRESHES-WEIGHTS')
	public function testAPartLeavesTheWeights(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'green', 2, false, null, null, null, null, null, null, 1);
			Assert.equals(0, run.status, run.warned.join('\n'));
			Assert.isFalse(FileSystem.exists(dir.file('bin/.suite-timings.tsv')));
		});
	}

	/** A part outside the plan is refused, never a green run of nothing; so is a silence limit of no seconds. */
	@:pin('control')
	@:killer('M-SHARD-PART-OUT-OF-RANGE')
	@:killer('M-SHARD-IDLE-ZERO')
	public function testAPartOutsideThePlanAndASilenceOfNothingAreRefused(): Void {
		Assert.equals(0, Shard.partOf('0', 8));
		Assert.equals(7, Shard.partOf('7', 8));
		for (bad in ['8', '-1', '', 'x', '1/8']) Assert.raises(Shard.partOf.bind(bad, 8), UsageError, bad);
		Assert.equals(300000, Shard.idleOf('300'));
		Assert.equals(1000, Shard.idleOf('1'));
		for (bad in ['0', '-5', '', 'x', '5m']) Assert.raises(Shard.idleOf.bind(bad), UsageError, bad);
	}

	/** `--part` and `--idle` as a CI job types them: one shard of the plan runs, and a silent one is cut after those seconds. */
	public function testTheCommandLineRunsOnePartAndCutsItAtTheSilenceItNames(): Void {
		TempDir.with(dir -> {
			Assert.stringContains(' over shard 1 of 3', commandLine(dir, 'green', ['-n', '3', '--part', '1']));
			Assert.same(['shard'], runsOf(dir));
		});
		TempDir.with(dir -> {
			final cut: String = commandLine(dir, 'stall', ['-n', '1', '--part', '0', '--idle', '1']);
			Assert.stringContains('made no progress for 1 s', cut);
			Assert.stringContains('last started: unit.Fake.testStuck', cut);
		});
	}

	/** The counts of one part are no whole suite, so a comparison with one is refused before a shard starts; without it neither is. */
	public function testAPartRefusesTheWholeSuiteComparisons(): Void {
		TempDir.with(dir -> {
			for (compared in [['--verify'], ['--expect', '1/2']])
				Assert.raises(commandLine.bind(dir, 'green', ['-n', '2', '--part', '0'].concat(compared)), UsageError, compared.join(' '));
			Assert.isFalse(FileSystem.exists(dir.file('runs')));
			Assert.stringContains('the one shard is the monolith run', commandLine(dir, 'green', ['-n', '1', '--verify']));
			Assert.stringContains('DIVERGED from --expect 1/2', commandLine(dir, 'green', ['-n', '1', '--expect', '1/2']));
		});
	}

	/** `--plan-only` names the plan's file and every shard's class list, and starts no shard. */
	public function testThePlanAloneNamesEveryShardsList(): Void {
		TempDir.with(dir -> {
			final printed: String = commandLine(dir, 'green', ['-n', '2', '--plan-only']);
			Assert.stringContains('dev shard: ${TestRegistry.classNames().length} classes over 2 shards (class parity OK)', printed);
			Assert.stringContains('/assigned.txt', printed);
			for (s in 0...2) Assert.stringContains('/shard$s.list', printed);
			Assert.isFalse(FileSystem.exists(dir.file('runs')));
		});
	}

	/** A shard that ends by a signal of its own or on the node heap limit is an answer about the tree, and the run names the signal. */
	@:pin('control')
	@:killer('M-SHARD-CRASH-READ-AS-KILL', 'M-SHARD-CRASH-UNNAMED')
	public function testACrashedShardIsAnAnswerThatNamesItsSignal(): Void {
		final ends: Map<String, String> = [
			'SIGABRT' => 'SIGABRT',
			'SIGSEGV' => 'SIGSEGV',
			'heap' => 'SIGKILL',
			'kill-crash' => 'SIGSEGV'
		];
		for (mode => signal in ends) TempDir.with(dir -> {
			final run: Ran = runFake(dir, mode, 2, true);
			Assert.equals(1, run.status, mode);
			Assert.isNull(run.killed, mode);
			final named: String = run.signalled ?? '';
			Assert.isTrue(new EReg('^shard [01] was killed by $signal$$', '').match(named), '$mode: $named');
			Assert.stringContains(named, run.printed[run.printed.length - 1]);
			Assert.same(['shard', 'shard'], runsOf(dir), 'the counts of a run cut short are compared with none');
		});
	}

	/** A shard something outside asked to end is no answer about the tree, as one the kernel killed is none. */
	@:pin('guard')
	public function testATerminatedShardIsNoAnswer(): Void {
		TempDir.with(dir -> {
			final run: Ran = runFake(dir, 'SIGTERM', 2, false);
			Assert.stringContains('was killed by SIGTERM', run.killed ?? '');
			Assert.equals(run.killed, run.signalled);
		});
	}

	/** Two hours are no limit for a shard that is not silent: only a bound far above an honest suite ends it. */
	@:pin('control')
	@:killer('M-SHARD-WALL-OF-AN-HONEST-RUN')
	public function testAShardIsNotCutForARunOfTwoHours(): Void {
		TempDir.with(dir -> FastHours.with(1000, () -> {
			final run: Ran = runFake(dir, 'long', 1, false);
			Assert.equals(0, run.status, run.printed.join('\n'));
		}));
	}

	/** `dev shard` over the fake runner in `dir` in `mode`; a kept work directory is removed again. */
	private static function runFake(
		dir: TempDir, mode: String, shards: Int, verify: Bool, ?expect: SuiteCounts, ?idleMs: Int, ?only: Array<String>,
		?failing: Array<String> -> Void, ?wholeRed: Bool -> Void, ?env: Map<String, String>, ?part: Int
	): Ran {
		writeFake(dir, mode);
		final printed: Array<String> = [];
		final warned: Array<String> = [];
		final run: ShardRun = Shard.run({
			repo: dir.path,
			testJs: dir.file('fake.js'),
			shards: shards,
			verify: verify,
			expect: expect,
			planOnly: false,
			keep: false,
			timings: dir.file('timings.tsv'),
			fixtureCache: null,
			print: printed.push,
			warn: warned.push,
			idleMs: idleMs,
			failing: failing,
			wholeRed: wholeRed,
			only: only,
			env: env,
			part: part
		});
		for (line in warned) if (line.startsWith('dev shard: work files kept in '))
			js.Syntax.code(
				"require('fs').rmSync({0}, { recursive: true, force: true })", line.substr('dev shard: work files kept in '.length)
			);
		return {
			status: run.status,
			printed: printed,
			warned: warned,
			signalled: run.signalled,
			killed: run.killed
		};
	}

	/** The runs the fake runner was started for, sorted: `mono` or `shard` each. */
	private static function runsOf(dir: TempDir): Array<String> {
		final lines: Array<String> = File.getContent(dir.file('runs')).split('\n').filter(l -> l != '');
		lines.sort(Compare.compareString);
		return lines;
	}

	private static function killQuietly(pid: Null<Int>): Void {
		if (pid != null) try js.Node.process.kill(pid) catch (exception: haxe.Exception) { // noqa: swallowed-exception
			// the sleeper may be gone already
		}
	}

	/** Write the fake runner into `dir`, to run in `mode`. */
	private static function writeFake(dir: TempDir, mode: String): Void {
		File.saveContent(dir.file('fake.js'), RUNNER);
		File.saveContent(dir.file('classes.txt'), TestRegistry.classNames().join('\n') + '\n');
		File.saveContent(dir.file('mode'), mode);
		FileSystem.createDirectory(dir.file('bin'));
	}

	/** What `dev shard <args>` said on stdout, then on stderr, run over the fake runner in `dir` in `mode`. */
	private static function commandLine(dir: TempDir, mode: String, args: Array<String>): String {
		writeFake(dir, mode);
		final saved: Null<String> = Sys.getEnv(NO_FIXTURE_CACHE);
		// a list, not a string added to: the analyzer reads the string before the call that fills it
		final said: Array<String> = [];
		CliFixture.always(() -> Sys.putEnv(NO_FIXTURE_CACHE, saved), () -> {
			Sys.putEnv(NO_FIXTURE_CACHE, '1');
			final warned: String = CliFixture.captureStderr(
				() -> said.push(CliFixture.captureStdout(() -> Shard.main(['--repo', dir.path, '--bin', 'fake.js'].concat(args))))
			);
			said.push(warned);
		});
		return said.join('');
	}

}
