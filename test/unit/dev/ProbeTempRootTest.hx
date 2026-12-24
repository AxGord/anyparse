package unit.dev;

import dev.Probe;
import dev.Repo;
import haxe.Exception;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

/** `dev.Probe` over a row whose answer names a file under the temp root: what a kit records is the same on every machine. */
@:nullSafety(Strict) final class ProbeTempRootTest extends Test {

	/** The run's own engine, `apq probe` naming on stderr where it staged its source. */
	@:pin('control')
	@:killer('M-PARITY-PROBE-STAGES-IN-THE-TEMP-ROOT')
	public function testARowNamingAFileUnderTheTempRootRecordsTheSameAnswerUnderEveryTempRoot(): Void {
		final tree: Null<String> = Repo.ofScript();
		if (tree == null) {
			Assert.fail('the suite runs from a tree\'s bin/');
			return;
		}
		final built: Null<String> = CliFixture.engineOrSkip();
		if (built == null) return;
		final engine: String = FileSystem.fullPath(built);
		TempDir.with(dir -> {
			final kitFile: String = dir.file('kit.json');
			File.saveContent(kitFile, '{"invocations":[{"name":"probe","argv":["apq","probe","class C {}","--lang","haxe"],"files":{}}]}');
			final plain: String = dir.file('plain');
			final other: String = dir.file('another-root');
			final linked: String = dir.file('linked');
			FileSystem.createDirectory(plain);
			FileSystem.createDirectory(other);
			js.node.Fs.symlinkSync(other, linked);
			for (oneProcess in [false, true]) {
				final first: Seen = observedUnder(plain, tree, engine, kitFile, oneProcess);
				Assert.equals(0, first.answer.exit);
				Assert.stringContains('staged source -> ', first.err);
				for (root in [other, linked])
					Assert.same(
						first.answer, observedUnder(root, tree, engine, kitFile, oneProcess).answer, '$root, one process: $oneProcess'
					);
			}
		});
	}

	/** What the kit's one row answers with `root` as the temp root. */
	private static function observedUnder(root: String, tree: String, engine: String, kitFile: String, oneProcess: Bool): Seen {
		final before: Null<String> = Sys.getEnv('TMPDIR');
		Sys.putEnv('TMPDIR', root);
		final seen: Array<Seen> = try {
			Probe.observe(tree, engine, Probe.load(kitFile), false, 1, oneProcess);
		} catch (exception: Exception) {
			Sys.putEnv('TMPDIR', before);
			throw exception;
		};
		Sys.putEnv('TMPDIR', before);
		return seen[0];
	}

}
