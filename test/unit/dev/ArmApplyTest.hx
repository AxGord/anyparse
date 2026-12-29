package unit.dev;

import anyparse.grammar.haxe.format.HaxeFormatConfigDiagnostics;
import anyparse.query.Cli;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/**
 * A run of `dev mutation-arm` inside the suite's process leaves that process's environment as it was: a shard runs the
 * classes after it in the same process, and one of them reads what the run would have left set.
 */
@:nullSafety(Strict) final class ArmApplyTest extends Test {

	/** `mutation-arm` silences the config report for the engines it starts; the report of a later test is still printed. */
	@:pin('control')
	@:killer('M-ARM-APPLY-SILENCE-LEAKS')
	public function testAConfigReportIsPrintedAfterAnArmRun(): Void {
		afterArmRun(dir -> {
			Assert.isNull(Sys.getEnv(HaxeFormatConfigDiagnostics.SILENCE_VAR), 'a variable that was unset is unset again');
			final config: String = dir.file('hxformat.json');
			File.saveContent(config, '{"noSuchKnob": 1}');
			final source: String = dir.file('A.hx');
			File.saveContent(source, 'class A {}\n');
			final stderr: String = CliFixture.captureStderr(() -> Cli.run(['fmt', '--list', source]));
			Assert.isTrue(stderr.contains('noSuchKnob'), 'the config report is silenced: $stderr');
		});
	}

	/** Run `body` in the scratch directory of an arm run that applied its cut, started with the silence variable unset. */
	private static function afterArmRun(body: TempDir -> Void): Void {
		TempDir.with(dir -> CliFixture.withEnvironment([HaxeFormatConfigDiagnostics.SILENCE_VAR => null], () -> {
			final repo: String = dir.file('repo');
			FileSystem.createDirectory(Path.join([repo, 'src/a']));
			FileSystem.createDirectory(Path.join([repo, 'test/testkit/arms']));
			File.saveContent(
				Path.join([repo, 'src/a/B.hx']), 'package a;\n\nclass B {\n\n\tpublic static function f():Int {\n\t\treturn 1;\n\t}\n\n}\n'
			);
			File.saveContent(
				Path.join([repo, 'test/testkit/arms/a.json']),
				'{"arms": [{"name": "M-X", "type": "a.B", "method": "f", "find": "return 1;", "replace": "return 2;"}]}'
			);
			Assert.equals(0, ArmApply.applyOnly(repo, ['M-X']), 'the cut applies, so the run reached the engine');
			body(dir);
		}));
	}

}
