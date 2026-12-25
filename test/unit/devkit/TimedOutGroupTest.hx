package unit.devkit;

import devkit.Command;
import devkit.Result;
import unit.check.ProcessProbe;

/**
 * A command cut at its timeout ends its whole process tree. The leader of the group (a meter) dies of the signal at once, while
 * a lease wrapper behind it still has to pass the signal on to the group it runs the command in, which nothing else can reach.
 */
@:nullSafety(Strict) final class TimedOutGroupTest extends Test {

	/** Milliseconds a command is given from its grant. */
	private static inline final LIMIT_MS: Int = 2000;

	/** Runs its arguments as a lease wrapper does, in a group of their own, and passes a SIGTERM on to it late. */
	private static final LATE_WRAPPER: String = 'const cp = require("child_process"); let c = null;'
		+ 'process.on("SIGTERM", () => setTimeout(() => process.kill(-c.pid, "SIGTERM"), 700));c = cp.spawn(process.argv[1], '
		+ 'process.argv.slice(2), { detached: true, stdio: "inherit" });c.on("exit", () => process.exit(143));';

	@:pin('control')
	@:killer('M-DRIVER-REAPS-BEFORE-ITS-GRACE')
	public function testACutCommandBehindALeaseWrapperEndsWithIt(): Void {
		// the shell is the leader that dies at once and leaves the wrapper to its group
		final leader: Array<String> = ['sh', '-c', '"$$@" & wait', 'sh', js.Node.process.execPath, '-e', LATE_WRAPPER];
		final run: Result = Command.of(['sh', '-c', 'echo $$$$; exec sleep 60'])
			.timeout(LIMIT_MS)
			.leasedUnder(leader)
			.run();
		Assert.isNull(run.status);
		Assert.stringContains('timed out after $LIMIT_MS ms', run.failure);
		Assert.equals('', run.err, 'a wrapper that ended by itself is no orphan');
		assertGone(run);
	}

	@:pin('control')
	@:killer('M-DRIVER-GRACE-END-UNNAMED')
	public function testWhatIgnoresTheSignalIsNamedAndKilledAfterTheGrace(): Void {
		final script: String = '(trap "" TERM; exec sleep 60) >/dev/null 2>&1 & echo $$!; wait';
		final run: Result = Command.of(['sh', '-c', script]).timeout(LIMIT_MS).run();
		Assert.isNull(run.status);
		Assert.stringContains('orphan left running: ${pidOf(run)} ', run.err);
		assertGone(run);
	}

	/** The process whose pid `run` printed ends, and none is left behind by a red run. */
	private static function assertGone(run: Result): Void {
		final pid: Int = pidOf(run);
		Assert.isTrue(pid > 0, 'the command never printed its pid');
		final left: Array<Int> = ProcessProbe.awaitGone([pid], LIMIT_MS);
		ProcessProbe.killAll(left);
		Assert.same([], left, 'the command still runs');
	}

	private static function pidOf(run: Result): Int {
		return Std.parseInt(run.out) ?? 0;
	}

}
