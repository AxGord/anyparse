package devkit;

import anyparse.proc.PendingRuns;
import anyparse.proc.ProcessRun;
import anyparse.proc.ProcessSpawn;
import anyparse.proc.Sleep;
import anyparse.proc.SpawnJob;
import haxe.Exception;
import haxe.Timer;

using Lambda;

/**
 * Commands run as separate processes, at most `size` at a time, their results answered in the order the commands
 * were given. The processes share nothing but the machine, so commands that write a common path must not share a
 * pool. Runs through `ProcessSpawn.runDriven` (or, with a `tick`, the same driver in the background), whose process driver kills
 * each command at its own `timeout`, ends it at its exit and names and kills what still holds its pipes.
 */
@:nullSafety(Strict) final class Pool {

	/**
	 * The rounds of `size` commands one driver run carries. The driver answers a whole batch in ONE reply, and a batch of
	 * every command could outgrow the longest string the runtime can hold; the cost is a wait for a batch's slowest
	 * command before the next batch starts.
	 */
	private static inline final BATCH_ROUNDS: Int = 8;

	/** The pause between two calls of a run's `tick`. */
	private static inline final TICK_MS: Int = 500;

	private static inline final MS_PER_SECOND: Float = 1000;

	private final _size: Int;

	private function new(size: Int) {
		_size = size;
	}

	/**
	 * Every command of `commands` run to its end, results in `commands` order. A pipeline is refused: run it alone. `tick`, when
	 * given, is called over and over while they run and once after the last ended.
	 */
	public function run(commands: Array<Command>, ?tick: () -> Void): Array<Result> {
		final pipeline: Null<Command> = commands.find(c -> c.isPipeline());
		if (pipeline != null) throw new Exception('`$pipeline` is a pipeline, which runs one stage at a time — run it alone');
		return commands.exists(c -> c.stdinText() != null)
			? TempDir.with(dir -> answer(commands, [ for (i => c in commands) c.job(stdinFile(dir, i, c)) ], tick))
			: answer(commands, commands.map(c -> c.job(null)), tick);
	}

	/** The command `command` makes of every item of `items`, run as `run` runs them. */
	public function map<T>(items: Array<T>, command: T -> Command, ?tick: () -> Void): Array<Result> {
		return run(items.map(command), tick);
	}

	private function answer(commands: Array<Command>, jobs: Array<SpawnJob>, tick: Null<() -> Void>): Array<Result> {
		final runs: Array<ProcessRun> = [];
		final batch: Int = _size * BATCH_ROUNDS;
		var from: Int = 0;
		while (from < jobs.length) {
			final round: Array<SpawnJob> = jobs.slice(from, from + batch).map(CpuMeter.wrap);
			final ended: Array<ProcessRun> = tick == null ? ProcessSpawn.runDriven(round, Command.MAX_BUFFER, _size) : ticked(round, tick);
			for (run in ended) runs.push(run);
			from += batch;
		}
		return [ for (i => c in commands) new Result(c.toString(), runs[i]) ];
	}

	/**
	 * `jobs` run in the background with `tick` called meanwhile; a driver
	 * past its bound is left to `PendingRuns.await`, which kills it.
	 */
	private function ticked(jobs: Array<SpawnJob>, tick: () -> Void): Array<ProcessRun> {
		final bound: Float = ProcessSpawn.driverBound(jobs, _size) / MS_PER_SECOND;
		final since: Float = Timer.stamp();
		final batch: PendingRuns = ProcessSpawn.startAll(jobs, Command.MAX_BUFFER, _size);
		while (batch.running() && (bound == 0 || Timer.stamp() - since < bound)) {
			tick();
			Sleep.pause(TICK_MS);
		}
		tick();
		return batch.await();
	}

	/** A pool running at most `size` commands at once. */
	public static function of(size: Int): Pool {
		if (size < 1) throw new Exception('a pool runs at least one command at a time, not $size');
		return new Pool(size);
	}

	/** The file in `dir` holding the standard input of the `i`-th command `c`, or null when it reads none. */
	private static function stdinFile(dir: TempDir, i: Int, c: Command): Null<String> {
		final text: Null<String> = c.stdinText();
		if (text == null) return null;
		final file: String = dir.file('stdin-$i');
		sys.io.File.saveContent(file, text);
		return file;
	}

}
