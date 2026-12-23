package anyparse.proc;

import haxe.Exception;
import haxe.io.Path;
#if (sys || nodejs)
import sys.FileSystem;
#end

using StringTools;

/**
 * The one answer to "which file on PATH does a shell run for a program's name",
 * and which ones stand behind it. A .cmd file of Windows is started by the path
 * found here: under its bare name it takes the current directory for its own.
 */
@:nullSafety(Strict) final class ProgramPath {

	/** The execute bits of a file's mode: owner, group and others. */
	private static inline final EXECUTE: Int = 73;

	/** The endings Windows runs a bare name by when PATHEXT names none. */
	private static final DEFAULT_ENDINGS: Array<String> = ['.com', '.exe', '.bat', '.cmd'];

	/** The first of `all`, null when there is none. */
	public static function find(name: String, windows: Bool, env: (name: String) -> Null<String>): Null<String> {
		return all(name, windows, env)[0];
	}

	/**
	 * Every program `name` on the PATH that `env` answers, in the order a shell tries them. Windows adds each ending of PATHEXT to
	 * the name; elsewhere a file without an execute bit is passed over.
	 */
	public static function all(name: String, windows: Bool, env: (name: String) -> Null<String>): Array<String> {
		final endings: Array<String> = windows ? endingsOf(env('PATHEXT') ?? '') : [''];
		final programs: Array<String> = [];
		// an empty entry would name the root of the disk
		for (dir in (env('PATH') ?? '').split(windows ? ';' : ':')) if (dir != '') for (ending in endings) {
			final file: String = Path.removeTrailingSlashes(dir) + (windows ? '\\' : '/') + name + ending;
			if (isProgram(file, windows)) programs.push(file);
		}
		return programs;
	}

	/** The endings the PATHEXT value `pathExt` lists. A blank one would run the bare name, which Windows does not. */
	private static function endingsOf(pathExt: String): Array<String> {
		final endings: Array<String> = [ for (ending in pathExt.toLowerCase().split(';')) if (ending.trim() != '') ending.trim() ];
		return endings.length == 0 ? DEFAULT_ENDINGS : endings;
	}

	private static function isProgram(file: String, windows: Bool): Bool {
		#if (sys || nodejs)
		// `stat` throws for a path that names nothing, a dangling link included
		final mode: Int = try FileSystem.stat(file).mode catch (exception: Exception) return false;
		return !FileSystem.isDirectory(file) && (windows || (mode & EXECUTE) != 0);
		#else
		return false;
		#end
	}

}
