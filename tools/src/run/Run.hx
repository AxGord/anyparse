package run;

import anyparse.proc.ProcessSpawn;
import anyparse.proc.ProgramPath;
import anyparse.query.FileIdentity;
import anyparse.query.format.json.HaxelibJsonParser;
import devkit.Result;
import devkit.TreeFiles;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * Where an installed `apq` stands: `root` holds the engine in `bin/` and what it reads in `tools/vendor/`, `command` is the
 * file a shell runs, whose directory belongs on PATH.
 */
typedef InstallPlace = { final root: String; final command: String; }

/** Where an install takes `apq` from: npm's registry, a packed npm package at an absolute path, or the sources of this package. */
private enum InstallRoute {
	Prebuilt;
	Packed(tgz: String);
	Source;
}

/** Why an install stopped, in the words the user reads. */
final class InstallFailure extends Exception {}

/**
 * The run script of the haxelib package: `haxelib run anyparse install` installs the prebuilt `apq` of the package's own version
 * from npm, or builds it from the package's sources. The one answer to "where does a haxelib install put the apq command, and
 * what may it overwrite". It is compiled for neko (`run.hxml`), where a child process has no directory of its own and runs in
 * this process's.
 */
@:nullSafety(Strict) final class Run {

	public static inline final USAGE: String = 'usage: haxelib run anyparse install [--build | --from <tgz>]';

	/** The package of npm that carries `apq`. It is not the name of the haxelib package, which npm refuses as too similar to `argparse`. */
	public static inline final NPM_PACKAGE: String = 'anyparse-cli';

	/** The file of the package that is the command on Windows: it starts `ENTRY` below its own directory. */
	public static final WINDOWS_COMMAND: String = 'tools/src/run/apq.cmd';

	/** The most output kept of one program. */
	private static inline final MAX_OUTPUT: Int = 64 * 1024 * 1024;

	/** `Sys.systemName` of Windows. */
	private static final WINDOWS: String = 'Windows';

	/** The library the build needs beside the package. */
	private static final BUILD_LIBRARY: String = 'hxnodejs';

	/** The build that writes `ENGINE` into the package. */
	private static final BUILD: String = 'bin/apq-npm.hxml';

	/** The file node starts, which finds the rest of `ENGINE` beside itself. */
	private static final ENTRY: String = 'bin/apq-npm.js';

	/** What the build writes and an installed `apq` runs. */
	private static final ENGINE: Array<String> = ['bin/apq.js', 'bin/apq-launch.js', ENTRY];

	/** The files the engine reads at run time, at the same place relative to it as in the package. */
	private static final VENDOR: String = 'tools/vendor';

	/**
	 * npm's codes of a package it could not get, the version not published yet and a registry that does not answer among them: the
	 * build from source needs neither. Any other failure is of this machine's npm, where the user has a choice to make.
	 */
	private static final FALLBACK_CODES: Array<String> = [
		'E404',
		'ETARGET',
		'ENOTFOUND',
		'EAI_AGAIN',
		'EAI_FAIL',
		'ECONNREFUSED',
		'ECONNRESET',
		'ETIMEDOUT',
		'ERR_SOCKET_TIMEOUT',
		'FETCH_ERROR',
		'ENETUNREACH',
		'EHOSTUNREACH',
		'ENOTCACHED',
		'E502',
		'E503',
		'E504'
	];

	public static function main(): Void {
		Sys.exit(run(Sys.args(), Sys.systemName(), Sys.getEnv));
	}

	/**
	 * The exit status of a `haxelib run` call in the package's directory: `args` ends with the directory of the caller, which
	 * haxelib adds.
	 */
	public static function run(args: Array<String>, system: String, env: (name: String) -> Null<String>): Int {
		final route: Null<InstallRoute> = routeOf(args.slice(0, -1), args[args.length - 1]);
		if (route == null) {
			Sys.stderr().writeString('$USAGE\n');
			return 2;
		}
		try {
			final version: String = packageVersion();
			final command: String = switch route {
				case Prebuilt: prebuilt(version, system, env);
				case Packed(tgz): packed(tgz, system, env);
				case Source: fromSource(system, env);
			}
			Sys.println('apq $version is installed: $command');
			final dir: String = Path.directory(command);
			final first: Null<String> = ProgramPath.find('apq', system == WINDOWS, env);
			if (first != null && !isSameFile(first, command, system))
				Sys.println(shadowedBy(first, dir));
			else if (!isOnPath(dir, env('PATH') ?? '', system))
				Sys.println(pathAdvice(dir, system));
			return 0;
		} catch (exception: InstallFailure) {
			Sys.stderr().writeString('anyparse install: ${exception.message}\n');
			return 1;
		}
	}

	/**
	 * The place of this user's `apq` on `system`, outside the haxelib repository so that it outlives a change of the library's
	 * version. A relative `XDG_DATA_HOME` counts as unset, as its specification says.
	 */
	public static function place(system: String, env: (name: String) -> Null<String>): InstallPlace {
		final variable: String = system == WINDOWS ? 'LOCALAPPDATA' : 'HOME';
		final base: String = env(variable) ?? '';
		if (base == '') throw new InstallFailure('$variable is not set, so there is no user directory to install apq into');
		if (system == WINDOWS) {
			final root: String = '${Path.removeTrailingSlashes(base)}\\anyparse';
			return { root: root, command: '$root\\apq.cmd' };
		}
		final data: String = env('XDG_DATA_HOME') ?? '';
		return {
			root: Path.join([Path.isAbsolute(data) ? data : Path.join([base, '.local/share']), 'anyparse']),
			command: Path.join([base, '.local/bin/apq'])
		};
	}

	/**
	 * Whether the directory `dir` is an entry of the PATH value `path`, in any spelling.
	 */
	public static function isOnPath(dir: String, path: String, system: String): Bool {
		return path.split(system == WINDOWS ? ';' : ':').map(pathKey.bind(_, system)).contains(pathKey(dir, system));
	}

	/** What a user does to make a shell find `dir`; the installer changes neither PATH nor a shell profile. */
	public static function pathAdvice(dir: String, system: String): String {
		final how: String = system == WINDOWS
			? 'Open "Edit environment variables for your account" from the Start menu, add that directory to Path'
			: 'Add this line to the profile of your shell (~/.zprofile for zsh, ~/.profile for bash): export PATH="$dir:$$PATH"';
		return '$dir is not on your PATH, so a shell does not find apq yet. $how, then open a new terminal.';
	}

	/** Why the install does not touch the `command` standing in its way; `link` is what it points to when it is a link. */
	public static function inTheWay(command: String, link: Null<String>): String {
		final what: String = link == null ? '' : ', a link to $link,';
		return '$command$what is in the way: this installer did not put it there. Remove or rename it, then run the install again';
	}

	/**
	 * Builds `apq` in the package, the current directory, puts it at `target` the way `system` runs a command, and runs the
	 * installed one.
	 */
	public static function install(target: InstallPlace, system: String): Void {
		refuseForeign(target, system);
		if (!exec('node', ['--version']).ok)
			throw new InstallFailure('apq runs on Node.js 18 or later, and no node is on PATH: install it from https://nodejs.org');
		requireBuildLibrary();
		Sys.println('Building apq from source; this takes a minute or two.');
		final build: Result = exec('haxe', [BUILD]);
		if (!build.ok)
			throw new InstallFailure('apq does not build from ${Sys.getCwd()}; it needs Haxe 4.3.4 or later: ${build.firstError()}');
		try {
			copy(target, system);
		} catch (exception: Exception) {
			throw new InstallFailure('cannot write apq into ${target.root}: ${exception.message}');
		}
		if (system != WINDOWS) {
			final entry: String = Path.join([target.root, ENTRY]);
			// the compiler writes the entry without the mode a command needs; what stands at the command by now is an earlier link
			require(exec('chmod', ['755', entry]), 'cannot make $entry a command');
			require(exec('ln', ['-sf', entry, target.command]), 'cannot link ${target.command}');
		}
		verify(target.command);
	}

	/** What a user does when a shell finds the `apq` at `first` before the one installed into `dir`. */
	public static function shadowedBy(first: String, dir: String): String {
		return 'Another apq comes first on your PATH: $first. Remove it, or put $dir before its directory.';
	}

	/**
	 * Fails the install when something that no earlier install made stands at the command of `target`. Windows has a file for a
	 * command, which is of this installer when the entry it starts stands below it.
	 */
	private static function refuseForeign(target: InstallPlace, system: String): Void {
		final dir: String = Path.directory(target.command);
		// a link whose target is gone does not exist by `FileSystem.exists`, yet it is in the way
		if (!FileSystem.exists(dir) || !FileSystem.readDirectory(dir).contains(Path.withoutDirectory(target.command))) return;
		final entry: String = Path.join([target.root, ENTRY]);
		final link: Null<String> = linkTarget(target.command);
		final own: Bool = system == WINDOWS ? FileSystem.exists(entry) : link == entry;
		if (!own) throw new InstallFailure(inTheWay(target.command, link));
	}

	/** Where the link at `path` leads, null for a file that is not a link and on Windows, which has no `readlink`. */
	private static function linkTarget(path: String): Null<String> {
		final link: Result = exec('readlink', [path]);
		return link.ok ? link.out.rtrim() : null;
	}

	/** Installs the library the build needs when haxelib does not find it from the package's directory. */
	private static function requireBuildLibrary(): Void {
		if (exec('haxelib', ['libpath', BUILD_LIBRARY]).ok) return;
		Sys.println('Installing the haxelib $BUILD_LIBRARY, which the build needs.');
		require(
			exec('haxelib', ['install', BUILD_LIBRARY, '--always']),
			'the build needs the haxelib $BUILD_LIBRARY; run `haxelib install $BUILD_LIBRARY` in ${Sys.getCwd()}'
			+ ', then the install again. haxelib said'
		);
	}

	/** Copies the built engine and what it reads to `target`, and on Windows its command. */
	private static function copy(target: InstallPlace, system: String): Void {
		final files: Array<String> = ENGINE.concat(TreeFiles.below('.', VENDOR, _ -> true));
		for (file in files) {
			final to: String = Path.join([target.root, file]);
			FileSystem.createDirectory(Path.directory(to));
			File.copy(file, to);
		}
		FileSystem.createDirectory(Path.directory(target.command));
		if (system == WINDOWS) File.copy(WINDOWS_COMMAND, target.command);
	}

	/**
	 * Fails the install unless `command`, run outside the package, answers the version of the package.
	 */
	private static function verify(command: String): Void {
		final expected: String = packageVersion();
		if (!FileSystem.exists(command))
			throw new InstallFailure('the install ended without an error, but its command $command is not there');
		Sys.setCwd(Path.directory(command));
		final run: Result = exec(command, ['--version']);
		if (!run.ok || run.out.trim() != expected)
			throw new InstallFailure('$command does not answer version $expected and exit 0: ${run.firstError()}');
	}

	/** Fails the install with `what` and the program's own first error unless `result` is a success. */
	private static function require(result: Result, what: String): Void {
		if (!result.ok) throw new InstallFailure('$what: ${result.firstError()}');
	}

	/** Runs `program` in the current directory, with no shell in between. */
	private static function exec(program: String, args: Array<String>): Result {
		return new Result(program, ProcessSpawn.exec({ cmd: program, args: args }, MAX_OUTPUT));
	}

	/** The route the words `asked` name, a relative package taken from the directory `caller`; null for a call that is no install. */
	private static function routeOf(asked: Array<String>, caller: String): Null<InstallRoute> {
		if (asked[0] != 'install') return null;
		return switch asked.slice(1) {
			case []: Prebuilt;
			case ['--build']: Source;
			case ['--from', tgz]: Packed(Path.isAbsolute(tgz) ? tgz : Path.join([caller, tgz]));
			case _: null;
		}
	}

	/** Installs the npm package of this `version`, or builds from source when npm cannot get it; answers the command. */
	private static function prebuilt(version: String, system: String, env: (name: String) -> Null<String>): String {
		final npm: Null<String> = ProgramPath.find('npm', system == WINDOWS, env);
		final what: String = '$NPM_PACKAGE@$version';
		if (npm != null) {
			Sys.println('Installing $what from npm.');
			final error: Null<NpmError> = npmInstall(npm, what);
			if (error == null) return npmCommand(npm, system);
			if (!FALLBACK_CODES.contains(error.code ?? '')) throw npmFailure(what, error);
			Sys.println('npm cannot get $what (${error.summary}), so apq is built from source instead.');
		} else {
			Sys.println('No npm is on PATH, so apq is built from source instead.');
		}
		return fromSource(system, env);
	}

	/** Installs the packed npm package at `tgz`, which the user named, so that no failure falls back; answers the command. */
	private static function packed(tgz: String, system: String, env: (name: String) -> Null<String>): String {
		final npm: Null<String> = ProgramPath.find('npm', system == WINDOWS, env);
		if (npm == null) throw new InstallFailure('--from needs npm, and no npm is on PATH: it comes with Node.js, https://nodejs.org');
		final error: Null<NpmError> = npmInstall(npm, tgz);
		if (error != null) throw npmFailure(tgz, error);
		return npmCommand(npm, system);
	}

	/** Builds from source and installs into the user's own directory; answers the command. */
	private static function fromSource(system: String, env: (name: String) -> Null<String>): String {
		final target: InstallPlace = place(system, env);
		install(target, system);
		return target.command;
	}

	/** What npm said when it could not install `what` for the user, null when it did. */
	private static function npmInstall(npm: String, what: String): Null<NpmError> {
		// npm's own retries keep a user without a network waiting for more than a minute
		final retries: Array<String> = ['--fetch-retries', '1', '--fetch-retry-mintimeout', '1000'];
		final run: Result = exec(npm, ['install', '--global', '--json', '--silent'].concat(retries).concat([what]));
		if (run.ok) return null;
		final said: Null<NpmError> = try
			// npm 7 and 8 print the document among their errors
			NpmAnswerParser.parse(run.out.trim() == '' ? run.err : run.out).error
		catch (_: Exception)
			null;
		return { code: said?.code, summary: said?.summary ?? run.firstError() };
	}

	/** The failure of an npm install that is the user's to settle, in npm's own words. */
	private static function npmFailure(what: String, error: NpmError): InstallFailure {
		return new InstallFailure('npm did not install $what (`haxelib run anyparse install --build` needs no npm): ${error.summary}');
	}

	/** The `apq` npm made in the directory of its global commands, run once. */
	private static function npmCommand(npm: String, system: String): String {
		final prefix: Result = exec(npm, ['prefix', '--global']);
		require(prefix, 'npm does not name its global directory');
		final dir: String = prefix.out.trim();
		final command: String = system == WINDOWS ? '$dir\\apq.cmd' : '$dir/bin/apq';
		verify(command);
		return command;
	}

	/** The version of this package, whose directory is the current one. */
	private static function packageVersion(): String {
		final version: Null<String> = HaxelibJsonParser.parse(File.getContent('haxelib.json')).version;
		// without a version npm would install its latest one
		if (version == null) throw new InstallFailure('${Sys.getCwd()}haxelib.json names no version');
		return version;
	}

	/** Whether two paths lead to one file, through any links. */
	private static function isSameFile(a: String, b: String, system: String): Bool {
		return pathKey(FileIdentity.realPath(a), system) == pathKey(FileIdentity.realPath(b), system);
	}

	/** What two spellings of one path on `system` have in common: Windows reads a path in any case and with either slash. */
	private static function pathKey(path: String, system: String): String {
		return Path.removeTrailingSlashes(system == WINDOWS ? Path.normalize(path).toLowerCase() : path);
	}

}
