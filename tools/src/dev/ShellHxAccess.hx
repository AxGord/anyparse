package dev;

import anyparse.grammar.shell.GateAstReader;
import anyparse.grammar.shell.ShellCommand;
import anyparse.grammar.shell.ShellInvocation;
import anyparse.grammar.shell.ShellListWriter;
import anyparse.grammar.shell.ShellSimpleCommand;
import anyparse.grammar.shell.ShellWordFormat;
import anyparse.runtime.ParseError;
import haxe.io.Path;

using Lambda;
using StringTools;

/**
 * The one answer to "does this shell command read or write a repo .hx outside hxq?"
 * The transcript audit follows literal cd targets and counts paths in the main tree, a worktree, or the agent's own
 * temporary slice. The gate's AST projection supplies the commands and redirections.
 */
@:nullSafety(Strict) final class ShellHxAccess {

	private static final READERS: Array<String> = ['cat', 'sed', 'head', 'tail', 'awk', 'nl', 'less', 'more'];
	private static final EDITOR_OPTION: EReg = ~/^-[a-zA-Z]*i/;
	private static final HX_PATH: EReg = ~/(?:^|\/)(?:src|test|tools\/src)\/.+\.hx$/;
	private static final SLICE_TREE: EReg = ~/^\/(?:private\/)?tmp\/hxqb-([A-Za-z0-9-]+)(?:\/|$)/;
	private static final OTHER_TMP: EReg = ~/^\/(?:private\/)?tmp\//;
	private static final MAIN_TREE: EReg = ~/^(?:\/[^\/]+)*\/anyparse(?:\/|$)/;
	private static final INTERPRETERS: Array<String> = ['python', 'python3', 'node', 'perl', 'ruby'];
	private static final SCRIPT_NAMES_HX: EReg = ~/\.hx['"\x60]/;
	private static final SCRIPT_WRITES: EReg = ~/open\([^)]*,\s*['"][wa]|write_text|writeFileSync|writeFile\b|\.write\(|File\.write/;

	/** Whether a reader names a repository Haxe source file. */
	public static function reads(command: String, cwd: Null<String>, slice: Null<String>): Bool {
		return readSegment(command, cwd, slice) != null;
	}

	/** The first reader of repository Haxe source, with its shell spelling. */
	public static function readSegment(command: String, cwd: Null<String>, slice: Null<String>): Null<String> {
		return spelling(find(
			command, cwd,
			(stage, words, dir) ->
				READERS.contains(words[0] ?? '')
				&& !edits(words)
				&& !stage.outputs.exists(output -> output.stdout)
				&& touches(words.slice(1).concat(stage.inputs), dir, slice)
		));
	}

	/** Whether a direct shell operation writes a repository Haxe source file outside hxq. */
	public static function writes(command: String, cwd: Null<String>, slice: Null<String>): Bool {
		return writeSegment(command, cwd, slice) != null;
	}

	/** Whether an invocation in the command list runs the query engine. */
	public static function runsHxq(command: String): Bool {
		return parseCommands(command).exists(stage -> viaHxq(unwrap(stage.words)));
	}

	/** The first direct writer of repository Haxe source outside hxq, with its shell spelling. */
	public static function writeSegment(command: String, cwd: Null<String>, slice: Null<String>): Null<String> {
		return spelling(find(command, cwd, (stage, words, dir) -> !viaHxq(words) && (
			(edits(words) && touches(words.slice(1), dir, slice))
			|| stage.outputs.exists(output -> isRepoHx(resolve(output.path, dir), slice))
			|| transfers(words, dir, slice)
		)));
	}

	/** Heuristic for an interpreter invocation whose transcript mentions a Haxe path and a write operation. */
	public static function scriptSegment(command: String, cwd: Null<String>, slice: Null<String>): Null<String> {
		if (!SCRIPT_NAMES_HX.match(command) || !SCRIPT_WRITES.match(command)) return null;
		final stage: Null<ShellAccessStage> = find(
			command, cwd, (_, words, dir) -> INTERPRETERS.contains(words[0] ?? '') && dir != null && isRepoPath(dir, slice)
		);
		return spelling(stage, true);
	}

	/** Whether a path belongs to the main repository or a slice worktree. */
	public static function isRepoPath(path: String, slice: Null<String>): Bool {
		return !path.contains('-logs')
			&& (SLICE_TREE.match(path) ? slice != null && SLICE_TREE.matched(1) == slice : !OTHER_TMP.match(path) && MAIN_TREE.match(path));
	}

	private static function parseCommands(command: String): Array<ShellAccessStage> {
		return try GateAstReader.readCommands(command) catch (_: ParseError) [];
	}

	private static function viaHxq(words: Array<Null<String>>): Bool {
		final executable: Null<String> = words[0];
		if (words.length < 2 || executable == null) return false;
		return switch Path.withoutDirectory(executable) {
			case 'hxq', 'hxq.js', 'apq', 'apq.js': true;
			case 'node':
				final script: Null<String> = words[1];
				words.length > 2 && script != null && script.endsWith('bin/apq.js');
			case _: false;
		};
	}

	private static function unwrap(words: Array<Null<String>>): Array<Null<String>> {
		return words[0] == 'rtk' ? words.slice(words[1] == 'proxy' ? 2 : 1) : words;
	}

	private static function edits(words: Array<Null<String>>): Bool {
		return (words[0] == 'sed' || words[0] == 'perl') && words.slice(1).exists(option -> option != null && EDITOR_OPTION.match(option));
	}

	private static function touches(words: Array<Null<String>>, dir: Null<String>, slice: Null<String>): Bool {
		return words.exists(word -> isRepoHx(resolve(word, dir), slice));
	}

	private static function isRepoHx(path: Null<String>, slice: Null<String>): Bool {
		return path != null && HX_PATH.match(path) && isRepoPath(path, slice);
	}

	private static function resolve(word: Null<String>, dir: Null<String>): Null<String> {
		return if (word == null)
			null
		else if (word.startsWith('/'))
			word
		else if (word == '' || word.contains('$') || word.startsWith('~') || dir == null)
			null
		else
			'$dir/${word.startsWith('./') ? word.substr(2) : word}';
	}

	private static function find(
		command: String, cwd: Null<String>, test: (ShellAccessStage, Array<Null<String>>, Null<String>) -> Bool
	): Null<ShellAccessStage> {
		final directories: Map<Int, Null<String>> = [];
		for (stage in parseCommands(command)) {
			var dir: Null<String> = cwd;
			for (scope in stage.scope) if (directories.exists(scope)) dir = directories[scope];
			final scope: Int = stage.scope[stage.scope.length - 1];
			final words: Array<Null<String>> = unwrap(stage.words);
			if (words[0] == 'cd' && words.length > 1)
				directories[scope] = words[1] == '-' ? null : resolve(words[1], dir);
			else if (test(stage, words, dir))
				return stage;
		}
		return null;
	}

	private static function spelling(stage: Null<ShellAccessStage>, beforeHeredoc: Bool = false): Null<String> {
		if (stage == null) return null;
		final command: ShellCommand = switch stage.command {
			case Simple(simple) if (beforeHeredoc):
				final body: ShellSimpleCommand = switch simple.command {
					case Invoked(invocation): Invoked(scriptInvocation(invocation));
					case Prefixed(prefixed):
						Prefixed({
							first: prefixed.first,
							prefixes: prefixed.prefixes,
							invocation: prefixed.invocation == null ? null : scriptInvocation(prefixed.invocation)
						});
				};
				Simple({ boundary: simple.boundary, command: body });
			case other: other;
		};
		return ShellListWriter.writeShellCommandNode(command, ShellWordFormat.WRITE_OPTIONS).trim();
	}

	private static function scriptInvocation(invocation: ShellInvocation): ShellInvocation {
		for (index => argument in invocation.arguments) switch argument.item {
			case Heredoc(_):
				return { name: invocation.name, afterName: invocation.afterName, arguments: invocation.arguments.slice(0, index) };
			case _:
		}
		return invocation;
	}

	private static function transfers(words: Array<Null<String>>, dir: Null<String>, slice: Null<String>): Bool {
		final args: Array<Null<String>> = words.slice(1).filter(word -> word == null || !word.startsWith('-'));
		final named: Array<Null<String>> = switch words[0] {
			case 'git':
				final move: Int = args.indexOf('mv');
				move == -1 ? [] : args.slice(move + 1);
			case 'cp', 'install': args.slice(-1);
			case 'mv', 'tee': args;
			case _: [];
		};
		return touches(named, dir, slice);
	}

}
