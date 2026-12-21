package unit.dev;

import dev.Dev;
import unit.cli.CliFixture;

/**
 * `dev`: a retired `HXQ_` spelling of a knob it reads, still set, stops
 * every subcommand (the engine pin only warns) and names the `APQ_` one.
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

	/** The retired engine pin is never silently ignored: the subcommand runs and stderr names the pin that replaced it. */
	@:pin('control')
	@:killer('M-DEV-RETIRED-PIN-SILENT')
	public function testARetiredEnginePinWarnsAndRuns(): Void {
		var status: Int = -1;
		var err: String = '';
		final saved: Null<String> = Sys.getEnv('APQ_BIN');
		CliFixture.always(() -> {
			Sys.putEnv('HXQ_BIN', null);
			Sys.putEnv('APQ_BIN', saved);
		}, () -> {
			Sys.putEnv('HXQ_BIN', '/nowhere/apq.js');
			err = CliFixture.captureStderr(() -> CliFixture.captureStdout(() -> status = Dev.run(['--help'])));
		});
		Assert.equals(0, status, 'the help still runs');
		Assert.stringContains('warning: HXQ_BIN is retired; set APQ_BIN instead', err);
	}

}
