package unit.proc;

import anyparse.check.haxe.oracle.OracleGenerationLock;
import anyparse.proc.ProcessLiveness;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.check.ProcessProbe;

/**
 * A process that ended and was never reaped — an orphan where process 1 reaps none, or a child of a process that waits for
 * none — still answers a signal and still has its line in the process table. It is not running, and nothing may wait for it.
 */
@:nullSafety(Strict) final class ProcessLivenessTest extends Test {

	/** Bytes a job here may print. */
	private static inline final ROOMY: Int = 1024 * 1024;

	/** The limit of the job that never ends by itself, in milliseconds. */
	private static inline final TIMEOUT_MS: Int = 1500;

	/** What the driver gives a killed group before it ends the rest of it by force (`GRACE` in its text), in milliseconds. */
	private static inline final GRACE_MS: Int = 3000;

	/**
	 * A shell line after which the job's group holds a zombie: its parent left the group and never waits for it. The file
	 * `ready` then names that parent, which stays so for a minute.
	 */
	private static final LEAVE_A_ZOMBIE: String = "perl -e 'pipe(R, W); if (!fork) { exit 0 } close W; <R>; setpgrp(0, 0);"
		+ " open(F, q(>), q(part)); print F $$; close F; rename(q(part), q(ready)); exec q(sleep), 60' >/dev/null 2>&1 &"
		+ ' while [ ! -s ready ]; do sleep 0.05; done; sleep 0.2;';

	/** A lock whose holder ended is free to take over, though its unreaped process still answers with the start time it recorded. */
	@:pin('control')
	@:killer('M-LIVENESS-ZOMBIE-READS-ALIVE')
	public function testALockHeldByAZombieIsAbandoned(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('zombielock', []);
		final holder: Int = ProcessProbe.zombie();
		final start: String = OracleGenerationLock.startTime(holder);
		Assert.notEquals('', start, 'the ended holder is still in the process table');
		FileSystem.createDirectory(Path.join([dir, 'writer']));
		File.saveContent(Path.join([dir, 'writer', 'owner']), '$holder\n$start\n${Date.now().getTime()}');
		Assert.isTrue(OracleGenerationLock.writerOf(dir)?.abandoned ?? false, 'the hold of an ended run is abandoned');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('the lock needs the node target');
		#end
	}

	/** A job that left only a zombie in its group left nothing running, and names nothing. */
	@:pin('control')
	@:killer('M-DRIVER-ZOMBIE-NAMED-AS-ORPHAN')
	public function testAZombieIsNoOrphanLeftRunning(): Void {
		#if nodejs
		inJobDir(dir -> {
			final run: ProcessRun = ProcessSpawn.runAll([{
				args: [],
				cwd: dir,
				shell: LEAVE_A_ZOMBIE,
				reap: true
			}], ROOMY, 1)[0];
			Assert.equals(0, run.status);
			Assert.equals('', run.err);
		});
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/** A killed job whose group holds nothing but a zombie is answered at once: the grace is for what still runs. */
	@:pin('control')
	@:killer('M-DRIVER-GRACE-FOR-ZOMBIES')
	public function testAGroupOfZombiesIsGrantedNoGrace(): Void {
		#if nodejs
		inJobDir(dir -> {
			final started: Float = Date.now().getTime();
			final run: ProcessRun = ProcessSpawn.runAll([{
				args: [],
				cwd: dir,
				shell: '$LEAVE_A_ZOMBIE exec sleep 60',
				timeout: TIMEOUT_MS
			}], ROOMY, 1)[0];
			final elapsed: Float = Date.now().getTime() - started;
			Assert.stringContains('timed out', run.failure);
			Assert.isTrue(FileSystem.exists(Path.join([dir, 'ready'])), 'the zombie was there before the job was killed');
			Assert.isTrue(elapsed < TIMEOUT_MS + GRACE_MS, 'answered after $elapsed ms');
		});
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

	/** The state `ps` prints is a letter and its flags: only `Z` in front is an ended process, and no answer is none. */
	@:pin('control')
	@:killer('M-LIVENESS-NO-ANSWER-READS-ENDED')
	public function testOnlyAZombieStateIsAnEndedOne(): Void {
		for (stat in ['Z', 'Zs', 'Z+', 'Z   \n', ' Zs\n']) Assert.isTrue(ProcessLiveness.ended(stat), 'ended: "$stat"');
		for (stat in ['S', 'Ss', 'R+', 'Ssl\n', 'T', 'I<', '', '\n']) Assert.isFalse(ProcessLiveness.ended(stat), 'not ended: "$stat"');
	}

	/** A zombie, a pid no process holds and the pids that name a process group are not running; this process is. */
	@:pin('control')
	@:killer('M-LIVENESS-ZOMBIE-READS-ALIVE')
	@:killer('M-LIVENESS-GROUP-PID-READS-ALIVE')
	public function testAZombieIsNotAlive(): Void {
		#if nodejs
		Assert.isTrue(ProcessLiveness.alive(js.Node.process.pid), 'this process');
		Assert.isFalse(ProcessLiveness.alive(ProcessProbe.zombie()), 'a zombie');
		Assert.isFalse(ProcessLiveness.alive(99999999), 'no process');
		Assert.isFalse(ProcessLiveness.alive(0), 'the own process group');
		#else
		Assert.pass('the probe needs the node target');
		#end
	}

	/** A process of another user, which refuses the signal, is running: process 1 is one unless the suite runs as root. */
	@:pin('control')
	@:killer('M-LIVENESS-STRANGER-READS-GONE')
	public function testAProcessOfAnotherUserIsAlive(): Void {
		#if nodejs
		Assert.isTrue(ProcessLiveness.alive(1));
		#else
		Assert.pass('the probe needs the node target');
		#end
	}

	/** Without a `ps` to ask the signal's answer stands. */
	public function testWithoutPsTheSignalDecides(): Void {
		#if nodejs
		CliFixture.withEnv('PATH', '/nonexistent', () -> {
			Assert.isTrue(ProcessLiveness.alive(js.Node.process.pid));
			Assert.isFalse(ProcessLiveness.alive(99999999));
		});
		#else
		Assert.pass('the probe needs the node target');
		#end
	}

	/** Where no `ps` told the holder's start time its pid alone is trusted: the hold of a process that runs stands. */
	public function testAHoldWithNoStartTimeIsJudgedByItsPid(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('startlesslock', []);
		FileSystem.createDirectory(Path.join([dir, 'writer']));
		File.saveContent(Path.join([dir, 'writer', 'owner']), '${js.Node.process.pid}\n\n${Date.now().getTime()}');
		Assert.isFalse(OracleGenerationLock.writerOf(dir)?.abandoned ?? true);
		CliFixture.removeDir(dir);
		#else
		Assert.pass('the lock needs the node target');
		#end
	}

	#if nodejs
	/** `body` in a directory of its own; the parent `LEAVE_A_ZOMBIE` named there is ended after it. */
	private static function inJobDir(body: String -> Void): Void {
		final dir: String = CliFixture.writeDir('zombiejob', []);
		body(dir);
		final ready: String = Path.join([dir, 'ready']);
		final parent: Null<Int> = FileSystem.exists(ready) ? Std.parseInt(File.getContent(ready)) : null;
		if (parent != null) ProcessProbe.killAll([parent]);
		CliFixture.removeDir(dir);
	}
	#end

}
