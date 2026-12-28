package dev;

import anyparse.proc.Sleep;
import devkit.Cmd.cmd;
import devkit.Summary.Outcome;
import haxe.Exception;
import haxe.Timer;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/** A reading of the base, or why a gate has none. */
enum BaseGot<T> {
	Got(value: T);
	NotGot(why: String);
}

/**
 * The one answer to "how does a gate row wait for a reading of the base that a branch of its own measures beside it": the
 * gate announces the branch in its logs before the branches start (`announce`); the branch leaves its reading or why there is
 * none, and only then lifts the announcement (`settle`); a row that asks while it stands waits for it (`read`) instead of
 * measuring the base a second time, and a row asking after a failed branch is told the same why. A land that has just read the
 * whole of a clean checkout leaves that reading in the same cache (`offer`), and a gate based on the commit starts no branch. One
 * instance per kind of base reading (`BaseSuite`, `BaseLint`), each with its own markers and its own cache shared by every
 * worktree on this machine.
 */
@:nullSafety(Strict) final class BaseBranch {

	private static inline final MS_PER_SECOND: Float = 1000;
	private static inline final POLL_MS: Int = 1000;

	/** How many of a row's limits the whole wait for its branch may take, the time queued for a lease included. */
	private static inline final CEILING_FACTOR: Float = 2;

	/** The gate row of the branch; it is no line of the gate's table. */
	public final row: String;

	/** The announcement of a branch still to leave its reading: the run's id; lifted when the branch has left it or why not. */
	public final pendingFile: String;

	/** Why the branch left no reading, when it left none. */
	public final unreadFile: String;

	/** The environment variable that names the shared cache instead of `_cacheName` under the scratch root. */
	private final _cacheVar: String;

	private final _cacheName: String;

	public function new(row: String, pendingFile: String, unreadFile: String, cacheVar: String, cacheName: String) {
		this.row = row;
		this.pendingFile = pendingFile;
		this.unreadFile = unreadFile;
		_cacheVar = cacheVar;
		_cacheName = cacheName;
	}

	/** The cache the readings are kept in, one entry per stamp, for every gate on this machine. */
	public inline function cache(): String {
		return cachePath(_cacheVar, _cacheName);
	}

	/** Whether this run's branch is still to leave its reading: a reading is awaited then, never measured a second time beside it. */
	public function pending(gate: GateTree): Bool {
		final marker: String = gate.log(pendingFile);
		return FileSystem.exists(marker) && File.getContent(marker) == gate.options.run;
	}

	/** Lift what an earlier run left — its announcement and its why — before this run decides whether it needs the branch. */
	public function reset(gate: GateTree): Void {
		for (name in [unreadFile, pendingFile]) {
			final file: String = gate.log(name);
			if (FileSystem.exists(file)) FileSystem.deleteFile(file);
		}
	}

	/** Announce this run's branch: from now on a row asking for the reading waits for it. */
	public function announce(gate: GateTree): Void {
		final granted: String = gate.branchProgress(row);
		if (FileSystem.exists(granted)) FileSystem.deleteFile(granted);
		File.saveContent(gate.log(pendingFile), gate.options.run);
	}

	/**
	 * The branch's row: `measure` (null when the reading is left, else why not) run, why it failed or threw left in the logs,
	 * and only then the announcement lifted, so a row waiting on it never sees the marker gone before the outcome is written.
	 */
	public function settle(gate: GateTree, measure: () -> Null<String>): Outcome {
		final why: Null<String> = try {
			measure();
		} catch (exception: Exception) {
			GateTree.clip(exception.message);
		};
		if (why != null) unread(gate, why);
		final marker: String = gate.log(pendingFile);
		if (FileSystem.exists(marker)) FileSystem.deleteFile(marker);
		return why == null ? Passed : Failed(why);
	}

	/**
	 * The reading for a row: `kept()` when it stands, else why this run found none, else — while the branch is announced — what
	 * it leaves once it lifts the announcement, else a measurement of the row's own (`measure`, as `settle` runs it); `missing`
	 * is the why of a branch that ended and left neither.
	 */
	public function read<T>(gate: GateTree, kept: () -> Null<T>, measure: () -> Null<String>, missing: String): BaseGot<T> {
		final held: Null<T> = kept();
		if (held != null) return Got(held);
		final failed: Null<String> = unreadWhy(gate);
		if (failed != null) return NotGot(failed);
		if (pending(gate)) {
			await(gate);
		} else {
			final why: Null<String> = measure();
			if (why != null) return NotGot(unread(gate, why));
		}
		final left: Null<T> = kept();
		return left != null ? Got(left) : NotGot(unreadWhy(gate) ?? missing);
	}

	/** Why this run found no reading, or null while none has failed: a second row never measures it again. */
	public function unreadWhy(gate: GateTree): Null<String> {
		final file: String = gate.log(unreadFile);
		return FileSystem.exists(file) ? File.getContent(file) : null;
	}

	/** `why`, left in the gate's logs for the rows of this run that ask next. */
	public function unread(gate: GateTree, why: String): String {
		File.saveContent(gate.log(unreadFile), why);
		return why;
	}

	/**
	 * Keep what a run over the checkout `tree` read as this row's entry for the commit `tree` stands at, in the cache under `root`:
	 * `fill` writes it into a staging directory under the stamp `stampOf` gives that commit. Null, else why nothing is kept: the tree
	 * holds more than its commit, or the entry could not be written. It never throws, since the run that offers a reading is judged
	 * without it.
	 */
	public function offer(
		tree: String, root: String, stampOf: (commit: String) -> String, fill: (staging: String, stamp: String) -> Void
	): Null<String> {
		return try {
			final commit: Null<String> = committedAt(tree);
			if (commit == null) {
				'$tree is not a clean checkout of a commit';
			} else {
				final cache: String = cachePath(_cacheVar, _cacheName, root);
				final stamp: String = stampOf(commit);
				BaseEngine.keep(cache, stamp, fill.bind(_, stamp));
				FileSystem.exists(Path.join([cache, stamp])) ? null : 'the entry of $commit was not written to $cache';
			}
		} catch (exception: Exception) {
			GateTree.clip(exception.message);
		};
	}

	/**
	 * Wait while the branch is announced: while it queues for its pool lease the row's budget does not run, and from the moment
	 * it rewrites its progress file (`announce` removed the last run's) the branch has the row's own limit; the whole wait is
	 * capped at `CEILING_FACTOR` limits so a dead pool still ends it.
	 */
	private function await(gate: GateTree): Void {
		final limit: Float = BranchWatch.idleOf([row]) / MS_PER_SECOND;
		final ceiling: Float = Timer.stamp() + limit * CEILING_FACTOR;
		var deadline: Float = ceiling;
		var granted: Bool = false;
		while (pending(gate) && Timer.stamp() < deadline) {
			if (!granted && FileSystem.exists(gate.branchProgress(row))) {
				granted = true;
				deadline = Math.min(ceiling, Timer.stamp() + limit);
			}
			Sleep.pause(POLL_MS);
		}
	}

	/**
	 * The one rule of a shared cache's place: the environment variable `cacheVar` when set, else `name` under `root`, by default
	 * the tools' persistent cache (`Land.cacheDir`), never the OS temp root, whose nightly purge empties an entry's files by age
	 * and keeps its directories.
	 */
	public static function cachePath(cacheVar: String, name: String, ?root: String): String {
		return Sys.getEnv(cacheVar) ?? Path.join([root ?? Land.cacheDir(Sys.getEnv), name]);
	}

	/** The programs a base reading depends on beside its commit: the compiler and the node on `PATH`, as each names its version. */
	public static function runtime(): String {
		return '${BaseEngine.toolchain()}\n${GateReuse.nodeVersion()}';
	}

	/** What a run's log says of the reading it offered as `row` of the next gate: kept, or `why` not. */
	public static function offered(row: String, why: Null<String>): String {
		return why == null ? '$row: kept for the next gate on this commit' : '$row: not kept for the next gate — $why';
	}

	/**
	 * The full commit `tree` is a checkout of, or null when the tree holds a change or an untracked file: what a run over it reads is
	 * then not the commit's. Throws when git cannot say.
	 */
	private static function committedAt(tree: String): Null<String> {
		final moved: String = cmd('git --no-optional-locks -C $tree status --porcelain').check().out;
		return moved == '' ? cmd('git -C $tree rev-parse HEAD').check().lines()[0] : null;
	}

}
