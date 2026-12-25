package unit.run;

import devkit.Command;
import devkit.Result;
import devkit.TempDir;
import haxe.io.Path;
import js.Node;
import js.node.Fs.Fs;
import run.Run;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import utest.Assert;
import utest.Test;

using StringTools;

/** What a run of the haxelib run script answered. */
private typedef ScriptRun = { final status: Int; final out: String; final err: String; }

/**
 * The run script of the haxelib package. Its choices are asked as they are; an install runs over a stand-in library, whose
 * build makes a one-line engine in place of `apq`, into a home directory of its own.
 */
@:nullSafety(Strict) final class RunTest extends Test {

	/** The directory haxelib adds to every call. */
	private static final CALLER: String = '/caller/';

	private static final FOREIGN: String = 'a file of the user\n';

	@:pin('control')
	@:killer('M-RUN-WINDOWS-PLACE-BY-HOME')
	public function testWindowsHasRootAndCommandInTheLocalAppData(): Void {
		final place: InstallPlace = Run.place('Windows', env(['LOCALAPPDATA' => 'D:\\local dir', 'HOME' => '/d/me']));
		Assert.equals('D:\\local dir\\anyparse', place.root);
		Assert.equals('D:\\local dir\\anyparse\\apq.cmd', place.command);
	}

	@:pin('control')
	@:killer('M-RUN-RELATIVE-DATA-HOME')
	public function testMacAndLinuxLinkFromTheLocalBinToTheDataDirectory(): Void {
		for (system in ['Mac', 'Linux']) {
			final place: InstallPlace = Run.place(system, env(['HOME' => '/me', 'LOCALAPPDATA' => 'D:\\x']));
			Assert.equals('/me/.local/share/anyparse', place.root);
			Assert.equals('/me/.local/bin/apq', place.command);
		}
		Assert.equals('/data/anyparse', Run.place('Linux', env(['HOME' => '/me', 'XDG_DATA_HOME' => '/data'])).root);
		Assert.equals('/me/.local/share/anyparse', Run.place('Linux', env(['HOME' => '/me', 'XDG_DATA_HOME' => 'data'])).root);
	}

	@:pin('control')
	@:killer('M-RUN-UNSET-HOME-ACCEPTED')
	public function testAnUnsetUserDirectoryIsNamed(): Void {
		for (system => variable in ['Windows' => 'LOCALAPPDATA', 'Mac' => 'HOME', 'Linux' => 'HOME']) {
			final said: String = try Run.place(system, env([])).root catch (exception: InstallFailure) exception.message;
			Assert.stringContains('$variable is not set', said);
		}
	}

	@:pin('control')
	@:killer('M-RUN-PATH-CASE-ON-WINDOWS')
	public function testAWindowsPathEntryCountsInAnyCaseAndWithEitherSlash(): Void {
		final dir: String = 'D:\\Local\\anyparse';
		Assert.isTrue(Run.isOnPath(dir, 'D:\\Windows;d:/local/Anyparse/', 'Windows'));
		Assert.isFalse(Run.isOnPath(dir, 'D:\\Windows;$dir\\bin', 'Windows'));
	}

	@:pin('control')
	@:killer('M-RUN-PATH-TRAILING-SLASH')
	public function testAPathEntryCountsWithATrailingSlashAndInItsOwnCase(): Void {
		Assert.isTrue(Run.isOnPath('/me/.local/bin', '/usr/bin:/me/.local/bin/', 'Linux'));
		Assert.isFalse(Run.isOnPath('/me/.local/bin', '/usr/bin:/ME/.local/bin', 'Linux'));
		Assert.isFalse(Run.isOnPath('/me/.local/bin', '', 'Mac'));
	}

	@:pin('control')
	@:killer('M-RUN-ONE-ADVICE')
	public function testTheAdviceNamesTheDirectoryAndTheWayOfTheSystem(): Void {
		final unix: String = Run.pathAdvice('/me/.local/bin', 'Mac');
		Assert.stringContains('/me/.local/bin is not on your PATH', unix);
		Assert.stringContains('export PATH="/me/.local/bin:$$PATH"', unix);
		final windows: String = Run.pathAdvice('D:\\anyparse', 'Windows');
		Assert.stringContains('D:\\anyparse is not on your PATH', windows);
		Assert.stringContains('Edit environment variables for your account', windows);
	}

	@:pin('control')
	@:killer('M-RUN-LINK-TARGET-UNNAMED')
	public function testTheRefusalNamesTheFileAndWhereALinkLeads(): Void {
		Assert.stringContains('/b/apq is in the way', Run.inTheWay('/b/apq', null));
		Assert.stringContains('/b/apq, a link to /src/bin/apq, is in the way', Run.inTheWay('/b/apq', '/src/bin/apq'));
	}

	@:pin('control')
	@:killer('M-RUN-ANY-COMMAND-INSTALLS')
	public function testACallThatIsNotAnInstallPrintsTheUsage(): Void {
		for (args in [
			[],
			['remove'],
			['install', '--fast'],
			['install', '--build', 'more'],
			['install', '--from'],
			['install', '--from', 'a.tgz', 'more']
		]) {
			final run: ScriptRun = script(args, 'Linux', []);
			Assert.equals(2, run.status);
			Assert.equals('${Run.USAGE}\n', run.err);
		}
	}

	/** The command is whole without the library: it runs, and the files the engine reads stand beside it, once that is gone. */
	@:pin('control')
	@:killer('M-RUN-VENDOR-LEFT-BEHIND')
	public function testTheInstalledCommandOutlivesTheLibrary(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			final neighbour: String = Path.join([Path.directory(command(dir)), 'other']);
			FileSystem.createDirectory(Path.directory(neighbour));
			File.saveContent(neighbour, FOREIGN);
			final run: ScriptRun = installed(dir, lib, ['install', '--build']);
			Assert.equals(0, run.status, run.err);
			Assert.stringContains('Building apq from source', run.out);
			Assert.stringContains('apq 1.2.3 is installed: ${command(dir)}\n', run.out);
			Assert.stringContains(Run.pathAdvice(Path.directory(command(dir)), 'Linux'), run.out);
			FileSystem.rename(lib, dir.file('gone'));
			Assert.equals('1.2.3\n', Command.of([command(dir)]).check().out);
			final root: String = dir.file('home dir/.local/share/anyparse');
			for (file in ['bin/apq.js', 'bin/apq-launch.js', 'tools/vendor/library-1/data.zz'])
				Assert.isTrue(FileSystem.exists('$root/$file'), file);
		});
	}

	@:pin('control')
	@:killer('M-RUN-OWN-LINK-FOREIGN')
	public function testAnInstallReplacesAnEarlierOneOfItsOwn(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			Assert.equals(0, installed(dir, lib, ['install', '--build']).status);
			stand(lib, '1.2.4', '1.2.4');
			final again: ScriptRun = installed(dir, lib, ['install', '--build'], Path.directory(command(dir)));
			Assert.equals(0, again.status, again.err);
			Assert.isFalse(again.out.contains('PATH'), 'no advice for a directory that is on PATH');
			Assert.equals('1.2.4\n', Command.of([command(dir)]).check().out);
			FileSystem.deleteFile(command(dir));
			File.saveContent(command(dir), FOREIGN);
			Assert.equals(1, installed(dir, lib, ['install', '--build']).status, 'a command of the user in the place of an earlier link');
			Assert.equals(FOREIGN, File.getContent(command(dir)));
		});
	}

	/** A link whose target is gone is in the way like any other file, though it does not exist by a look through it. */
	@:pin('control')
	@:killer('M-RUN-FOREIGN-OVERWRITTEN')
	public function testAnApqTheInstallerDidNotPutThereStays(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			final at: String = command(dir);
			FileSystem.createDirectory(Path.directory(at));
			File.saveContent(at, FOREIGN);
			final file: ScriptRun = installed(dir, lib, ['install', '--build']);
			Assert.equals(1, file.status);
			Assert.equals('anyparse install: ${Run.inTheWay(at, null)}\n', file.err);
			Assert.equals(FOREIGN, File.getContent(at));
			FileSystem.deleteFile(at);
			Fs.symlinkSync('/no/such/apq', at);
			final link: ScriptRun = installed(dir, lib, ['install', '--build']);
			Assert.equals(1, link.status);
			Assert.equals('anyparse install: ${Run.inTheWay(at, '/no/such/apq')}\n', link.err);
			Assert.equals('/no/such/apq', Fs.readlinkSync(at));
			Assert.isFalse(FileSystem.exists('$lib/bin/apq-npm.js'), 'the refusal comes before the build');
		});
	}

	/** Windows has no link: the command is the file of the package, copied above the engine it starts, by every install. */
	@:pin('control')
	@:killer('M-RUN-WINDOWS-COMMAND-LEFT-BEHIND')
	public function testAWindowsInstallCopiesTheCommandFile(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			final target: InstallPlace = windowsPlace(dir);
			for (_ in 0...2) within(dir, lib, () -> CliFixture.captureStdout(Run.install.bind(target, 'Windows')));
			Assert.equals(File.getContent('$lib/${Run.WINDOWS_COMMAND}'), File.getContent(target.command));
		});
	}

	@:pin('control')
	@:killer('M-RUN-FOREIGN-OVERWRITTEN')
	public function testAWindowsCommandWithNoEngineBelowItStays(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			final target: InstallPlace = windowsPlace(dir);
			FileSystem.createDirectory(target.root);
			File.saveContent(target.command, FOREIGN);
			Assert.raises(() -> within(dir, lib, Run.install.bind(target, 'Windows')), InstallFailure);
			Assert.equals(FOREIGN, File.getContent(target.command));
			Assert.isFalse(FileSystem.exists('$lib/bin/apq-npm.js'), 'the refusal comes before the build');
		});
	}

	@:pin('control')
	@:killer('M-RUN-VERSION-UNCOMPARED')
	public function testACommandAnsweringAnotherVersionFailsTheInstall(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			stand(lib, '9.9.9', '1.2.3');
			final run: ScriptRun = installed(dir, lib, ['install', '--build']);
			Assert.equals(1, run.status);
			Assert.equals('anyparse install: ${command(dir)} does not answer version 9.9.9 and exit 0: 1.2.3\n', run.err);
			stand(lib, '1.2.3', '1.2.3', 3);
			Assert.equals(1, installed(dir, lib, ['install', '--build']).status, 'the right version from a failing command');
		});
	}

	@:pin('control')
	@:killer('M-RUN-NODE-UNCHECKED')
	public function testAMachineWithoutNodeIsToldBeforeTheBuild(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			withEnv(['PATH' => dir.file('nothing')], () -> {
				final run: ScriptRun = installed(dir, lib, ['install', '--build']);
				Assert.equals(1, run.status);
				Assert.stringContains('no node is on PATH', run.err);
			});
		});
	}

	@:pin('control')
	@:killer('M-RUN-COPY-FAILURE-UNSAID')
	public function testADirectoryThatTakesNoWriteIsNamed(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			final share: String = dir.file('home dir/.local/share');
			FileSystem.createDirectory(Path.directory(share));
			File.saveContent(share, '');
			final run: ScriptRun = installed(dir, lib, ['install', '--build']);
			Assert.equals(1, run.status);
			Assert.stringContains('cannot write apq into $share/anyparse', run.err);
		});
	}

	@:pin('control')
	@:killer('M-RUN-BUILD-FAILURE-IGNORED')
	public function testAFailedBuildNamesTheCompilersError(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			File.saveContent('$lib/src/Main.hx', 'class Main { static function main() noSuchName(); }\n');
			final run: ScriptRun = installed(dir, lib, ['install', '--build']);
			Assert.equals(1, run.status);
			Assert.stringContains('it needs Haxe 4.3.4 or later', run.err);
			Assert.stringContains('noSuchName', run.err);
		});
	}

	@:pin('control')
	@:killer('M-RUN-LIBRARY-ALWAYS-INSTALLED')
	public function testTheBuildLibraryIsInstalledOnlyWhenItIsAbsent(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			final log: String = '${haxelib(dir)}.log';
			Assert.isFalse(installed(dir, lib, ['install', '--build']).out.contains('hxnodejs'));
			Assert.equals('libpath hxnodejs\n', File.getContent(log));
			File.saveContent('${haxelib(dir)}.libpath-fails', '');
			final run: ScriptRun = installed(dir, lib, ['install', '--build']);
			Assert.equals(0, run.status, run.err);
			Assert.stringContains('Installing the haxelib hxnodejs', run.out);
			Assert.equals('libpath hxnodejs\nlibpath hxnodejs\ninstall hxnodejs --always\n', File.getContent(log));
		});
	}

	@:pin('control')
	@:killer('M-RUN-LIBRARY-FAILURE-IGNORED')
	public function testABuildLibraryThatCannotBeInstalledIsNamedWithItsCommand(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			for (call in ['libpath', 'install']) File.saveContent('${haxelib(dir)}.$call-fails', '');
			final run: ScriptRun = installed(dir, lib, ['install', '--build']);
			Assert.equals(1, run.status);
			Assert.stringContains('run `haxelib install hxnodejs` in', run.err);
			Assert.stringContains('Error: no install', run.err);
		});
	}

	/** The script as haxelib starts it: compiled for neko, in the library's directory, the caller's directory added. */
	@:pin('guard')
	public function testTheCompiledScriptInstalls(): Void {
		installing(dir -> {
			final build: String = dir.file('build');
			FileSystem.createDirectory(build);
			for (name in ['run.hxml', 'src', 'tools']) Fs.symlinkSync(Path.join([CliFixture.repoRoot(), name]), '$build/$name');
			Command.of(['haxe', 'run.hxml']).at(build).check();
			final script: Command = Command.of(['neko', '$build/run.n', 'install', CALLER])
				.env('HOME', dir.file('home dir'))
				.env('XDG_DATA_HOME', '');
			final lib: String = library(dir);
			final npm: String = npm(dir);
			within(dir, lib, () -> {
				final fetched: Result = script.at(lib).run();
				Assert.equals(0, fetched.status, fetched.err);
				Assert.stringContains('apq 1.2.3 is installed: ${npmCommand(dir)}\n', fetched.out);
				Assert.isFalse(FileSystem.exists(command(dir)), 'the package of npm needs no build');
				File.saveContent('$npm.out', npmError('ETARGET', 'No matching version found.'));
				final built: Result = script.at(lib).run();
				Assert.equals(0, built.status, built.err);
			});
			Assert.equals('1.2.3\n', Command.of([command(dir)]).check().out);
		});
	}

	@:pin('control')
	@:killer('M-RUN-NPM-LATEST', 'M-RUN-NPM-BY-THE-HAXELIB-NAME', 'M-RUN-NPM-PATIENT')
	public function testAnInstallFetchesThePackageOfItsOwnVersionFromNpm(): Void {
		installing(dir -> {
			final npm: String = npm(dir);
			final run: ScriptRun = installed(dir, library(dir), ['install']);
			Assert.equals(0, run.status, run.err);
			Assert.equals(
				'install --global --json --silent --fetch-retries 1 --fetch-retry-mintimeout 1000 ${Run.NPM_PACKAGE}@1.2.3\n'
				+ 'prefix --global\n',
				File.getContent('$npm.log')
			);
			Assert.stringContains('apq 1.2.3 is installed: ${npmCommand(dir)}\n', run.out);
			Assert.stringContains(Run.pathAdvice(Path.directory(npmCommand(dir)), 'Linux'), run.out);
			Assert.isFalse(run.out.contains('Building apq from source'));
			Assert.isFalse(FileSystem.exists(command(dir)), 'npm makes the only command');
		});
	}

	/**
	 * Each code is one npm gave: a version or a package that is not published, a registry that refuses, one that has no address, one
	 * that never answers.
	 */
	@:pin('control')
	@:killer('M-RUN-NPM-FALLBACK-DROPPED', 'M-RUN-NPM-FALLBACK-UNSAID', 'M-RUN-NPM-SILENT-REGISTRY-STOPS')
	public function testAPackageNpmCannotGetIsBuiltFromSource(): Void {
		for (code in ['ETARGET', 'E404', 'ECONNREFUSED', 'ENOTFOUND', 'FETCH_ERROR']) installing(dir -> {
			File.saveContent('${npm(dir)}.out', npmError(code, 'said of $code'));
			final run: ScriptRun = installed(dir, library(dir), ['install']);
			Assert.equals(0, run.status, run.err);
			Assert.stringContains(
				'\nnpm cannot get ${Run.NPM_PACKAGE}@1.2.3 (said of $code), so apq is built from source instead.\n', run.out
			);
			Assert.stringContains('apq 1.2.3 is installed: ${command(dir)}\n', run.out);
			Assert.equals('1.2.3\n', Command.of([command(dir)]).check().out);
		});
	}

	@:pin('control')
	@:killer('M-RUN-NPM-ABSENCE-UNSAID')
	public function testAMachineWithoutNpmBuildsFromSource(): Void {
		installing(dir -> {
			final run: ScriptRun = installed(dir, library(dir), ['install']);
			Assert.equals(0, run.status, run.err);
			Assert.isTrue(run.out.startsWith('No npm is on PATH, so apq is built from source instead.\n'), run.out);
			Assert.equals('1.2.3\n', Command.of([command(dir)]).check().out);
		});
	}

	/** A directory npm may not write and an `apq` npm did not put there are the user's to settle, and so is what npm cannot explain. */
	@:pin('control')
	@:killer('M-RUN-NPM-FAILURE-HIDDEN')
	public function testAFailureOfTheMachinesNpmStopsWithItsMessage(): Void {
		final refusal: String = 'npm did not install ${Run.NPM_PACKAGE}@1.2.3 (`haxelib run anyparse install --build` needs no npm)';
		for (code in ['EACCES', 'EEXIST', null]) installing(dir -> {
			File.saveContent('${npm(dir)}.out', npmError(code, 'said of $code'));
			final run: ScriptRun = installed(dir, library(dir), ['install']);
			Assert.equals(1, run.status);
			Assert.equals('anyparse install: $refusal: said of $code\n', run.err);
			Assert.isFalse(FileSystem.exists(command(dir)), 'nothing is built');
		});
	}

	/** npm 7 and 8 print the document on the error stream; a failure with no document is told by its first line. */
	@:pin('control')
	@:killer('M-RUN-NPM-ERROR-STREAM-UNREAD', 'M-RUN-NPM-PLAIN-FAILURE-UNSAID')
	public function testAFailureIsReadFromTheErrorStreamToo(): Void {
		installing(dir -> {
			final npm: String = npm(dir);
			final lib: String = library(dir);
			File.saveContent('$npm.err', npmError('EACCES', 'no access'));
			Assert.stringContains(': no access\n', installed(dir, lib, ['install']).err);
			File.saveContent('$npm.err', 'npm error: a broken npm\n');
			final plain: ScriptRun = installed(dir, lib, ['install']);
			Assert.equals(1, plain.status);
			Assert.stringContains(': npm error: a broken npm\n', plain.err);
		});
	}

	/** haxelib starts the script in the library's directory, so a relative path is one of the directory the user called it from. */
	@:pin('control')
	@:killer('M-RUN-FROM-LIBRARY-DIRECTORY')
	public function testAPackedPackageIsInstalledFromThePathTheUserGave(): Void {
		for (given => path in [
			'some dir/apq.tgz' => '${CALLER}some dir/apq.tgz',
			'/other/apq.tgz' => '/other/apq.tgz'
		]) installing(dir -> {
			final npm: String = npm(dir);
			final run: ScriptRun = installed(dir, library(dir), ['install', '--from', given]);
			Assert.equals(0, run.status, run.err);
			Assert.isTrue(File.getContent('$npm.log').contains(' $path\n'), File.getContent('$npm.log'));
			Assert.stringContains('apq 1.2.3 is installed: ${npmCommand(dir)}\n', run.out);
		});
	}

	@:pin('control')
	@:killer('M-RUN-FROM-FAILURE-IGNORED', 'M-RUN-FROM-WITHOUT-NPM-BUILDS')
	public function testAPackedPackageThatDoesNotInstallIsNotReplacedByABuild(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			final bare: ScriptRun = installed(dir, lib, ['install', '--from', '/a.tgz']);
			Assert.equals(1, bare.status);
			Assert.stringContains('--from needs npm', bare.err);
			File.saveContent('${npm(dir)}.out', npmError('ETARGET', 'no version'));
			final run: ScriptRun = installed(dir, lib, ['install', '--from', '/a.tgz']);
			Assert.equals(1, run.status);
			Assert.stringContains('npm did not install /a.tgz', run.err);
			Assert.isFalse(FileSystem.exists(command(dir)), 'nothing is built');
		});
	}

	@:pin('control')
	@:killer('M-RUN-NPM-COMMAND-UNRUN')
	public function testACommandOfNpmAnsweringAnotherVersionFailsTheInstall(): Void {
		installing(dir -> {
			final npm: String = npm(dir, '9.9.9');
			final run: ScriptRun = installed(dir, library(dir), ['install', '--from', '/a.tgz']);
			Assert.equals(1, run.status);
			Assert.isTrue(File.getContent('$npm.log').endsWith('prefix --global\n'));
			Assert.equals('anyparse install: ${npmCommand(dir)} does not answer version 1.2.3 and exit 0: 9.9.9\n', run.err);
		});
	}

	@:pin('control')
	@:killer('M-RUN-NPM-PREFIX-FAILURE-IGNORED')
	public function testAnNpmThatNamesNoDirectoryFailsTheInstall(): Void {
		installing(dir -> {
			FileSystem.deleteFile('${npm(dir)}.prefix');
			final run: ScriptRun = installed(dir, library(dir), ['install']);
			Assert.equals(1, run.status);
			Assert.stringContains('npm does not name its global directory', run.err);
		});
	}

	/** On Windows npm is a .cmd file, started by its path, and its commands stand in the prefix itself. */
	@:pin('control')
	@:killer('M-RUN-NPM-WINDOWS-COMMAND-IN-BIN')
	public function testAWindowsInstallTakesTheCmdFilesOfNpm(): Void {
		installing(dir -> {
			final npm: String = npm(dir);
			final cmd: String = '${dir.file('programs')}\\npm.cmd';
			for (name in ['', '.prefix', '.version']) File.copy('$npm$name', '$cmd$name');
			Fs.chmodSync(cmd, '755');
			final installed: String = '${dir.file('npm dir')}\\apq.cmd';
			program(installed, 'echo 1.2.3');
			var run: ScriptRun = { status: -1, out: '', err: '' };
			within(dir, library(dir), () -> run = script(['install'], 'Windows', ['PATH' => dir.file('programs')]));
			Assert.equals(0, run.status, run.err);
			Assert.stringContains('apq 1.2.3 is installed: $installed\n', run.out);
		});
	}

	/** A link that leads to the installed command is not another `apq`. */
	@:pin('control')
	@:killer('M-RUN-SHADOW-UNSAID', 'M-RUN-SHADOW-BY-ITS-OWN-LINK')
	public function testAnotherApqThatComesFirstOnPathIsNamed(): Void {
		installing(dir -> {
			final lib: String = library(dir);
			final bin: String = dir.file('early');
			final path: String = '$bin:${Path.directory(npmCommand(dir))}';
			final npm: String = npm(dir);
			program('$bin/apq', 'echo 0.1.0');
			final other: ScriptRun = installed(dir, lib, ['install'], path);
			Assert.equals(0, other.status, other.err);
			Assert.stringContains(Run.shadowedBy('$bin/apq', Path.directory(npmCommand(dir))), other.out);
			FileSystem.deleteFile('$bin/apq');
			Fs.symlinkSync(npmCommand(dir), '$bin/apq');
			FileSystem.deleteFile('$npm.log');
			Assert.isTrue(installed(dir, lib, ['install'], path).out.endsWith('apq 1.2.3 is installed: ${npmCommand(dir)}\n'));
		});
	}

	@:pin('control')
	@:killer('M-RUN-SHADOW-WORDS')
	public function testTheWarningOfAnotherApqNamesItAndTheDirectoryToPutFirst(): Void {
		final said: String = Run.shadowedBy('/early/apq', '/npm/bin');
		Assert.stringContains('first on your PATH: /early/apq.', said);
		Assert.stringContains('put /npm/bin before', said);
	}

	@:pin('control')
	@:killer('M-RUN-NO-VERSION-IS-LATEST')
	public function testALibraryWithoutAVersionInstallsNothing(): Void {
		installing(dir -> {
			final npm: String = npm(dir);
			final lib: String = library(dir);
			File.saveContent('$lib/haxelib.json', '{"name": "library"}\n');
			final run: ScriptRun = installed(dir, lib, ['install']);
			Assert.equals(1, run.status);
			Assert.stringContains('haxelib.json names no version', run.err);
			Assert.isFalse(FileSystem.exists('$npm.log'));
		});
	}

	/** npm links no command when its configuration says `bin-links=false`, and then its directory of commands may not exist. */
	@:pin('control')
	@:killer('M-RUN-COMMAND-ABSENCE-UNSEEN')
	public function testAnNpmThatMakesNoCommandFailsTheInstallInOneLine(): Void {
		for (args in [['install'], ['install', '--from', '/a.tgz']]) installing(dir -> {
			program(npm(dir), '[ "$$1" != prefix ] || cat "$$0.prefix"');
			final run: ScriptRun = installed(dir, library(dir), args);
			Assert.equals(1, run.status);
			Assert.equals(
				'anyparse install: the install ended without an error, but its command ${npmCommand(dir)} is not there\n', run.err
			);
			Assert.isFalse(FileSystem.exists(Path.directory(npmCommand(dir))));
		});
	}

	/** `body` over a scratch directory, where the machine has the links and modes an install makes. */
	private static function installing(body: (dir: TempDir) -> Void): Void {
		if (Node.process.platform == 'win32')
			Assert.pass('an install on Windows starts a .cmd file, which node does not run');
		else
			TempDir.with(body);
	}

	/** The command an install into the home directory of `dir` makes. */
	private static function command(dir: TempDir): String {
		return dir.file('home dir/.local/bin/apq');
	}

	/** The place of a Windows install, spelled so that this system reads it. */
	private static function windowsPlace(dir: TempDir): InstallPlace {
		final root: String = dir.file('local dir/anyparse');
		return { root: root, command: '$root/apq.cmd' };
	}

	/**
	 * The stand-in for haxelib: it does whatever it is asked, except a command that a file `<it>.<command>-fails` names, and
	 * writes every call down in `<it>.log`. No test then changes the haxelib repository of the machine.
	 */
	private static function haxelib(dir: TempDir): String {
		return dir.file('programs/haxelib');
	}

	/**
	 * The script run in the library `lib` for the user whose home is in `dir` and whose PATH is the stand-in programs of `dir`, then
	 * `path`.
	 */
	private static function installed(dir: TempDir, lib: String, args: Array<String>, path: String = ''): ScriptRun {
		var run: ScriptRun = { status: -1, out: '', err: '' };
		within(
			dir, lib,
			() -> run = script(args, 'Linux', [
				'HOME' => dir.file('home dir'),
				'PATH' => '${Path.directory(haxelib(dir))}:$path'
			])
		);
		return run;
	}

	/** `body` run in the library `lib` with the stand-in haxelib of `dir` first on PATH. */
	private static function within(dir: TempDir, lib: String, body: () -> Void): Void {
		final caller: String = Sys.getCwd();
		final path: String = '${Path.directory(haxelib(dir))}:${Sys.getEnv('PATH')}';
		Sys.setCwd(lib);
		CliFixture.always(() -> Sys.setCwd(caller), () -> withEnv(['PATH' => path], body));
	}

	/** The script over `args` as haxelib passes them, on `system` with the variables `values`. */
	private static function script(args: Array<String>, system: String, values: Map<String, String>): ScriptRun {
		var status: Int = -1;
		var out: String = '';
		final err: String = CliFixture.captureStderr(
			() -> out = CliFixture.captureStdout(() -> status = Run.run(args.concat([CALLER]), system, env(values)))
		);
		return { status: status, out: out, err: err };
	}

	private static function env(values: Map<String, String>): (name: String) -> Null<String> {
		return name -> values[name];
	}

	/** `body` with the variables `values` set in this process. */
	private static function withEnv(values: Map<String, String>, body: () -> Void): Void {
		final declared: Map<String, Null<String>> = [ for (name in values.keys()) name => Sys.getEnv(name) ];
		for (name => value in values) Sys.putEnv(name, value);
		CliFixture.always(() -> for (name => value in declared) Sys.putEnv(name, value), body);
	}

	/** A program at `path`: the shell script `text`. */
	private static function program(path: String, text: String): Void {
		FileSystem.createDirectory(Path.directory(path));
		File.saveContent(path, '#!/bin/sh\n$text\n');
		Fs.chmodSync(path, '755');
	}

	/** A library of version 1.2.3 whose build writes an engine answering it, and the haxelib it is installed with. */
	private static function library(dir: TempDir): String {
		final lib: String = dir.file('library');
		for (sub in ['bin', 'src', 'tools/vendor/library-1']) FileSystem.createDirectory('$lib/$sub');
		program(haxelib(dir), 'echo "$$@" >> "$$0.log"\n[ ! -e "$$0.$$1-fails" ] || { echo "Error: no $$1" >&2; exit 1; }');
		program('$lib/${Run.WINDOWS_COMMAND}', 'exec node "$${0%/*}/bin/apq-npm.js" "$$@"');
		File.saveContent('$lib/shebang.txt', '#!/usr/bin/env node\n');
		File.saveContent(
			'$lib/bin/apq-npm.hxml',
			"-cp src\n-main Main\n-D source-header=\n--macro includeFile('shebang.txt', 'top')\n-js bin/apq-npm.js\n"
		);
		for (file in ['bin/apq.js', 'bin/apq-launch.js', 'tools/vendor/library-1/data.zz']) File.saveContent('$lib/$file', '$file\n');
		stand(lib, '1.2.3', '1.2.3');
		return lib;
	}

	/** Makes the library `lib` one of `version`, whose engine answers `answer` outside the library and exits with `status`. */
	private static function stand(lib: String, version: String, answer: String, status: Int = 0): Void {
		final answered: String = 'require("fs").existsSync("shebang.txt") ? "asked in the library" : "$answer"';
		final code: String = 'console.log($answered); process.exitCode = $status';
		File.saveContent('$lib/haxelib.json', '{"name": "library", "version": "$version"}\n');
		File.saveContent('$lib/src/Main.hx', 'class Main { static function main() js.Syntax.code(\'$code\'); }\n');
	}

	/** The command the stand-in npm of `dir` installs. */
	private static function npmCommand(dir: TempDir): String {
		return dir.file('npm dir/bin/apq');
	}

	/**
	 * The stand-in for npm, whose `apq` answers `version`: it writes every call down in `<it>.log` and fails with what a file
	 * `<it>.out` or `<it>.err` holds for that stream.
	 */
	private static function npm(dir: TempDir, version: String = '1.2.3'): String {
		final it: String = dir.file('programs/npm');
		program(
			it,
			'echo "$$@" >> "$$0.log"\n[ "$$1" != prefix ] || exec cat "$$0.prefix"\n[ ! -e "$$0.out" ] || { cat "$$0.out"; exit 1; }\n'
			+ '[ ! -e "$$0.err" ] || { cat "$$0.err" >&2; exit 1; }\nat="${dir.file('npm dir')}/bin"\n'
			+ 'mkdir -p "$$at" && printf \'#!/bin/sh\\necho %s\\n\' "$$(cat "$$0.version")" > "$$at/apq"\nchmod 755 "$$at/apq"'
		);
		File.saveContent('$it.prefix', '${dir.file('npm dir')}\n');
		File.saveContent('$it.version', version);
		return it;
	}

	/** What npm prints for a failure of `code`, null when npm has no code for it. */
	private static function npmError(code: Null<String>, summary: String): String {
		final spelled: String = code == null ? 'null' : '"$code"';
		return '{"error": {"code": $spelled, "summary": "$summary", "detail": "more\\nlines"}}\n';
	}

}
