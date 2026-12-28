package unit.dev;

import dev.ReleaseRuns;

/** Which run of the release workflow speaks for a tag, and what a red one asks for. */
@:nullSafety(Strict) final class ReleaseRunsTest extends Test {

	/** A run the push of the tag started. */
	private static final PUSHED: ReleaseRun = run(false);

	/** A run started by hand, which skips npm. */
	private static final BY_HAND: ReleaseRun = run(true);

	@:pin('control')
	@:killer('M-RELEASE-RUN-OF-MOVED-TAG')
	public function testARunOfTheTagsEarlierPlaceDoesNotCount(): Void {
		inWorld(world -> {
			world.runs = [world.pushRun(7, 'earlier', 'completed', 'failure')];
			Assert.isNull(current(world));
			world.runs.unshift(world.pushRun(8, 'here', 'queued'));
			Assert.isNull(ReleaseRuns.current(world.world(), 'v1.2.0', 'here'));
			Assert.equals('8', current(world)?.id);
			Assert.equals(false, current(world)?.byHand);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-RUN-HAND-UNSEEN')
	public function testTheNewestRunStartedByHandSpeaksForTheTag(): Void {
		inWorld(world -> {
			world.runs = [
				world.handRun(10, 'completed', 'success'),
				world.handRun(9, 'completed', 'failure'),
				world.pushRun(8, 'here', 'completed', 'failure')
			];
			final found: Null<ReleaseRun> = current(world);
			Assert.equals('10', found?.id);
			Assert.equals(true, found?.green);
			Assert.equals(true, found?.byHand);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-RUN-HAND-OF-OTHER')
	public function testARunStartedByHandForALaterTagIsNotThisOnes(): Void {
		inWorld(world -> {
			world.runs = [
				world.handRun(10, 'completed', 'success'),
				world.pushRun(9, 'elsewhere', 'completed', 'failure'),
				world.pushRun(8, 'here', 'completed', 'failure')
			];
			Assert.equals('8', current(world)?.id);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-ADVICE-LATE-NPM')
	public function testARunThatPublishedIsNeverCalledUnpublished(): Void {
		final jobs: Array<ReleaseJob> = [job('npm', 'success'), job('haxelib', 'failure')];
		for (npmHas in [false, true]) {
			final advice: String = ReleaseRuns.advice(PUSHED, jobs, npmHas);
			Assert.stringContains('npm has the version', advice);
			Assert.stringContains('`rerun`', advice);
		}
	}

	@:pin('control')
	@:killer('M-RELEASE-ADVICE-BY-HAND')
	public function testARunWhoseNpmJobFailedThoughNpmHasTheVersionGoesOnByHand(): Void {
		final jobs: Array<ReleaseJob> = [job('npm', 'failure')];
		Assert.stringContains('`by_hand`, a run that skips npm', ReleaseRuns.advice(PUSHED, jobs, true));
		Assert.stringContains('npm does not show the version', ReleaseRuns.advice(PUSHED, jobs, false));
		Assert.stringContains('`rerun` the failed jobs', ReleaseRuns.advice(BY_HAND, [job('npm', 'skipped')], true));
	}

	/** The run of v1.1.0 standing at the commit `here`. */
	private static function current(world: ReleaseStandIn): Null<ReleaseRun> {
		return ReleaseRuns.current(world.world(), 'v1.1.0', 'here');
	}

	private static function job(name: String, conclusion: String): ReleaseJob {
		return { id: '1', name: name, conclusion: conclusion };
	}

	private static function run(byHand: Bool): ReleaseRun {
		return {
			id: '1',
			byHand: byHand,
			attempt: 1,
			finished: true,
			green: false,
			conclusion: 'failure',
			commit: 'here',
			url: ''
		};
	}

	private static function inWorld(use: ReleaseStandIn -> Void): Void {
		TempDir.with(dir -> use(new ReleaseStandIn(dir)));
	}

}
