package unit;

import dev.Binaries;
import devkit.Cmd.cmd;
import devkit.Result;
import devkit.TempDir;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import utest.Assert;
import utest.Test;

using StringTools;

/** The real discovery build resolves automatic targets while retaining hand-arm validation. */
@:nullSafety(Strict) final class TestDiscoveryAutoKillerTest extends Test {

	@:pin('control')
	@:killer('M-AUTO-KILLER-TREATED-AS-HAND')
	public function testDiscoveryAcceptsAMixedPinAndReportsInvalidAutomaticTargets(): Void {
		TempDir.with(dir -> {
			final root: String = CliFixture.repoRoot();
			final registry: String = dir.file('testkit/TestRegistry.hx');
			FileSystem.createDirectory(Path.directory(registry));
			File.copy(Path.join([root, 'test/testkit/TestRegistry.hx']), registry);
			FileSystem.createDirectory(dir.file('testkit/arms'));
			File.saveContent(
				dir.file('testkit/arms/example.json'),
				'{"arms":[{"name":"M-HAND","type":"example.Subject","method":"value","force":"0","note":"Replace the score the fixture '
				+ 'observes."}]}'
			);
			FileSystem.createDirectory(dir.file('example'));
			File.saveContent(
				dir.file('example/Subject.hx'),
				'package example; class Subject { public static function value(): Int return 7; }'
				+ ' class Secondary { public static function value(): Int return 1; }'
			);
			final valid: Result = build(dir, root, 'auto:example.Subject.Secondary.value');
			Assert.isTrue(valid.ok, valid.out + valid.err);
			if (valid.ok) {
				final pins: Result = cmd('node ${dir.file('discovery.js')} --list-pins').at(root).run();
				Assert.isTrue(pins.ok, pins.out + pins.err);
				Assert.isTrue(
					pins.out.contains('example.OnlyTest#testValue :: control :: auto:example.Subject.Secondary.value,M-HAND'), pins.out
				);
			}
			final malformed: Result = build(dir, root, 'auto:example.Subject.Secondary..value');
			Assert.isFalse(malformed.ok);
			Assert.isTrue(malformed.err.contains('malformed automatic killer'), malformed.err);
			final missing: Result = build(dir, root, 'auto:example.Subject.Secondary.absent');
			Assert.isFalse(missing.ok);
			Assert.isTrue(missing.err.contains('must name a method declared by a class'), missing.err);
		});
	}

	private static function build(dir: TempDir, root: String, target: String): Result {
		File.saveContent(dir.file('example/OnlyTest.hx'), [
			'package example;',
			'class OnlyTest extends utest.Test {',
			'@:pin("control") @:killer("$target", "M-HAND")',
			'public function testValue() utest.Assert.equals(1, Subject.Secondary.value());',
			'}'
		].join('\n'));
		return cmd('haxe test-js-common.hxml ${Binaries.CODEGEN} -cp ${dir.file('.')} -js ${dir.file('discovery.js')}').at(root).run();
	}

}
