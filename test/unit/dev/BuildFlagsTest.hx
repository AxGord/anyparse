package unit.dev;

import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.util.Compare;
import dev.Binaries;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import testkit.TestConfigs;

using Lambda;
using StringTools;

/**
 * The split between a real build and the typecheck the compiler oracle runs: every build leaf of `Binaries.HXMLS` carries
 * `-D analyzer-optimize`, the typecheck leaf `Binaries.checkOf` names carries the same flags without it, and `apq.json`
 * declares the typecheck leaf to the oracle, never the build leaf.
 */
@:nullSafety(Strict) final class BuildFlagsTest extends Test {

	/** The line that makes a typecheck leaf write nothing, whoever runs it by hand. */
	private static final TYPECHECK_ONLY: String = '--no-output';

	private static final CODEGEN: String = Binaries.CODEGEN.join(' ');

	/** What keeps a write a closure makes to a local inside a call the local is appended to after; `AppendAfterCallTest` runs the shape. */
	private static final NO_FUSION: String = '-D analyzer-no-user-var-fusion';

	public function testEveryBuildLeafCarriesTheCodegenFlagAndNoTypecheckLeafDoes(): Void {
		for (leaf in Binaries.HXMLS) {
			Assert.contains(CODEGEN, flags(leaf), '$leaf is a real build');
			Assert.notContains(CODEGEN, flags(Binaries.checkOf(leaf)), '${Binaries.checkOf(leaf)} is a typecheck');
		}
	}

	public function testATypecheckLeafIsItsBuildLeafWithoutTheCodegenFlag(): Void {
		for (leaf in Binaries.HXMLS) {
			final build: Array<String> = flags(leaf).filter(flag -> flag != CODEGEN);
			final check: Array<String> = flags(Binaries.checkOf(leaf));
			Assert.contains(TYPECHECK_ONLY, check, '${Binaries.checkOf(leaf)} writes nothing');
			Assert.notContains(TYPECHECK_ONLY, build, '$leaf is a real build');
			Assert.equals(build.join('\n'), check.filter(flag -> flag != TYPECHECK_ONLY).join('\n'), leaf);
		}
	}

	public function testTheOracleIsDeclaredTheTypecheckLeavesOnly(): Void {
		final declared: Array<String> = TestConfigs.oracles(TestConfigs.discover('apq.json'), new HaxeQueryPlugin())
			.map(oracle -> Path.normalize(oracle.hxml));
		for (leaf in Binaries.HXMLS) {
			Assert.isTrue(declared.exists(hxml -> hxml.endsWith('/${Binaries.checkOf(leaf)}')), 'declared: ${Binaries.checkOf(leaf)}');
			Assert.isFalse(declared.exists(hxml -> hxml.endsWith('/$leaf')), 'not declared: $leaf');
		}
	}

	/** Every engine build (the shared leaf, `dev worker-build`, `dev base-engine`) reaches full DCE through the engine's common flags. */
	public function testTheEngineIsBuiltUnderFullDce(): Void {
		Assert.contains('-dce full', flags('bin/apq-js-common.hxml'));
	}

	/**
	 * A build line that splices `Binaries.CODEGEN` into its argv takes every other flag from the common file, which is all a
	 * typecheck leaf reads, so that leaf shows what such a build gets; the build files of the three directories are the rest.
	 */
	@:pin('guard')
	public function testEveryOptimizedBuildTurnsTheFusionOfUserVariablesOff(): Void {
		for (leaf in Binaries.HXMLS) Assert.contains(NO_FUSION, flags(Binaries.checkOf(leaf)), 'the common flags of $leaf');
		final optimized: Array<String> = [
			for (dir in ['.', 'bin', 'tools'])
				for (name in FileSystem.readDirectory(dir))
					if (name.endsWith('.hxml') && flags('$dir/$name').contains(CODEGEN)) '$dir/$name'
		];
		Assert.contains('bin/apq-launch-common.hxml', optimized);
		for (hxml in optimized) Assert.contains(NO_FUSION, flags(hxml), hxml);
	}

	public function testATypecheckLeafIsNamedByItsBuildLeaf(): Void {
		Assert.equals('bin/apq-js-check.hxml', Binaries.checkOf('bin/apq-js.hxml'));
		Assert.equals('test-js-check.hxml', Binaries.checkOf('test-js.hxml'));
	}

	/** The flag lines of `hxml` with every hxml it includes expanded in place, sorted; a `--cmd` is a build step, not a flag. */
	private static function flags(hxml: String): Array<String> {
		final out: Array<String> = [];
		for (raw in File.getContent(hxml).split('\n')) {
			final line: String = raw.trim();
			if (line == '' || line.startsWith('#') || line.startsWith('--cmd')) continue;
			if (!line.startsWith('-') && line.endsWith('.hxml'))
				for (flag in flags(line)) out.push(flag)
			else
				out.push(line);
		}
		out.sort(Compare.compareString);
		return out;
	}

}
