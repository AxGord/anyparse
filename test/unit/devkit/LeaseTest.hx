package unit.devkit;

import devkit.Command;
import devkit.Lease;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import unit.cli.CliFixture;

using Lambda;

/**
 * `devkit.Lease`: a run under its caller's lease never asks the pool again, a run inside a workflow without one asks the
 * pool through `wf-run`, and a leased command keeps everything but the prefix that takes the lease.
 */
@:nullSafety(Strict) final class LeaseTest extends Test {

	/** The first two lines of `wf-run --status`, as the workflow engine prints them. */
	private static inline final STATUS: String = 'pool /Users/me/.claude/workflow-pool: budget 10, held 7, load 5.23 (external 4.6, threshold 2)\n'
		+ 'locks held: none\n';

	/** Prints `DEVKIT_PROBE` and the threads its lease granted. */
	private static final SHOW_LEASE: String = 'process.stdout.write(process.env.DEVKIT_PROBE + "|" + process.env.WF_THREADS)';

	/** A `wf-run` that skips its own options and runs the command after `--` on a grant of three threads. */
	private static final FAKE_WF_RUN: String = '#!/bin/sh\nwhile [ "$$1" != "--" ]; do shift; done\nshift\nWF_THREADS=3 exec "$$@"\n';

	@:pin('control')
	@:killer('M-LEASE-NEST-UNDER-HELD')
	public function testARunUnderItsCallersLeaseNeverAsksThePool(): Void {
		TempDir.with(dir -> {
			final root: String = pluginRoot(dir);
			var probed: Int = 0;
			final probe: String -> Null<Int> = _ -> {
				probed++;
				return 10;
			};
			Assert.isTrue(Lease.modeOf(4, root, probe).match(Held(4)));
			Assert.equals(0, probed, 'a held lease nests no lease under it');
			Assert.isTrue(Lease.modeOf(null, root, probe).match(Own(_, 10)));
			Assert.isTrue(Lease.modeOf(null, root, _ -> null).match(Unpooled), 'a pool whose budget does not come is none');
			Assert.isTrue(Lease.modeOf(null, null, probe).match(Unpooled), 'outside a workflow');
			Assert.isTrue(Lease.modeOf(null, dir.file('none'), probe).match(Unpooled), 'a root without wf-run');
		});
	}

	public function testTheBudgetIsTheOneTheStatusNames(): Void {
		Assert.equals(10, Lease.budgetOf(STATUS));
		Assert.isNull(Lease.budgetOf('wf-run: something else\n'));
	}

	public function testAnAskTakesAFixedOrAFlexibleLease(): Void {
		final command: Command = Command.of(['node', 'bin/test.js']);
		final mode: LeaseMode = Own('/p/scripts/wf-run', 10);
		Assert.same([
			'/p/scripts/wf-run',
			'--fail-open',
			'--threads',
			'2',
			'--label',
			'lint',
			'--',
			'sh',
			'-c'
		], Lease.take(mode, command, { min: 2, max: 2 }, 'lint').argv.slice(0, 9));
		Assert.same(['sh', 'node', 'bin/test.js'], Lease.take(mode, command, { min: 2, max: 2 }, 'lint').argv.slice(-3));
		Assert.same([
			'/p/scripts/wf-run',
			'--fail-open',
			'--threads',
			'2-6',
			'--wait-full=${Lease.WAIT_FULL_SECONDS}',
			'--label',
			'suite',
			'--',
			'sh',
			'-c'
		], Lease.take(mode, command, { min: 2, max: 6 }, 'suite').argv.slice(0, 10));
		Assert.same(['sh', 'node', 'bin/test.js'], Lease.take(mode, command, { min: 2, max: 6 }, 'suite').argv.slice(-3));
		Assert.same(command.argv, Lease.take(mode, command, null, 'x').argv, 'no ask, no lease');
		Assert.same(command.argv, Lease.take(Held(10), command, { min: 1, max: 1 }, 'x').argv);
		Assert.same(command.argv, Lease.take(Unpooled, command, { min: 1, max: 1 }, 'x').argv);
	}

	public function testALeasedCommandRunsOnItsGrantWithItsOwnEnvironment(): Void {
		TempDir.with(dir -> {
			final wfRun: String = Path.join([pluginRoot(dir), 'scripts/wf-run']);
			final command: Command = Command.of(['node', '-e', SHOW_LEASE]).at(dir.path).env('DEVKIT_PROBE', 'kept');
			final run: Result = Lease.take(Own(wfRun, 10), command, { min: 2, max: 6 }, 'probe').run();
			Assert.equals('kept|3', run.out, run.err);
		});
	}

	/** A lease asked ahead queues one priority step above the caller's own `WF_PRIORITY`, read as the pool reads it. */
	public function testAheadIsOneStepAboveTheCallersPriority(): Void {
		final own: Null<String> = Sys.getEnv('WF_PRIORITY');
		final read: Array<Int> = [];
		CliFixture.always(() -> Sys.putEnv('WF_PRIORITY', own ?? ''), () -> {
			for (value in ['5', '-100', '', 'high', '5x']) {
				Sys.putEnv('WF_PRIORITY', value);
				read.push(Lease.ahead());
			}
		});
		Assert.same([6, -99, 1, 1, 1], read);
		final argv: Array<String> = Lease.take(Own('/p/scripts/wf-run', 10), Command.of(['true']), { min: 1, max: 1, priority: 7 }, 'x')
			.argv;
		Assert.contains('--priority=7', argv);
	}

	/** A flexible lease with a time for every size of its range hands the pool its curve, one `K:SEC` pair per size, in order. */
	@:pin('control')
	@:killer('M-LEASE-EST-EMITTED')
	public function testAFlexibleLeaseWithACurveNamesEverySize(): Void {
		final seconds: Map<Int, Int> = [4 => 70, 2 => 120, 3 => 90];
		final argv: Array<String> = Lease.take(
			Own('/p/scripts/wf-run', 10), Command.of(['true']), { min: 2, max: 4, estSeconds: seconds }, 'suite'
		)
			.argv;
		Assert.same([
			'--wait-full=${Lease.WAIT_FULL_SECONDS}',
			'--est-by-threads=2:120,3:90,4:70',
			'--label'
		], argv.slice(4, 7));
	}

	/** A lease with no curve, a fixed one and one with a size missing or without a time carries no estimate: the pool's fallback stays. */
	@:pin('control')
	@:killer('M-LEASE-EST-ONLY-WITH-CURVE')
	@:killer('M-LEASE-EST-NONE-WITHOUT-CURVE')
	public function testALeaseWithoutAFullCurveNamesNone(): Void {
		final mode: LeaseMode = Own('/p/scripts/wf-run', 10);
		final command: Command = Command.of(['true']);
		final asks: Array<Ask> = [
			{ min: 2, max: 4 },
			{ min: 3, max: 3, estSeconds: [3 => 60] },
			{ min: 2, max: 4, estSeconds: [2 => 120, 4 => 70] },
			{ min: 2, max: 3, estSeconds: [2 => 120, 3 => 0] }
		];
		for (ask in asks) Assert.equals(-1, Lease.take(mode, command, ask, 'x').argv.join(' ').indexOf('--est-by-threads'));
	}

	@:pin('control')
	@:killer('M-LEASE-CORES-IGNORED')
	@:killer('M-LEASE-CORES-UNCAPPED')
	@:killer('M-LEASE-CORES-PRIORITY-DROPPED')
	public function testAnAskOfProcessesOnSeveralCpusLeasesTheCpus(): Void {
		final command: Command = Command.of(['node', 'bin/apq.js']);
		final mode: LeaseMode = Own('/p/scripts/wf-run', 10);
		final threadsOf: Ask -> String = ask -> {
			final argv: Array<String> = Lease.take(mode, command, ask, 'lint').argv;
			return argv[argv.indexOf('--threads') + 1];
		};
		Assert.equals('2', threadsOf({ min: 1, max: 1, cores: 2 }));
		Assert.equals('4-10', threadsOf({ min: 2, max: 6, cores: 2 }), 'a scaled ask never names more than the budget');
		Assert.equals('1', threadsOf({ min: 1, max: 1, cores: 0 }), 'fewer than one cpu is one');
		final curve: Array<String> = Lease.take(mode, command, {
			min: 1,
			max: 2,
			cores: 2,
			estSeconds: [1 => 60, 2 => 40]
		}, 'lint').argv;
		Assert.isFalse(curve.exists(word -> word.startsWith('--est-by-threads')), 'a curve by process count names no size of cpus');
		Assert.same(command.argv, Lease.take(Held(10), command, { min: 1, max: 1, cores: 2 }, 'x').argv);
		final ranked: Array<String> = Lease.take(mode, command, {
			min: 1,
			max: 1,
			cores: 2,
			priority: 3
		}, 'lint').argv;
		Assert.contains('--priority=3', ranked, 'a scaled ask keeps the priority it queues at');
	}

	@:pin('control')
	@:killer('M-LEASE-CORES-UNGUARDED')
	public function testACommandWithoutAGrantIsHandedNoProcessCount(): Void {
		TempDir.with(dir -> {
			final unleased: Result = Command.of([
				'env',
				'-u',
				'WF_THREADS',
				'sh',
				'-c',
				Lease.perProcess(2),
				'sh',
				'node',
				'-e',
				SHOW_LEASE
			])
				.at(dir.path)
				.env('DEVKIT_PROBE', 'kept')
				.run();
			Assert.equals('kept|undefined', unleased.out, unleased.err);
			final one: Result = Command.of(['sh', '-c', Lease.perProcess(2), 'sh', 'node', '-e', SHOW_LEASE])
				.at(dir.path)
				.env('DEVKIT_PROBE', 'kept')
				.env('WF_THREADS', '1')
				.run();
			Assert.equals('kept|1', one.out, 'a grant below the cpus of one process still runs one');
		});
	}

	@:pin('control')
	@:killer('M-LEASE-CORES-CPUS-TO-COMMAND')
	public function testACommandLeasedByTheCpuSeesItsProcesses(): Void {
		TempDir.with(dir -> {
			final wfRun: String = Path.join([pluginRoot(dir), 'scripts/wf-run']);
			final command: Command = Command.of(['node', '-e', SHOW_LEASE]).at(dir.path).env('DEVKIT_PROBE', 'kept');
			final twoCpus: Result = Lease.take(Own(wfRun, 10), command, { min: 1, max: 1, cores: 2 }, 'probe').run();
			Assert.equals('kept|1', twoCpus.out, twoCpus.err);
			final fourCpus: Result = Lease.take(Own(wfRun, 10), command, { min: 1, max: 1, cores: 4 }, 'probe').run();
			Assert.equals('kept|1', fourCpus.out, 'never fewer than one process');
			final oneCpu: Result = Lease.take(Own(wfRun, 10), command, { min: 1, max: 1, cores: 1 }, 'probe').run();
			Assert.equals('kept|3', oneCpu.out, oneCpu.err);
		});
	}

	/**
	 * A lease taker that runs each process on several cpus holds the cpus
	 * it leased, up to the pool's budget; one that takes none holds none.
	 */
	@:pin('control')
	@:killer('M-LEASE-THREADS-OF-CORES')
	public function testAnAskForSeveralCpusPerProcessHoldsTheCpus(): Void {
		final own: LeaseMode = Own('/p/scripts/wf-run', 10);
		Assert.equals(Lease.NODE_CORES, Lease.threadsOf(own, { min: 1, max: 1, cores: Lease.NODE_CORES }));
		Assert.equals(4, Lease.threadsOf(own, { min: 1, max: 4 }));
		Assert.equals(3, Lease.threadsOf(Own('/p/scripts/wf-run', 3), { min: 1, max: 2, cores: 2 }));
		Assert.isNull(Lease.threadsOf(Unpooled, { min: 1, max: 1 }));
		Assert.isNull(Lease.threadsOf(Held(4), { min: 1, max: 1 }));
	}

	/**
	 * Where memory is bounded an ask leases the threads whose part of it
	 * holds its processes, or the whole command, and none more elsewhere.
	 */
	@:pin('control')
	@:killer('M-LEASE-PROCESS-MEMORY-IGNORED')
	@:killer('M-LEASE-MEMORY-IGNORED')
	public function testAnAskLeasesTheThreadsThatHoldItsMemory(): Void {
		final own: LeaseMode = Own('/p/scripts/wf-run', 4);
		final threadsAt: (Int, Ask) -> Null<Int> = (mib, ask) -> DeclaredMemory.with(mib, Lease.threadsOf.bind(own, ask));
		final each: Ask = { min: 1, max: 1, processMemory: 5000 };
		final whole: Ask = { min: 1, max: 1, memory: 9000 };
		Assert.equals(2, threadsAt(15360, each));
		Assert.equals(3, threadsAt(15360, whole));
		Assert.equals(1, threadsAt(0, each));
		Assert.equals(1, threadsAt(0, whole));
		Assert.equals(3, threadsAt(15360, { min: 3, max: 3, memory: 9000 }), 'threads already asked count');
		final argv: Array<String> = DeclaredMemory.with(15360, () -> Lease.take(own, Command.of(['node']), whole, 'lint').argv);
		Assert.isFalse(argv.contains(Lease.perProcess(3)), 'a command that holds the memory as a whole is told all its threads');
		final fits: Ask = {
			min: 1,
			max: 2,
			memory: 3000,
			estSeconds: [1 => 60, 2 => 40]
		};
		final curve: Array<String> = DeclaredMemory.with(15360, () -> Lease.take(own, Command.of(['node']), fits, 'lint').argv);
		Assert.contains('--est-by-threads=1:60,2:40', curve, 'an ask its memory does not raise keeps its curve');
	}

	/** A process that asks for a lease of its own reaches the pool its environment names although its caller holds a lease. */
	@:pin('control')
	@:killer('M-LEASE-OWN-MISSES-THE-POOL')
	public function testALeaseOfItsOwnIsAskedUnderACallersLease(): Void {
		TempDir.with(dir -> {
			final root: String = pluginRoot(dir);
			sys.io.File.saveContent(Path.join([root, 'scripts/wf-run']), '#!/bin/sh\necho "pool /p: budget 8, held 0"\n');
			CliFixture.withEnvironment(['WF_PLUGIN_ROOT' => root, 'WF_THREADS' => '3'], () -> {
				Assert.isTrue(Lease.pooled().match(Own(_, 8)));
				Assert.isTrue(Lease.ofEnvironment().match(Held(3)));
			});
		});
	}

	/** A workflow plugin root in `dir` whose `scripts/wf-run` is the fake one. */
	private static function pluginRoot(dir: TempDir): String {
		final root: String = dir.file('plugin');
		FileSystem.createDirectory(Path.join([root, 'scripts']));
		final wfRun: String = Path.join([root, 'scripts/wf-run']);
		sys.io.File.saveContent(wfRun, FAKE_WF_RUN);
		js.Syntax.code("require('fs').chmodSync({0}, 0o755)", wfRun);
		return root;
	}

}
