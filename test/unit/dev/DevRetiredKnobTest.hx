package unit.dev;

import dev.Dev;
import unit.cli.CliFixture;

/**
 * `dev`: a retired `HXQ_` spelling of a knob it reads, the engine pin included, still set, stops every subcommand and
 * names the `APQ_` one.
 */
@:nullSafety(Strict) final class DevRetiredKnobTest extends Test {

	@:pin('control')
	@:killer('M-DEV-RETIRED-ENV-UNGUARDED')
	public function testARetiredHookPathStopsEverySubcommand(): Void {
		var status: Int = -1;
		var err: String = '';
		CliFixture.always(() -> Sys.putEnv('HXQ_GATE_HOOK', null), () -> {
			Sys.putEnv('HXQ_GATE_HOOK', '/nowhere/hook.sh');
			err = CliFixture.captureStderr(() -> CliFixture.captureStdout(() -> status = Dev.run(['--help'])));
		});
		Assert.equals(2, status, 'a refusal, not the help');
		Assert.stringContains('HXQ_GATE_HOOK is no longer read; set APQ_GATE_HOOK instead', err);
	}

	/** The retired engine pin stops every subcommand too: no tool of a tree still hands it to `dev`, so one left set is a mistake. */
	@:pin('control')
	@:killer('M-DEV-RETIRED-PIN-SILENT')
	public function testARetiredEnginePinStopsEverySubcommand(): Void {
		var status: Int = -1;
		var err: String = '';
		CliFixture.always(() -> Sys.putEnv('HXQ_BIN', null), () -> {
			Sys.putEnv('HXQ_BIN', '/nowhere/apq.js');
			err = CliFixture.captureStderr(() -> CliFixture.captureStdout(() -> status = Dev.run(['--help'])));
		});
		Assert.equals(2, status, 'a refusal, not the help');
		Assert.stringContains('HXQ_BIN is no longer read; set APQ_BIN instead', err);
	}

}
