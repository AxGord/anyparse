package unit.devkit;

import dev.TestTranscript;
import devkit.Command;
import devkit.MachineMemory;
import devkit.Result;

/** `devkit.MachineMemory`: which machine bounds the processes of a tool, and the threads that hold a process of a size. */
@:nullSafety(Strict) final class MachineMemoryTest extends Test {

	private static inline final CLOUD_MIB: Int = 15 * 1024;

	@:pin('control')
	@:killer('M-MEMORY-BOUND-ANYWHERE')
	@:killer('M-MEMORY-RESERVE-DROPPED')
	public function testOnlyASystemThatKillsOrADeclarationBoundsTheMemory(): Void {
		final bounded: Int = CLOUD_MIB - MachineMemory.RESERVE_MIB;
		Assert.equals(bounded, MachineMemory.boundOf(null, 'Linux', CLOUD_MIB));
		Assert.isNull(MachineMemory.boundOf(null, 'Mac', CLOUD_MIB));
		Assert.equals(bounded, MachineMemory.boundOf('$CLOUD_MIB', 'Mac', 0), 'a declared size bounds any system');
		Assert.isNull(MachineMemory.boundOf('0', 'Linux', CLOUD_MIB), 'a declared 0 lifts the bound');
	}

	@:pin('control')
	@:killer('M-MEMORY-THREADS-ROUNDED-DOWN')
	@:killer('M-MEMORY-THREADS-UNCAPPED')
	public function testAProcessTakesTheThreadsWhosePartOfTheMemoryHoldsIt(): Void {
		Assert.equals(1, MachineMemory.threadsOf(3000, 4, 12000));
		Assert.equals(2, MachineMemory.threadsOf(3001, 4, 12000));
		Assert.equals(4, MachineMemory.threadsOf(90000, 4, 12000), 'never more than the pool has');
		Assert.equals(1, MachineMemory.threadsOf(90000, 4, null), 'nothing bounds it');
		Assert.equals(1, MachineMemory.threadsOf(null, 4, 12000), 'it names no size');
	}

	/** A run the driver ended itself says why, so only one ended by a signal the driver did not send counts as killed. */
	@:pin('control')
	@:killer('M-RESULT-KILLED-UNSEEN')
	public function testOnlyARunEndedByASignalNotOurOwnIsKilled(): Void {
		Assert.isTrue(ended(null, '').killed);
		for (signal in [9, 11, 15]) Assert.isTrue(ended(128 + signal, '').killed, 'a shell passes on the status of its killed child');
		Assert.isFalse(ended(null, 'node timed out after 5 ms').killed);
		Assert.isFalse(ended(1, '').killed);
		Assert.isFalse(ended(0, '').killed);
	}

	/** A run names the signal that ended it: its own, or the one whose status a shell passed on. */
	@:pin('control')
	@:killer('M-RESULT-SHELL-SIGNAL-UNNAMED')
	public function testAKilledRunNamesItsSignal(): Void {
		final named: Map<Int, String> = [
			129 => 'SIGHUP',
			130 => 'SIGINT',
			134 => 'SIGABRT',
			137 => 'SIGKILL',
			139 => 'SIGSEGV',
			143 => 'SIGTERM'
		];
		for (status => signal in named) Assert.equals(signal, ended(status, '').signal);
		Assert.isNull(ended(null, '').signal, 'a run that cannot say which');
		Assert.isNull(ended(1, '').signal);
	}

	/** A machine holds what fills its bound exactly, and a process a MiB larger is refused with both sizes. */
	@:pin('control')
	@:killer('M-MEMORY-RESERVE-DROPPED')
	public function testAProcessLargerThanTheBoundIsRefused(): Void {
		final most: Int = CLOUD_MIB - MachineMemory.RESERVE_MIB;
		Assert.isNull(DeclaredMemory.with(CLOUD_MIB, MachineMemory.refusal.bind(most)));
		final why: Null<String> = DeclaredMemory.with(CLOUD_MIB, () -> MachineMemory.refusal(most + 1));
		Assert.equals('needs ${most + 1} MiB of memory, and this machine has $most MiB to give', why);
	}

	/**
	 * A row that says a process was killed names the signal, and the memory only for a SIGKILL on a machine that kills for it.
	 */
	@:pin('control')
	@:killer('M-MEMORY-BLAMED-FOR-ANY-KILL')
	public function testAKilledProcessNamesTheMachinesMemory(): Void {
		final reported: Int = Std.int(js.node.Os.totalmem() / (1024 * 1024));
		final said: (Int, Null<String>) -> String = (mib, signal) -> DeclaredMemory.with(mib, MachineMemory.killed.bind(signal));
		Assert.equals('killed by SIGKILL, probably out of memory (this machine has $reported MiB)', said(CLOUD_MIB, 'SIGKILL'));
		Assert.equals('killed by SIGKILL', said(0, 'SIGKILL'), 'no kernel kills for memory here');
		Assert.equals('killed by SIGSEGV', said(CLOUD_MIB, 'SIGSEGV'), 'a crash is no lack of memory');
		Assert.equals('killed by a signal', said(CLOUD_MIB, null));
	}

	public function testATestThatDeclaresNothingSeesNoBound(): Void {
		Assert.isNull(MachineMemory.bound());
	}

	/** The suite answers the same on every host: a runner whose caller declares a small machine still shows its tests no bound. */
	@:pin('control')
	@:killer('M-RUNNER-MEMORY-UNDECLARED')
	public function testARunOnASmallMachineShowsItsTestsNoBound(): Void {
		final ran: Result = Command.of([js.Node.process.execPath, js.Node.__filename])
			.env('APQ_TEST', 'test:unit.devkit.MachineMemoryTest.testATestThatDeclaresNothing')
			.env(MachineMemory.VAR, '7168')
			.run();
		Assert.equals(0, ran.status, ran.out + ran.err);
		Assert.equals(1, TestTranscript.parseTestSummary(ran.out).tests);
	}

	/** A run that ended with `status` and `failure`. */
	private static function ended(status: Null<Int>, failure: String): Result {
		return new Result('node', {
			status: status,
			out: '',
			err: 'orphan left running: 7 haxe',
			failure: failure,
			overflowed: false
		});
	}

}
