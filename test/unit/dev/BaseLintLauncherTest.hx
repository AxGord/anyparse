package unit.dev;

import dev.BaseLint;
import dev.LauncherEnv;
import devkit.CpuMeter;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

/**
 * `dev.BaseLint`: the lint of a base checkout runs that checkout's `bin/apq`, never the retired `bin/hxq` beside it, whatever
 * the launcher answers to another question and whether or not the tool runs under a cpu meter.
 */
@:nullSafety(Strict) final class BaseLintLauncherTest extends Test {

	/** The retired launcher as a checkout from after the rename holds it. */
	private static inline final STUB: String = "echo 'hxq was renamed to apq' >&2\nexit 1\n";

	@:pin('control')
	@:killer('M-BASELINT-RUNS-RETIRED-STUB')
	public function testALauncherThatFailsAnotherQuestionStillRunsTheBaseLint(): Void {
		TempDir.with(dir -> {
			final launcher: String = 'if [ "$$1" = --node-flags ]; then echo "no flags today" >&2; exit 1; fi\necho "ran $$1"\n';
			final lint: Result = lintOf(dir, launcher);
			Assert.equals('ran lint\n', lint.out);
		});
	}

	@:pin('control')
	@:killer('M-BASELINT-RUNS-RETIRED-STUB')
	@:killer('M-BASELINT-ENGINE-UNPINNED')
	public function testTheBaseLintOfAMeteredToolRunsTheLauncherOfTheCheckout(): Void {
		TempDir.with(dir -> {
			CpuMeter.begin(dir.file('usage'));
			CliFixture.always(CpuMeter.end, () -> {
				final launcher: String = File.getContent(Path.join([CliFixture.repoRoot(), LauncherEnv.LAUNCHER]));
				final lint: Result = lintOf(dir, launcher);
				Assert.equals('engine lint\n', lint.out);
			});
		});
	}

	/** The base lint of a checkout under `dir` whose `bin/apq` is `launcher` and whose `bin/hxq` is the retired stub. */
	private static function lintOf(dir: TempDir, launcher: String): Result {
		final tree: String = dir.file('checkout');
		final errLog: String = dir.file('lint.err');
		final engine: String = dir.file('engine.js');
		FileSystem.createDirectory(Path.join([tree, 'bin']));
		File.saveContent(Path.join([tree, 'bin/apq']), launcher);
		File.saveContent(Path.join([tree, 'bin/hxq']), STUB);
		File.saveContent(engine, "console.log('engine ' + process.argv[2]);\n");
		final run: Result = BaseLint.command(tree, engine, errLog).run();
		Assert.isTrue(run.ok, 'the base lint failed: ${FileSystem.exists(errLog) ? File.getContent(errLog) : run.failure}');
		return run;
	}

}
