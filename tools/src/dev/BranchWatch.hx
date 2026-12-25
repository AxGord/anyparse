package dev;

import devkit.Command;

/**
 * The one answer to "how long may a gate branch go without starting a row before it is cut": each row's limit is a few
 * times the slowest honest run of the row on a loaded pool, never at or below it (the pool's own history of a row, `wf pool_status`,
 * is the reading), since a row's own commands print nothing until they end (the base row
 * is a base checkout's build and whole suite, `BaseSuite`, and the suite and corpus rows may wait for it; the infra4 row may
 * wait for the base-lint row, `BaseLint`, before its own lints, one lint at most `GateLint.LINT_TIMEOUT_MS` each, and its own
 * leases' waits are invisible to its watch, so its limit is that of the whole branch run), and a
 * branch's limit is the longest of its rows'. The suite row is also watched shard by shard (`Shard.IDLE_MS`), and the
 * arms row rewrites the progress file as each track ends, so its limit bounds the gap between tracks, not the run.
 */
@:nullSafety(Strict) final class BranchWatch {

	/** The environment variable whose value, in milliseconds, replaces every limit: how a test makes a stand-in branch stall quickly. */
	public static final IDLE_VAR: String = 'SLICE_GATE_IDLE_MS';

	private static inline final MS_PER_MINUTE: Int = 60 * 1000;

	/** The limit of a row `LIMITS` does not name, in minutes. */
	private static inline final DEFAULT_MINUTES: Int = 20;

	private static inline final BRANCH_TIMEOUT_MS: Int = 2 * 60 * 60 * 1000;

	/** The limit of each gate row, in minutes. */
	private static final LIMITS: Map<String, Int> = [
		'suite' => 60,
		'lists' => 5,
		'base' => 40,
		'corpus' => 45,
		'fmt' => 10,
		'lint' => 120,
		'jvm' => 40,
		'infra4' => 120,
		'base-lint' => 60,
		'scrub' => 10,
		'artifacts' => 5,
		'kits' => 15,
		'arms' => 45,
		SliceGate.AUTO_ROW => 60
	];

	/** How long the branch running `rows` may go without starting a row before it is cut, in milliseconds. */
	public static function idleOf(rows: Array<String>): Int {
		final declared: Int = Std.parseInt(Sys.getEnv(IDLE_VAR) ?? '') ?? 0;
		if (declared > 0) return declared;
		var minutes: Int = 0;
		for (name in rows) minutes = Std.int(Math.max(minutes, LIMITS[name] ?? DEFAULT_MINUTES));
		return minutes * MS_PER_MINUTE;
	}

	/** Automatic mutation uses the verdict watchdog as its only timeout. */
	public static function watchBranch(command: Command, rows: Array<String>, progress: String, wallMs: Int = BRANCH_TIMEOUT_MS): Command {
		final automatic: Bool = rows.contains(SliceGate.AUTO_ROW);
		final watched: Command = command.timeout(automatic ? anyparse.proc.ProcessSpawn.IDLE_ONLY : wallMs)
			.watched(BranchWatch.idleOf(rows), progress, !automatic);
		return automatic ? watched.tethered() : watched;
	}

}
