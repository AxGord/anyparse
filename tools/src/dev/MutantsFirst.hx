package dev;

import dev.MutantRecheck.MutantRunRecord;

using StringTools;

/**
 * `dev slice-gate <worktree> --mutants`: the one answer to "which of a slice's own generated mutants are still open before its
 * gate". It runs the build and the `mutation-auto` row alone and hands the open ones back, so a slice learns of them without the
 * gate's other rows. The gate still runs the row whole, and that reading is the verdict.
 */
@:nullSafety(Strict) final class MutantsFirst {

	/** No mutant is open. */
	public static inline final CLEAR: Int = 0;

	/** Some are, each on a line of its own. */
	public static inline final OPEN: Int = 1;

	/** The run answered nothing, and the gate is the one to say why. */
	public static inline final UNANSWERED: Int = 2;

	public static final FLAG: String = '--mutants';

	/** In the gate's logs: every row of the last run. The gate's own row keeps the log a reviewer reads. */
	public static final LOG: String = 'mutants-first.log';

	/** Runs `row`, the build and the `mutation-auto` row of `gate`, unless the slice makes no mutant, which asks for no build. */
	public static function run(gate: GateTree, row: () -> Void): Int {
		switch MutantOperators.planOf(gate.tree, gate.tree, gate.base, 'HEAD') {
			case Left(why):
				Sys.println('mutants: no plan: ${GateTree.clip(why)}');
				return UNANSWERED;
			case Right(plan) if (plan.mutants.length == 0):
				Sys.println('mutants: the change makes none');
				return CLEAR;
			case Right(_):
		}
		row();
		Sys.println(gate.summary.table());
		if (gate.summary.passed()) return CLEAR;
		final open: Array<String> = openOf(MutantRecheck.read(gate.log(MutantRecheck.FILE)), gate.git(['rev-parse', 'HEAD']).trim());
		if (open.length == 0) return UNANSWERED;
		Sys.println('open: ${open.length} (every row in ${gate.log(LOG)})');
		for (line in open) Sys.println(line);
		return OPEN;
	}

	/** What `record` leaves open of the commit `head`: nothing when its last run was of another commit, so this one never ended. */
	public static function openOf(record: Null<MutantRunRecord>, head: String): Array<String> {
		return record?.lastTip == head ? record?.open ?? [] : [];
	}

}
