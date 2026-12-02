package dev;

import devkit.Command;
import devkit.Result;
import sys.FileSystem;
import sys.io.File;

/**
 * The one answer to "which node flags does a whole-tree lint spawn run with, and how does its row say it died of the node heap
 * limit": the lint's spawn gets an old space above node's default, which a lint of `src` and `test` outgrew, and a row names a
 * heap death instead of a bare exit status.
 */
@:nullSafety(Strict)
final class LintHeap {

	/** The environment variable the `hxq` shim reads its node flags from (`node_flags` in `bin/apq`). */
	public static final NODE_FLAGS_VAR: String = 'HXQ_NODE_FLAGS';

	/** The node flags of a whole-tree lint: the shim's default young generation and an old space above node's default. */
	public static final FLAGS: String = '--max-semi-space-size=64 --max-old-space-size=12288';

	/** What node writes to its standard error when it runs out of heap. */
	private static final HEAP_DEATH: EReg = ~/JavaScript heap out of memory|scavenge might not succeed/;

	/** `lint`, to run with `FLAGS` as the shim's node flags. */
	public static inline function spawn(lint: Command): Command {
		return lint.env(NODE_FLAGS_VAR, FLAGS);
	}

	/** Whether `err`, the standard error of a node process, is the fatal line of one that ran out of heap. */
	public static inline function diedOnHeap(err: String): Bool {
		return HEAP_DEATH.match(err);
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

}
