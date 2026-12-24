package anyparse.query;

import haxe.Exception;
import haxe.io.Path;

/**
 * The one answer to "where does apq keep what it remembers about one project": the directory `.apq` directly under the
 * project's root. In the project and not in the OS temp dir, because a reboot empties the temp dir and two shells may name
 * two of them, while the memory has to be met by every later run of the same tree.
 */
@:nullSafety(Strict) final class ProjectState {

	/** The name of the directory, directly under a project's root. */
	public static final STATE_DIR: String = '.apq';

	/** The state directory of the project rooted at `home`. */
	public static function dirOf(home: String): String {
		return Path.join([home, STATE_DIR]);
	}

	/**
	 * Makes an existing state directory ignore ITSELF, by a `.gitignore` of `*` (the pytest / ruff / mypy cache shape), so no
	 * project lists it in its own ignore file. One already there is the project's and stays. Null when `dir` is ignored or
	 * does not exist, else why the file could not be written.
	 */
	public static function ignoreItself(dir: String): Null<String> {
		#if (sys || nodejs)
		final ignore: String = Path.join([dir, '.gitignore']);
		if (!sys.FileSystem.exists(dir) || sys.FileSystem.exists(ignore)) return null;
		return try {
			sys.io.File.saveContent(ignore, '*\n');
			null;
		} catch (exception: Exception) {
			'could NOT write $ignore (${exception.message}) — list $STATE_DIR/ in the project\'s ignore file instead';
		};
		#else
		return null;
		#end
	}

}
