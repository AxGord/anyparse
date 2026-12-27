package anyparse.check.haxe.oracle;

import anyparse.core.ContentHash;
import anyparse.proc.ProcessRun;
import anyparse.proc.ProcessSpawn;
import anyparse.query.ProjectState;
import anyparse.util.Compare;
import haxe.Exception;
import haxe.io.Path;

/**
 * The one answer to "what do the files beside its hashed sources hold that a macro of the build compiled in this directory
 * may read": a table, a template, a manifest. Which of them a compile reads, the compiler does not say, so a verdict may
 * cross into another checkout only when all of them agree.
 *
 * They are the files of the enclosing git tree, uncommitted, untracked and ignored ones included. Of the ignored ones, what
 * builds and apq make is left out (`madeUnder`, `ProjectState`), since two builds of one content differ in bytes; a macro that
 * reads a file there all the same is a hole of the comparison. A directory git does not describe gives every file under it.
 */
@:nullSafety(Strict) final class OracleDataFiles {

	/**
	 * The most files one digest covers, and the most entries a walk reads: past it the comparison would cost what it saves.
	 */
	private static inline final MAX_FILES: Int = 20000;

	/** The most bytes one digest reads, for the same reason. */
	private static inline final MAX_BYTES: Float = 64.0 * 1024 * 1024;

	/** The output cap of the listing. */
	private static inline final LISTING_BUFFER: Int = 64 * 1024 * 1024;

	/**
	 * One hash over every such file of the build `hxml` compiled in `root`, by its path from there and its content, the files
	 * `hashed` already holds left out; null when they are too many, or one cannot be read. `outputs` are the absolute paths the build
	 * declares it writes. `memo` holds what was read of the tree already, the hash of a file by its absolute path among it, for a
	 * caller that asks for several builds of one tree.
	 */
	public static function digest(
		root: String, hxml: String, hashed: Map<String, String>, outputs: Array<String>, ?memo: Map<String, String>
	): Null<String> {
		#if (sys || nodejs)
		final files: Null<Array<String>> = listed(root, hxml, outputs, memo);
		if (files == null || files.length > MAX_FILES) return null;
		final beside: Array<{ file: String, path: String }> = [ for (file in files) {
			final path: String = Path.normalize(Path.join([root, file]));
			if (!hashed.exists(path)) { file: file, path: path };
		} ];
		var bytes: Float = 0;
		for (entry in beside) {
			final size: Null<Float> = sizeOf(entry.path);
			if (size == null) return null;
			bytes += size;
		}
		if (bytes > MAX_BYTES) return null;
		final lines: Array<String> = [];
		for (entry in beside) {
			final hash: Null<String> = memo?.get(entry.path) ?? hashOf(entry.path);
			if (hash == null) return null;
			memo?.set(entry.path, hash);
			lines.push('${entry.file} $hash');
		}
		lines.sort(Compare.compareString);
		return ContentHash.md5(lines.join('\n'));
		#else
		return null;
		#end
	}

	/**
	 * The files of the git tree around `root` that `kinds` of `git ls-files` name, relative to `root`; null when git does not answer.
	 * `memo` holds a listing by its command line: a tree of many ignored files is listed once for all its builds.
	 */
	private static function gitFiles(root: String, kinds: Array<String>, memo: Null<Map<String, String>>): Null<Array<String>> {
		final args: Array<String> = ['ls-files', '-z'].concat(kinds).concat(['--exclude-standard', '--', ':/']);
		final asked: String = 'git -C $root ${args.join(' ')}';
		final listing: Null<String> = memo?.get(asked) ?? listingOf(root, args);
		if (listing == null) return null;
		memo?.set(asked, listing);
		return [ for (file in listing.split('\x00')) if (file != '') file ];
	}

	/**
	 * What the path of an ignored file starts with, a slash after it, when builds made it: the compiler's own `dump`, and for each of
	 * `outputs` the directory that holds it, where other builds leave theirs too. Of an output directly in `root` it is the output
	 * itself and the names that extend it, for that directory holds the sources; one outside `root` keeps its absolute path, which
	 * no listed file starts with.
	 */
	private static function madeUnder(root: String, outputs: Array<String>): Array<String> {
		final checkout: CheckoutRoot = new CheckoutRoot(root);
		return ['dump/'].concat([ for (output in outputs) {
			final path: String = checkout.relative(output);
			final dir: String = Path.directory(path);
			final starts: Array<String> = dir == '' ? ['$path/', '$path.'] : ['$dir/'];
			for (start in starts) start;
		} ]);
	}

	/** What git run in `root` with `args` prints; null unless it ran to its end, since a part of a listing compares nothing. */
	private static function listingOf(root: String, args: Array<String>): Null<String> {
		final run: ProcessRun = ProcessSpawn.exec({ cmd: 'git', args: args, cwd: root }, LISTING_BUFFER);
		return run.status == 0 ? run.out : null;
	}

	#if (sys || nodejs)
	/**
	 * The files to compare, relative to `root`: those of the git tree around it, one git still lists but the tree no longer holds left
	 * out, or every file under `root` when it is in no git tree or in an ignored part of one, where `hxml` is not among them. Null
	 * when they cannot be listed.
	 */
	private static function listed(
		root: String, hxml: String, outputs: Array<String>, memo: Null<Map<String, String>>
	): Null<Array<String>> {
		final kept: Null<Array<String>> = gitFiles(root, ['--cached', '--others'], memo);
		if (kept == null || !kept.contains(new CheckoutRoot(root).relative(hxml))) return walked(root);
		final ignored: Null<Array<String>> = gitFiles(root, ['--others', '--ignored'], memo);
		if (ignored == null) return null;
		final made: Array<String> = madeUnder(root, outputs);
		return kept.filter(file ->
			sys.FileSystem.exists(Path.join([root, file]))
		).concat(
			ignored.filter(file -> !'/$file'.contains('/${ProjectState.STATE_DIR}/') && !made.exists(start -> '$file/'.startsWith(start)))
		);
	}

	/**
	 * Every file under `root`, relative to it, but git's own and what apq keeps about the project; null when the tree is too large to
	 * compare.
	 */
	private static function walked(root: String): Null<Array<String>> {
		final files: Array<String> = [];
		final dirs: Array<String> = [''];
		var read: Int = 0;
		try
			while (dirs.length > 0) {
				final dir: String = dirs.pop() ?? '';
				for (entry in sys.FileSystem.readDirectory(Path.join([root, dir]))) if (
					entry != '.git' && entry != ProjectState.STATE_DIR
				) {
					if (++read > MAX_FILES) return null;
					final path: String = Path.join([dir, entry]);
					(sys.FileSystem.isDirectory(Path.join([root, path])) ? dirs : files).push(path);
				}
			}
		catch (exception: Exception)
			return null;
		return files;
	}

	/** The size of the file at `path`, null for a path the file system refuses. */
	private static function sizeOf(path: String): Null<Float> {
		return try sys.FileSystem.stat(path).size catch (exception: Exception) null;
	}

	/**
	 * The md5 of the bytes at `path`, or null when they cannot be read, as of a nested repository, which git lists as one directory.
	 */
	private static function hashOf(path: String): Null<String> {
		return try ContentHash.md5Bytes(sys.io.File.getBytes(path)) catch (exception: Exception) null;
	}
	#end

}
