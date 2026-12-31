package unit.dev;

import dev.BaseBranch.BaseGot;
import dev.BaseLint;
import dev.BaseSuite;
import dev.GateLint;
import dev.GateMemory;
import dev.GateTree;
import dev.LintHeap;
import dev.MutationCheck;
import dev.SliceGate;
import devkit.Command;
import devkit.Lease;
import devkit.MachineMemory;
import devkit.Result;
import devkit.Summary.Outcome;
import sys.FileSystem;
import sys.io.File;
import unit.devkit.DeclaredMemory;

/** A slice gate on a machine whose memory its lints outgrow: what runs at once, and what a row whose lint the kernel killed says. */
@:nullSafety(Strict) @:access(dev.GateLint) final class GateMemoryTest extends Test {

	/** The machine of a cloud session, in MiB. */
	private static inline final CLOUD_MIB: Int = 15 * 1024;

	/** The threads of a cloud session's pool. */
	private static inline final CLOUD_BUDGET: Int = 4;

	/** An engine the kernel kills while a process it started still runs. */
	private static final KILLED: String = 'sleep 30 > /dev/null 2>&1 &\nkill -9 $$$$\n';

	/** A lint killed by the kernel says so in its row, which names no process it left behind. */
	@:pin('control')
	@:killer('M-RESULT-KILLED-UNSEEN')
	public function testALintTheKernelKilledSaysSoInItsRow(): Void {
		TempDir.with(dir -> {
			final outcome: Outcome = new GateLint(LintStandIn.gate(dir, KILLED)).lintPair(['src'], null, [], null, null);
			switch outcome {
				case NotRun(why):
					Assert.isTrue(why.indexOf('was killed by SIGKILL') >= 0, why);
					Assert.equals(-1, why.indexOf('orphan'), why);
				case _: Assert.fail('a killed lint ended as $outcome');
			}
		});
	}

	/** The two lints of the row run one after the other on a machine that cannot hold both, and at once where nothing bounds them. */
	@:pin('control')
	@:killer('M-GATE-LINT-PAIR-ALWAYS-AT-ONCE')
	public function testTheLintsOfARowRunInTurnWhenTheMachineCannotHoldBoth(): Void {
		Assert.equals('start end start end', DeclaredMemory.with(CLOUD_MIB, lintOrder));
		Assert.equals('start start end end', DeclaredMemory.with(0, lintOrder));
	}

	/** A machine too small for one lint gets a row that says so, and no lint is started on it. */
	@:pin('control')
	@:killer('M-GATE-LINT-REFUSAL-DROPPED')
	public function testAMachineThatCannotHoldALintStartsNone(): Void {
		TempDir.with(dir -> {
			final started: String = dir.file('started');
			final gate: GateTree = LintStandIn.gate(dir, 'echo x > "$started"\necho "[]"\n');
			switch DeclaredMemory.with(4 * 1024, () -> new GateLint(gate).lintPair(['src'], null, [], null, null)) {
				case NotRun(why):
					Assert.isTrue(why.indexOf('needs ${LintHeap.MEMORY_MIB} MiB of memory') >= 0, why);
				case other:
					Assert.fail('a lint the machine cannot hold ended as $other');
			}
			Assert.isFalse(FileSystem.exists(started));
		});
	}

	/** A base lint the kernel killed says so, not that it printed no report. */
	@:pin('control')
	@:killer('M-BASE-LINT-KILLED-UNNAMED')
	public function testABaseLintTheKernelKilledSaysSo(): Void {
		TempDir.with(dir -> {
			final killed: Result = Command.of(['sh', '-c', KILLED]).run();
			final why: Null<String> = BaseLint.keep(killed, 'stamp', dir.file('lint-base.json'), dir.file('cache'));
			Assert.isTrue(why != null && why.indexOf('killed by SIGKILL') >= 0, '$why');
		});
	}

	/** Where memory is bounded a lint's engine gets a smaller old space and its oracle fewer compiles at once. */
	@:pin('control')
	@:killer('M-LINT-HEAP-COMPILES-UNBOUNDED')
	@:killer('M-LINT-HEAP-OLD-SPACE-UNBOUNDED')
	public function testALintIsHeldToItsMemoryWhereItIsBounded(): Void {
		Assert.equals('--max-semi-space-size=64 --max-old-space-size=12288|unset', spawned(0, ''));
		Assert.equals('--max-semi-space-size=64 --max-old-space-size=6144|2', spawned(CLOUD_MIB, ''));
		Assert.equals('--max-semi-space-size=64 --max-old-space-size=6144|1', spawned(CLOUD_MIB, '1'), 'a count the caller names stands');
	}

	/** On a cloud machine each branch leases the threads whose part of the memory holds it, and elsewhere the threads it uses. */
	@:pin('control')
	@:killer('M-GATE-MEMORY-UNDECLARED')
	public function testTheBranchesOfACloudGateLeaseTheThreadsThatHoldThem(): Void {
		final asked: Array<String> -> Array<String> = rows ->
			[ for (mib in [CLOUD_MIB, 0]) DeclaredMemory.with(mib, threadsOf.bind(rows)) ];
		Assert.same(['2', '2'], asked(['suite', 'corpus']));
		Assert.same(['2', '2'], asked([SliceGate.AUTO_ROW]));
		Assert.same(['3', '3'], asked(['lint']));
		Assert.same(['3', '1'], asked([BaseLint.ROW]));
		Assert.same(['1', '1'], asked(['jvm']));
		final each: Int = Std.int((CLOUD_MIB - MachineMemory.RESERVE_MIB) / CLOUD_BUDGET);
		for (row in ['lint', BaseLint.ROW, 'suite', BaseSuite.ROW]) {
			final holds: Int = DeclaredMemory.with(CLOUD_MIB, () -> GateMemory.of([row])) ?? 0;
			final threads: Int = Std.parseInt(DeclaredMemory.with(CLOUD_MIB, () -> threadsOf([row]))) ?? 0;
			Assert.isTrue(holds > 0 && threads * each >= holds, '$row holds $holds MiB on $threads thread(s) of $each MiB');
		}
	}

	/** A kill job of the arms phase leases two threads on a cloud machine: it holds more than one thread's part of the memory. */
	@:pin('control')
	@:killer('M-GATE-ARMS-MEMORY-DROPPED')
	public function testTheArmsPhaseLeasesTheMemoryOfItsJobs(): Void {
		final asked: Int -> String = mib ->
			threadsIn(DeclaredMemory.with(mib, () -> SliceGate.armsCommand(pool(), Command.of(['node']), 'arms', 2)));
		Assert.equals('1-2', asked(0));
		Assert.equals('2-4', asked(CLOUD_MIB));
	}

	/** A lint of the infra4 row leases the threads that hold it, as the lint row does. */
	@:pin('control')
	@:killer('M-GATE-INFRA4-LINT-MEMORY-DROPPED')
	public function testAnInfraLintLeasesTheMemoryItHolds(): Void {
		TempDir.with(dir -> {
			final lint: GateLint = new GateLint(LintStandIn.gate(dir, 'echo "[]"\n'), true, pool());
			final asked: Int -> String = mib -> threadsIn(DeclaredMemory.with(mib, () -> lint.infraLint(Command.of(['node']), 'tree')));
			Assert.equals('3', asked(CLOUD_MIB));
			Assert.equals('1', asked(0));
		});
	}

	/** A base lint larger than the machine is not started, and the row that waits for its report gets that reason. */
	@:pin('control')
	@:killer('M-GATE-LINT-REFUSAL-DROPPED')
	public function testAMachineThatCannotHoldTheBaseLintSaysSo(): Void {
		TempDir.with(dir -> {
			final gate: GateTree = LintStandIn.gate(dir, 'echo "[]"\n');
			switch DeclaredMemory.with(4 * 1024, BaseLint.read.bind(gate)) {
				case NotGot(why): Assert.isTrue(why.indexOf('needs ${LintHeap.MEMORY_MIB} MiB of memory') >= 0, why);
				case Got(report): Assert.fail('a base lint the machine cannot hold left $report');
			}
		});
	}

	/** A lint that failed by itself still quotes what it printed. */
	@:pin('guard')
	public function testALintThatFailedByItselfQuotesWhatItPrinted(): Void {
		TempDir.with(dir -> {
			final gate: GateTree = LintStandIn.gate(dir, 'echo "error: no such rule"\nexit 2\n');
			switch new GateLint(gate).lintPair(['src'], null, [], null, null) {
				case NotRun(why): Assert.isTrue(why.indexOf('error: no such rule') >= 0, why);
				case other: Assert.fail('a failed lint ended as $other');
			}
		});
	}

	/** The lint row declares both of its lints on a machine that holds both, and one where they run in turn. */
	@:pin('control')
	@:killer('M-GATE-LINT-PAIR-ALWAYS-AT-ONCE')
	public function testTheLintRowDeclaresWhatItRunsAtOnce(): Void {
		Assert.equals(2 * LintHeap.MEMORY_MIB, DeclaredMemory.with(32 * 1024, GateLint.rowMemory));
		Assert.equals(LintHeap.MEMORY_MIB, DeclaredMemory.with(CLOUD_MIB, GateLint.rowMemory));
	}

	/**
	 * On a workstation's pool the generated mutants run on more slots than
	 * the suite has shards, and no more than their part of the budget.
	 */
	@:pin('control')
	@:killer('M-GATE-KNEE-SHARED')
	public function testTheMutationRowLeasesUpToItsOwnKnee(): Void {
		final asked: (Int, String) -> String = (budget, row) ->
			DeclaredMemory.with(0, threadsOf.bind([row], Own('/p/scripts/wf-run', budget)));
		Assert.equals('2-${MutationCheck.SLOT_KNEE}', asked(64, SliceGate.AUTO_ROW));
		Assert.equals('2-4', asked(64, 'suite'));
		Assert.isTrue(MutationCheck.SLOT_KNEE > Lease.FAN_OUT_KNEE);
	}

	/** The order in which the lints of a pair started and ended. */
	private static function lintOrder(): String {
		var order: String = '';
		TempDir.with(dir -> {
			final log: String = dir.file('order');
			final stub: String = 'echo start >> "$log"\nsleep 1\necho end >> "$log"\necho "[]"\n';
			final gate: GateTree = LintStandIn.gate(dir, stub);
			final checkout: String = dir.file('base');
			FileSystem.createDirectory(checkout);
			final outcome: Outcome = new GateLint(gate).lintPair(['src'], checkout, ['src'], null, null);
			Assert.isTrue(outcome.match(Passed), 'the pair ended as $outcome');
			order = File.getContent(log).split('\n').filter(line -> line != '').join(' ');
		});
		return order;
	}

	/** The `--threads` value the leased `command` asks for. */
	private static function threadsIn(command: Command): String {
		return command.argv[command.argv.indexOf('--threads') + 1];
	}

	/** The threads the gate's branch running `rows` asks the pool of `mode` for, the cloud's by default. */
	private static function threadsOf(rows: Array<String>, ?mode: LeaseMode): String {
		final facts: GateDemand = {
			recording: false,
			infra: 0,
			touchedHx: true,
			jvmMoved: true,
			kitsMoved: false,
			typerMoved: false,
			ruleInfra: null
		};
		final demand: Array<String> -> Null<Int> = SliceGate.demandOf.bind(facts);
		return threadsIn(GateMemory.leased(mode ?? pool(), SliceGate.GATE_BRANCHES, demand, r -> Command.of(['node', r[0]]), 'gate')(rows));
	}

	/** The pool of a cloud session. */
	private static function pool(): LeaseMode {
		return Own('/p/scripts/wf-run', CLOUD_BUDGET);
	}

	/** `LintHeap.spawn`'s node flags and compile bound on a machine of `mib` MiB whose environment names `compiles`. */
	private static function spawned(mib: Int, compiles: String): String {
		final name: String = 'APQ_ORACLE_PARALLEL';
		final show: Command = Command.of(['sh', '-c', 'printf "%s|%s" "$$APQ_NODE_FLAGS" "$${$name:-unset}"']);
		final before: Null<String> = Sys.getEnv(name);
		Sys.putEnv(name, compiles);
		final out: String = DeclaredMemory.with(mib, () -> LintHeap.spawn(show).run().out);
		Sys.putEnv(name, before);
		return out;
	}

}
