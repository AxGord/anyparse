package unit.dev;

import dev.BranchWatch;
import dev.GateLint;

/** `dev.BranchWatch`: a row's limit is above the time an honest run of the row takes on a loaded pool. */
@:nullSafety(Strict) final class BranchWatchTest extends Test {

	private static inline final MS_PER_MINUTE: Int = 60 * 1000;

	/**
	 * The p90 of what each row's lease took in the pool's own history, in minutes: a lint is the whole tree with the compiler oracle, and
	 * `base-lint` and `lint` take what a lint takes. The suite and corpus rows are measured together as one branch.
	 */
	private static final TYPICAL_MINUTES: Map<String, Int> = [
		'suite' => 20,
		'corpus' => 20,
		'base' => 8,
		'jvm' => 18,
		'kits' => 2,
		'arms' => 7,
		'lint' => 26,
		'base-lint' => 26
	];

	/**
	 * A row cut at its typical run costs a whole regate each time the pool is a little slower: every measured row's limit,
	 * and a lint's own, is twice its typical or more.
	 */
	@:pin('guard')
	public function testARowsLimitIsWellAboveItsTypicalRun(): Void {
		for (row => typical in TYPICAL_MINUTES) Assert.isTrue(BranchWatch.idleOf([row]) >= 2 * typical * MS_PER_MINUTE, row);
		Assert.isTrue(GateLint.LINT_TIMEOUT_MS >= 2 * (TYPICAL_MINUTES['lint'] ?? 0) * MS_PER_MINUTE, 'lint timeout');
	}

	/** The infra4 row waits for the base lint and then runs lints of its own, none of which its watch can see into. */
	@:pin('guard')
	public function testTheInfra4LimitCoversTheBaseLintAndALintOfItsOwn(): Void {
		final needed: Int = BranchWatch.idleOf(['base-lint']) + GateLint.LINT_TIMEOUT_MS;
		Assert.isTrue(BranchWatch.idleOf(['infra4']) >= needed, 'infra4: ${BranchWatch.idleOf(['infra4'])} ms, needs $needed');
	}

	/** The lint row's limit covers its two lints in turn, each at its own limit: a lint killed there is no stall of the branch. */
	@:pin('guard')
	public function testTheLintRowsLimitCoversALintAtItsOwnLimit(): Void {
		Assert.isTrue(BranchWatch.idleOf(['lint']) >= 2 * GateLint.LINT_TIMEOUT_MS);
	}

}
