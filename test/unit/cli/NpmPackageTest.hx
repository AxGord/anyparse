package unit.cli;

import anyparse.query.Cli;
import anyparse.query.cli.NpmEntry;
import anyparse.query.cli.command.GraphCommand;
import anyparse.query.format.json.HaxelibJsonParser;
import anyparse.util.Compare;
import devkit.Command;
import devkit.Result;
import devkit.TempDir;
import haxe.io.Path;
import js.Node;
import run.Run;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * The npm package of `apq`: what `package.json` ships and what its command does once installed. The process half packs a
 * copy of the package holding a stub engine, installs it with npm into a directory of its own and runs the command npm made.
 */
@:nullSafety(Strict) final class NpmPackageTest extends Test {

	/** An engine that says which file it is and what it was asked. */
	private static final STUB_ENGINE: String = 'console.log(__filename + " " + process.argv.slice(2).join("|"));\nprocess.exitCode = 3;\n';

	/**
	 * The files of the package, those npm adds unasked (`package.json`, the readme and the license) included.
	 */
	private static final SHIPPED: Array<String> = [
		'LICENSE',
		'README.md',
		'bin/apq-launch.js',
		'bin/apq-npm.js',
		'bin/apq.js',
		'package.json',
		'tools/vendor/mermaid-11.17.2/LICENSE',
		'tools/vendor/mermaid-11.17.2/mermaid.zz'
	];

	/** The engine reports the version of this repository's `haxelib.json`, not of a library standing earlier on the class path. */
	@:pin('control')
	@:killer('M-VERSION-FROM-ANOTHER-LIBRARY')
	public function testTheEngineReportsTheVersionOfThisLibrary(): Void {
		Assert.equals(versionIn('haxelib.json'), Cli.version());
	}

	@:pin('control')
	@:killer('M-VERSION-FLAG-IS-NO-COMMAND')
	public function testTheVersionFlagPrintsTheVersion(): Void {
		var code: Int = -1;
		final out: String = CliFixture.captureStdout(() -> code = Cli.entry(['--version']));
		Assert.equals(0, code);
		Assert.equals('${Cli.version()}\n', out);
	}

	@:pin('guard')
	public function testBothManifestsNameOneVersion(): Void {
		Assert.equals(versionIn('haxelib.json'), versionIn('package.json'));
	}

	/** The launcher gets itself, the engine beside it and the caller's own arguments, every one of them. */
	@:pin('control')
	@:killer('M-NPM-ENTRY-DROPS-ARGUMENTS')
	public function testTheEntryHandsEveryArgumentToTheLauncher(): Void {
		Assert.same([
			'node',
			Path.join(['pkg', 'apq-launch.js']),
			Path.join(['pkg', 'apq.js']),
			'lint',
			'a b.hx'
		], NpmEntry.launcherArgv(['node', 'pkg/apq-npm.js', 'lint', 'a b.hx'], 'pkg').map(Path.normalize));
	}

	/** An installed engine reads the Mermaid library shipped with it: the tree it was built from is on another machine. */
	@:pin('control')
	@:killer('M-MERMAID-ONLY-IN-THE-BUILD-TREE')
	public function testAnInstalledEngineReadsTheMermaidLibraryShippedWithIt(): Void {
		TempDir.with(dir -> {
			final engine: String = dir.file('bin/apq.js');
			final shipped: String = dir.file(SHIPPED[SHIPPED.length - 1]);
			final elsewhere: String = GraphCommand.mermaidFile(engine);
			Assert.isTrue(FileSystem.exists(elsewhere), 'a private engine outside the tree reads the tree it was built from');
			FileSystem.createDirectory(dir.file('bin'));
			FileSystem.createDirectory(Path.directory(shipped));
			File.saveContent(shipped, '');
			Assert.equals(shipped, Path.normalize(GraphCommand.mermaidFile(engine)));
		});
	}

	/**
	 * The package holds the generated files and what they read at run time — no shell launcher, no code cache, no source — and
	 * the command npm makes of it runs the engine through its code cache: written by the first call beside the engine, or for
	 * the user where the cache cannot stand there, and read by the next.
	 */
	@:pin('guard')
	public function testAnInstalledPackageRunsAndWarmsItsOwnCache(): Void {
		if (Node.process.platform == 'win32') {
			Assert.pass('the command npm makes on Windows is a .cmd file, which starts through cmd.exe alone');
			return;
		}
		TempDir.with(dir -> {
			final pkg: String = dir.file('pkg');
			stage(pkg);
			final packed: Result = npm(dir, ['pack', '--ignore-scripts', '--pack-destination', dir.path]).at(pkg).check();
			Assert.equals(
				'${Run.NPM_PACKAGE}-${versionIn('package.json')}.tgz', packed.out.trim(),
				'a haxelib install asks npm for the package shipped here'
			);
			final tarball: String = dir.file(packed.out.trim());
			final listed: Array<String> = Command.of(['tar', '-tzf', tarball]).lines().map(line -> line.substr('package/'.length));
			listed.sort(Compare.compareString);
			Assert.same(SHIPPED, listed);

			final prefix: String = dir.file('prefix');
			npm(dir, ['install', '-g', '--prefix', prefix, tarball]).check();
			final bin: String = FileSystem.fullPath('$prefix/lib/node_modules/${Run.NPM_PACKAGE}/bin');
			final call: Command = Command.of(['$prefix/bin/apq', 'fmt', 'a b.hx'])
				.env('APQ_CODE_CACHE_TRACE', '1')
				.env('XDG_CACHE_HOME', dir.file('user-cache'));
			for (expected in ['miss', 'hit']) {
				final run: Result = call.run();
				Assert.equals(3, run.status, run.err);
				Assert.equals('$bin/apq.js fmt|a b.hx\n', run.out);
				Assert.equals('apq-launch: code cache $expected ($bin/apq.js.v8cache)\n', run.err);
			}

			// a directory in the cache's place refuses the save for every user, root included
			FileSystem.deleteFile('$bin/apq.js.v8cache');
			FileSystem.createDirectory('$bin/apq.js.v8cache');
			final first: Result = call.run();
			final second: Result = call.run();
			Assert.stringContains('code cache miss', first.err);
			Assert.stringContains('code cache hit (${dir.file('user-cache')}/apq/', second.err);
			Assert.equals(first.out, second.out);
		});
	}

	/** The version the JSON manifest `name` of this repository gives; the two manifests spell the key alike. */
	private static function versionIn(name: String): Null<String> {
		return HaxelibJsonParser.parse(File.getContent(Path.join([CliFixture.repoRoot(), name]))).version;
	}

	/** A copy of the package's tree in `pkg`: its real entry and launcher, a stub engine, and files that must not ship. */
	private static function stage(pkg: String): Void {
		final root: String = CliFixture.repoRoot();
		for (dir in ['bin', 'src', 'tools/dev', Path.directory(SHIPPED[SHIPPED.length - 1])]) FileSystem.createDirectory('$pkg/$dir');
		for (file in SHIPPED) if (!file.startsWith('bin/')) File.copy('$root/$file', '$pkg/$file');
		File.copy('$root/.gitignore', '$pkg/.gitignore');
		File.saveContent('$pkg/bin/apq.js', STUB_ENGINE);
		for (name in ['launch', 'npm']) Command.of(['haxe', 'bin/apq-$name-common.hxml', '-js', '$pkg/bin/apq-$name.js']).at(root).check();
		for (file in ['bin/apq', 'bin/hxq', 'bin/apq.js.v8cache', 'src/A.hx', 'tools/dev/B.hx']) File.saveContent('$pkg/$file', '');
	}

	/** An npm call that reads no registry and keeps its cache in `dir`. */
	private static function npm(dir: TempDir, args: Array<String>): Command {
		return Command.of(['npm'].concat(args).concat(['--offline', '--no-audit', '--no-fund', '--cache', dir.file('npm-cache')]));
	}

}
