package anyparse.query.cli;

import anyparse.ds.Set;
import anyparse.query.UnreadSources.UnreadSource;
import anyparse.util.Compare;
import haxe.io.Path;
import sys.FileSystem;

using Lambda;

/**
 * The one answer to "which source files of a project did a run leave unread": every file of the grammar under the project's
 * directory that is neither a run file nor a file of the resolution scope. A hidden directory, `node_modules` and a directory
 * holding a repository of its own are no part of the project: they hold tool state, copies and other projects.
 */
@:nullSafety(Strict) final class UnreadProjectFiles {

	/** Directories whose sources belong to no build of the project. */
	private static final SKIPPED_DIRECTORIES: Array<String> = ['node_modules'];

	/**
	 * The files of grammar `lang` under each of `homes` that `isRead`, asked by `identity`, does not know, each named by its path
	 * from its home. A directory reached twice is walked once; one that cannot be listed and a file that cannot be read are left out.
	 */
	public static function read(
		lang: String, homes: Array<String>, isRead: (String) -> Bool, identity: (String) -> String
	): Array<UnreadSource> {
		final out: Array<UnreadSource> = [];
		final walked: Set<String> = new Set<String>();
		for (home in homes) {
			final files: Array<String> = filesUnder(home, '', lang, identity, walked);
			files.sort(Compare.compareString);
			for (file in files) {
				final path: String = Path.join([home, file]);
				if (isRead(identity(path))) continue;
				final source: Null<String> = try CliIo.readSourceForParse(path) catch (_: Exception) null;
				if (source == null) continue;
				final text: String = source;
				out.push({ file: file, source: text });
			}
		}
		return out;
	}

	/**
	 * The files of grammar `lang` under the directory `dir` of `home`, each by its path from `home`. An entry that is no source is
	 * listed as a directory: one that is a plain file lists nothing. `walked` holds every directory reached, so a link back up ends
	 * the walk.
	 */
	private static function filesUnder(
		home: String, dir: String, lang: String, identity: (String) -> String, walked: Set<String>
	): Array<String> {
		final at: String = Path.join([home, dir]);
		final id: String = identity(at);
		final names: Array<String> = try FileSystem.readDirectory(at) catch (_: Exception) [];
		if (walked.has(id) || (dir != '' && names.exists(name -> ConfigFinder.REPOSITORY_MARKERS.contains(name)))) return [];
		walked.add(id);
		final paths: Array<String> = [
			for (name in names) if (!name.startsWith('.') && !SKIPPED_DIRECTORIES.contains(name)) Path.join([dir, name])
		];
		return paths.flatMap(path -> CliArgs.langOfFile(path) == lang ? [path] : filesUnder(home, path, lang, identity, walked));
	}

}
