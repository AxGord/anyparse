package anyparse.check.haxe.oracle;

import anyparse.check.LintConfig.OracleGenerate;
import anyparse.check.config.GenerateNeed;
import anyparse.check.config.GenerateSteps;
import anyparse.proc.ProcessRun;
import anyparse.proc.SpawnJob;
import anyparse.query.FileIdentity;
import haxe.io.Path;

/**
 * The one answer to "what does apq itself do around a declarative generation" (`GenerateSteps`): the host and the
 * prerequisites that skip it, the tree it clears before the program runs, the files it prunes and writes after — each a
 * filesystem step or one program with its arguments, so a generation starts no shell on any host.
 */
@:nullSafety(Strict) final class GenerateStepsRun {

	/** The name of the system this process runs on, as `hosts` spells it. */
	public static function host(): String {
		return Sys.systemName().toLowerCase();
	}

	/** What `steps` needs that `host` is not (`needs a mac host`), or null when its generation can run there. */
	public static function hostRefusal(steps: GenerateSteps, host: String): Null<String> {
		return steps.hosts.length == 0 || steps.hosts.contains(host) ? null : 'needs a ${steps.hosts.join(' or ')} host';
	}

	/** The job that writes `generate`'s hxml: its program and arguments for the declarative form, else its shell command line. */
	public static function job(generate: OracleGenerate, timeout: Int, groupFile: String): SpawnJob {
		final steps: Null<GenerateSteps> = generate.steps;
		return if (steps == null)
			{
				args: [],
				cwd: generate.root,
				shell: generate.command,
				timeout: timeout,
				groupFile: groupFile
			}
		else
			{
				cmd: steps.run[0],
				args: steps.run.slice(1),
				cwd: generate.root,
				timeout: timeout,
				groupFile: groupFile
			};
	}

	/** The job that checks `need`, run from `root` with no shell. */
	public static function needJob(need: GenerateNeed, root: String, timeout: Int): SpawnJob {
		return {
			cmd: need.run[0],
			args: need.run.slice(1),
			cwd: root,
			timeout: timeout
		};
	}

	/** What `need`'s check answered when the machine lacks it (`needs lime setup android — … exited 1`), or null when it passed. */
	public static function unmet(need: GenerateNeed, run: ProcessRun): Null<String> {
		final check: String = need.run.join(' ');
		return if (run.failure != '')
			'needs ${need.what} — `$check`: ${run.failure}'
		else if (run.status != 0)
			'needs ${need.what} — `$check` exited ${run.status}'
		else
			null;
	}

	/**
	 * Clears the way before the program runs: deletes every declared hxml, so one the program does not write is missing
	 * afterwards rather than stale, and makes each `clean` path an empty directory. A `clean` path or declared hxml
	 * through a symbolic link, or a directory standing at a declared hxml, refuses the run before anything is deleted.
	 * Null when done, else why not.
	 */
	public static function before(steps: GenerateSteps, root: String, hxmls: Array<String>): Null<String> {
		#if (sys || nodejs)
		final linked: Null<String> = throughLink(root, steps.clean.concat(hxmls));
		if (linked != null) return linked;
		for (hxml in hxmls) if (sys.FileSystem.exists(hxml) && sys.FileSystem.isDirectory(hxml)) return 'its hxml $hxml is a directory';
		try {
			for (hxml in hxmls) if (sys.FileSystem.exists(hxml)) sys.FileSystem.deleteFile(hxml);
			for (path in steps.clean) {
				final dir: String = Path.join([root, path]);
				if (sys.FileSystem.exists(dir)) removeTree(dir);
				sys.FileSystem.createDirectory(dir);
			}
		} catch (exception: haxe.Exception) {
			return 'could not clear its output before the run: ${exception.message}';
		}
		#end
		return null;
	}

	/**
	 * Finishes a run that succeeded: deletes every file inside a `clean` directory that lies under no directory named in
	 * `keep` (when `keep` names any), then writes each of `write`. A `clean` or `write` path through a symbolic link — the
	 * program may have made one — refuses it, so neither step reaches outside the config's directory. Null when done, else
	 * why not.
	 */
	public static function after(steps: GenerateSteps, root: String): Null<String> {
		#if (sys || nodejs)
		final linked: Null<String> = throughLink(root, steps.clean.concat(steps.write.map(file -> file.path)));
		if (linked != null) return linked;
		try {
			if (steps.keep.length > 0) for (path in steps.clean) prune(Path.join([root, path]), steps.keep, false);
			for (file in steps.write) {
				final path: String = Path.join([root, file.path]);
				sys.FileSystem.createDirectory(Path.directory(path));
				sys.io.File.saveContent(path, file.lines.map(line -> '$line\n').join(''));
			}
		} catch (exception: haxe.Exception) {
			return 'could not finish its output after the run: ${exception.message}';
		}
		#end
		return null;
	}

	/**
	 * Why the first of `paths` may not be cleared, written nor taken for an output: the path itself, or a component of it below
	 * `root` when it lies there, is a symbolic link, a dangling one included, since each is read without following it. Null when
	 * none is, and on a target that cannot read a link unfollowed. Whether a path lies below `root` is the filesystem's answer,
	 * not its spelling's (`rootOf`, asked of the directories above the path). A `root` refused itself (`rootRefusal`) refuses them all.
	 */
	public static function throughLink(root: String, paths: Array<String>): Null<String> {
		#if nodejs
		final refused: Null<String> = rootRefusal(root);
		if (refused != null) return refused;
		final top: String = Path.removeTrailingSlashes(Path.normalize(root));
		final topIdentity: String = FileIdentity.realPath(top);
		for (path in paths) {
			var at: String = Path.normalize(Path.isAbsolute(path) ? path : Path.join([top, path]));
			final stop: Null<String> = rootOf(Path.directory(at), top, topIdentity);
			final inside: Bool = stop != null;
			while (at != stop) {
				final stat: Null<js.node.fs.Stats> = try js.node.Fs.lstatSync(at) catch (exception: haxe.Exception) null;
				if (stat != null && stat.isSymbolicLink())
					return '"$path" leads through the symbolic link $at — apq never clears, writes nor takes a generation through one';
				if (!inside) break;
				at = Path.directory(at);
			}
		}
		#end
		return null;
	}

	/**
	 * Why no step may run from the config directory `root` at all, or null when they may: every path of the steps, and the
	 * generation's state, is joined to it as text, so a `..` after a symbolic link names another directory than the one the
	 * filesystem reads the config through. Null also on a target that cannot tell the two apart.
	 */
	public static function rootRefusal(root: String): Null<String> {
		#if nodejs
		final joined: String = FileIdentity.spelled(root);
		if (inode(root) != inode(joined))
			return '$root crosses a symbolic link before a "..", so its steps would reach $joined'
				+ ', another directory than the one the config was read from';
		#end
		return null;
	}

	/**
	 * The directory of `at`, `at` included, that is the directory `top`: `top` spelled alike, or one `FileIdentity` names the
	 * same, so another case or short-name spelling of the root and a link leading to it count as the root. A path that leaves the
	 * root through a link and enters it again has several: the outermost one, so the link between them is still judged. Null when
	 * none is the root.
	 */
	private static function rootOf(at: String, top: String, topIdentity: String): Null<String> {
		#if nodejs
		var outermost: Null<String> = null;
		var dir: String = at;
		while (dir != '') {
			if (dir == top) return dir;
			if (FileIdentity.realPath(dir) == topIdentity) outermost = dir;
			dir = Path.directory(dir);
		}
		return outermost;
		#else
		return null;
		#end
	}

	/** Which file the filesystem reaches through `path` exactly as spelled, its `..` taken after the links before it; null when none. */
	private static function inode(path: String): Null<String> {
		return #if nodejs try {
			final stat: js.node.fs.Stats = js.node.Fs.statSync(path);
			'${stat.dev}:${stat.ino}';
		} catch (exception: haxe.Exception) {
			null;
		} #else null #end;
	}

	#if (sys || nodejs)
	/**
	 * Deletes every regular file under `dir` that lies under no directory named in `keep`;
	 * `kept` when `dir` already does. A symbolic link is never followed nor deleted.
	 */
	private static function prune(dir: String, keep: Array<String>, kept: Bool): Void {
		if (!sys.FileSystem.exists(dir)) return;
		for (name in sys.FileSystem.readDirectory(dir)) {
			final path: String = Path.join([dir, name]);
			#if nodejs
			final stat: js.node.fs.Stats = js.node.Fs.lstatSync(path);
			if (stat.isSymbolicLink()) continue;
			final directory: Bool = stat.isDirectory();
			#else
			final directory: Bool = sys.FileSystem.isDirectory(path);
			#end
			if (directory)
				prune(path, keep, kept || keep.contains(name))
			else if (!kept)
				sys.FileSystem.deleteFile(path);
		}
	}

	/**
	 * Deletes `dir` and everything under it, never following a symbolic link out of it; a failure propagates, so a tree
	 * that would not clear is never generated into.
	 */
	private static function removeTree(dir: String): Void {
		#if nodejs
		js.Syntax.code("require('fs').rmSync({0}, { recursive: true })", dir);
		#else
		for (name in sys.FileSystem.readDirectory(dir)) {
			final path: String = Path.join([dir, name]);
			if (sys.FileSystem.isDirectory(path))
				removeTree(path)
			else
				sys.FileSystem.deleteFile(path);
		}
		sys.FileSystem.deleteDirectory(dir);
		#end
	}
	#end

}
