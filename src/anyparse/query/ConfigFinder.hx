package anyparse.query;

/**
 * One config document a walk-up found: its content and the ABSOLUTE path it was read
 * from, which is what lets a caller resolve a config-relative setting against the
 * directory of the document that declared it.
 */
typedef ConfigFile = { var content: String; var path: String; }

/**
 * A whole walk-up: the readable documents nearest first, plus the paths of any that
 * EXIST and could not be read. The second list is not diagnostics tidiness — a chain
 * that silently drops a document the project wrote applies the ancestor's answer to a
 * question the project already answered, with nothing on stderr to say so.
 */
typedef ConfigChain = { var documents: Array<ConfigFile>; var unreadable: Array<String>; }

/**
 * Walks up the directory tree from a file looking for a named project config,
 * returning its content. The shared IO half of every walk-up config lookup
 * (`checkstyle.json` via `CheckstyleConfigFinder`, `apq.json` via
 * `LintConfig.discover`); the conditional compilation for file IO lives here in
 * one place so callers stay target-agnostic.
 */
@:nullSafety(Strict) final class ConfigFinder {

	/**
	 * The files that mark a project root — the directory holding one is the LAST an
	 * inheriting walk reads, its own document included. Lives here rather than at the
	 * calling layer because it is a fact about the WALK, and any future chain-folding
	 * config must stop at the same place this one does.
	 */
	public static final PROJECT_ROOT_MARKERS: Array<String> = ['.git', LIBRARY_MANIFEST];

	/** The project config's file name — the one answer to "what is the config called"; every reader goes through it. */
	public static final PROJECT_CONFIG: String = 'apq.json';

	/** The former name of `PROJECT_CONFIG`, still read (same format, same inheritance chain); a directory holding both is an error. */
	public static final LEGACY_PROJECT_CONFIG: String = 'apqlint.json';

	/** The marker of a git work tree alone — a `projectRoot` that must stop at the repository, not at a nested library. */
	public static final REPOSITORY_MARKERS: Array<String> = ['.git'];

	/** The manifest a published library keeps at its project root. */
	private static inline final LIBRARY_MANIFEST: String = 'haxelib.json';

	/**
	 * EVERY project config on the way up from `path`'s directory, NEAREST FIRST — the chain a config that
	 * EXTENDS its ancestors is folded from (`LintConfig.discover`), as opposed to the nearest-only entries below,
	 * which are what a config that REPLACES its ancestors wants. In each directory `PROJECT_CONFIG` or, failing
	 * it, `LEGACY_PROJECT_CONFIG`; a directory holding BOTH throws `ConfigConflict` — choosing one silently would
	 * apply settings the other was written to override.
	 *
	 * `boundary` names the files that mark a project root (`.git`, `haxelib.json`): the directory holding one is
	 * the LAST the walk reads, its own document included. That bound is not tidiness. A nearest-only lookup treats
	 * a stray document in `/tmp` or `$HOME` as a fallback nobody reaches once the project ships its own; a CHAIN
	 * folds it in regardless, and the project config carries `compilerOracle`, an hxml `CompilerOracle.typecheck`
	 * executes — an hxml is not inert (`--macro`, `--cmd`). Unbounded inheritance would let any writable ancestor
	 * directory choose what a lint of an unrelated project runs. Pass no boundary to walk to the filesystem root.
	 *
	 * An unreadable document does not stop the walk — the nearest config failing to open must not hide the ones
	 * above it — but its path is REPORTED in `unreadable` rather than dropped: silently losing a document the
	 * project wrote is the one outcome with no diagnostic at all.
	 */
	public static inline function findUpProject(path: String, ?boundary: Array<String>): ConfigChain {
		return walkUp(path, PROJECT_CONFIG, false, boundary, null, LEGACY_PROJECT_CONFIG);
	}

	/**
	 * EVERY `filename` from `path`'s directory up to and INCLUDING `stopDir`, NEAREST FIRST —
	 * the bound a chain has when the caller can COMPUTE where the walk ends instead of
	 * recognising it by a marker file, which is what a source root derived from a module's
	 * package is.
	 *
	 * A `stopDir` the walk is not UNDER ends it at `path`'s own directory: an unresolvable bound
	 * yields the shortest chain, never the longest — climbing past a bound would let an ancestor
	 * nobody named decide what this file sees.
	 */
	public static inline function findUpTo(path: String, filename: String, stopDir: String): ConfigChain {
		return walkUp(path, filename, false, null, stopDir);
	}

	/**
	 * Walk up from `path`'s directory looking for a file named `filename` and
	 * return its content, or null when none is found, it cannot be read, or the
	 * target has no file IO.
	 */
	public static function findUp(path: String, filename: String): Null<String> {
		final found: Null<ConfigFile> = findUpFile(path, filename);
		return found?.content;
	}

	/**
	 * As `findUp`, but also returns the ABSOLUTE path of the config that matched, so a
	 * caller can resolve a config-relative setting against the config's own directory.
	 * Null when none is found, unreadable, or the target has no file IO. UNBOUNDED, as
	 * it always was — a nearest-only lookup is reached by a stray ancestor document only
	 * when the project ships none of its own, which is the fallback it is meant to be.
	 */
	public static function findUpFile(path: String, filename: String): Null<ConfigFile> {
		final found: Array<ConfigFile> = walkUp(path, filename, true).documents;
		return found.length == 0 ? null : found[0];
	}

	/** Whether a readable FILE exists at `path` — the one existence probe outside a walk, so the IO stays here. */
	public static function fileExists(path: String): Bool {
		return #if (sys || nodejs) sys.FileSystem.exists(path) && !sys.FileSystem.isDirectory(path) #else false #end;
	}

	/**
	 * `path` absolute against the process directory — the form every walk here names a file it found in — so a
	 * path a caller holds and one a walk answered compare equal exactly when they name one file. Unchanged on a
	 * target with no file IO.
	 */
	public static function absolute(path: String): String {
		return #if (sys || nodejs) sys.FileSystem.absolutePath(path) #else path #end;
	}

	/**
	 * The nearest directory at or above `dir` holding one of `markers` (default `PROJECT_ROOT_MARKERS`) — the project root
	 * the inheriting walk stops at — or null when none does, or the target has no file IO.
	 */
	public static function projectRoot(dir: String, ?markers: Array<String>): Null<String> {
		#if (sys || nodejs)
		var current: String = haxe.io.Path.removeTrailingSlashes(sys.FileSystem.absolutePath(dir));
		while (current != '') {
			if (marksProjectRoot(current, markers ?? PROJECT_ROOT_MARKERS)) return current;
			final parent: String = haxe.io.Path.directory(current);
			if (parent == current) break;
			current = parent;
		}
		#end
		return null;
	}

	/**
	 * Whether the project `dir` belongs to publishes a library: its root (`projectRoot`) holds the library manifest. A manifest
	 * of an enclosing directory past that root is another project's.
	 */
	public static function publishesLibrary(dir: String): Bool {
		final root: Null<String> = projectRoot(dir);
		return root != null && fileExists('$root/$LIBRARY_MANIFEST');
	}

	/** Whether `dir` lies strictly beneath `bound` — the walk may climb while it does, and stops AT `bound`. */
	private static inline function under(dir: String, bound: String): Bool {
		return dir != bound && dir.indexOf('$bound/') == 0;
	}

	/**
	 * The shared walk: from `path`'s directory upward, collecting each readable
	 * `filename` and the path of each one that exists but cannot be read.
	 * `stopAtFirst` answers the nearest one only — and, faithful to the contract
	 * `findUpFile` has always had, treats an unreadable nearest match as no match at
	 * all rather than walking past it. `boundary` ends the walk AFTER the directory holding one of its
	 * files, so a project root's own document is still read; `stopDir` ends it after that directory itself.
	 */
	private static function walkUp(
		path: String, filename: String, stopAtFirst: Bool, ?boundary: Array<String>, ?stopDir: String, ?alias: String
	): ConfigChain {
		final out: Array<ConfigFile> = [];
		final unreadable: Array<String> = [];
		#if (sys || nodejs)
		final bound: Null<String> = stopDir == null ? null : sys.FileSystem.absolutePath(stopDir);
		var dir: String = haxe.io.Path.directory(sys.FileSystem.absolutePath(path));
		while (dir != '') {
			var candidate: String = '$dir/$filename';
			if (alias != null && fileExists('$dir/$alias')) {
				if (fileExists(candidate)) throw new ConfigConflict(dir, filename, alias);
				candidate = '$dir/$alias';
			}
			if (sys.FileSystem.exists(candidate) && !sys.FileSystem.isDirectory(candidate)) {
				final content: Null<String> = try sys.io.File.getContent(candidate) catch (exception: haxe.Exception) null;
				// Re-bound: strict null-safety does not carry a narrowed local into a structure literal.
				if (content == null) {
					unreadable.push(candidate);
				} else {
					final text: String = content;
					out.push({ content: text, path: candidate });
				}
				if (stopAtFirst) return { documents: out, unreadable: unreadable };
			}
			// A computed bound the walk is not UNDER cannot be reached by climbing, and climbing past
			// it is the fail-open direction — an ancestor nobody asked for decides what this file sees.
			if (marksProjectRoot(dir, boundary) || (bound != null && !under(dir, bound))) break;
			final parent: String = haxe.io.Path.directory(dir);
			if (parent == dir) break;
			dir = parent;
		}
		#end
		return { documents: out, unreadable: unreadable };
	}

	/** Whether `dir` holds any of `boundary`'s files — the project root the walk stops at. False when no boundary was asked for. */
	private static function marksProjectRoot(dir: String, boundary: Null<Array<String>>): Bool {
		if (boundary == null) return false;
		#if (sys || nodejs)
		for (marker in boundary) if (sys.FileSystem.exists('$dir/$marker')) return true;
		#end
		return false;
	}

}
