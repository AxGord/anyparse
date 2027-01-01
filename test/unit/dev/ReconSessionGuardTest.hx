package unit.dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import unit.dev.WorkflowStates.WorkflowState;

@:nullSafety(Strict) final class ReconSessionGuardTest extends Test {

	@:pin('guard')
	public function testMissingSessionReturnsToRecon(): Void {
		WorkflowExec.withEngine(root -> {
			final pipeline: String = '.claude/workflows/slice-pipeline.yaml';
			final route: Null<WorkflowState> = WorkflowStates.of(root, pipeline)['recon_executor'];
			final env: JValue = JValueTools.field(route?.loaded, 'env') ?? JNull;
			final bound: JValue = WorkflowExec.object(['MODEL' => '{{context.model_recon}}', 'S' => '{{context.recon_session}}']);
			utest.Assert.isTrue(JValueTools.equals(bound, env), 'the guard reads the model and the session of the context');
			final reply: JValue = WorkflowExec.run(root, pipeline, 'recon_executor', {
				cwd: Sys.getCwd(),
				env: [],
				visits: [],
				context: ['model_recon' => 'codex:test', 'recon_session' => '']
			});
			utest.Assert.equals('recon', JValueTools.stringAt(reply, 'target'));
			utest.Assert.stringContains(
				'start the slice-recon session, then transition started with set: {recon_session: <its id>}', WorkflowExec.printed(reply)
			);
		});
	}

}
