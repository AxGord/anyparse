package run;

import anyparse.proc.ProcessSpawn;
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

/** Why an install stopped, in the words the user reads. */
final class InstallFailure extends Exception {}

/**
 * The run script of the haxelib package: `haxelib run anyparse install` builds `apq` from the package's sources and installs
 * it for the user. The one answer to "where does a haxelib install put the apq command, and what may it overwrite". It is
 * compiled for neko (`run.hxml`), where a child process has no directory of its own and runs in this process's.
 */
@:nullSafety(Strict) final class Run {

	public static inline final USAGE: String = 'usage: haxelib run anyparse install [--build]';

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

	public static function main(): Void {
		Sys.exit(run(Sys.args(), Sys.systemName(), Sys.getEnv));
	}

	/**
	 * The exit status of a `haxelib run` call in the package's directory: `args` ends with the directory of the caller, which
	 * haxelib adds. `--build` names the build from source, which is what `install` does without it too.
	 */
	public static function run(args: Array<String>, system: String, env: (name: String) -> Null<String>): Int {
		final asked: Array<String> = args.slice(0, -1);
		if (asked[0] != 'install' || asked.length > 2 || (asked.length == 2 && asked[1] != '--build')) {
			Sys.stderr().writeString('$USAGE\n');
			return 2;
		}
		try {
			final target: InstallPlace = place(system, env);
			final version: String = install(target, system);
			Sys.println('apq $version is installed: ${target.command}');
			final dir: String = Path.directory(target.command);
			if (!isOnPath(dir, env('PATH') ?? '', system)) Sys.println(pathAdvice(dir, system));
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

	/** Whether the directory `dir` is an entry of the PATH value `path`; Windows reads a path in any case and with either slash. */
	public static function isOnPath(dir: String, path: String, system: String): Bool {
		final windows: Bool = system == WINDOWS;
		function key(entry: String): String {
			return windows ? Path.removeTrailingSlashes(Path.normalize(entry)).toLowerCase() : Path.removeTrailingSlashes(entry);
		}
		return path.split(windows ? ';' : ':').map(key).contains(key(dir));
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
	 * Builds `apq` in the package, the current directory, and puts it at `target` the way `system` runs a command; answers the
	 * version the installed one gave.
	 */
	public static function install(target: InstallPlace, system: String): String {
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
		return verified(target);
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

	/** The version the command of `target` answers outside the package, which has to be the package's own. */
	private static function verified(target: InstallPlace): String {
		final expected: Null<String> = HaxelibJsonParser.parse(File.getContent('haxelib.json')).version;
		Sys.setCwd(target.root);
		final run: Result = exec(target.command, ['--version']);
		final answer: String = run.out.trim();
		if (run.ok && answer == expected) return answer;
		throw new InstallFailure('${target.command} does not answer version $expected and exit 0: ${run.firstError()}');
	}

	/** Fails the install with `what` and the program's own first error unless `result` is a success. */
	private static function require(result: Result, what: String): Void {
		if (!result.ok) throw new InstallFailure('$what: ${result.firstError()}');
	}

	/** Runs `program` in the current directory, with no shell in between. */
	private static function exec(program: String, args: Array<String>): Result {
		return new Result(program, ProcessSpawn.exec({ cmd: program, args: args }, MAX_OUTPUT));
	}

}
