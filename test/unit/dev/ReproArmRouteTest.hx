package unit.dev;

import anyparse.grammar.json.JValueTools;
import haxe.PosInfos;
import unit.dev.WorkflowStates.WorkflowState;

using StringTools;

/**
 * The reproduce step's route for a symptom that is an arm's own: the pool hook refuses an arm run typed by hand, so the
 * `repro` prompt offers `repro_arm`, and the engine-run `repro_arm_check` runs the named arms on the base and records the
 * verdict as the repro row.
 */
@:nullSafety(Strict) final class ReproArmRouteTest extends Test {

	private static final WORKER: String = '.claude/workflows/slice-worker.yaml';

	public function testTheReproStepOffersAnArmRouteBesideTheTestRoute(): Void {
		withState('repro', repro -> {
			Assert.equals('repro_arm_check', repro.transitions['repro_arm']);
			Assert.equals('repro_check', repro.transitions['check']);
			Assert.isTrue(repro.text.contains('repro_arms'), 'the prompt names the key that carries the arm names');
		});
	}

	public function testAnArmVerdictOnTheBaseIsTheReproductionAndAnythingElseGoesBackToRepro(): Void {
		withState('repro_arm_check', check -> {
			Assert.equals('exec', check.fields['type']);
			Assert.equals('implement', WorkflowStates.nextOf(check, 0));
			Assert.equals('repro', WorkflowStates.nextOf(check, 20));
			Assert.equals('repro', WorkflowStates.nextOf(check, 15));
			Assert.equals('repro', check.fields['on_timeout']);
			Assert.notNull(JValueTools.at(check.loaded, 'resource.threads'), 'the arms run under the pool');
		});
	}

	public function testTheArmsRunOnTheUnchangedBaseAndWriteTheVerdictTheReviewerReads(): Void {
		withState('repro_arm_check', check -> {
			final command: String = check.fields['command'] ?? '';
			Assert.isTrue(
				command.contains('git diff --name-only "$$base" -- src tools/src test/testkit/arms'),
				'a source or arm-registry difference refuses the run'
			);
			Assert.isTrue(
				command.contains('git ls-files --others --exclude-standard -- src tools/src test/testkit/arms'), 'an untracked one too'
			);
			Assert.isTrue(
				command.contains('node bin/test.js --list-arms'),
				'an arm the registry does not declare is refused, not read as a reproduction'
			);
			Assert.isTrue(command.contains('no arm named'), 'the refusal names the arm');
			Assert.isTrue(command.contains('mutation-arm $$names $$flag'), 'the arms run through the dev tool');
			Assert.isTrue(command.contains('--check-apply'), 'rot can be read without a suite run');
			Assert.isTrue(command.contains('repro-verdict.txt'), 'the verdict is the repro row');
			Assert.isTrue(command.contains('reproduced: '), 'the verdict line a reviewer reads');
		});
	}

	/** The test route classifies its run with `dev mutation-verdict`, and a run of it that fails refuses the step (exit 15). */
	public function testTheTestRouteClassifiesThroughTheDevCommand(): Void {
		withState('repro_check', check -> {
			final command: String = check.fields['command'] ?? '';
			Assert.isTrue(command.contains('/bin/dev.js" mutation-verdict '), command);
			Assert.isTrue(command.contains('could not classify') && command.contains('exit 15;'), command);
		});
	}

	private static function withState(name: String, body: (state: WorkflowState) -> Void, ?pos: PosInfos): Void {
		WorkflowStates.with(WORKER, states -> body(WorkflowStates.named(states, name)), pos);
	}

}
