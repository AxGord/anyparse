package unit.proc;

import anyparse.proc.PendingRuns;
import anyparse.proc.Sleep;
import unit.check.ProcessProbe;

using StringTools;

/**
 * `PendingRuns`: a batch started with `ProcessSpawn.startAll` runs while the caller goes on, and `cancel` ends it.
 *
 * A fixture waits for what a job leaves (its pid, its answer, its end) and not for a length of time; one that waits for a
 * bound to pass says why.
 */
@:nullSafety(Strict) final class PendingRunsTest extends Test {

	/** Milliseconds between two looks for what a job or its driver leaves. */
	private static inline final POLL_MS: Int = 50;

	/** Megabytes a job may print — far more than an `echo` needs. */
	private static inline final BUFFER: Int = 1024 * 1024;

	/** Seconds a job is given to start and write its pid: bounds a hang, the wait ends once the pid is there. */
	private static inline final START_S: Float = 90;

	/**
	 * Milliseconds without a heartbeat the wedged driver of a test is granted:
	 * several beats, so a live driver is never taken for a stopped one.
	 */
	private static inline final SILENCE_MS: Int = 2000;

	/** Milliseconds without a heartbeat a driver is granted when its caller names none. */
	private static inline final DEFAULT_SILENCE_MS: Int = 10000;

	/** Seconds the tethered job sleeps: past any stall of the fixture, so only the tether or the cleanup ends it. */
	private static inline final TETHERED_S: Int = 600;

	/**
	 * The batch runs while the caller only looks on, so the answer is there when asked for, with the job's output, and the job
	 * ran once. The job lasts the second the answer is given, so one that ran again to answer is late as well.
	 */
	@:pin('control')
	@:killer('M-PENDING-RUNS-IN-FOREGROUND')
	public function testABatchRunsWhileTheCallerWorks(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('pendingruns', []);
		final pending: PendingRuns = ProcessSpawn.startAll(
			[{ args: [], cwd: dir, shell: 'echo run >> ran && sleep 1 && echo done' }], BUFFER, 1
		);
		final until: Float = Sys.time() + START_S;
		while (pending.running() && Sys.time() < until) Sleep.pause(POLL_MS);
		final asked: Float = Sys.time();
		final runs: Array<ProcessRun> = pending.await();
		Assert.isTrue(Sys.time() - asked < 1, 'the answer was ready: the job ran while the caller slept');
		Assert.equals(0, runs[0].status);
		Assert.equals('done', StringTools.trim(runs[0].out));
		Assert.equals('run\n', sys.io.File.getContent('$dir/ran'), 'the job ran once');
		Assert.same(runs, pending.await(), 'asked again, the same answer');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	/**
	 * The batch talks to its driver inside a directory of its own, readable by this user alone, and the jobs file is gone
	 * as soon as the driver read it — a run killed mid-batch leaves no job list behind — and the directory with the answer.
	 */
	@:pin('control')
	@:killer('M-PENDING-JOBS-FILE-KEPT')
	public function testTheBatchFilesArePrivateAndShortLived(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('pendingfiles', []);
		final before: Array<String> = pendingDirs();
		final pending: PendingRuns = ProcessSpawn.startAll([{ args: [], cwd: dir, shell: 'echo $$$$ > job.pid' }], BUFFER, 1);
		Assert.notNull(awaitPid('$dir/job.pid'), 'the job started, so the driver has read the jobs');
		final made: Array<String> = [ for (d in pendingDirs()) if (!before.contains(d)) d ];
		Assert.equals(1, made.length, 'one directory for the batch');
		final own: String = haxe.io.Path.join([anyparse.core.TempScratch.root(), made[0] ?? '']);
		final mode: Int = js.node.Fs.statSync(own).mode & 511;
		Assert.equals(448, mode, 'owner-only permissions');
		Assert.isFalse(sys.FileSystem.exists('$own/jobs.json'), 'the driver deleted the jobs once read');
		pending.await();
		Assert.isFalse(sys.FileSystem.exists(own), 'and the directory is gone with the answer');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	/**
	 * A cancelled batch ends the job it started: the job's last step never runs, and the answer is a cancellation. The job is
	 * gone before the look at its last step, so nothing is left that could still take it.
	 */
	@:pin('control')
	@:killer('M-PENDING-CANCEL-LEAVES-JOBS')
	public function testACancelledBatchEndsItsJobs(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('pendingcancel', []);
		final pending: PendingRuns = ProcessSpawn.startAll(
			[{ args: [], cwd: dir, shell: 'echo $$$$ > job.pid && sleep 5 && touch marker' }], BUFFER, 1
		);
		final job: Null<Int> = awaitPid('$dir/job.pid');
		Assert.notNull(job, 'the job started');
		pending.cancel();
		if (job != null) Assert.same([], ProcessProbe.awaitGone([job]), 'the job ended');
		Assert.isFalse(sys.FileSystem.exists('$dir/marker'), 'the job was ended before its last step');
		Assert.isTrue(pending.await()[0].cancelled == true, 'and the batch answers it as cancelled');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	/**
	 * A TETHERED job dies with the driver that started it, however the driver went: a SIGKILL of the driver alone is what
	 * a SIGKILL of the process group `apq` and its driver share does to the driver, and leaves it no handler to run. The
	 * job's own process group is not the driver's, so nothing but the tether can end it.
	 */
	@:pin('control')
	@:killer('M-TETHER-IGNORES-EOF')
	@:access(anyparse.proc.PendingRuns)
	public function testATetheredJobDiesWithItsDriver(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('pendingtether', []);
		final pending: PendingRuns = ProcessSpawn.startAll([{
			args: [],
			cwd: dir,
			shell: 'echo $$$$ > job.pid && exec sleep $TETHERED_S',
			tethered: true
		}], BUFFER, 1);
		final job: Null<Int> = awaitPid('$dir/job.pid');
		final driver: Null<Int> = pending._pid;
		Assert.notNull(job, 'the job started');
		Assert.notNull(driver, 'the batch has a driver');
		if (job != null && driver != null) {
			Assert.isTrue(ProcessProbe.alive(job), 'the job runs while its driver does');
			Assert.equals(0, ProcessProbe.outlivingKilledDriver(driver, [job]).length, 'the job outlived its driver');
		}
		pending.cancel();
		CliFixture.removeDir(dir);
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	/**
	 * A background driver that stops doing its work is killed once its bound is spent, and `await` answers every job as
	 * one that produced no verdict instead of polling a stopped process forever. Run in a child process
	 * (`testkit.TestChild.wedge`), so a bound that fails fails this test instead of hanging the suite. The bound is real time:
	 * it has to outlast the driver's start, or the driver is killed before it is stopped.
	 */
	@:pin('control')
	@:killer('M-PENDING-UNBOUNDED')
	public function testAWedgedBackgroundDriverIsKilledAtItsBound(): Void {
		#if nodejs
		if (js.Node.process.platform == 'win32') {
			Assert.pass('no SIGSTOP on Windows');
			return;
		}
		final dir: String = CliFixture.writeDir('pendingwedge', []);
		final runs: Null<Array<ProcessRun>> = testkit.TestChild.wedge('bounded-pending', dir, 1500);
		Assert.notNull(runs, 'await answered while the driver was stopped');
		if (runs != null) {
			Assert.isNull(runs[0].status, 'no verdict');
			Assert.isTrue(runs[0].failure.indexOf('did not answer within 1500 ms') >= 0, 'and the failure says why: ${runs[0].failure}');
		}
		CliFixture.removeDir(dir);
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	@:pin('control')
	@:killer('M-PENDING-IGNORE-HEARTBEAT')
	public function testAWedgedDriverIsKilledInAMixedIdleOnlyBatch(): Void {
		#if nodejs
		if (js.Node.process.platform == 'win32') {
			Assert.pass('no SIGSTOP on Windows');
			return;
		}
		for (role in ['bounded-run', 'bounded-pending']) {
			final dir: String = CliFixture.writeDir('idlewedge', []);
			final runs: Null<Array<ProcessRun>> = testkit.TestChild.wedge(role, dir, 0, SILENCE_MS);
			Assert.notNull(runs, '$role killed the stopped driver and answered');
			Assert.equals(0, pendingDirs(dir).length, 'the driver batch directory is removed');
			if (runs != null) {
				Assert.equals(2, runs.length);
				for (run in runs) {
					Assert.isNull(run.status);
					Assert.stringContains('the process driver stopped sending heartbeats', run.failure);
				}
			}
			CliFixture.removeDir(dir);
		}
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	/**
	 * With no silence named a driver counts as stopped past the default one and not before it. The heartbeat is dated back by hand
	 * once the driver is gone, so the test waits for neither.
	 */
	@:pin('control')
	@:killer('M-PENDING-DEFAULT-SILENCE-LONG')
	@:access(anyparse.proc.PendingRuns)
	public function testADriverIsGrantedTheDefaultSilenceWhenNoneIsNamed(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('pendingsilence', []);
		final pending: PendingRuns = ProcessSpawn.startAll([{
			args: [],
			cwd: dir,
			shell: 'echo $$$$ > job.pid && exec sleep $TETHERED_S',
			timeout: ProcessSpawn.IDLE_ONLY,
			tethered: true
		}], BUFFER, 1);
		Assert.notNull(awaitPid('$dir/job.pid'), 'the job started');
		final driver: Null<Int> = pending._pid;
		Assert.notNull(driver, 'the batch has a driver');
		if (driver != null) Assert.same([], ProcessProbe.outlivingKilledDriver(driver, [driver]), 'the driver beats no more');
		function silentFor(ms: Int): Bool {
			final beat: Date = Date.fromTime(Date.now().getTime() - ms);
			js.node.Fs.utimesSync(pending._heartbeat, beat, beat);
			return pending.driverStalled();
		}
		Assert.isFalse(silentFor(Std.int(DEFAULT_SILENCE_MS / 2)), 'half the default is no silence');
		Assert.isTrue(silentFor(DEFAULT_SILENCE_MS + 1000), 'past the default it is');
		pending.cancel();
		CliFixture.removeDir(dir);
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	@:pin('control')
	@:killer('M-PENDING-FAIL-ORDINARY-LAUNCH')
	public function testOnlyAnOrdinaryBatchCanFallBackAfterLaunchFailure(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('failedpending', []);
		final roots: Array<String> = ['TMPDIR', 'TMP', 'TEMP'];
		final previous: Map<String, Null<String>> = [ for (name in roots) name => Sys.getEnv(name) ];
		final restore: () -> Void = () -> for (name => value in previous) Sys.putEnv(name, value);
		CliFixture.always(() -> {
			restore();
			CliFixture.removeDir(dir);
		}, () -> {
			for (name in roots) Sys.putEnv(name, '$dir/missing');
			final ordinary: PendingRuns = ProcessSpawn.startAll([{ args: [], shell: 'echo ordinary' }], BUFFER, 1);
			final automatic: PendingRuns = ProcessSpawn.startAll([{
				args: [],
				shell: 'echo automatic',
				timeout: ProcessSpawn.IDLE_ONLY,
				idle: 1000
			}], BUFFER, 1);
			restore();
			final fallback: ProcessRun = ordinary.await()[0];
			Assert.equals(0, fallback.status);
			Assert.equals('ordinary', fallback.out.trim());
			final refused: ProcessRun = automatic.await()[0];
			Assert.isNull(refused.status);
			Assert.stringContains('the supervised process driver could not start', refused.failure);
		});
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	@:pin('control')
	@:killer('M-PENDING-IGNORE-DRIVER-EXIT')
	public function testADriverThatDiesWithoutAnAnswerEndsTheBatch(): Void {
		#if nodejs
		if (js.Node.process.platform == 'win32') {
			Assert.pass('no SIGKILL on Windows');
			return;
		}
		final pending: PendingRuns = ProcessSpawn.startAll([{ args: [], shell: 'kill -KILL $$PPID' }], BUFFER, 1, 10000);
		final run: ProcessRun = pending.await()[0];
		Assert.isNull(run.status);
		Assert.stringContains('the background process driver ended without an answer', run.failure);
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	@:pin('control')
	@:killer('M-PENDING-ORDINARY-REQUIRES-HEARTBEAT')
	public function testAnOrdinaryBatchCanRunBeyondTheHeartbeatWindow(): Void {
		#if nodejs
		final pending: PendingRuns = ProcessSpawn.startAll([{
			cmd: 'node',
			args: ['-e', 'setTimeout(() => console.log("ordinary"), 1500)'],
			timeout: 20000
		}], BUFFER, 1, null, 500);
		final run: ProcessRun = pending.await()[0];
		Assert.equals(0, run.status, run.failure);
		Assert.equals('ordinary', run.out.trim());
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	/** A batch runs until its answer is there or its driver is gone, a driver that died and was never reaped included. */
	@:pin('control')
	@:killer('M-PENDING-DEAD-DRIVER-READS-RUNNING')
	@:access(anyparse.proc.PendingRuns)
	public function testABatchRunsUntilItsAnswerOrTheEndOfItsDriver(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('pendingrunning', []);
		final pending: PendingRuns = ProcessSpawn.startAll([{
			args: [],
			cwd: dir,
			shell: 'echo $$$$ > job.pid && exec sleep $TETHERED_S',
			tethered: true
		}], BUFFER, 1);
		Assert.notNull(awaitPid('$dir/job.pid'), 'the job started');
		Assert.isTrue(pending.running(), 'the driver works on the job');
		sys.io.File.saveContent(pending._result, '');
		Assert.isFalse(pending.running(), 'the answer is there, though its driver has not exited yet');
		sys.FileSystem.deleteFile(pending._result);
		final driver: Null<Int> = pending._pid;
		if (driver != null) {
			ProcessProbe.killAll([driver]);
			Assert.same([], ProcessProbe.awaitGone([driver]));
		}
		Assert.isFalse(pending.running(), 'the driver died');
		pending.cancel();
		CliFixture.removeDir(dir);
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	/** A cancelled batch runs no more from that moment, though its driver still grants a job that ignores the signal its grace. */
	@:access(anyparse.proc.PendingRuns)
	public function testACancelledBatchIsNotRunningWhileItsDriverWindsDown(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('pendingwinddown', []);
		final pending: PendingRuns = ProcessSpawn.startAll(
			[{ args: [], cwd: dir, shell: "trap '' TERM; echo $$ > job.pid; exec sleep 30" }], BUFFER, 1
		);
		final job: Null<Int> = awaitPid('$dir/job.pid');
		Assert.notNull(job, 'the job started');
		final driver: Int = pending._pid ?? 0;
		pending.cancel();
		Assert.isTrue(ProcessProbe.alive(driver), 'the driver waits the grace out');
		Assert.isFalse(pending.running());
		// the driver ends with the job, so the rest of the grace need not pass
		if (job != null) ProcessProbe.killAll([job]);
		Assert.same([], ProcessProbe.awaitGone([driver]));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('no asynchronous process API on this target');
		#end
	}

	#if nodejs
	/** The pid written to `path`, waiting for the file to appear and fill; null when it never does. */
	private static function awaitPid(path: String): Null<Int> {
		final until: Float = Sys.time() + START_S;
		while (true) {
			final text: String = sys.FileSystem.exists(path) ? StringTools.trim(sys.io.File.getContent(path)) : '';
			final pid: Null<Int> = Std.parseInt(text);
			// the look after the last sleep is taken even past the bound: a stalled fixture must not miss a pid already there
			if (pid != null || Sys.time() >= until) return pid;
			Sleep.pause(POLL_MS);
		}
	}

	/** The batch directories under the scratch root now. */
	private static function pendingDirs(?root: String): Array<String> {
		return [
			for (entry in sys.FileSystem.readDirectory(root ?? anyparse.core.TempScratch.root()))
				if (StringTools.startsWith(entry, 'apq-pending-')) entry
		];
	}
	#end

}
