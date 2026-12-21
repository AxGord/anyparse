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
	 * `bin/apq` names the replacement of a retired name the launcher reads, an empty value included, and runs on: the
	 * tools of a tree from before the rename still hand those names to it.
	 */
	@:pin('guard')
	public function testTheLauncherWarnsOfARetiredKnob(): Void {
		final shim: String = Path.join([CliFixture.repoRoot(), 'bin', 'apq']);
		for (name in ['HXQ_BIN', 'HXQ_QUIET', 'HXQ_NODE_FLAGS']) {
			final run: Result = Command.of(['sh', shim, '--node-flags']).env(name, '').run();
			Assert.equals(0, run.status, '$name warns and runs');
			Assert.stringContains('$name is retired; set APQ_${name.substr(4)} instead', run.err);
		}
		Assert.equals('', Command.of(['sh', shim, '--node-flags']).env('APQ_NODE_FLAGS', '').run().err, 'the new spelling says nothing');
	}

	/**
	 * The bridge for a retired name the tools of an older tree still set: a warning naming the replacement, the value taken
	 * under the new name only when that one is unset.
	 */
	@:pin('control')
	@:killer('M-RETIRED-ENV-NOT-HANDED-OVER')
	public function testARetiredPinIsHandedOverOnlyWhenTheNewNameIsUnset(): Void {
		final adopted: Map<String, String> = [];
		final lone: Array<String> = RetiredEnv.handOver(
			['BIN'], name -> ['HXQ_BIN' => '/a.js'][name], (name, value) -> adopted[name] = value
		);
		Assert.same(['HXQ_BIN is retired; set APQ_BIN instead'], lone);
		Assert.equals('/a.js', adopted['APQ_BIN']);
		adopted.clear();
		final both: Array<String> = RetiredEnv.handOver(
			['BIN'], name -> ['HXQ_BIN' => '/a.js', 'APQ_BIN' => '/b.js'][name], (name, value) -> adopted[name] = value
		);
		Assert.equals(1, both.length, 'still warned');
		Assert.isFalse(adopted.exists('APQ_BIN'), 'the new name wins');
		Assert.same([], RetiredEnv.handOver(['BIN'], name -> null, (name, value) -> adopted[name] = value));
	}

}
