package anyparse.query.cli.gate;

import sys.FileSystem;
import sys.io.File;

using anyparse.util.Groups;
using Lambda;

/**
 * Directory filters used for the bounded search for a matching file.
 */
typedef GatePathSearch = { final excludeDirs: Array<String>; final hidden: Bool; };

/**
 * The words, file inputs and nested command sources projected for one pipeline stage.
 */
typedef HookStage = { final words: Array<String>; final inputs: Array<String>; final nested: Array<String>; };

/**
 * The one answer to "what does a shell command path mean to the read gate?"
 * Keeps the observed working directories and variables for one command analysis.
 */
@:nullSafety(Strict) final class GatePaths {

	private static inline final EXPANSION_STEPS: Int = 20000;
	private static inline final EXPANSION_WIDTH: Int = 2000;
	private static inline final SUBSTITUTION_DEPTH: Int = 3;
	private static inline final FOR_VALUES_START: Int = 3;
	private static inline final WALK_BUDGET: Int = 20000;
	private static final GIT_DIR: String = '.git';
	private static final DEPENDENCY_DIR: String = 'node_modules';

	private final _scratch: Array<String> = [];
	private final _cds: Array<String> = [];
	private final _vars: Map<String, Array<String>> = [];
	private final _roots: Array<String> = [];
	private final _stageDirectories: Map<HookStage, String> = [];
	private final _cwd: String;

	private var _current: String;

	public function new(cwd: String, scratch: Array<String>) {
		_cwd = cwd;
		_current = cwd;
		for (dir in scratch) if (dir != '') {
			_scratch.push(dir);
			_scratch.push(FileIdentity.realPath(dir));
		}
	}

	public function root(): String return _roots[0] ?? _cwd;

	public function observe(stage: HookStage, command: Null<HookCommand>): Void {
		_stageDirectories[stage] = _current;
		final words: Array<String> = stage.words;
		if (words[0] == 'for' && words[2] == 'in')
			_vars[words[1]] = substituteAll(words.slice(FOR_VALUES_START));
		else
			for (word in words) {
				if (!assignment(word)) break;
				final eq: Int = word.indexOf('=');
				final value: String = word.substr(eq + 1);
				if (value != '') _vars[word.substring(0, eq)] = substitute(value, 0);
			}
		if (command == null || command.head != 'cd' || command.args.length == 0) return;
		final target: String = command.args[0];
		if (target.contains('$') || target.startsWith('-')) return;
		final directory: String = absolute(_current, home(target));
		#if !nodejs
		if (!FileSystem.exists(directory)) return;
		#end
		if (!FileSystem.isDirectory(directory)) return;
		_current = directory;
		_cds.push(_current);
	}

	public function resolveRoots(): Void {
		for (dir in [_cwd].concat(_cds)) for (root in projectRoots(dir)) _roots.pushUnique(root);
	}

	public function substituteAll(words: Array<String>): Array<String> {
		return [ for (word in words) for (value in substitute(word, 0)) value ];
	}

	public function resolve(path: String): String {
		final expanded: String = home(path);
		final glob: Bool = isGlob(expanded);
		if (Path.isAbsolute(expanded)) return glob ? Path.normalize(expanded) : FileIdentity.realPath(expanded);
		for (offset in 0..._cds.length) {
			final candidate: String = Path.join([_cds[_cds.length - 1 - offset], expanded]);
			if (FileSystem.exists(glob ? Path.directory(candidate) : candidate)) return glob ? candidate : FileIdentity.realPath(candidate);
		}
		final candidate: String = Path.join([_cwd, expanded]);
		return glob ? candidate : FileIdentity.realPath(candidate);
	}

	public function inRoots(path: String): Bool return _roots.exists(root -> under(path, root));

	/** Output files resolve against the stage's directory even before they exist. */
	public function writesSource(stage: HookStage, operands: Array<String>): Bool {
		final directory: String = _stageDirectories[stage] ?? _cwd;
		for (operand in operands) for (value in substitute(operand, 0, directory)) if (value.endsWith('.hx')) {
			final target: String = FileIdentity.realPath(absolute(directory, home(value)));
			final project: Bool = inRoots(target) || projectRoots(Path.directory(target)).exists(inRoots);
			if (project && !isScratch(target, project)) return true;
		}
		return false;
	}

	public function isScratch(path: String, project: Bool = false): Bool {
		return ~/(^|\/)(node_modules|\.git)(\/|$)|-logs(\/|$)/.match(path)
			|| (!project && !inRoots(path) && _scratch.exists(root -> under(path, root)));
	}

	public function expand(path: String): Array<String> {
		if (!isGlob(path)) return [path];
		var current: Array<String> = ['/'];
		var budget: Int = EXPANSION_STEPS;
		for (segment in path.split('/')) if (segment != '') {
			final next: Array<String> = [];
			for (base in current) {
				if (budget <= 0) break;
				if (segment == '**') {
					budget = collectDescendants(base, next, budget);
				} else if (isGlob(segment)) {
					for (name in entries(base)) {
						if (--budget < 0) break;
						if (matches(segment, name) && (!name.startsWith('.') || segment.startsWith('.')))
							next.push(Path.join([base, name]));
					}
				} else {
					final child: String = Path.join([base, segment]);
					if (FileSystem.exists(child)) next.push(child);
				}
			}
			current = next.slice(0, EXPANSION_WIDTH);
		}
		return current.map(FileIdentity.realPath);
	}

	/**
	 * Whether a path belongs to the project the gate answers for, in any of its checkouts.
	 * Unlike `inRoots`, another repository the command changed into does not count.
	 */
	public function inProject(path: String): Bool {
		final project: Array<String> = projectRoots(root());
		return projectRoots(path).exists(checkout -> project.exists(root -> under(checkout, root)));
	}

	private function substitute(word: String, depth: Int, ?directory: String): Array<String> {
		final withPwd: String = ~/\$\{PWD\}|\$PWD(?![A-Za-z0-9_])/g.map(word, _ -> directory ?? _current);
		if (!withPwd.contains('$') || depth > SUBSTITUTION_DEPTH) return [withPwd];
		for (name => values in _vars) {
			final dollar: String = '\\$';
			final pattern: EReg = new EReg('$dollar\\{$name\\}|$dollar$name(?![A-Za-z0-9_])', 'g');
			if (!pattern.match(withPwd)) continue;
			final result: Array<String> = [];
			for (value in values)
				for (sub in substitute(pattern.map(withPwd, _ -> value), depth + 1, directory))
					if (result.length < EXPANSION_WIDTH) result.push(sub);
			return result;
		}
		return [home(withPwd)];
	}

	public static function projectRoots(dir: String): Array<String> {
		var current: String = FileIdentity.realPath(dir);
		while (true) {
			final git: String = Path.join([current, GIT_DIR]);
			if (FileSystem.exists(git)) {
				final content: String = try File.getContent(git) catch (exception: Exception) '';
				final pointer: EReg = ~/^gitdir:\s*(.+)$/m;
				final worktree: EReg = ~/^(.*)[\/\\]\.git[\/\\]worktrees[\/\\][^\/\\]+$/;
				return pointer.match(content) && worktree.match(absolute(current, pointer.matched(1).trim()))
					? [current, FileIdentity.realPath(worktree.matched(1))]
					: [current];
			}
			final parent: String = Path.directory(current);
			if (parent == '') return [];
			current = parent;
		}
	}

	public static function entries(path: String): Array<String> {
		return try FileSystem.readDirectory(path) catch (exception: Exception) [];
	}

	public static function walkDirectory(path: String): Bool {
		return #if nodejs try js.node.Fs.lstatSync(path).isDirectory() catch (exception: Exception) false #else FileSystem.exists(path)
			&& FileSystem.isDirectory(path)
			&& FileIdentity.realPath(path) == FileIdentity.spelled(path) #end;
	}

	public static function walkFile(path: String): Bool {
		return #if nodejs try
			js.node.Fs.lstatSync(path).isFile()
		catch (exception: Exception)
			false #else FileSystem.exists(path) && !FileSystem.isDirectory(path) #end;
	}

	public static function ignoredDir(name: String): Bool return name == GIT_DIR || name == DEPENDENCY_DIR || name.endsWith('-logs');

	public static function dirHolds(spec: GatePathSearch, dir: String, ext: String, allowed: String -> Bool): Bool {
		var budget: Int = WALK_BUDGET;
		final stack: Array<String> = [dir];
		while (stack.length > 0) {
			final base: String = stack[stack.length - 1];
			stack.pop();
			for (name in entries(base)) {
				if (--budget < 0) return false;
				final path: String = Path.join([base, name]);
				if (walkDirectory(path)) {
					if (ignoredDir(name) || (!spec.hidden && name.startsWith('.'))) continue;
					if (!spec.excludeDirs.exists(glob -> matches(glob, name))) stack.push(path);
				} else if (name.endsWith(ext) && allowed(name)) {
					return true;
				}
			}
		}
		return false;
	}

	public static function assignment(word: String): Bool return ~/^[A-Za-z_][A-Za-z0-9_]*=/.match(word);

	public static function isGlob(word: String): Bool return Glob.isGlob(word) || word.contains('{');

	public static function matches(pattern: String, name: String): Bool {
		final brace: EReg = ~/\{([^{}]*)\}/;
		final pending: Array<String> = [pattern];
		var budget: Int = EXPANSION_WIDTH;
		while (pending.length > 0 && budget-- > 0) {
			final next: String = pending[pending.length - 1];
			pending.pop();
			if (!brace.match(next)) {
				if (Glob.covers(next, name)) return true;
				continue;
			}
			final left: String = brace.matchedLeft();
			final right: String = brace.matchedRight();
			for (option in brace.matched(1).split(',')) pending.push(left + option + right);
		}
		return false;
	}

	private static function collectDescendants(base: String, into: Array<String>, budget: Int): Int {
		final stack: Array<String> = [base];
		var remaining: Int = budget;
		while (stack.length > 0 && remaining > 0) {
			final dir: String = stack[stack.length - 1];
			stack.pop();
			into.push(dir);
			final names: Array<String> = entries(dir);
			final width: Int = Std.int(Math.min(remaining, names.length));
			remaining -= width;
			for (index in 0...width) {
				final name: String = names[index];
				if (name == GIT_DIR || name == DEPENDENCY_DIR) continue;
				final child: String = Path.join([dir, name]);
				if (walkDirectory(child)) stack.push(child);
			}
		}
		return remaining;
	}

	private static function home(path: String): String {
		final home: String = #if nodejs js.node.Os.homedir() #else Sys.getEnv('HOME') ?? '' #end;
		return path.startsWith('~/') ? Path.join([home, path.substr(2)]) : path;
	}

	private static function absolute(base: String, path: String): String {
		return Path.isAbsolute(path) ? Path.normalize(path) : Path.join([base, path]);
	}

	private static function under(path: String, root: String): Bool {
		return path == root || path.startsWith(Path.addTrailingSlash(root));
	}

}
