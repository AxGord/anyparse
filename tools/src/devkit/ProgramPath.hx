package devkit;

import haxe.io.Path;
import sys.FileSystem;

/**
 * The one answer to "which file on PATH does a shell run for a program's name". A .cmd file of Windows is started by the path
 * found here: under its bare name it takes the current directory for its own.
 */
@:nullSafety(Strict) final class ProgramPath {

	/** The execute bits of a file's mode: owner, group and others. */
	private static inline final EXECUTE: Int = 73;

	/**
	 * The first program `name` on the PATH that `env` answers, null when there is none. Windows adds each ending of PATHEXT to
	 * the name; elsewhere a file without an execute bit is passed over.
	 */
	public static function find(name: String, windows: Bool, env: (name: String) -> Null<String>): Null<String> {
		final endings: Array<String> = windows ? (env('PATHEXT') ?? '.COM;.EXE;.BAT;.CMD').toLowerCase().split(';') : [''];
		// an empty entry would name the root of the disk
		for (dir in (env('PATH') ?? '').split(windows ? ';' : ':')) if (dir != '') for (ending in endings) {
			final file: String = Path.removeTrailingSlashes(dir) + (windows ? '\\' : '/') + name + ending;
			if (isProgram(file, windows)) return file;
		}
		return null;
	}

	private static function isProgram(file: String, windows: Bool): Bool {
		return FileSystem.exists(file) && !FileSystem.isDirectory(file) && (windows || (FileSystem.stat(file).mode & EXECUTE) != 0);
	}

}
