package anyparse.proc;

using StringTools;

#if nodejs
import haxe.Exception;
import js.node.ChildProcess;
import js.node.ChildProcess.ChildProcessSpawnSyncResult;
#end

/**
 * The one answer to "is the process with this pid still running". A process that ended stays in the process table as a
 * zombie until its parent waits for it — for good, where process 1 of a container adopts orphans and reaps none — and a
 * zombie answers a signal and shows its start time like a live one, so a signal alone proves nothing.
 *
 * The process driver of `ProcessSpawn` asks the same of a whole process group. It is node text run by a node of its own,
 * which no function of this module reaches, so it shares the letter `ENDED` instead.
 */
@:nullSafety(Strict) final class ProcessLiveness {

	/** The letter the `stat` column of `ps` starts with for a process that ended and was not reaped. */
	public static inline final ENDED: String = 'Z';

	/** Whether `stat`, what `ps -o stat=` printed for one process, says it ended; an empty answer says nothing. */
	public static inline function ended(stat: String): Bool {
		return stat.ltrim().startsWith(ENDED);
	}

	#if nodejs
	/**
	 * Whether the process `pid` still runs; one this process may not signal does. Where `ps` cannot tell (Windows, an image
	 * without it) the signal's answer stands, so a doubt counts as running.
	 */
	public static function alive(pid: Int): Bool {
		if (pid <= 0 || !signalable(pid)) return false;
		if (js.Node.process.platform == 'win32') return true;
		final res: ChildProcessSpawnSyncResult = ChildProcess.spawnSync('ps', ['-o', 'stat=', '-p', '$pid'], { encoding: 'utf8' });
		return !ended('${res.stdout ?? ''}');
	}

	/** Whether the process table still holds `pid`: signal 0 delivers nothing, it only asks. */
	private static function signalable(pid: Int): Bool {
		return try {
			js.Syntax.code('process.kill({0}, 0)', pid);
			true;
		} catch (exception: Exception) {
			final error: { ?code: String } = exception.native;
			error.code == 'EPERM';
		};
	}
	#end

}
