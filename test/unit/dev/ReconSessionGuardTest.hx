package unit.dev;

import devkit.Command;
import unit.dev.WorkflowRoutes.WorkflowState;

@:nullSafety(Strict) final class ReconSessionGuardTest extends Test {

	@:pin('guard')
	public function testMissingSessionReturnsToRecon(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf('.claude/workflows/slice-pipeline.yaml');
		final route: Null<WorkflowState> = states['recon_executor'];
		if (route == null) {
			utest.Assert.fail('missing recon executor');
			return;
		}
		final command: String = WorkflowRoutes.blockOf(route, 'command');
		final result: devkit.Result = Command.of(['sh', '-c', command]).env('MODEL', 'codex:test').env('S', '').run();
		utest.Assert.equals('recon', WorkflowRoutes.nextOf(route, result.status ?? -1));
		utest.Assert.stringContains(
			'start the slice-recon session, then transition started with set: {recon_session: <its id>}', result.out
		);
		utest.Assert.stringContains('    env:\n      MODEL: "{{context.model_recon}}"\n      S: "{{context.recon_session}}"', route.text);
	}

}
