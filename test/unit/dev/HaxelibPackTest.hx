package unit.dev;

import dev.HaxelibPack;
import devkit.Args.UsageError;
import devkit.Cmd.cmd;
import devkit.CommandFailed;
import devkit.TreeFiles;
import haxe.Exception;
import haxe.io.Bytes;
import haxe.io.BytesOutput;
import haxe.io.Path;
import haxe.zip.Entry;
import haxe.zip.Writer;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/** What a run of `dev haxelib-pack` answered. */
private typedef PackRun = { final status: Int; final out: String; final err: String; }

/**
 * `dev haxelib-pack` over a stand-in library: a repository with the listed files, whose build makes a one-line engine in
 * place of `apq`, so the check runs a real compiler without the cost of the real engine.
 */
@:nullSafety(Strict) final class HaxelibPackTest extends Test {

	private static final BUILD: String = 'bin/apq-npm.hxml';
	private static final BUILD_LINES: String = '-cp src\n-main Main\n-js bin/apq-npm.js\n';

	/** A file of the stand-in repository the package does not list. */
	private static final UNLISTED_BUILD: String = 'bin/extra.hxml';

	/** The main class of the stand-in repository's run script. */
	private static final RUN_SOURCE: String = 'tools/src/run/Run.hx';

	/** A build that succeeds and writes nothing. */
	private static final NO_OUTPUT_LINES: String = '-cp src\n-main Main\n-js bin/unused.js\n--no-output\n';

	@:pin('guard')
	public function testEveryListedPathStandsInThisRepository(): Void {
		for (path in HaxelibPack.PATHS) Assert.isTrue(FileSystem.exists(Path.join([CliFixture.repoRoot(), path])), path);
		Assert.contains(run.Run.WINDOWS_COMMAND, HaxelibPack.PATHS);
	}

	/** Tests, developer tools, generated files and an uncommitted file stay out of the package. */
	@:pin('control')
	@:killer('M-HAXELIB-PACK-WHOLE-TREE')
	public function testThePackageHoldsTheCommittedFilesOfTheListAlone(): Void {
		TempDir.with(dir -> {
			final repo: String = library(dir);
			File.saveContent('$repo/src/Uncommitted.hx', '');
			final root: String = dir.file('unpacked');
			HaxelibPack.unpack(packed(dir, repo), root);
			final committed: Array<String> = HaxelibPack.PATHS.map(path -> path == 'src/' ? 'src/Main.hx' : path);
			final expected: Array<String> = committed.concat([HaxelibPack.RUN_SCRIPT]);
			expected.sort(anyparse.util.Compare.compareString);
			Assert.same(expected, TreeFiles.below(root, '', _ -> true));
			for (path in committed) Assert.equals(File.getContent('$repo/$path'), File.getContent('$root/$path'), path);
		});
	}

	/** The run script comes of the committed source, whatever stands in the tree: an edit of it, or one built earlier. */
	@:pin('control')
	@:killer('M-HAXELIB-PACK-RUN-SCRIPT-OF-THE-TREE')
	public function testTheRunScriptIsBuiltFromTheCommit(): Void {
		TempDir.with(dir -> {
			final repo: String = library(dir);
			File.saveContent('$repo/$RUN_SOURCE', script('edited'));
			File.saveContent('$repo/${HaxelibPack.RUN_SCRIPT}', 'built earlier');
			final root: String = dir.file('unpacked');
			HaxelibPack.unpack(packed(dir, repo), root);
			Assert.equals('committed\n', cmd('neko ${HaxelibPack.RUN_SCRIPT}').at(root).check().out);
		});
	}

	@:pin('control')
	@:killer('M-HAXELIB-PACK-RUN-SCRIPT-UNLISTED')
	public function testACheckNamesAMissingRunScript(): Void {
		TempDir.with(dir -> {
			final zip: String = archive(dir, [ for (path in HaxelibPack.PATHS) path == 'src/' ? 'src/Main.hx' : path ]);
			Assert.equals('haxelib-pack: $zip lacks run.n\n', checked([zip]).err);
		});
	}

	@:pin('control')
	@:killer('M-HAXELIB-PACK-MACHINE-LINE-ENDINGS')
	public function testTheMachinesLineEndingSettingDoesNotReachThePackage(): Void {
		TempDir.with(dir -> {
			final repo: String = library(dir);
			cmd('git config core.autocrlf true').at(repo).check();
			final root: String = dir.file('unpacked');
			HaxelibPack.unpack(packed(dir, repo), root);
			Assert.equals(BUILD_LINES, File.getContent('$root/$BUILD'));
		});
	}

	@:pin('control')
	@:killer('M-HAXELIB-PACK-WHOLE-TREE')
	public function testAListedPathTheCommitLacksFailsThePack(): Void {
		TempDir.with(dir -> {
			final repo: String = library(dir);
			Assert.raises(() -> HaxelibPack.pack(repo, dir.file('p.zip'), HaxelibPack.PATHS.concat(['no-such'])), CommandFailed);
		});
	}

	@:pin('guard')
	public function testAPackageThatBuildsPassesAndNamesTheVersions(): Void {
		TempDir.with(dir -> {
			final zip: String = packed(dir, library(dir));
			final compiler: String = cmd('haxe -version').check().out.trim();
			final run: PackRun = checked([zip]);
			Assert.equals(0, run.status, run.err);
			Assert.equals('haxelib-pack: apq 1.2.3 builds from $zip with Haxe $compiler\n', run.out);
		});
	}

	/** No build reads the readme or a license, so only the list tells that one is missing. */
	@:pin('control')
	@:killer('M-HAXELIB-PACK-MISSING-UNNAMED')
	public function testACheckNamesTheListedFilesAPackageLacks(): Void {
		TempDir.with(dir -> {
			final zip: String = dir.file('p.zip');
			HaxelibPack.pack(library(dir), zip, HaxelibPack.PATHS.filter(path -> !['README.md', 'LICENSE'].contains(path)));
			Assert.equals('haxelib-pack: $zip lacks README.md, LICENSE\n', checked([zip]).err);
		});
	}

	/** The repository builds; its package does not, because the list lacks a file the build reads. */
	@:pin('control')
	@:killer('M-HAXELIB-PACK-BUILD-FAILURE-IGNORED')
	public function testAFileTheBuildReadsOutsideTheListFailsTheCheck(): Void {
		TempDir.with(dir -> {
			final repo: String = library(dir, [BUILD => '$UNLISTED_BUILD\n']);
			cmd('haxe $BUILD').at(repo).check();
			final zip: String = packed(dir, repo);
			final run: PackRun = checked([zip]);
			Assert.stringContains('haxelib-pack: apq does not build from $zip with Haxe', run.err);
			Assert.stringContains(UNLISTED_BUILD, run.err);
		});
	}

	@:pin('control')
	@:killer('M-HAXELIB-PACK-CHECK-ALWAYS-ZERO')
	public function testAFailedCheckExitsNonZero(): Void {
		TempDir.with(dir -> Assert.equals(1, checked([packed(dir, library(dir, [BUILD => '$UNLISTED_BUILD\n']))]).status));
	}

	@:pin('control')
	@:killer('M-HAXELIB-PACK-VERSION-UNCOMPARED')
	public function testAnEngineAnsweringAnotherVersionFailsTheCheck(): Void {
		TempDir.with(dir -> {
			final run: PackRun = checked([
				packed(dir, library(dir, ['haxelib.json' => '{"name": "library", "version": "9.9.9"}\n']))
			]);
			Assert.equals(1, run.status);
			Assert.stringContains('does not answer version 9.9.9 and exit 0: 1.2.3', run.err);
		});
	}

	@:pin('control')
	@:killer('M-HAXELIB-PACK-LIBRARY-UNCHECKED')
	public function testAnAbsentBuildLibraryIsNamedWithItsInstallCommand(): Void {
		TempDir.with(dir -> {
			final zip: String = packed(dir, library(dir));
			final declared: Null<String> = Sys.getEnv('HAXELIB_PATH');
			final none: String = dir.file('libraries');
			FileSystem.createDirectory(none);
			Sys.putEnv('HAXELIB_PATH', none);
			CliFixture.always(() -> Sys.putEnv('HAXELIB_PATH', declared), () -> {
				final run: PackRun = checked([zip]);
				Assert.equals(1, run.status);
				Assert.stringContains('haxelib install hxnodejs', run.err);
			});
		});
	}

	@:pin('control')
	@:killer('M-HAXELIB-PACK-COMPILER-IGNORED')
	public function testTheCheckRunsTheCompilerItIsGiven(): Void {
		TempDir.with(dir -> {
			final zip: String = packed(dir, library(dir));
			Assert.raises(() -> checked([zip, '--haxe', dir.file('no-such/haxe')]), CommandFailed);
		});
	}

	@:pin('control')
	@:killer('M-HAXELIB-PACK-OPTION-DROPPED')
	public function testAnOptionOfTheOtherModeIsRefused(): Void {
		TempDir.with(dir -> {
			final repo: String = library(dir);
			final zip: String = dir.file('p.zip');
			Assert.raises(() -> HaxelibPack.main([zip, '--repo', repo, '--haxe', 'haxe']), UsageError);
			Assert.isFalse(FileSystem.exists(zip));
			Assert.raises(() -> HaxelibPack.main(['--check', packed(dir, repo), '--repo', repo]), UsageError);
		});
	}

	@:pin('control')
	@:killer('M-HAXELIB-PACK-ENGINE-STATUS-IGNORED')
	public function testAnEngineThatPrintsItsVersionAndFailsFailsTheCheck(): Void {
		TempDir.with(dir -> {
			final failing: String = engine('console.log("1.2.3"); process.exitCode = 3');
			Assert.equals(1, checked([packed(dir, library(dir, ['src/Main.hx' => failing]))]).status);
		});
	}

	/** The build runs in the unpacked package, where a path relative to the caller's directory names nothing. */
	@:pin('control')
	@:killer('M-HAXELIB-PACK-COMPILER-PATH-UNRESOLVED')
	public function testACompilerNamedByARelativePathRunsInTheBuild(): Void {
		if (js.Node.process.platform == 'win32') {
			Assert.pass('a shell script stands in for the named compiler');
			return;
		}
		TempDir.with(dir -> {
			final compiler: String = dir.file('named-haxe');
			File.saveContent(compiler, '#!/bin/sh\nexec haxe "$$@"\n');
			js.node.Fs.chmodSync(compiler, '755');
			final zip: String = packed(dir, library(dir));
			final caller: String = Sys.getCwd();
			Sys.setCwd(dir.path);
			CliFixture.always(() -> Sys.setCwd(caller), () -> {
				final run: PackRun = checked([zip, '--haxe', './named-haxe']);
				Assert.equals(0, run.status, run.err);
			});
		});
	}

	/** An archive entry names its own destination, so one with `..` in it could write beside the directory the check owns. */
	@:pin('control')
	@:killer('M-HAXELIB-PACK-ENTRY-ESCAPES')
	public function testAnEntryLeadingOutOfThePackageIsRefusedAndNotWritten(): Void {
		TempDir.with(dir -> for (outside in ['outside.txt', 'package-beside/outside.txt']) {
			final zip: String = archive(dir, ['../$outside']);
			Assert.raises(() -> HaxelibPack.unpack(zip, dir.file('package')), Exception);
			Assert.isFalse(FileSystem.exists(dir.file(outside)), outside);
		});
	}

	/** A directory under the name of a listed file, or a file under the name of a listed directory, is not what the list names. */
	@:pin('control')
	@:killer('M-HAXELIB-PACK-KIND-BLIND')
	public function testADirectoryDoesNotPassForAListedFileNorAFileForADirectory(): Void {
		TempDir.with(dir -> {
			final zip: String = archive(dir, [
				for (path in HaxelibPack.PATHS)
					switch path {
						case 'LICENSE': 'LICENSE/text';
						case 'src/': 'src';
						case _: path;
					}
			]);
			Assert.equals('haxelib-pack: $zip lacks LICENSE, src/, run.n\n', checked([zip]).err);
		});
	}

	/** An engine that came in the archive would answer for one the build never wrote. */
	@:pin('control')
	@:killer('M-HAXELIB-PACK-UNLISTED-ACCEPTED')
	public function testAPackageCarryingABuiltEngineIsRefused(): Void {
		TempDir.with(dir -> {
			final repo: String = library(dir, [BUILD => NO_OUTPUT_LINES, 'bin/apq-npm.js' => 'console.log("1.2.3");\n']);
			final zip: String = dir.file('p.zip');
			HaxelibPack.pack(repo, zip, HaxelibPack.PATHS.concat(['bin/apq-npm.js']));
			final run: PackRun = checked([zip]);
			Assert.equals(1, run.status);
			Assert.equals('haxelib-pack: $zip holds bin/apq-npm.js, which the package does not list (1 such in all)\n', run.err);
		});
	}

	@:pin('control')
	@:killer('M-HAXELIB-PACK-OUTPUT-UNCHECKED')
	public function testABuildThatWritesNoEngineFailsTheCheck(): Void {
		TempDir.with(dir -> {
			final zip: String = packed(dir, library(dir, [BUILD => NO_OUTPUT_LINES]));
			final run: PackRun = checked([zip]);
			Assert.equals(1, run.status);
			Assert.equals('haxelib-pack: the build of $zip succeeded and wrote no bin/apq-npm.js\n', run.err);
		});
	}

	/** `dev haxelib-pack --check` over `args`. */
	private static function checked(args: Array<String>): PackRun {
		var status: Int = -1;
		var out: String = '';
		final err: String = CliFixture.captureStderr(() ->
			out = CliFixture.captureStdout(() -> status = HaxelibPack.main(['--check'].concat(args)))
		);
		return { status: status, out: out, err: err };
	}

	/** The package `dev haxelib-pack` writes of `repo`. */
	private static function packed(dir: TempDir, repo: String): String {
		final zip: String = dir.file('package.zip');
		var status: Int = -1;
		final out: String = CliFixture.captureStdout(() -> status = HaxelibPack.main([zip, '--repo', repo]));
		Assert.equals(0, status);
		Assert.equals('haxelib-pack: wrote $zip\n', out);
		return zip;
	}

	/**
	 * A repository of one commit: every listed file, some the package must not carry, and an engine that answers 1.2.3;
	 * `changed` replaces the content of the files it names.
	 */
	private static function library(dir: TempDir, ?changed: Map<String, String>): String {
		final repo: String = dir.file('library');
		final files: Map<String, String> = [ for (path in HaxelibPack.PATHS) if (path != 'src/') path => '$path\n' ];
		files['haxelib.json'] = '{"name": "library", "version": "1.2.3"}\n';
		files['src/Main.hx'] = engine('console.log("1.2.3")');
		files['run.hxml'] = '-cp tools/src\n-main run.Run\n-neko run.n\n';
		files[RUN_SOURCE] = script('committed');
		// long enough that the archive deflates it, where it stores the short files as they are
		files['README.md'] = ''.rpad('a readme line\n', 1000);
		files[BUILD] = BUILD_LINES;
		files[UNLISTED_BUILD] = BUILD_LINES;
		for (path in ['bin/apq.js', 'test/MainTest.hx', 'tools/src/dev/Dev.hx']) files[path] = '';
		if (changed != null) for (path => content in changed) files[path] = content;
		for (path => content in files) {
			final file: String = Path.join([repo, path]);
			FileSystem.createDirectory(Path.directory(file));
			File.saveContent(file, content);
		}
		cmd('git init -q -b main').at(repo).check();
		cmd('git add -A').at(repo).check();
		cmd('git -c user.name=t -c user.email=t@t commit -q -m base').at(repo).check();
		return repo;
	}

	/** The source of a run script that prints `text`. */
	private static function script(text: String): String {
		return 'package run;\nclass Run { static function main() Sys.println("$text"); }\n';
	}

	/** The source of an engine that runs the JavaScript `code`. */
	private static function engine(code: String): String {
		return 'class Main { static function main() js.Syntax.code(\'$code\'); }\n';
	}

	/** A zip in `dir` of files with the given entry names, each holding its own name. */
	private static function archive(dir: TempDir, names: Array<String>): String {
		final entries: List<Entry> = new List();
		for (name in names) {
			final data: Bytes = Bytes.ofString(name);
			entries.add({
				fileName: name,
				fileSize: data.length,
				fileTime: Date.now(),
				compressed: false,
				dataSize: data.length,
				data: data,
				crc32: null
			});
		}
		final out: BytesOutput = new BytesOutput();
		new Writer(out).write(entries);
		final zip: String = dir.file('archive.zip');
		File.saveBytes(zip, out.getBytes());
		return zip;
	}

}
