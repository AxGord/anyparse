package unit.proc;

import anyparse.proc.Sleep;
import anyparse.proc.SpawnJob;
import unit.check.ProcessProbe;

using StringTools;

/**
 * `ProcessSpawn` — the one `haxe` child process the compiler-oracle package starts, and the
 * three OUTCOMES its callers read apart.
 *
 * They were three near-copies before, and what had drifted between them is exactly what
 * these tests pin: whether a non-zero exit is a verdict or a refusal, and whether an output
 * OVERFLOW is distinguishable from a compiler that never ran. The second one has no other
 * cover: an overflow arrives as a spawn error with a null status, so a caller that reads
 * only `status` cannot tell "the build failed and here is why" from "there is no `haxe` on
 * this machine".
 */
@:nullSafety(Strict) final class ProcessSpawnTest extends Test {

	/** Big enough that nothing this test runs can reach it. */
	private static inline final ROOMY: Int = 8 * 1024 * 1024;

	/**
	 * How long a job may take to write its child's pid: past a loaded host's lateness,
	 * well inside the suite's stall cut.
	 */
	private static inline final PID_WAIT_MS: Int = 120000;

	/**
	 * How long a killed job's command may take to die after the driver's SIGTERM: the driver's own grace plus a loaded
	 * host's lateness, well inside the suite's stall cut.
	 */
	private static inline final KILL_WAIT_MS: Int = 20000;

	/**
	 * How long a job that ignores the SIGTERM may live: past the driver's grace, under its last-resort kill of every
	 * group, so a driver without the grace's SIGKILL still fails the test.
	 */
	private static inline final HARD_KILL_WAIT_MS: Int = 5000;

	/** How long a cut job may be silent: past a loaded host's lateness in starting its command. */
	private static inline final SILENCE_MS: Int = 3000;

	/**
	 * A wrapper that runs its command in a group of its own and passes a signal on to it, a moment late: one SIGKILLed at once never
	 * does. The pid is announced only once the handlers exist, so no SIGTERM lands between the two.
	 */
	private static final FORWARDER: String = 'const cp = require("child_process");const c = cp.spawn("sleep", ["30"], { detached: true, '
		+ 'stdio: "ignore" });for (const s of ["SIGINT", "SIGTERM", "SIGHUP"]) process.on(s, () '
		+ '=> setTimeout(() => { try { process.kill(-c.pid, s); } catch (err) {} }, 200));'
		+ 'c.on("exit", code => process.exit(code === null ? 1 : code));require("fs").writeFileSync("child.txt", String(c.pid));';

	/** A run that PRODUCED a verdict carries no `failure`, whatever it exited with. */
	public function testASuccessfulRunCarriesNoFailure(): Void {
		final run: ProcessRun = ProcessSpawn.run(['--version'], null, ROOMY);
		if (run.failure != '') {
			Assert.pass('haxe unavailable — skipped (${run.failure})');
			return;
		}
		Assert.equals(0, run.status);
		Assert.isFalse(run.overflowed);
		Assert.isTrue(run.out.length + run.err.length > 0, 'the version text reaches the caller through one of the two streams');
	}

	/**
	 * A compiler that ran and REFUSED is not a failure of the spawn: `status` carries the
	 * refusal and `failure` stays empty, which is what lets `CompilerOracle` answer `Rejected`
	 * here and `Unavailable` for a missing binary.
	 */
	public function testARejectedRunIsStillARun(): Void {
		final run: ProcessRun = ProcessSpawn.run(['--no-such-flag-zzz'], null, ROOMY);
		if (run.failure != '' && run.status == null && run.out == '' && run.err == '') {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		Assert.equals('', run.failure, 'the process ran; only its verdict was negative');
		Assert.notEquals(0, run.status);
		Assert.isFalse(run.overflowed);
	}

	/** On nodejs the working directory is honoured; the native `sys` branch has none to honour. */
	public function testHonoursCwdMatchesTheTarget(): Void {
		Assert.equals(#if nodejs true #else false #end, ProcessSpawn.honoursCwd());
	}

	/**
	 * `stopAfterFailure` ends every LATER job: a fast failure cancels a slow job declared after it (killed while running
	 * with two slots, never started with one), so a rejection does not wait for — or pay for — a compile that cannot
	 * change the verdict.
	 */
	@:pin('control')
	@:killer('M-DRIVER-NEVER-STOPS')
	public function testAFailureEndsTheJobsDeclaredAfterIt(): Void {
		#if nodejs
		final jobs: Array<SpawnJob> = [
			{ args: [], cwd: null, shell: 'exit 3' },
			{ args: [], cwd: null, shell: 'sleep 5' }
		];
		final started: Float = Date.now().getTime();
		final overlapped: Array<ProcessRun> = ProcessSpawn.runAll(jobs, ROOMY, 2, true);
		Assert.equals(3, overlapped[0].status, 'the failure is answered as it ran');
		Assert.isTrue(overlapped[1].cancelled == true && overlapped[1].unstarted != true, 'the running later job was killed');
		final sequential: Array<ProcessRun> = ProcessSpawn.runAll(jobs, ROOMY, 1, true);
		Assert.isTrue(sequential[1].unstarted == true, 'with one slot it never started');
		Assert.isTrue(Date.now().getTime() - started < 4000, 'neither run waited for the slow job');
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/**
	 * A cancelled shell job's CHILDREN die with it: the kill reaches the job's whole process group, so a build tool the
	 * shell started cannot keep writing after its job was answered. The child here writes a file two seconds in.
	 */
	@:pin('control')
	@:killer('M-DRIVER-KILLS-ONLY-THE-SHELL')
	public function testACancelledShellJobTakesItsChildrenWithIt(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('spawngroup', []);
		final jobs: Array<SpawnJob> = [
			{ args: [], cwd: null, shell: 'sleep 0.5; exit 1' },
			{ args: [], cwd: dir, shell: '(sleep 2; echo leaked > leak.txt) & wait' }
		];
		final runs: Array<ProcessRun> = ProcessSpawn.runAll(jobs, ROOMY, 2, true);
		Assert.isTrue(runs[1].cancelled == true, 'the later job was cancelled');
		Sleep.pause(3000);
		Assert.isFalse(sys.FileSystem.exists('$dir/leak.txt'), 'and the process it started died with it');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/** A job that outlives its `timeout` is killed and answered as timed out, not waited for. */
	@:pin('control')
	@:killer('M-DRIVER-NO-TIMEOUT')
	public function testAJobPastItsTimeoutIsKilled(): Void {
		#if nodejs
		final started: Float = Date.now().getTime();
		final runs: Array<ProcessRun> = ProcessSpawn.runAll([{
			args: [],
			cwd: null,
			shell: 'sleep 5',
			timeout: 300
		}], ROOMY, 1);
		Assert.isNull(runs[0].status, 'no exit status: it was killed');
		Assert.isTrue(runs[0].failure.indexOf('timed out') >= 0, 'and says so: ${runs[0].failure}');
		Assert.isTrue(Date.now().getTime() - started < 4000, 'without waiting the five seconds out');
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/**
	 * A signal to the process driver takes every running job's process group down with it: the groups are detached, so a
	 * Ctrl-C at the terminal would otherwise leave a build tool writing on. The job records its child's pid, the driver
	 * gets SIGTERM, and the child must be gone.
	 */
	@:pin('control')
	@:killer('M-DRIVER-SIGNAL-ORPHANS')
	public function testASignalledDriverTakesItsJobsWithIt(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('spawnsignal', []);
		// the jobs go in through a FILE: this test blocks its own event loop while it polls, so a piped write would never flush
		sys.io.File.saveContent(
			'$dir/jobs.json', ProcessSpawn.jobsText([{ args: [], cwd: dir, shell: 'sleep 30 & echo $! > child.txt; wait' }])
		);
		final driver: Dynamic = js.node.ChildProcess.spawn(
			js.Node.process.execPath, ProcessSpawn.driverArgs(1, ROOMY, false, { result: '', jobs: '$dir/jobs.json' }), { stdio: 'ignore' }
		);
		final child: Null<Int> = waitForPid('$dir/child.txt');
		Assert.notNull(child, 'the job started its child');
		driver.kill('SIGTERM');
		final gone: Bool = child != null && ProcessProbe.awaitGone([child], 5000).length == 0;
		if (!gone && child != null) js.Syntax.code('process.kill({0}, "SIGKILL")', child);
		Assert.isTrue(gone, 'the job\'s child died with the driver');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/**
	 * A driver whose `apq` parent is SIGKILLed — no handler runs in a killed process — notices its parent is gone and
	 * takes its jobs' groups down within about a second. The parent is a child process of this binary
	 * (`testkit.TestChild`), killed while its job's own child runs.
	 */
	@:pin('control')
	@:killer('M-DRIVER-OUTLIVES-ITS-PARENT')
	public function testAKilledParentTakesItsJobsWithIt(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('spawnparent', []);
		sys.io.File.saveContent(
			'$dir/jobs.json', testkit.TestChild.jobsText([{ args: [], cwd: dir, shell: 'sleep 30 & echo $! > child.txt; wait' }])
		);
		final env: Dynamic = js.Syntax.code('Object.assign({}, process.env)');
		env.APQ_TEST_CHILD = 'spawn';
		env.APQ_TEST_CHILD_INPUT = '$dir/jobs.json';
		final parent: Dynamic = js.node.ChildProcess.spawn(
			js.Node.process.execPath, [js.Syntax.code('process.argv[1]')], { env: env, stdio: 'ignore' }
		);
		final child: Null<Int> = waitForPid('$dir/child.txt');
		Assert.notNull(child, 'the job started its child');
		parent.kill('SIGKILL');
		final gone: Bool = child != null && ProcessProbe.awaitGone([child], 3000).length == 0;
		if (!gone && child != null) js.Syntax.code('process.kill({0}, "SIGKILL")', child);
		Assert.isTrue(gone, 'the job\'s child died once its apq was gone');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/**
	 * The process driver gets its jobs through a FILE, its stdin is the null device. Node's `spawnSync` on macOS can lose
	 * the writability wakeup of an `input` pipe — the stdin socket drained, the caller asleep in `kevent` with bytes still
	 * to write — and a driver blocked reading that stdin never starts a job: the `runAll` hang. The job asks what its
	 * parent, the driver, holds as fd 0.
	 */
	@:pin('control')
	@:killer('M-DRIVER-READS-STDIN')
	public function testTheDriverReadsItsJobsFromNoPipe(): Void {
		#if nodejs
		if (js.Node.process.platform == 'win32') {
			Assert.pass('no lsof or /proc to ask on Windows');
			return;
		}
		final runs: Array<ProcessRun> = ProcessSpawn.runAll([{
			args: [],
			cwd: null,
			shell: 'if [ -e /proc/$$PPID/fd/0 ]; then readlink /proc/$$PPID/fd/0; else lsof -a -p $$PPID -d 0 -F n; fi'
		}], ROOMY, 1);
		Assert.equals(0, runs[0].status, 'the probe ran: ${runs[0].failure} ${runs[0].err}');
		Assert.isTrue(runs[0].out.indexOf('/dev/null') >= 0, 'the driver\'s stdin is the null device, not a pipe: ${runs[0].out}');
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/**
	 * A driver that stops doing its work is killed once its bound is spent, and every job answers that it produced no
	 * verdict: nothing waits on a wedged driver forever. Run in a child process (`testkit.TestChild.wedge`), so a driver
	 * the bound fails to end fails this test instead of hanging the suite.
	 */
	@:pin('control')
	@:killer('M-DRIVER-UNBOUNDED')
	public function testAWedgedDriverIsKilledAtItsBound(): Void {
		#if nodejs
		if (js.Node.process.platform == 'win32') {
			Assert.pass('no SIGSTOP on Windows');
			return;
		}
		final dir: String = CliFixture.writeDir('spawnwedge', []);
		final runs: Null<Array<ProcessRun>> = testkit.TestChild.wedge('bounded-run', dir, 1500);
		Assert.notNull(runs, 'runAll answered while its driver was stopped');
		if (runs != null) {
			Assert.isNull(runs[0].status, 'no verdict');
			Assert.isTrue(runs[0].failure.indexOf('did not answer within 1500 ms') >= 0, 'and the failure says why: ${runs[0].failure}');
		}
		CliFixture.removeDir(dir);
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/**
	 * The bound grows by a round of the longest job for every `parallel` jobs, a job naming no `timeout` counting as a long
	 * one: three jobs of one second each cost two more seconds run one at a time than all at once, and a job without a
	 * timeout outweighs any short one.
	 */
	@:pin('control')
	@:killer('M-DRIVER-BOUND-IGNORES-ROUNDS')
	public function testTheDriverBoundScalesWithTheJobs(): Void {
		final short: Array<SpawnJob> = [ for (_ in 0...3) { args: [], cwd: null, timeout: 1000 } ];
		Assert.equals(2000, ProcessSpawn.driverBound(short, 1) - ProcessSpawn.driverBound(short, 3));
		final open: Array<SpawnJob> = [{ args: [], cwd: null }];
		Assert.isTrue(ProcessSpawn.driverBound(open, 1) > ProcessSpawn.driverBound([{ args: [], cwd: null, timeout: 60000 }], 1));
	}

	/**
	 * A killed job may run its command in a process group of its own, as a pool lease wrapper does: the driver ends it with a
	 * SIGTERM the wrapper forwards, never a bare SIGKILL that leaves it no handler, so the command dies with the driver.
	 */
	@:pin('control')
	@:killer('M-DRIVER-KILLS-WITHOUT-GRACE')
	public function testAKilledJobForwardsItsEndToItsOwnGroup(): Void {
		#if nodejs
		final shell: String = 'exec \'${js.Node.process.execPath}\' forward.js';
		final died: Bool = childDiesWithDriver('spawnforward', [{ name: 'forward.js', source: FORWARDER }], shell);
		Assert.isTrue(died, 'the command the job started in its own group died with the driver');
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/**
	 * A job that ignores the SIGTERM is SIGKILLed once the grace is out, its whole group with it: the driver waits for it
	 * rather than exiting with the group alive.
	 */
	@:pin('control')
	@:killer('M-DRIVER-NO-HARD-KILL')
	public function testAJobIgnoringTheTermIsKilledAfterTheGrace(): Void {
		#if nodejs
		final died: Bool = childDiesWithDriver(
			'spawnstubborn', [], "trap '' TERM; sleep 30 & echo $! > child.txt; wait", HARD_KILL_WAIT_MS
		);
		Assert.isTrue(died, 'the job\'s child died once the grace was out');
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/**
	 * A pipe held by a process still in the job's own group is named and killed once the job's shell has exited: the sibling
	 * job is not delayed by it and carries no orphan line.
	 */
	public function testAHolderInTheJobGroupIsNamedAndKilled(): Void {
		#if nodejs
		final holder: Int = 93;
		final started: Float = Date.now().getTime();
		final runs: Array<ProcessRun> = ProcessSpawn.runAll([
			{ args: [], cwd: null, shell: 'sleep $holder & echo done' },
			{ args: [], cwd: null, shell: 'echo ok' }
		], ROOMY, 2);
		final line: EReg = ~/orphan held output: (\d+) sleep 93/;
		final named: Bool = line.match(runs[0].err);
		final pid: Null<Int> = named ? Std.parseInt(line.matched(1)) : null;
		final alive: Bool = pid != null && ProcessProbe.awaitGone([pid], KILL_WAIT_MS).length > 0;
		if (pid != null && alive) js.Syntax.code('process.kill({0}, "SIGKILL")', pid);
		Assert.equals(0, runs[0].status);
		Assert.isTrue(named, 'the holder is named in the job\'s err: ${runs[0].err}');
		Assert.isFalse(alive, 'and it was killed, not left running');
		Assert.equals('', runs[1].err);
		Assert.isTrue(Date.now().getTime() - started < holder * 1000 / 4, 'the run ended without waiting the holder out');
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/**
	 * The core count is a constant of the machine: asking for the machine's threads again does not start `sysctl` again. A `sysctl`
	 * on the path counts its starts; the first read of the process may already have happened, so one start at most is allowed.
	 */
	@:pin('control')
	@:killer('M-MACHINE-THREADS-REREAD')
	public function testTheMachineCoreCountIsReadOnce(): Void {
		#if nodejs
		if (js.node.Os.platform() != 'darwin') {
			Assert.pass('only macOS reads its performance cores through sysctl');
			return;
		}
		devkit.TempDir.with(dir -> {
			final reads: String = dir.file('reads');
			final shim: String = dir.file('sysctl');
			sys.io.File.saveContent(shim, '#!/bin/sh\necho read >> "$reads"\nexec /usr/sbin/sysctl "$$@"\n');
			js.node.Fs.chmodSync(shim, 493);
			final path: String = Sys.getEnv('PATH') ?? '';
			Sys.putEnv('PATH', '${dir.path}:$path');
			try {
				for (_ in 0...3) ProcessSpawn.machineThreads();
			} catch (exception: haxe.Exception) {
				Sys.putEnv('PATH', path);
				throw exception;
			}
			Sys.putEnv('PATH', path);
			final starts: Int = sys.FileSystem.exists(reads) ? sys.io.File.getContent(reads).trim().split('\n').length : 0;
			Assert.isTrue(starts <= 1, 'sysctl started $starts times for three reads');
		});
		#end
	}

	/**
	 * A short program that names no `timeout` is still bounded, and a job's own `timeout` wins; a compile is bounded by nothing
	 * unless it names a limit, as before.
	 */
	@:pin('control')
	@:killer('M-SHORT-BOUND-DEFAULT')
	public function testAShortProgramWithNoTimeoutIsGrantedABound(): Void {
		for (program in ['git', 'ps', 'pgrep'])
			Assert.isTrue(ProcessSpawn.boundOf({ cmd: program, args: [] }) > 0, '$program has a default bound');
		Assert.equals(0, ProcessSpawn.boundOf({ args: [] }));
		Assert.equals(0, ProcessSpawn.boundOf({ cmd: 'node', args: [] }));
		Assert.equals(7, ProcessSpawn.boundOf({ cmd: 'git', args: [], timeout: 7 }));
	}

	/** A hung short run is killed at its bound and its failure names the program with its arguments, not the program alone. */
	@:pin('control')
	@:killer('M-TIMEOUT-NAMES-ARGV')
	public function testAShortRunPastItsTimeoutNamesItsArguments(): Void {
		#if nodejs
		final run: ProcessRun = ProcessSpawn.exec({ cmd: 'git', args: ['-c', 'alias.hang=!sleep 3', 'hang'], timeout: 300 }, ROOMY);
		Assert.isNull(run.status);
		Assert.equals('git -c alias.hang=!sleep 3 hang timed out after 300 ms', run.failure);
		#end
	}

	/** The kill a node spawn is armed with is the job's bound: a short program with no `timeout` of its own is armed, a compile is not. */
	@:pin('control')
	@:killer('M-EXEC-IGNORES-DEFAULT-BOUND')
	public function testTheSpawnOfAShortProgramIsArmedWithItsBound(): Void {
		Assert.isTrue(
			Reflect.field(ProcessSpawn.spawnOptions({ cmd: 'git', args: [] }), 'timeout') > 0,
			'a git with no timeout is killed at its default bound'
		);
		Assert.equals('SIGKILL', Reflect.field(ProcessSpawn.spawnOptions({ cmd: 'git', args: [] }), 'killSignal'));
		Assert.equals(11, Reflect.field(ProcessSpawn.spawnOptions({ cmd: 'git', args: [], timeout: 11 }), 'timeout'));
		Assert.isNull(Reflect.field(ProcessSpawn.spawnOptions({ args: [] }), 'timeout'), 'a compile is bounded only by a timeout it names');
	}

	/**
	 * A job that starts its child late is waited for, not failed: the pid wait outlasts the five seconds a loaded host
	 * has been seen to need. The job here writes its pid after six.
	 */
	@:pin('control')
	@:killer('M-PID-WAIT-FIXED-SHORT')
	public function testThePidWaitOutlastsALateStart(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('spawnlate', []);
		js.node.ChildProcess.spawn('sh', ['-c', 'sleep 6; echo 4242 > pid.txt'], { cwd: dir, stdio: 'ignore' });
		Assert.equals(4242, waitForPid('$dir/pid.txt'), 'the late pid was waited for');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/** A program run in this process, with no driver between, names the signal that ended it, and none when it ended by itself. */
	@:pin('control')
	@:killer('M-EXEC-SIGNAL-DROPPED')
	public function testAProgramRunHereNamesTheSignalThatEndedIt(): Void {
		#if nodejs
		final ran: String -> ProcessRun = script -> ProcessSpawn.exec({ cmd: 'sh', args: ['-c', script] }, ROOMY);
		final killed: ProcessRun = ran('kill -9 $$$$');
		Assert.isNull(killed.status);
		Assert.equals('', killed.failure);
		Assert.equals('SIGKILL', killed.signal);
		Assert.isNull(ran('exit 1').signal);
		#else
		Assert.pass('a signal is named on the node target');
		#end
	}

	/** A tethered job whose driver was SIGKILLed ends by its tether alone, and its wrapper still passes that end on to its own group. */
	@:pin('control')
	@:killer('M-TETHER-KILLS-WITHOUT-GRACE')
	public function testATetheredWrapperPassesTheEndOfItsDriverOn(): Void {
		#if nodejs
		final shell: String = 'exec \'${js.Node.process.execPath}\' forward.js';
		final died: Bool = childDiesWithDriver('spawntether', [{ name: 'forward.js', source: FORWARDER }], shell, KILL_WAIT_MS, true);
		Assert.isTrue(died, 'the command the tethered job started in its own group died with the driver');
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/** A tethered job that ignores the SIGTERM is SIGKILLed by its tether, with no driver left to do it. */
	@:pin('control')
	@:killer('M-TETHER-NO-HARD-KILL')
	public function testATetheredJobIgnoringTheTermIsKilledAfterTheGrace(): Void {
		#if nodejs
		final died: Bool = childDiesWithDriver(
			'spawntetherstubborn', [], "trap '' TERM; sleep 30 & echo $! > child.txt; wait", KILL_WAIT_MS, true
		);
		Assert.isTrue(died, 'the job\'s child died once the grace was out');
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/** A tethered wrapper cut for its silence leaves the command of its own group no longer running than itself. */
	@:pin('control')
	@:killer('M-TETHER-KILLS-WITHOUT-GRACE')
	public function testATetheredWrapperCutForSilencePassesItOn(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('spawnsilent', [{ name: 'forward.js', source: FORWARDER }]);
		final run: ProcessRun = ProcessSpawn.runAll([{
			cmd: js.Node.process.execPath,
			args: ['forward.js'],
			cwd: dir,
			timeout: ProcessSpawn.IDLE_ONLY,
			idle: SILENCE_MS,
			tethered: true
		}], ROOMY, 1)[0];
		Assert.stringContains('made no progress for 3 s', run.failure);
		final child: Null<Int> = waitForPid('$dir/child.txt');
		Assert.notNull(child, 'the wrapper started its command');
		if (child != null) {
			final left: Array<Int> = ProcessProbe.awaitGone([child], HARD_KILL_WAIT_MS);
			ProcessProbe.killAll(left);
			Assert.same([], left, 'the command outlived the wrapper that was cut');
		}
		CliFixture.removeDir(dir);
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/**
	 * Start the process driver on the one shell job `shell` in a fresh directory holding `files`, wait for the job to write
	 * its child's pid to `child.txt`, SIGTERM the driver, and answer whether the child was gone within `waitMs`; false when
	 * it never started or was alive then, when it is SIGKILLed here. A `tethered` job's driver is SIGKILLed instead, so its
	 * tether alone can end it.
	 */
	private static function childDiesWithDriver(
		prefix: String, files: Array<{ name: String, source: String }>, shell: String, waitMs: Int = KILL_WAIT_MS, tethered: Bool = false
	): Bool {
		#if nodejs
		final dir: String = CliFixture.writeDir(prefix, files);
		sys.io.File.saveContent('$dir/jobs.json', ProcessSpawn.jobsText([{
			args: [],
			cwd: dir,
			shell: shell,
			tethered: tethered
		}]));
		final driver: js.node.child_process.ChildProcess = js.node.ChildProcess.spawn(
			js.Node.process.execPath, ProcessSpawn.driverArgs(1, ROOMY, false, { result: '', jobs: '$dir/jobs.json' }), { stdio: 'ignore' }
		);
		final child: Null<Int> = waitForPid('$dir/child.txt');
		if (child == null) {
			driver.kill('SIGKILL');
			CliFixture.removeDir(dir);
			return false;
		}
		driver.kill(tethered ? 'SIGKILL' : 'SIGTERM');
		final died: Bool = ProcessProbe.awaitGone([child], waitMs).length == 0;
		if (!died) js.Syntax.code('process.kill({0}, "SIGKILL")', child);
		CliFixture.removeDir(dir);
		return died;
		#else
		return false;
		#end
	}

	#if nodejs
	/**
	 * An overflow says the compiler RAN. `status` is null either way, so without `overflowed`
	 * this is indistinguishable from a missing binary — and the two send a reader to opposite
	 * places. One byte of buffer against `haxe --version` is the smallest way to produce it.
	 */
	public function testAnOverflowIsToldApartFromAMissingBinary(): Void {
		final run: ProcessRun = ProcessSpawn.run(['--version'], null, 1);
		if (!run.overflowed && run.failure.indexOf('could not launch') != -1) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		Assert.isTrue(run.overflowed, 'got: ${run.failure}');
		Assert.isNull(run.status);
		Assert.isTrue(run.failure.indexOf('output buffer') != -1, 'and the sentence names the buffer: ${run.failure}');
	}

	/**
	 * The pid written to `path` once it appears: the file is the event.
	 * The bound only keeps a job that never started from holding the run until the suite's stall cut.
	 */
	private static function waitForPid(path: String): Null<Int> {
		final deadline: Float = Date.now().getTime() + PID_WAIT_MS;
		while (true) {
			final text: Null<String> = try sys.io.File.getContent(path) catch (exception: haxe.Exception) null;
			final pid: Null<Int> = Std.parseInt(StringTools.trim(text ?? ''));
			if (pid != null) return pid;
			if (Date.now().getTime() >= deadline) return null;
			Sleep.pause(50);
		}
	}
	#end

}
