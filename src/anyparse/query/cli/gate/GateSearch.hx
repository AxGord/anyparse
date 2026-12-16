package anyparse.query.cli.gate;

import sys.FileSystem;

using anyparse.util.Arrays;

/**
 * The path operands and file filters extracted from a search command.
 */
typedef GateSearchSpec = {
	final operands: Array<String>;
	var recursive: Bool;
	final includes: Array<String>;
	final excludes: Array<String>;
	final excludeDirs: Array<String>;
	final types: Array<String>;
	final typesNot: Array<String>;
	var hidden: Bool;
	var listOnly: Bool;
};

/**
 * Explicit file hits and whether the search reaches files through a directory or glob.
 */
typedef GateReach = { final files: Array<String>; var broad: Bool; };

/**
 * Evidence a shell command can read source or project JSON.
 */
enum GateFinding {
	SourceSearch(reach: GateReach);
	SourceView(reach: GateReach);
	FindView;
	ProjectJson;
}

/**
 * The gate invocation and its wrapper and version-control context.
 */
typedef HookCommand = {
	final head: String;
	final args: Array<String>;
	final rtkRead: Bool;
	final vcs: Bool;
	final gitGrep: Bool;
};

/**
 * The one answer to "which source or project JSON files can a grep-family command reach?"
 * Interprets command arguments after shell tokenization and resolves paths through GatePaths.
 */
@:nullSafety(Strict) final class GateSearch {

	private static final LONG_VALUES: Array<String> = [
		'include',
		'exclude',
		'exclude-dir',
		'include-dir',
		'exclude-from',
		'file',
		'regexp',
		'max-count',
		'after-context',
		'before-context',
		'context',
		'label',
		'directories',
		'devices',
		'binary-files',
		'group-separator',
		'glob',
		'iglob',
		'type',
		'type-not',
		'type-add',
		'replace',
		'threads',
		'max-filesize',
		'encoding',
		'max-depth',
		'sort',
		'sortr',
		'ignore-file',
		'pre',
		'pre-glob',
		'engine',
		'colors',
		'ignore',
		'depth'
	];

	public static function parseSearch(command: HookCommand, args: Array<String>): GateSearchSpec {
		final rg: Bool = command.head == 'rg';
		final ignoring: Bool = rg || command.head == 'ack' || command.head == 'ag';
		final values: String = if (rg)
			'efgtTmABCjMEr'
		else if (ignoring)
			'efmABCdDG'
		else
			'efmABCdD';
		final spec: GateSearchSpec = newSearch(ignoring || command.gitGrep, !ignoring);
		final positional: Array<String> = [];
		var patternGiven: Bool = false;
		var i: Int = 0;
		while (i < args.length) {
			final arg: String = args[i++];
			if (arg == '--') {
				for (rest in args.slice(i)) positional.push(rest);
				break;
			}
			if (arg.startsWith('--')) {
				final eq: Int = arg.indexOf('=');
				final name: String = eq < 0 ? arg.substr(2) : arg.substring(2, eq);
				final value: String = if (eq >= 0)
					arg.substr(eq + 1)
				else if (name != 'color' && LONG_VALUES.contains(name))
					args[i++] ?? ''
				else
					'';
				patternGiven = applyLongSearchOption(spec, name, value) || patternGiven;
			} else if (arg.length > 1 && arg.startsWith('-')) {
				final parsed: { next: Int, patternGiven: Bool } = parseShortSearch(spec, args, i, arg, values, rg);
				i = parsed.next;
				patternGiven = parsed.patternGiven || patternGiven;
			} else {
				positional.push(arg);
			}
		}
		collectSearchOperands(spec, patternGiven ? positional : positional.slice(1));
		return spec;
	}

	public static function searchReach(spec: GateSearchSpec, ext: String, paths: GatePaths, stdinFed: Bool): GateReach {
		final reach: GateReach = { files: [], broad: false };
		if (spec.listOnly) return reach;
		final operands: Array<String> = if (spec.operands.length > 0)
			paths.substituteAll(spec.operands)
		else if (stdinFed || !spec.recursive)
			[]
		else
			['.'];
		for (operand in operands) if (operand != '-') {
			final abs: String = paths.resolve(operand);
			final glob: Bool = GatePaths.isGlob(abs);
			for (file in paths.expand(abs)) {
				if (!FileSystem.exists(file) || paths.isScratch(file)) continue;
				if (ext == '.json' && !paths.inRoots(file)) continue;
				if (FileSystem.isDirectory(file)) {
					final filters: GatePaths.GatePathSearch = { hidden: spec.hidden, excludeDirs: spec.excludeDirs };
					if (spec.recursive && GatePaths.dirHolds(filters, file, ext, name -> allows(spec, name))) reach.broad = true;
				} else if (file.endsWith(ext) && allows(spec, Path.withoutDirectory(file))) {
					reach.files.push(file);
					reach.broad = reach.broad || glob;
				}
			}
		}
		return reach;
	}

	public static function searchFinding(spec: GateSearchSpec, paths: GatePaths, stdinFed: Bool): Null<GateFinding> {
		final hx: GateReach = searchReach(spec, '.hx', paths, stdinFed);
		if (hx.broad || hx.files.length > 0) return SourceSearch(hx);
		final json: GateReach = searchReach(spec, '.json', paths, stdinFed);
		return json.broad || json.files.length > 0 ? ProjectJson : null;
	}

	private static function newSearch(recursive: Bool, hidden: Bool): GateSearchSpec {
		return {
			operands: [],
			recursive: recursive,
			includes: [],
			excludes: [],
			excludeDirs: [],
			types: [],
			typesNot: [],
			hidden: hidden,
			listOnly: false
		};
	}

	private static function collectSearchOperands(spec: GateSearchSpec, operands: Array<String>): Void {
		final exclusion: EReg = ~/^:(?:!|\^|\(exclude\))(.*)$/;
		for (operand in operands) {
			if (exclusion.match(operand))
				spec.excludes.push(exclusion.matched(1));
			else if (!operand.startsWith(':'))
				spec.operands.push(operand);
		}
	}

	private static function parseShortSearch(
		spec: GateSearchSpec, args: Array<String>, index: Int, arg: String, values: String, rg: Bool
	): { next: Int, patternGiven: Bool } {
		var next: Int = index;
		for (k in 1...arg.length) {
			final ch: String = arg.charAt(k);
			if (values.contains(ch)) {
				final value: String = k + 1 < arg.length ? arg.substr(k + 1) : args[next++] ?? '';
				return { next: next, patternGiven: applyShortSearchOption(spec, ch, value, rg) };
			}
			if (!rg && (ch == 'r' || ch == 'R')) spec.recursive = true;
			if (rg && ch == 'u') spec.hidden = true;
		}
		return { next: next, patternGiven: false };
	}

	private static function applyLongSearchOption(spec: GateSearchSpec, name: String, value: String): Bool {
		switch name {
			case 'recursive', 'dereference-recursive':
				spec.recursive = true;
			case 'include', 'glob', 'iglob':
				addGlob(spec, value);
			case 'exclude':
				spec.excludes.push(value);
			case 'exclude-dir':
				spec.excludeDirs.push(value);
			case 'type':
				spec.types.push(value);
			case 'type-not':
				spec.typesNot.push(value);
			case 'hidden':
				spec.hidden = true;
			case 'files':
				spec.listOnly = true;
		}
		return name == 'file' || name == 'regexp' || name == 'files';
	}

	private static function applyShortSearchOption(spec: GateSearchSpec, name: String, value: String, rg: Bool): Bool {
		if (rg) switch name {
			case 'g':
				addGlob(spec, value);
			case 't':
				spec.types.push(value);
			case 'T':
				spec.typesNot.push(value);
		}
		return name == 'e' || name == 'f';
	}

	private static function addGlob(spec: GateSearchSpec, value: String): Void {
		if (value.startsWith('!'))
			spec.excludes.push(value.substr(1));
		else
			spec.includes.push(value);
	}

	private static function extensions(type: String): Array<String> {
		return switch type {
			case 'hx', 'haxe': ['.hx'];
			case 'json': ['.json'];
			case 'md', 'markdown': ['.md', '.markdown'];
			case 'js': ['.js', '.mjs', '.cjs'];
			case 'ts': ['.ts', '.tsx'];
			case 'py': ['.py'];
			case 'yaml': ['.yaml', '.yml'];
			case 'txt': ['.txt'];
			case 'sh': ['.sh'];
			case _: [];
		};
	}

	private static function matchesType(types: Array<String>, name: String, defaultMatch: Bool): Bool {
		var known: Bool = false;
		for (type in types) for (extension in extensions(type)) {
			known = true;
			if (name.endsWith(extension)) return true;
		}
		return !known && defaultMatch;
	}

	private static function allows(spec: GateSearchSpec, name: String): Bool {
		return (spec.includes.length == 0 || matchesGlob(spec.includes, name))
			&& !matchesGlob(spec.excludes, name)
			&& matchesType(spec.types, name, true)
			&& !matchesType(spec.typesNot, name, false);
	}

	private static function matchesGlob(globs: Array<String>, name: String): Bool {
		return globs.findMap(glob -> GatePaths.matches(Path.withoutDirectory(glob), name) ? glob : null) != null;
	}

}
