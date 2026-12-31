package unit.dev;

import dev.BranchSign;
import dev.GateMemory;
import dev.GateTree;
import dev.Shard;
import devkit.MachineMemory;
import devkit.Summary.Outcome;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import unit.devkit.DeclaredMemory;

/** What a run left: the shrinks it asked the pool for, and the threads its rows report or its options hold. */
private typedef Left = { final asked: Array<String>; final threads: Array<Null<Int>>; }

/** The threads of a gate's suite run whose shards end one after another: an ended shard's go back to the pool while the rest run. */
@:nullSafety(Strict) final class ShardLeaseTest extends Test {

	/** The file a watched run shows its sign in. */
	private static final SIGN: String = 'progress';

	/** The sign of a run whose slow shard stands in its test. */
	private static final SLOW_SIGN: String = 'suite: unit.Slow.test';

	/** A suite branch under a lease of its own keeps the threads of the shard that still runs, and its row reports what it was granted. */
	@:pin('control')
	@:killer('M-SHARD-LEFT-UNTOLD', 'M-GATE-SUITE-KEEPS-ENDED-SHARDS')
	public function testASuiteBranchGivesBackTheThreadOfAnEndedShard(): Void {
		final left: Left = suiteRow(['--rows', 'suite,corpus']);
		Assert.same(['--shrink 1'], left.asked);
		Assert.same([2, 1], left.threads, 'the suite is charged its grant, the row after it what is left');
	}

	/** A branch on a share of its caller's lease gives none of it back: its siblings run on it. */
	@:pin('control')
	@:killer('M-GATE-SHARDS-SHRINK-HELD')
	public function testASuiteOnAShareOfItsCallersLeaseGivesNothingBack(): Void {
		Assert.same([], suiteRow(['--rows', 'suite', '--threads', '2']).asked);
	}

	/** Where memory is bounded a shard holds several threads, and all of those of the shards that still run are kept. */
	@:pin('control')
	@:killer('M-LEASE-KEEP-COUNTS-PROCESSES')
	public function testTheThreadsKeptHoldTheMemoryOfTheShardsThatRun(): Void {
		final shrunkTo: (Int, Int) -> String = (mib, running) -> given(mib, running, 0).asked.join(',');
		Assert.equals('--shrink 2', shrunkTo(0, 2));
		final bounded: Int = 2 * GateMemory.SUITE_PROCESS_MIB + MachineMemory.RESERVE_MIB;
		Assert.equals('--shrink 2', shrunkTo(bounded, 1), 'half the memory is half the pool');
	}

	/** A pool that refuses leaves the gate the threads it had. */
	@:pin('control')
	@:killer('M-GATE-SHARDS-REFUSAL-IGNORED')
	public function testARefusedShrinkLeavesTheThreads(): Void {
		Assert.same([1], given(0, 1, 0).threads);
		Assert.same([2], given(0, 1, 1).threads);
	}

	/** The end of a shard is told once, however long the rest run, and the watch of the run still sees the tests they start. */
	@:pin('control')
	@:killer('M-SHARD-LEFT-TOLD-AGAIN', 'M-SHARD-LEFT-HIDES-SIGN')
	public function testTheEndOfAShardIsToldOnceBesideTheSignOfTheRest(): Void {
		TempDir.with(dir -> {
			final told: Array<Int> = [];
			final ran: ShardRun = watched(dir, 2, told.push);
			Assert.equals(0, ran.status, ran.verdict);
			Assert.same([1], told);
			Assert.equals(SLOW_SIGN, File.getContent(dir.file(SIGN)));
		});
	}

	/** Of three shards one dies, one ends and one runs on: the dead one left no report, so two are told to run still, never one. */
	@:pin('control')
	@:killer('M-SHARD-LEFT-COUNTS-STARTED')
	public function testAShardThatDiedIsNotToldAsEnded(): Void {
		TempDir.with(dir -> CliFixture.withEnvironment([ShardLease.DYING_VAR => '1'], () -> {
			final told: Array<Int> = [];
			// past its last test the slow shard has ended too, and one is then the dead shard alone
			final ran: ShardRun = watched(dir, 3, running -> if (File.getContent(dir.file(SIGN)) != SLOW_SIGN) told.push(running));
			Assert.equals(1, ran.status, 'the shard that died is red');
			Assert.same([2], told);
		}));
	}

	/** What a gate under a lease of its own of two threads asks and holds after it was told `running` shards still run. */
	private static function given(mib: Int, running: Int, status: Int): Left {
		var asked: Array<String> = [];
		var threads: Null<Int> = null;
		TempDir.with(dir -> {
			final options: GateOptions = LintStandIn.gate(dir, '').options;
			options.threads = 2;
			options.ownLease = true;
			asked = ShardLease.asked(
				dir, status, () -> DeclaredMemory.with(mib, () -> {
					final left: Null<Int -> Void> = GateMemory.shardsLeft(options);
					if (left == null)
						Assert.fail('a lease of its own is given back')
					else
						left(running);
				})
			);
			threads = options.threads;
		});
		return { asked: asked, threads: [threads] };
	}

	/** What a gate's suite branch started with `options` asked the pool, and the threads its rows report; its suite is green. */
	private static function suiteRow(options: Array<String>): Left {
		var asked: Array<String> = [];
		var threads: Array<Null<Int>> = [];
		TempDir.with(dir -> asked = ShardLease.asked(
			dir, 0, () -> DeclaredMemory.with(0, () -> {
				SliceGateTest.suiteBranch('apq.json', options, (tree, logs) -> {
					final file: String = Path.join([tree, 'test/${ShardLease.QUICK.split('.').join('/')}.hx']);
					FileSystem.createDirectory(Path.directory(file));
					File.saveContent(file, '');
					File.saveContent(Path.join([tree, 'bin/test.js']), ShardLease.RUNNER);
					// the base is not read here: a reason left for it ends the wait
					File.saveContent(Path.join([logs, 'suite-base.unread']), 'none');
				}, (steps, _) -> {
					Assert.same(NotRun('green, no base to compare with: none'), steps[0]?.outcome);
					threads = steps.map(step -> step.threads);
				});
			})
		));
		return { asked: asked, threads: threads };
	}

	/**
	 * A run of the fake runner in `dir` over `shards` shards, its sign kept in `SIGN`; `left` is told what the run tells, and the
	 * first telling lets the slow shard end after it stood a while.
	 */
	private static function watched(dir: TempDir, shards: Int, left: Int -> Void): ShardRun {
		FileSystem.createDirectory(dir.file('bin'));
		File.saveContent(dir.file('fake.js'), ShardLease.RUNNER);
		final log: String = dir.file('asked.log');
		return Shard.run({
			repo: dir.path,
			testJs: dir.file('fake.js'),
			shards: shards,
			verify: false,
			expect: null,
			planOnly: false,
			keep: false,
			timings: null,
			fixtureCache: null,
			print: _ -> {},
			warn: _ -> {},
			env: [ShardLease.ASKED_VAR => log, ShardLease.STANDS_VAR => '1800'],
			sign: new BranchSign(dir.file(SIGN), 'suite'),
			left: running -> {
				left(running);
				File.saveContent(log, '--shrink');
			}
		});
	}

}
