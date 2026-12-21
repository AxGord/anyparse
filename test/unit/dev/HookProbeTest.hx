package unit.dev;

import dev.HookProbe;
import devkit.Command;
import sys.io.File;
import unit.cli.CliFixture;

/** `dev gate-probe` and `dev lint-warn-probe` drive the hook their `APQ_` variable names, instead of the tree's own copy. */
@:nullSafety(Strict) final class HookProbeTest extends Test {

	/** The status a probe answers when it finds no hook to drive. */
	private static inline final NO_HOOK: Int = 77;

	public function testTheGateProbeDrivesTheHookItsVariableNames(): Void {
		Assert.notEquals(NO_HOOK, probeWith('APQ_GATE_HOOK', HookProbe.gate), 'the named hook is driven');
	}

	public function testTheLintWarnProbeDrivesTheHookItsVariableNames(): Void {
		Assert.notEquals(NO_HOOK, probeWith('APQ_LINT_WARN_HOOK', HookProbe.lintWarn), 'the named hook is driven');
	}

	/** `probe` over an empty tree with `variable` naming a hook that reads its payload and says nothing. */
	private static function probeWith(variable: String, probe: Array<String> -> Int): Int {
		var status: Int = -1;
		TempDir.with(dir -> {
			final hook: String = dir.file('hook.sh');
			File.saveContent(hook, '#!/bin/sh\ncat > /dev/null\n');
			Command.of(['chmod', '+x', hook]).run().check();
			final saved: Null<String> = Sys.getEnv(variable);
			CliFixture.always(() -> Sys.putEnv(variable, saved), () -> {
				Sys.putEnv(variable, hook);
				CliFixture.captureStdout(() -> status = probe(['--repo', dir.file('')]));
			});
		});
		return status;
	}

}
