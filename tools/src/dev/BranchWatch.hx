package dev;

import devkit.Command;

/**
 * The one answer to "how long may a gate branch stay silent before it is cut": silence is no change of the branch's progress file, which
 * names each row as it starts, each test of a suite a row runs (the suite, the base's, the one the reach recording runs), each look of a
 * row that waits for a base branch (`BranchSign`), and each track of the arms row as it ends. A limit so bounds a step that says nothing,
 * never the length of a run: a build, a lint, the corpus sweeps. Each row's limit is a few times the slowest honest run of such a step
 * on a loaded pool, never at or below it (the pool's own history of a row, `wf pool_status`, is the reading); a lint is one step, at most
 * `GateLint.LINT_TIMEOUT_MS`, and the infra4 row's own leases' waits are invisible to its watch, so its limit is that of the whole
 * branch run. A branch's limit is the longest of its rows'. A suite is
 * also watched shard by shard (`Shard.IDLE_MS`), so one that hangs ends
 * there, sooner, with its test named.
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

	/**
	 * How long the branch running `rows` may leave its progress file unchanged before it is cut, in milliseconds: the limit of a whole
	 * branch run when it `leasesItself`, since its waits for the pool leave no sign.
	 */
	public static function idleOf(rows: Array<String>, leasesItself: Bool = false): Int {
		final declared: Int = Std.parseInt(Sys.getEnv(IDLE_VAR) ?? '') ?? 0;
		if (declared > 0) return declared;
		if (leasesItself) return BRANCH_TIMEOUT_MS;
		var minutes: Int = 0;
		for (name in rows) minutes = Std.int(Math.max(minutes, LIMITS[name] ?? DEFAULT_MINUTES));
		return minutes * MS_PER_MINUTE;
	}

	/** Automatic mutation uses the verdict watchdog as its only timeout. */
	public static function watchBranch(
		command: Command, rows: Array<String>, progress: String, wallMs: Int = BRANCH_TIMEOUT_MS, leasesItself: Bool = false
	): Command {
		final automatic: Bool = rows.contains(SliceGate.AUTO_ROW);
		final watched: Command = command.timeout(automatic ? anyparse.proc.ProcessSpawn.IDLE_ONLY : wallMs)
			.watched(idleOf(rows, leasesItself), progress, !automatic);
		return automatic ? watched.tethered() : watched;
	}

}
