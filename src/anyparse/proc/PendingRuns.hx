package anyparse.proc;

import anyparse.core.PhaseTimings;
import anyparse.proc.ProcessSpawn;
import haxe.Exception;

using Lambda;
using StringTools;

#if nodejs
import haxe.io.Path;
#end

/**
 * A `ProcessSpawn.runAll` batch running in the BACKGROUND (`ProcessSpawn.startAll`): the process driver is started
 * at once and the caller goes on with its own work; `await` blocks until every job closed and answers
 * exactly what `runAll` would have, `cancel` ends the batch.
 *
 * The driver is talked to through two files, since a synchronous caller never lets node deliver a pipe's data or a
 * child's exit: the jobs go in through one, and the runs come back through the other, which exists only once it is
 * complete. A driver that died without an answer — found by probing its pid, as an exited child nobody reaped still
 * holds one — is answered like a failed `runAll` driver: every job a run that produced no verdict, and so is one
 * still without an answer past its bound (`ProcessSpawn.driverBound`), which is wedged and is killed. The driver already
 * ends every job it started when this process is gone, so an abandoned batch leaves nothing running.
 *
 * On a target without an asynchronous process API nothing starts before `await`, which then runs `runAll`.
 */
@:nullSafety(Strict) final class PendingRuns {

	/** Milliseconds between two looks for the answer while `await` blocks. */
	private static inline final POLL_MS: Int = 20;

	/** Looks between two probes of whether the driver still lives. */
	private static inline final POLLS_PER_PROBE: Int = 25;

	/** Silence of the driver itself, independent of how long a job or a lease takes. */
	private static inline final DRIVER_IDLE_MS: Int = 10000;

	private final _jobs: Array<SpawnJob>;
	private final _maxBuffer: Int;
	private final _parallel: Int;
	private final _stop: Bool;
	private final _supervised: Bool;

	/** Milliseconds after the start past which a driver still without an answer counts as wedged (`ProcessSpawn.driverBound`). */
	private final _bound: Int;

	private var _answer: Null<Array<ProcessRun>> = null;

	#if nodejs
	/** When the driver was started, in milliseconds since the epoch. */
	private final _started: Float = Date.now().getTime();

	private var _pid: Null<Int> = null;

	/** The batch's own directory, made with `mkdtemp`: private to this user, and no other process can have named it first. */
	private var _dir: String = '';

	private var _result: String = '';
	private var _heartbeat: String = '';
	#end

	public function new(jobs: Array<SpawnJob>, maxBuffer: Int, parallel: Int, ?bound: Int, stop: Bool = false) {
		_jobs = jobs;
		_maxBuffer = maxBuffer;
		_parallel = parallel;
		_stop = stop;
		final wall: Int = ProcessSpawn.driverBound(jobs, parallel);
		_bound = bound ?? wall;
		_supervised = wall == 0;
		#if nodejs
		if (jobs.length == 0) {
			_answer = [];
			return;
		}
		final batch: Null<DriverBatch> = ProcessSpawn.writeJobs(jobs, 'apq-pending-');
		// a batch whose jobs could not be written leaves `_pid` null, and `await` runs it in the foreground
		if (batch == null) return;
		_dir = batch.dir;
		_result = Path.join([_dir, 'runs.json']);
		if (_supervised) _heartbeat = Path.join([_dir, 'heartbeat']);
		try {
			final child: Dynamic = js.node.ChildProcess.spawn(
				js.Node.process.execPath,
				ProcessSpawn.driverArgs(parallel, maxBuffer, stop, { result: _result, jobs: batch.jobs, heartbeat: _heartbeat }),
				{ stdio: 'ignore', env: ProcessSpawn.childEnv() }
			);
			// a batch nobody awaits must not keep this process alive: the driver ends its jobs once this process is gone
			child.unref();
			_pid = child.pid;
		} catch (exception: Exception) { // noqa: swallowed-exception
			// a driver that could not be started leaves `_pid` null, and `await` runs the batch in the foreground
		}
		#end
	}

	/**
	 * The runs of every job in job order, as `runAll` answers them — blocking until the batch ended. Asked again, the
	 * same answer. A batch whose driver could not be started runs now, in the foreground.
	 */
	public function await(): Array<ProcessRun> {
		final held: Null<Array<ProcessRun>> = _answer;
		if (held != null) return held;
		#if nodejs
		final pid: Null<Int> = _pid;
		final answer: Array<ProcessRun> = if (pid != null)
			collect(pid)
		else if (_supervised)
			ProcessSpawn.unanswered(_jobs.length, 'the supervised process driver could not start', '', false)
		else
			ProcessSpawn.runAll(_jobs, _maxBuffer, _parallel, _stop, _bound);
		#else
		final answer: Array<ProcessRun> = ProcessSpawn.runAll(_jobs, _maxBuffer, _parallel, _stop, _bound);
		#end
		_answer = answer;
		return answer;
	}

	/**
	 * End the batch: the driver ends every job it started, and a later `await` answers every job as cancelled. A batch
	 * already answered keeps its answer.
	 */
	public function cancel(): Void {
		if (_answer != null) return;
		#if nodejs
		final pid: Null<Int> = _pid;
		if (pid != null) try js.Node.process.kill(pid, 'SIGTERM') catch (exception: Exception) { // noqa: swallowed-exception
			// a driver already gone has nothing left to end
		}
		forget();
		#end
		_answer = ProcessSpawn.unanswered(_jobs.length, 'cancelled — the batch was abandoned', '', true);
	}

	/**
	 * Whether the batch's driver still runs, so a tethered job's process has not ended. A cancelled or finished batch does not, nor one
	 * that never got a driver.
	 */
	public function running(): Bool {
		#if nodejs
		final pid: Null<Int> = _pid;
		return _answer == null && pid != null && !sys.FileSystem.exists(_result) && living(pid);
		#else
		return false;
		#end
	}

	#if nodejs
	/** Block until driver `pid` wrote its answer, or died without one, and read it. */
	private function collect(pid: Int): Array<ProcessRun> {
		return PhaseTimings.measure('haxe await background batch', () -> collectTimed(pid));
	}

	/** `collect`, untimed. */
	private function collectTimed(pid: Int): Array<ProcessRun> {
		var polls: Int = 0;
		while (!sys.FileSystem.exists(_result)) {
			if (_bound > 0 && Date.now().getTime() - _started > _bound) {
				// a driver this far past every job's share is wedged: SIGKILL is the one signal it cannot leave unanswered
				try js.Node.process.kill(pid, 'SIGKILL') catch (exception: Exception) { // noqa: swallowed-exception
					// a driver gone meanwhile has nothing left to end
				}
				forget();
				return ProcessSpawn.unanswered(
					_jobs.length, 'the background process driver did not answer within $_bound ms and was killed', '', false
				);
			}
			if (++polls % POLLS_PER_PROBE == 0 && !living(pid)) break;
			if (driverStalled()) {
				try js.Node.process.kill(pid, 'SIGKILL') catch (exception: Exception) { // noqa: swallowed-exception
					// A driver gone meanwhile has nothing left to end.
				}
				forget();
				return ProcessSpawn.unanswered(_jobs.length, 'the process driver stopped sending heartbeats and was killed', '', false);
			}
			Sleep.pause(POLL_MS);
		}
		final text: Null<String> = try sys.io.File.getContent(_result) catch (exception: Exception) null;
		forget();
		final answer: Null<Array<ProcessRun>> = text == null ? null : ProcessSpawn.runsOf(text);
		return answer != null && answer.length == _jobs.length
			? answer : ProcessSpawn.unanswered(_jobs.length, 'the background process driver ended without an answer', '', false);
	}

	/** A live but stopped driver can still answer the process probe. */
	private function driverStalled(): Bool {
		if (!_supervised) return false;
		final last: Float = try sys.FileSystem.stat(_heartbeat).mtime.getTime() catch (exception: Exception) _started;
		return Date.now().getTime() - last > DRIVER_IDLE_MS;
	}

	/** Delete the batch's directory and what is left in it. */
	private function forget(): Void {
		if (_dir != '') ProcessSpawn.dropBatch(_dir);
	}

	/**
	 * Whether `pid` still runs. A child this process never reaped stays a zombie that a signal probe still finds, so
	 * off Windows `ps` is asked for its state as well.
	 */
	private static function living(pid: Int): Bool {
		// signal 0 delivers nothing: it only asks whether the pid exists
		try
			js.Syntax.code('process.kill({0}, 0)', pid)
		catch (exception: Exception)
			return false;
		if (js.Node.process.platform == 'win32') return true;
		final res: Dynamic = js.node.ChildProcess.spawnSync('ps', ['-o', 'stat=', '-p', '$pid'], { encoding: 'utf8' });
		// no `ps` to ask: the signal probe's answer stands
		if (res.error != null) return true;
		final state: String = StringTools.trim(res.stdout == null ? '' : '${res.stdout}');
		return state != '' && !state.startsWith('Z');
	}
	#end

}
