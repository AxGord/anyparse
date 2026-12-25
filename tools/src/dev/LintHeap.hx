package dev;

import devkit.Command;
import devkit.MachineMemory;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/** Where a lint's peak heap stands against its budget. */
enum HeapVerdict {

	Within;

	/** Above the warn share of the budget. */
	Warn;

	/** Above the budget: the land is red. */
	Over;

}

/**
 * The one answer to "which node flags does a whole-tree lint spawn run with, and how does its row say it died of the node heap
 * limit": the lint's spawn gets an old space above node's default, which a lint of `src` and `test` outgrew, and a row names a
 * heap death instead of a bare exit status.
 */
@:nullSafety(Strict) final class LintHeap {

	/** The share of the budget above which a peak is a warning. */
	public static inline final WARN_SHARE: Float = 0.7;

	/**
	 * The MiB one lint of the repository holds at its peak where the machine's memory is bounded: its engine, or
	 * `BOUNDED_COMPILES` compiles of its oracle beside it, one of them the largest configuration's.
	 */
	public static inline final MEMORY_MIB: Int = 9 * 1024;

	/**
	 * The environment variable the launcher reads its node flags from (`node_flags` in `bin/apq`).
	 */
	public static final NODE_FLAGS_VAR: String = 'APQ_NODE_FLAGS';

	/** The node flags the shim gives a run naming none (`node_flags` in `bin/apq`): node's own old space, a user's run's limit. */
	public static final SHIM_FLAGS: String = '--max-semi-space-size=64';

	/** The environment variable naming the directory the probe leaves each node process's peak live heap in. */
	public static final OUT_VAR: String = 'ANYPARSE_LINT_HEAP_OUT';

	/** The probe under a tree's root: preloaded, it reads a node process's peak live heap; run as a script, node's heap limit. */
	public static final PROBE: String = 'tools/lint-heap-probe.cjs';

	/** The old space of a lint, in MiB, on a machine whose memory nothing bounds. */
	private static inline final OLD_SPACE_MIB: Int = 12 * 1024;

	/** The old space of a lint, in MiB, where memory is bounded: above what a lint keeps live, and inside `MEMORY_MIB`. */
	private static inline final BOUNDED_OLD_SPACE_MIB: Int = 6 * 1024;

	private static inline final BYTES_PER_MIB: Float = 1024 * 1024;
	private static inline final PERCENT: Float = 100;

	/** The compiles a lint's oracle runs at once where memory is bounded, however many threads the lint has. */
	private static inline final BOUNDED_COMPILES: Int = 2;

	/** What node writes to its standard error when it runs out of heap. */
	private static final HEAP_DEATH: EReg = ~/JavaScript heap out of memory|scavenge might not succeed/;

	/** The variable that bounds the compiles a lint's oracle runs at once. */
	private static final COMPILES_VAR: String = 'APQ_ORACLE_PARALLEL';

	/**
	 * The node flags of a whole-tree lint: the shim's default young generation and an old space above node's default, so a
	 * gate never dies before it has measured; the budget, not this flag, is what the lint is held to. Where the machine's memory
	 * is bounded the old space is smaller, for a collector that puts a collection off takes memory the machine does not have.
	 */
	public static inline function flags(): String {
		return '$SHIM_FLAGS --max-old-space-size=${MachineMemory.bound() == null ? OLD_SPACE_MIB : BOUNDED_OLD_SPACE_MIB}';
	}

	/** Whether `err`, the standard error of a node process, is the fatal line of one that ran out of heap. */
	public static inline function diedOnHeap(err: String): Bool {
		return HEAP_DEATH.match(err);
	}

	/** Where a peak of `peak` MiB stands against a budget of `budget` MiB. */
	public static inline function verdictOf(peak: Float, budget: Float): HeapVerdict {
		return if (peak > budget) Over else if (peak > budget * WARN_SHARE) Warn else Within;
	}

	/**
	 * `lint`, to run with `flags` as the shim's node flags and, where the machine's memory is bounded, `BOUNDED_COMPILES` compiles
	 * at once unless the caller's environment names a count, under the names its tree reads them by (`LauncherEnv`).
	 */
	public static function spawn(lint: Command, renamed: Bool = true): Command {
		final free: Bool = MachineMemory.bound() == null || (Sys.getEnv(COMPILES_VAR) ?? '') != '';
		final held: Command = free ? lint : LauncherEnv.pin(lint, COMPILES_VAR, '$BOUNDED_COMPILES', renamed);
		return LauncherEnv.pin(held, NODE_FLAGS_VAR, flags(), renamed);
	}

	/**
	 * How `run` ended, for a row: a node heap death says so, else its exit status or the signal that ended it, with the failure
	 * text the run carries.
	 */
	public static function endOf(run: Result): String {
		if (diedOnHeap(run.err)) return 'killed by the node heap limit';
		final status: String = run.status == null ? 'ended by a signal' : 'exited ${run.status}';
		return run.failure == '' ? status : '$status, ${run.failure}';
	}

	/** Whether the standard error file `errLog` holds a node heap death: a gate's logged commands write their standard error there. */
	public static function diedOnHeapIn(errLog: String): Bool {
		return FileSystem.exists(errLog) && diedOnHeap(File.getContent(errLog));
	}

	/**
	 * `lint` with the probe of `tree` preloaded into each of its node processes, which leaves its peak live heap in the
	 * directory `out`; a tree without the probe runs `lint` as it is.
	 */
	public static function measured(lint: Command, tree: String, out: String): Command {
		final probe: String = Path.join([tree, PROBE]);
		return FileSystem.exists(probe) ? lint.env('NODE_OPTIONS', '--require "$probe"').env(OUT_VAR, out) : lint;
	}

	/**
	 * The largest peak live heap, in MiB, the node processes of a measured run left in the directory `out`, which is then
	 * removed; null when none left one (a run that died, or a tree without the probe).
	 */
	public static function peakIn(out: String): Null<Float> {
		if (!FileSystem.exists(out)) return null;
		var peak: Null<Float> = null;
		for (name in FileSystem.readDirectory(out)) {
			final file: String = Path.join([out, name]);
			final bytes: Float = Std.parseFloat(File.getContent(file));
			FileSystem.deleteFile(file);
			if (!Math.isNaN(bytes)) peak = Math.max(peak ?? 0, bytes / BYTES_PER_MIB);
		}
		FileSystem.deleteDirectory(out);
		return peak;
	}

	/**
	 * The budget in MiB: the heap limit node reports on this machine under the shim's default flags, read by running the
	 * probe `probe` now; null when it reports none.
	 */
	public static function budget(probe: String): Null<Float> {
		final run: Result = Command.of(['node', SHIM_FLAGS, probe]).run();
		final bytes: Float = Std.parseFloat(run.out);
		return run.ok && bytes > 0 ? bytes / BYTES_PER_MIB : null;
	}

	/** A peak against its budget, for a row or a line: `peaked at P MiB of live heap, S% of the B MiB budget`. */
	public static function line(peak: Float, budget: Float): String {
		return 'peaked at ${Math.round(peak)} MiB of live heap, ${Math.round(peak / budget * PERCENT)}% of the ${Math.round(budget)}'
			+ ' MiB budget';
	}

	/** Why no lint of the repository can run on this machine, for a row; null when one can. */
	public static function refusal(): Null<String> {
		final why: Null<String> = MachineMemory.refusal(MEMORY_MIB);
		return why == null ? null : 'a lint $why';
	}

}
