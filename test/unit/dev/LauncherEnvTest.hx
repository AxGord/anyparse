package unit.dev;

import dev.BaseLint;
import dev.BaseSuite;
import dev.GateTree;
import dev.LauncherEnv;
import dev.LintHeap;
import devkit.Cmd.cmd;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

/**
 * `dev.LauncherEnv`: only a launcher that prints the sentinel back for `--node-flags` counts as renamed, whatever engine pin
 * and node flags the gate process inherited, and the base lint and the base suite hand a checkout from before the rename the
 * engine pin and the node flags under the retired names its tools read.
 */
@:nullSafety(Strict) final class LauncherEnvTest extends Test {

	/** The last commit whose launcher reads the `HXQ_` names. */
	private static final PRE_RENAME: String = 'e476822e3';

	/** A shim that prints the engine pin and the node flags it was given, under both spellings. */
	private static final ECHO_SHIM: String = "printf '%s|%s|%s|%s' \"$APQ_BIN\" \"$APQ_NODE_FLAGS\" \"$HXQ_BIN\" \"$HXQ_NODE_FLAGS\"\n";

	/**
	 * A launcher from before the rename is never taken for a renamed one: not when an inherited `HXQ_BIN` pins an engine that
	 * would print the sentinel, nor a launcher that merely exits 0; the current launcher is, under the same inherited names.
	 */
	@:pin('control')
	@:killer('M-LAUNCHER-ENV-RETIRED-DROPPED')
	@:killer('M-LAUNCHER-ENV-ALWAYS-RENAMED')
	@:killer('M-LAUNCHER-ENV-NEVER-RENAMED')
	@:killer('M-LAUNCHER-ENV-PROBE-STATUS-ONLY')
	@:killer('M-LAUNCHER-ENV-PROBE-INHERITS-PATH')
	@:killer('M-LAUNCHER-ENV-PROBE-OUTPUT-ONLY')
	@:killer('M-LAUNCHER-ENV-PROBE-SENTINEL-ANYWHERE')
	public function testOnlyALauncherThatPrintsTheSentinelBackIsRenamed(): Void {
		TempDir.with(dir -> {
			final echoing: String = dir.file('echoing.js');
			File.saveContent(echoing, 'console.log("${LauncherEnv.SENTINEL}");\n');
			inherited(['HXQ_BIN' => echoing, 'HXQ_NODE_FLAGS' => ''], () -> {
				Assert.isFalse(LauncherEnv.renamed(tree(dir.file('old'), oldLauncher())), 'a launcher from before the rename');
				Assert.isFalse(LauncherEnv.renamed(tree(dir.file('zero'), 'exit 0\n')), 'a launcher that only exits 0');
				final failing: String = "printf '%s\\n' \"$APQ_NODE_FLAGS\"; exit 1\n";
				Assert.isFalse(LauncherEnv.renamed(tree(dir.file('failing'), failing)), 'the sentinel with a nonzero exit');
				final chatty: String = "printf '%s\\nextra\\n' \"$APQ_NODE_FLAGS\"\n";
				Assert.isFalse(LauncherEnv.renamed(tree(dir.file('chatty'), chatty)), 'the sentinel and another line');
				Assert.isTrue(LauncherEnv.renamed(tree(dir.file('renamed'), renamedLauncher())), 'the current launcher');
				Assert.isFalse(LauncherEnv.renamed(dir.file('none')), 'no launcher at all');
			});
			Assert.same(['APQ_BIN', 'HXQ_BIN'], LauncherEnv.names(GateTree.ENGINE_VAR, false));
			Assert.same(['APQ_NODE_FLAGS'], LauncherEnv.names(LintHeap.NODE_FLAGS_VAR, true));
		});
	}

	/**
	 * The base lint of a checkout from before the rename hands its launcher the base engine and the heap flags under the
	 * retired names, over an inherited real engine pin and node flags that make node print its version and exit 0; a renamed
	 * checkout gets the `APQ_` names alone.
	 */
	@:pin('control')
	@:killer('M-BASELINT-PIN-NOT-PER-TREE')
	@:killer('M-LAUNCHER-ENV-PIN-FIRST-ONLY')
	@:killer('M-LAUNCHER-ENV-NEVER-RENAMED')
	public function testTheBaseLintOfAnOldCheckoutPinsItsEngineAndHeapUnderTheRetiredNames(): Void {
		TempDir.with(dir -> inherited(versionPrinting(), () -> {
			final engine: String = '/base/bin/apq.js';
			final old: String = BaseLint.command(tree(dir.file('old'), oldLauncher()), engine, dir.file('old.err')).run().out;
			Assert.equals('$engine|${LintHeap.FLAGS}|$engine|${LintHeap.FLAGS}', old);
			final renamed: String = BaseLint.command(tree(dir.file('renamed'), renamedLauncher()), engine, dir.file('renamed.err'))
				.run()
				.out;
			Assert.equals('$engine|${LintHeap.FLAGS}|${liveEngine()}|--version', renamed);
		}));
	}

	/** The base suite of a checkout from before the rename pins its engine under the retired name too, and restores both. */
	@:pin('control')
	@:killer('M-BASESUITE-PIN-NOT-PER-TREE')
	@:killer('M-LAUNCHER-ENV-NEVER-RENAMED')
	public function testTheBaseSuiteOfAnOldCheckoutPinsItsEngineUnderTheRetiredName(): Void {
		TempDir.with(dir -> inherited(versionPrinting(), () -> {
			final old: String = tree(dir.file('old'), oldLauncher());
			final seen: String = BaseSuite.withEngine(old, () -> '${Sys.getEnv('APQ_BIN')}|${Sys.getEnv('HXQ_BIN')}');
			final engine: String = Path.join([old, 'bin/apq.js']);
			Assert.equals('$engine|$engine', seen);
			Assert.equals(liveEngine(), Sys.getEnv('HXQ_BIN'), 'the retired pin is restored');
			final renamed: String = tree(dir.file('renamed'), renamedLauncher());
			final kept: String = BaseSuite.withEngine(renamed, () -> Sys.getEnv('HXQ_BIN') ?? '');
			Assert.equals(liveEngine(), kept, 'a renamed checkout is not handed the retired name');
		}));
	}

	/** The launcher of the commit before the rename, read from the history. */
	private static function oldLauncher(): String {
		return cmd('git show $PRE_RENAME:bin/apq').at(CliFixture.repoRoot()).check().out;
	}

	/** The current launcher, the one the suite was built beside. */
	private static function renamedLauncher(): String {
		return File.getContent(Path.join([CliFixture.repoRoot(), 'bin/apq']));
	}

	/** A real engine, as a gate process could have inherited it under the retired pin. */
	private static function liveEngine(): String {
		return Sys.getEnv(GateTree.ENGINE_VAR) ?? Path.join([CliFixture.repoRoot(), 'bin/apq.js']);
	}

	/** Retired names pinning a real engine with node flags that make node print its version and exit 0. */
	private static function versionPrinting(): Map<String, String> {
		return ['HXQ_BIN' => liveEngine(), 'HXQ_NODE_FLAGS' => '--version'];
	}

	/** `path`, created as a checkout whose launcher is `launcher` and whose shim prints what it was given. */
	private static function tree(path: String, launcher: String): String {
		FileSystem.createDirectory(Path.join([path, 'bin']));
		File.saveContent(Path.join([path, 'bin/apq']), launcher);
		File.saveContent(Path.join([path, 'bin/hxq']), ECHO_SHIM);
		return path;
	}

	/** `body` with `retired` set as a gate process could have inherited them, and the pins restored afterwards. */
	private static function inherited(retired: Map<String, String>, body: () -> Void): Void {
		final names: Array<String> = [ for (name in retired.keys()) name ].concat([GateTree.ENGINE_VAR, LintHeap.NODE_FLAGS_VAR]);
		final saved: Array<Null<String>> = [ for (name in names) Sys.getEnv(name) ];
		final engine: String = liveEngine();
		CliFixture.always(() -> for (i => name in names) Sys.putEnv(name, saved[i]), () -> {
			for (name => value in retired) Sys.putEnv(name, value);
			Sys.putEnv(GateTree.ENGINE_VAR, engine);
			Sys.putEnv(LintHeap.NODE_FLAGS_VAR, null);
			body();
		});
	}

}
