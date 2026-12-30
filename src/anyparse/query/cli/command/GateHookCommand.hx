package anyparse.query.cli.command;

import anyparse.grammar.shell.GateAstReader;
import anyparse.grammar.shell.ShellUtilityArguments;
import anyparse.proc.ProcessRun;
import anyparse.proc.ProcessSpawn;
import anyparse.query.cli.gate.GatePaths;
import anyparse.query.cli.gate.GateSearch;
import anyparse.query.format.json.GateHookWire;
import haxe.io.Path;

using Lambda;

private typedef GateTools = { final enabled: (root: String) -> Bool; final skipParse: (file: String) -> Bool; };

private typedef GateAnalysis = {
	final findings: Array<GateFinding>;
	final allHx: Array<String>;
	var warning: Null<String>;
	var writeReason: Null<String>;
	var loop: Bool;
	var loopViewerVar: Bool;
	var hxqSeen: Bool;
};

private typedef GatePipeline = { final upstream: Array<String>; var findHx: Bool; var hxqReason: Null<String>; };
private typedef GateStatement = { final stages: Array<GateAstStage>; final depth: Int; };

/**
 * The one answer to "what should the apq read gate tell a Claude tool call?" The command reads the
 * hook protocol on stdin and classifies shell text without executing it or opening source files.
 * Dispatch leaves argument errors to the hook so it can emit its fail-open diagnostic.
 */
@:nullSafety(Strict) final class GateHookCommand implements CliCommand implements LanguageFree {

	private static inline final PROJECT_BUDGET: Int = 5000;
	private static inline final PROJECT_DEPTH: Int = 3;
	private static inline final PROBE_TIMEOUT: Int = 15000;
	private static inline final PROBE_BUFFER: Int = 64 * 1024 * 1024;
	private static inline final NESTING_LIMIT: Int = 5;
	private static inline final SHELL_LIMIT: Int = 1024 * 1024;

	private static final CONTEXT: String = 'apq: .hx is read through apq, never grep/sed/cat/head/tail — load Skill apq first ('
		+ "`apq show <file> --select '<sel>'`, `apq refs`, `apq search`; project JSON: `apq get <file> <path>`).";

	private static final SEARCH_REASON: String = 'apq gate: structural query on a parseable .hx — use apq, grep/rg forbidden. Where a name is '
		+ 'declared, read or written: `apq refs <Name> <dir> ['
		+ "--decls --source]`; who uses a type: `apq uses`; a pattern: `apq search '<pattern>'`; a string or "
		+ "comment: `apq lit '<text>' <dir> [--include-comments]`; the code of one node: `apq show <file> "
		+ "--select '<sel>'`. A text search of something that is not code structure: add `# HXQ_OK:prose`. To "
		+ "search other files, name them (`--include='*.md'`, `-g '*.md'`, a path with no .hx).";

	private static final VIEW_REASON: String = 'apq gate: viewing a parseable .hx via sed/cat/head/tail/awk — use `apq show <file> ['
		+ '--range L:L2 | --select <sel>]` (`--outline` maps the file first), not shell text extraction.';

	private static final FIND_REASON: String = 'apq gate: `find … -exec <reader>` (or `find … | xargs <reader>`) '
		+ 'over .hx is locate-then-view in one shell call. Locate by declaration and read in one call: `apq refs '
		+ '<Name> <dir> --decls --source` (`--doc` adds the leading doc comment); or locate by file name with '
		+ "`find <dir> -name X.hx` (no -exec), then `apq show <path> --select '<sel>'`.";

	private static final LIST_REASON: String = 'apq gate: apq output is already structured — drop `| head/tail/sed/awk`; use `apq … '
		+ '--limit N` (refs, uses, meta, search, blast, lit, mentions) or read the whole output.';

	private static final BOUNDED_REASON: String = 'apq gate: apq output is already structured — drop `| head/tail/sed/awk`; `ast`, `diff`, `strip` '
		+ 'and `writer-equals` are bounded: narrow with `--depth N` or `--select`.';

	private static final PROSE_REASON: String = 'apq gate: `# HXQ_OK:prose` excuses a grep/rg STRING search only — it does not excuse '
		+ 'viewing a parseable .hx via sed/cat/head/tail/awk. Use `apq show <file> ['
		+ '--range L:L2 | --select <sel>]`.';

	private static final JSON_REASON: String = 'apq gate: grep over a project JSON document — read it structurally: `apq get <file> '
		+ "<path>` (a dotted path, `.` the whole document, `--select '<sel>'` to start from a "
		+ 'node). Not for scratch output in /tmp or a `-logs` directory; to search other files, '
		+ "name them (`--include='*.md'`, `-g '*.md'`).";

	private static final VERIFY_REASON: String = 'apq gate: `# HXQ_OK` is verified. Either a named .hx parses ('
		+ 'probed with `apq ast <file> --depth 0`), or no concrete .hx file was named (a glob, a directory, a recursive search). It passes '
		+ 'only when every named .hx genuinely fails to parse. Use apq, or `# HXQ_OK:prose` for a real string or comment search.';

	private static final WRITE_REASON: String = 'apq gate: shell write to a project .hx. Create files with apq new <path> --raw - --write '
		+ "and an inline heredoc. Patch existing files with apq patch <path> --select '<selector>' - "
		+ '--write <<\'PATCH\'\n<old text>\n====\n<new text>\nPATCH\nApply lint autofixes with apq '
		+ 'lint <path> --fix. Put probe fixtures under /tmp or a -logs directory.';

	private static final FEED_REASON: String = 'apq gate: file, pipe or substitution feed to raw apq new. Pass the file text inline '
		+ 'with apq new <path> --raw - --write and a heredoc.';

	private static final SEARCH_HEADS: Array<String> = ['grep', 'egrep', 'fgrep', 'rg', 'ack', 'ag'];
	private static final VIEW_HEADS: Array<String> = ['sed', 'cat', 'awk', 'nl', 'tac', 'bat', 'less', 'more', 'head', 'tail'];

	private static final WRAPPERS: Array<String> = [
		'sudo',
		'command',
		'env',
		'rtk',
		'time',
		'nohup',
		'exec',
		'builtin',
		'nice',
		'stdbuf',
		'export',
		'local',
		'declare',
		'readonly'
	];

	private static final SHELLS: Array<String> = ['bash', 'sh', 'zsh', 'dash', 'ksh'];
	private static final BOUNDED: Array<String> = ['ast', 'diff', 'strip', 'writer-equals'];

	public function new() {}

	public function name(): String return 'gate-hook';

	public function summary(): String return 'answer a Claude read-gate hook payload from stdin';

	public function flags(): CliFlags return new CliFlags(['--probe'], []);

	public function usage(): Void CliIo.sysPrint('Usage: apq gate-hook [--probe]\n');

	public function run(args: Array<String>, ctx: CliContext): Int {
		try {
			if (probeArgs(args)) {
				CliIo.sysPrint('apq gate-hook\n');
			} else if (args.contains('--help') || args.contains('-h')) {
				usage();
			} else {
				final output: String = respond(ctx.readStdin(), { enabled: available, skipParse: skipParse }, defaultScratch());
				if (output != '') CliIo.sysPrint(output);
			}
		} catch (exception: Exception) {
			CliIo.stderr('apq-gate: ' + ~/[\r\n]+/g.replace(exception.message, ' ') + ' — the call passes as is\n');
		}
		return 0;
	}

	/** Encode the engine hook protocol. Its consumers treat an empty response as a pass. */
	public static function respond(input: String, tools: GateTools, scratch: Array<String>): String {
		final decision: Null<GateHookDecision> = decide(GateHookWire.read(input), tools, scratch);
		return decision == null ? '' : GateHookWire.write(decision, CONTEXT);
	}

	private static function probeArgs(args: Array<String>): Bool {
		var probe: Bool = false;
		var i: Int = 0;
		while (i < args.length) switch args[i++] {
			case '--probe':
				probe = true;
			case '--lang-default', '--lang':
				if (i >= args.length || args[i].startsWith('-')) throw new Exception('missing language option value');
				i++;
			case '--help', '-h':
			case arg:
				throw new Exception('unknown option "$arg"');
		}
		return probe;
	}

	private static function decide(payload: GateHookPayload, tools: GateTools, scratch: Array<String>): Null<GateHookDecision> {
		final cwd: String = payload.cwd == '' ? Sys.getCwd() : payload.cwd;
		if (payload.event == 'SubagentStart') return tools.enabled(GatePaths.projectRoots(cwd)[0] ?? cwd) ? Context : null;
		return switch payload.tool {
			case 'Bash': payload.command == '' ? null : decideBash(payload.command, new GatePaths(cwd, scratch), tools);
			case 'Grep': decideGrep(payload, new GatePaths(cwd, scratch), tools);
			case _: null;
		};
	}


	private static function decideBash(command: String, paths: GatePaths, tools: GateTools): Null<GateHookDecision> {
		final analysis: GateAnalysis = analyze(command, paths);
		if ((analysis.findings.length == 0 && analysis.warning == null && analysis.writeReason == null) || !tools.enabled(paths.root()))
			return null;
		if (analysis.writeReason != null) return Deny(analysis.writeReason);
		for (finding in analysis.findings) {
			final reason: Null<String> = refusal(finding, command, tools);
			if (reason != null) return Deny(reason);
		}
		return analysis.warning == null ? null : Warn(analysis.warning);
	}

	private static function decideGrep(input: GateHookPayload, paths: GatePaths, tools: GateTools): Null<GateHookDecision> {
		final pattern: String = input.pattern;
		if (pattern.contains('HXQ_OK:prose')) return null;
		final target: String = input.path;
		final glob: String = input.glob;
		final type: String = input.type;
		final search: GateSearchSpec = {
			operands: [target == '' ? '.' : target],
			recursive: true,
			includes: glob == '' ? [] : [glob],
			excludes: [],
			excludeDirs: [],
			types: type == '' ? [] : [type],
			typesNot: [],
			hidden: false,
			listOnly: false
		};
		paths.resolveRoots();
		final finding: Null<GateFinding> = GateSearch.searchFinding(search, paths, false);
		if (finding == null || !tools.enabled(paths.root())) return null;
		final reason: Null<String> = refusal(finding, pattern, tools);
		return reason == null ? null : Deny(reason);
	}

	private static function refusal(finding: GateFinding, text: String, tools: GateTools): Null<String> {
		final prose: Bool = text.contains('HXQ_OK:prose');
		final hasOk: Bool = text.contains('HXQ_OK');
		return switch finding {
			case ProjectJson: prose ? null : JSON_REASON;
			case SourceSearch(reach): prose ? null : verified(reach, hasOk, tools, SEARCH_REASON);
			case SourceView(reach): prose ? PROSE_REASON : verified(reach, hasOk, tools, VIEW_REASON);
			case FindView: prose ? PROSE_REASON : verified({ files: [], broad: true }, hasOk, tools, FIND_REASON);
		};
	}

	private static function verified(reach: GateReach, hasOk: Bool, tools: GateTools, reason: String): Null<String> {
		if (!hasOk) return reason;
		if (reach.broad || reach.files.length == 0) return VERIFY_REASON;
		for (file in reach.files) if (!tools.skipParse(file)) return VERIFY_REASON;
		return null;
	}

	private static function defaultScratch(): Array<String> {
		final temp: String = #if nodejs js.node.Os.tmpdir() #else Sys.getEnv('TEMP') ?? '' #end;
		return ['/tmp', '/private/tmp', temp, Sys.getEnv('TMPDIR') ?? ''];
	}

	private static function available(root: String): Bool {
		if ((Sys.getEnv('PATH') ?? '') == '' || !projectHasHx(root)) return false;
		final proc: ProcessRun = runProbe('apq', ['probe', '--lang', 'haxe', 'class C{}'], Sys.getCwd(), true);
		return proc.status == 0;
	}

	private static function skipParse(file: String): Bool {
		final result: ProcessRun = runProbe('apq', ['ast', '--lang-default', 'haxe', file, '--depth', '0'], Sys.getCwd());
		final output: String = result.out + result.err;
		return !output.startsWith('(') && !output.contains('(module') && ~/expected|parse error|Unexpected|skip-parse/.match(output);
	}

	private static function runProbe(program: String, args: Array<String>, cwd: String, noRebuild: Bool = false): ProcessRun {
		#if nodejs
		final env: haxe.DynamicAccess<String> = {};
		if (noRebuild) {
			env.set('APQ_AUTO_REBUILD', '0');
			env.set('APQ_QUIET', '1');
		}
		return ProcessSpawn.exec({
			cmd: program,
			args: args,
			cwd: cwd,
			timeout: PROBE_TIMEOUT,
			env: ProcessSpawn.environment(env)
		}, PROBE_BUFFER);
		#else
		return ProcessSpawn.exec({ cmd: program, args: args }, PROBE_BUFFER);
		#end
	}

	private static function projectHasHx(root: String): Bool {
		final listed: ProcessRun = runProbe('git', [
			'-C',
			root,
			'ls-files',
			'--cached',
			'--others',
			'--exclude-standard',
			'--',
			'*.hx'
		], root);
		if (listed.status == 0) return listed.out.trim() != '';
		var budget: Int = PROJECT_BUDGET;
		final stack: Array<{ depth: Int, dir: String }> = [{ dir: root, depth: 0 }];
		while (stack.length > 0) {
			final entry: Null<{ depth: Int, dir: String }> = stack.pop();
			if (entry == null) break;
			for (name in GatePaths.entries(entry.dir)) {
				if (--budget < 0) return false;
				final path: String = Path.join([entry.dir, name]);
				if (GatePaths.walkDirectory(path)) {
					if (entry.depth < PROJECT_DEPTH && !name.startsWith('.') && name != 'node_modules')
						stack.push({ dir: path, depth: entry.depth + 1 });
				} else if (name.endsWith('.hx') && GatePaths.walkFile(path)) {
					return true;
				}
			}
		}
		return false;
	}

	private static function hxPath(word: String): Null<String> {
		final pattern: EReg = ~/^(.*\.hx)(?::\d+(?::\d+)?)?$/;
		return pattern.match(word) ? pattern.matched(1) : null;
	}

	private static function viewed(operands: Array<String>, paths: GatePaths): GateReach {
		final reach: GateReach = { files: [], broad: false };
		for (operand in paths.substituteAll(operands)) {
			final path: Null<String> = hxPath(operand);
			if (path == null) continue;
			final abs: String = paths.resolve(path);
			for (file in paths.expand(abs)) if (file.endsWith('.hx') && !paths.isScratch(file) && GatePaths.walkFile(file)) {
				reach.files.push(file);
				reach.broad = reach.broad || GatePaths.isGlob(abs);
			}
		}
		return reach;
	}

	private static function analyze(command: String, paths: GatePaths): GateAnalysis {
		if (command.length > SHELL_LIMIT) throw new Exception('shell command exceeds the gate input limit');
		final analysis: GateAnalysis = {
			findings: [],
			warning: null,
			writeReason: null,
			allHx: [],
			loop: false,
			loopViewerVar: false,
			hxqSeen: false
		};
		final statements: Array<GateStatement> = flatten(command, 0, analysis);
		for (statement in statements) for (stage in statement.stages) paths.observe(stage, commandOf(stage.invocation));
		paths.resolveRoots();
		for (statement in statements) inspectPipeline(statement, paths, analysis);
		if (analysis.loop && analysis.loopViewerVar && !analysis.hxqSeen) {
			final reach: GateReach = viewed(analysis.allHx, paths);
			if (reach.files.length > 0) analysis.findings.push(SourceView(reach));
		}
		return analysis;
	}

	private static function inspectPipeline(statement: GateStatement, paths: GatePaths, analysis: GateAnalysis): Void {
		final pipeline: GatePipeline = { upstream: [], findHx: false, hxqReason: null };
		var hasPrecedingReadStage: Bool = false;
		for (stage in statement.stages) {
			final pipedRead: Bool = hasPrecedingReadStage;
			if (GateAstReader.hasReadContext(stage)) hasPrecedingReadStage = true;
			for (word in stage.words.concat(stage.inputs)) {
				final path: Null<String> = hxPath(word);
				if (path != null) analysis.allHx.push(path);
			}
			if (paths.writesSource(stage, stage.outputs)) analysis.writeReason ??= WRITE_REASON;
			final call: Null<HookCommand> = commandOf(stage.invocation);
			if (call == null) continue;
			final inner: Null<HookCommand> = call.head == 'xargs' ? commandOf(ShellUtilityArguments.xargs(call.args)) : null;
			final piped: Array<String> = inner == null
				? [] : pipeline.upstream.filter(word -> hxPath(word) != null || GatePaths.isGlob(word));
			final args: Array<String> = inner == null ? call.args : inner.args.concat(piped);
			final selected: HookCommand = inner ?? call;
			analysis.writeReason ??= inspectWrite(selected, args, stage, paths);
			if (selected.head == 'find') {
				final find: Null<ShellFindArguments> = ShellUtilityArguments.find(args);
				if (find != null) inspectFind(find, statement.depth, paths, pipeline, analysis);
				continue;
			}
			for (word in stage.invocation.slice(1)) pipeline.upstream.push(word);
			if (inner != null && (pipeline.findHx || piped.exists(word -> hxPath(word) != null)))
				inspectUtilityShell(inner, statement.depth, paths, analysis);
			final finding: Null<GateFinding> = inspectStage(selected, args, stage, pipedRead, inner != null, paths, pipeline, analysis);
			if (finding != null) analysis.findings.push(finding);
		}
	}

	private static function inspectWrite(call: HookCommand, args: Array<String>, stage: GateAstStage, paths: GatePaths): Null<String> {
		if ((call.head == 'hxq' || call.head == 'apq') && args[0] == 'new' && args.contains('--raw')) {
			if (stage.fileInput || stage.nested.length > 0) return FEED_REASON;
			final producer: Null<GateAstStage> = stage.pipeSource;
			if (producer != null) {
				final upstream: Null<HookCommand> = commandOf(producer.invocation);
				if (upstream == null || !['echo', 'printf'].contains(upstream.head) || producer.nested.length > 0) return FEED_REASON;
			}
		}
		final destinations: Array<String> = switch call.head {
			case 'cp', 'mv', 'install', 'ln', 'rsync', 'ditto': args.slice(-1);
			case 'tee': args;
			case 'sed', 'perl', 'ruby':
				final editor: Null<ShellEditorArguments> = ShellUtilityArguments.editor(call.head, args);
				editor != null && editor.inPlace ? editor.files : [];
			case _: [];
		};
		return paths.writesSource(stage, destinations) ? WRITE_REASON : null;
	}

	private static function inspectStage(
		call: HookCommand, args: Array<String>, stage: HookStage, pipedRead: Bool, fromXargs: Bool, paths: GatePaths,
		pipeline: GatePipeline, analysis: GateAnalysis
	): Null<GateFinding> {
		final words: Array<String> = stage.words;
		final apq: Int = call.head == 'node' ? args.findIndex(word -> ~/(^|\/)apq\.js$/.match(word)) : -1;
		if (call.head == 'hxq' || call.head == 'apq' || apq >= 0) {
			analysis.hxqSeen = true;
			final sub: String = apq >= 0 ? args[apq + 1] : args[0];
			pipeline.hxqReason = words.exists(word -> hxPath(word) != null) ? (BOUNDED.contains(sub) ? BOUNDED_REASON : LIST_REASON) : null;
		} else if (call.vcs) {
			analysis.hxqSeen = true;
		} else if (SEARCH_HEADS.contains(call.head)) {
			return fromXargs && pipeline.findHx
				? SourceSearch({ files: [], broad: true })
				: GateSearch.searchFinding(GateSearch.parseSearch(call, args), paths, pipedRead && !fromXargs);
		} else if (isViewer(call)) {
			return inspectViewer(args.concat(stage.inputs), paths, fromXargs, pipeline, analysis);
		}
		return null;
	}

	private static function inspectFind(
		find: ShellFindArguments, depth: Int, paths: GatePaths, pipeline: GatePipeline, analysis: GateAnalysis
	): Void {
		for (word in find.roots.concat(find.selectors)) if (hxPath(word) == null) pipeline.upstream.push(word);
		if (!findNamesHx(find, paths)) return;
		pipeline.findHx = true;
		for (command in find.commands) {
			final inner: Null<HookCommand> = commandOf(command);
			if (inner == null) continue;
			if (SEARCH_HEADS.contains(inner.head))
				analysis.findings.push(SourceSearch({ files: [], broad: true }));
			else if (isViewer(inner))
				analysis.findings.push(FindView);
			else
				inspectUtilityShell(inner, depth, paths, analysis);
		}
	}

	private static function inspectViewer(
		operands: Array<String>, paths: GatePaths, fromXargs: Bool, pipeline: GatePipeline, analysis: GateAnalysis
	): Null<GateFinding> {
		if (fromXargs && pipeline.findHx) return FindView;
		final reach: GateReach = viewed(operands, paths);
		if (reach.files.length > 0) return SourceView(reach);
		if (operands.exists(word -> word.contains('$') && !word.startsWith('-'))) analysis.loopViewerVar = true;
		analysis.warning ??= pipeline.hxqReason;
		return null;
	}

	private static function findNamesHx(find: ShellFindArguments, paths: GatePaths): Bool {
		if (!find.roots.concat(find.selectors).exists(word -> word.endsWith('.hx'))) return false;
		final dirs: Array<String> = find.roots.length > 0 ? paths.substituteAll(find.roots) : ['.'];
		return dirs.exists(dir -> !paths.isScratch('${paths.resolve(dir)}/'));
	}

	private static function isViewer(command: HookCommand): Bool return command.rtkRead || VIEW_HEADS.contains(command.head);

	private static function inspectUtilityShell(command: HookCommand, depth: Int, paths: GatePaths, analysis: GateAnalysis): Void {
		if (depth >= NESTING_LIMIT) return;
		final body: Null<String> = shellBody(command);
		if (body != null) for (statement in flatten(body, depth + 1, analysis)) inspectPipeline(statement, paths, analysis);
	}

	private static function commandOf(words: Array<String>): Null<HookCommand> {
		var i: Int = 0;
		var rtk: Bool = false;
		while (i < words.length && WRAPPERS.contains(words[i])) {
			final word: String = words[i++];
			if (word == 'rtk') {
				rtk = true;
				if (words[i] == 'proxy') i++;
				continue;
			}
			while (i < words.length && words[i].startsWith('-')) i++;
			if (word == 'env') while (i < words.length && GatePaths.assignment(words[i])) i++;
		}
		if (i >= words.length) return null;
		var head: String = Path.withoutDirectory(words[i]);
		var args: Array<String> = words.slice(i + 1);
		var vcs: Bool = false;
		var gitGrep: Bool = false;
		if (head == 'git') {
			var k: Int = 0;
			while (k < args.length && args[k].startsWith('-')) k += args[k] == '-C' || args[k] == '-c' ? 2 : 1;
			final sub: String = args[k];
			if (sub == 'grep') {
				head = 'grep';
				args = args.slice(k + 1);
				gitGrep = true;
			} else {
				vcs = ['diff', 'show', 'log', 'blame'].contains(sub);
			}
		}
		return {
			head: head,
			args: args,
			rtkRead: rtk && head == 'read',
			vcs: vcs,
			gitGrep: gitGrep
		};
	}

	private static function flatten(src: String, depth: Int, analysis: GateAnalysis): Array<GateStatement> {
		final parsed: GateAstProjection = GateAstReader.project(src, true);
		analysis.loop = analysis.loop || parsed.hasLoop;
		final statements: Array<GateStatement> = parsed.statements.map(stages -> { stages: stages, depth: depth });
		if (depth >= NESTING_LIMIT) return statements;
		final all: Array<GateStatement> = statements.copy();
		for (statement in statements) for (stage in statement.stages) {
			for (nested in stage.nested) for (part in flatten(nested, depth + 1, analysis)) all.push(part);
			final call: Null<HookCommand> = commandOf(stage.invocation);
			if (call == null) continue;
			final body: Null<String> = shellBody(call);
			if (body != null) for (part in flatten(body, depth + 1, analysis)) all.push(part);
		}
		return all;
	}

	private static function shellBody(command: HookCommand): Null<String> {
		if (command.head == 'eval') return command.args.join(' ');
		if (!SHELLS.contains(command.head)) return null;
		final script: Int = command.args.findIndex(arg -> ~/^-[A-Za-z]*c[A-Za-z]*$/.match(arg));
		return script < 0 ? null : command.args[script + 1];
	}

}
