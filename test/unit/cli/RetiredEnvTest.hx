package unit.cli;

import anyparse.query.Cli;
import anyparse.query.cli.RetiredEnv;
import devkit.Command;
import devkit.Result;
import haxe.io.Path;

/**
 * The retired `HXQ_` environment names: a process that reads a knob refuses to start while its old spelling is set, and
 * names the `APQ_` spelling that replaced it.
 */
@:nullSafety(Strict) final class RetiredEnvTest extends Test {

	@:pin('control')
	@:killer('M-RETIRED-ENV-IGNORED')
	public function testARetiredNameStillSetIsRefusedWithItsReplacement(): Void {
		function lookup(env: Map<String, String>): String -> Null<String> {
			return name -> env[name];
		}
		final refused: Null<String> = RetiredEnv.refusal(RetiredEnv.ENGINE, lookup(['HXQ_PROGRESS' => '1']));
		Assert.equals('HXQ_PROGRESS is no longer read; set APQ_PROGRESS instead', refused);
		Assert.notNull(RetiredEnv.refusal(RetiredEnv.ENGINE, lookup(['HXQ_SOURCE_MAX_LINES' => ''])), 'an empty value is still set');
		Assert.isNull(RetiredEnv.refusal(RetiredEnv.ENGINE, lookup(['APQ_PROGRESS' => '1'])), 'the new spelling is no refusal');
		Assert.isNull(RetiredEnv.refusal(RetiredEnv.ENGINE, lookup([])), 'nothing set');
	}

	@:pin('control')
	@:killer('M-CLI-RETIRED-ENV-UNGUARDED')
	public function testTheEngineRefusesARetiredKnobBeforeAnyCommand(): Void {
		var status: Int = -1;
		var err: String = '';
		CliFixture.always(() -> Sys.putEnv('HXQ_NO_PROGRESS', null), () -> {
			Sys.putEnv('HXQ_NO_PROGRESS', '1');
			err = CliFixture.captureStderr(() -> CliFixture.captureStdout(() -> status = Cli.entry(['--help'])));
		});
		Assert.equals(2, status, 'a usage refusal, not the help');
		Assert.stringContains('set APQ_NO_PROGRESS instead', err);
	}

	/**
	 * `bin/apq` refuses to run while a retired name of a knob it reads is set, an empty value included, and names the
	 * replacement; the new spelling alone says nothing.
	 */
	@:pin('guard')
	public function testTheLauncherRefusesARetiredKnob(): Void {
		final shim: String = Path.join([CliFixture.repoRoot(), 'bin', 'apq']);
		for (name in [
			'HXQ_BIN',
			'HXQ_QUIET',
			'HXQ_AUTO_REBUILD',
			'HXQ_SHARED_REBUILD',
			'HXQ_NODE_FLAGS',
			'HXQ_CODE_CACHE'
		]) {
			final run: Result = Command.of(['sh', shim, '--node-flags']).env(name, '').run();
			Assert.equals(2, run.status, '$name is refused');
			Assert.stringContains('$name is no longer read; set APQ_${name.substr(4)} instead', run.err);
		}
		Assert.equals('', Command.of(['sh', shim, '--node-flags']).env('APQ_NODE_FLAGS', '').run().err, 'the new spelling says nothing');
	}

}
