package dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;
import anyparse.grammar.json.JsonFormat;
import anyparse.util.Compare;
import haxe.Exception;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.Eof;
import sys.io.File;
import sys.io.FileInput;

using StringTools;

/** One agent's transcript, read. */
typedef AgentReading = {

	var id: String;

	/** The role the opening of its first prompt names (`TokenTranscript.ROLE_*`). */
	var role: String;

	/** The slice its prompt (else its task line) names. */
	var slice: Null<String>;

	var tools: Map<String, ToolStat>;
	var turns: Array<TurnReading>;

	/** The shell commands that read a repo `.hx` with `cat`/`sed -n`/`head`/`tail`. */
	var hxReads: Array<String>;

	/** The commands and tool calls that wrote a repo `.hx` outside hxq. */
	var hxWrites: Array<String>;

	/** The interpreter scripts run in a repo directory that name a `.hx` and call a write: a heuristic. */
	var scriptWrites: Array<String>;

	/** The reads and writes the gate hook denied: attempts that never ran. */
	var deniedReads: Array<String>;

	var deniedWrites: Array<String>;

	/** The characters of the write payloads (hxq write ops, `Edit`, `Write`) and the leading blanks among them. */
	var writeChars: Int;

	var indentChars: Int;

}

/** The calls of one kind and the sizes of what they sent and got back. */
typedef ToolStat = {

	var calls: Int;
	var inChars: Int;
	var outChars: Int;

	/** The calls whose output was over `OVER_SMALL` / `OVER_LARGE` tokens. */
	var over2k: Int;

	var over5k: Int;

	/** The calls with the largest answers, the largest first. */
	var biggest: Array<BigCall>;

}

/** A call and the size of its answer. */
typedef BigCall = { var outChars: Int; var call: String; }

/** A prompt opening and the role it names. */
private typedef RolePrefix = { var prefix: String; var role: String; }

/** One API message of an agent: when it began and ended (ms since the epoch) and its usage fields. */
typedef TurnReading = {

	var model: String;
	var start: Float;
	var end: Float;
	var input: Int;
	var output: Int;
	var cacheRead: Int;

	/** The tokens written to the 5-minute and the 1-hour cache. */
	var write5m: Int;

	var write1h: Int;

}

/** A tool call seen and not yet answered. */
private typedef PendingCall = {

	var key: String;
	var inChars: Int;

	/** The command, path or input of the call, one line, clipped. */
	var call: String;

	var access: Access;

}

/** The samples a call gives to the bypass counts, each null when the call is not that kind of access. */
private typedef Access = { var read: Null<String>; var write: Null<String>; var script: Null<String>; }

/** One content block of a transcript message, as far as the audit reads it. */
private typedef Block = {
	var ?type: String;
	var ?id: String;
	var ?name: String;
	var ?input: Input;
	var ?toolUseId: String;
	var ?isError: Bool;
	var ?text: String;
	var ?content: JValue;
}

/** The fields of a tool call's input the audit looks at, whichever the tool, and the whole input as JSON text. */
private typedef Input = {
	var ?command: String;
	var ?filePath: String;
	var ?newString: String;
	var ?content: String;
	var json: String;
}

/**
 * The one answer to "what did ONE agent's transcript spend": reads a Claude Code subagent transcript (JSONL, one event per
 * line) into its tool calls (output and input size per tool, hxq subcommand, dev command, git subcommand or plugin call), its
 * model turns (usage fields, one per API message), the slice its prompt names, and the ways it went round hxq (shell reads of
 * repo `.hx`, writes of repo `.hx` outside hxq). Sizes are characters; `CHARS_PER_TOKEN` converts them. Summing and pricing
 * the readings is `TokenReport`.
 */
@:nullSafety(Strict)
final class TokenTranscript {

	/** The rough size of a token in characters, the converter every size of the audit goes through. */
	public static inline final CHARS_PER_TOKEN: Int = 4;

	/** The tool output sizes, in tokens, the audit counts the calls over. */
	public static inline final OVER_SMALL: Int = 2000;

	public static inline final OVER_LARGE: Int = 5000;

	/** The roles an agent is classed into by the opening of its first prompt. */
	public static inline final ROLE_DRIVER: String = 'driver';

	public static inline final ROLE_WORKER: String = 'anyparse worker';
	public static inline final ROLE_REVIEWER: String = 'anyparse reviewer';
	public static inline final ROLE_ENGINE_WORKER: String = 'engine worker';
	public static inline final ROLE_ENGINE_REVIEWER: String = 'engine reviewer';

	/** The size of one read of a transcript file. */
	public static inline final CHUNK_BYTES: Int = 65536;

	public static final ROLE_OTHER: String = 'other';

	/** How many leading-command rounds of `cd`, `export`, `VAR=` and `rtk` prefixes a command line is stripped of. */
	private static inline final PREFIX_ROUNDS: Int = 6;

	/** How many characters of a command a sample of a bypass keeps. */
	private static inline final SAMPLE_LENGTH: Int = 140;

	/** How many of a row's largest calls the reading keeps, and how long their text may be. */
	private static inline final BIGGEST_CALLS: Int = 3;

	private static inline final CALL_LENGTH: Int = 120;

	/** The shape of a slice id: a hyphenated word or a letter run with a number. */
	private static inline final SLICE_SHAPE: String = '[A-Z][A-Z0-9]*(?:-[A-Za-z0-9]+)+|[A-Z]+[0-9]+[a-z]?';

	private static inline final NEWLINE: Int = 10;
	private static inline final CARRIAGE_RETURN: Int = 13;
	private static final WORKFLOW_PREFIX: String = 'mcp__plugin_workflow_wf__';
	private static final MCP_PREFIX: String = 'mcp__';
	private static final HOOK_DENIAL: String = 'PreToolUse:';
	private static final BASH: String = 'Bash';

	/**
	 * The role of each known prompt opening; the first prefix that opens the prompt wins, no prefix means `ROLE_OTHER`.
	 * The Russian openings stay: transcripts of prompts that used them are still read from the audit roots.
	 */
	private static final ROLE_PREFIXES: Array<RolePrefix> = [
		{ prefix: 'You are the slice driver', role: ROLE_DRIVER },
		{ prefix: 'You are the task driver', role: ROLE_DRIVER },
		{ prefix: 'You are the driver of', role: ROLE_DRIVER },
		{ prefix: 'You are the worker of anyparse', role: ROLE_WORKER },
		{ prefix: 'You are the worker for slice', role: ROLE_WORKER },
		{ prefix: 'You are the READ-ONLY worker for slice', role: ROLE_WORKER },
		{ prefix: 'Ты воркер среза', role: ROLE_WORKER },
		{ prefix: 'You review anyparse slice', role: ROLE_REVIEWER },
		{ prefix: 'You are the pre-merge REVIEWER', role: ROLE_REVIEWER },
		{ prefix: 'You are the REVIEWER of anyparse', role: ROLE_REVIEWER },
		{ prefix: 'You are the READ-ONLY adversarial reviewer', role: ROLE_REVIEWER },
		{ prefix: 'You are the READ-ONLY reviewer', role: ROLE_REVIEWER },
		{ prefix: 'Review slice', role: ROLE_REVIEWER },
		{ prefix: 'Ты ревьюер среза', role: ROLE_REVIEWER },
		{ prefix: 'Срез ', role: ROLE_ENGINE_WORKER },
		{ prefix: 'You are the worker of engine slice', role: ROLE_ENGINE_WORKER },
		{ prefix: 'Review engine slice', role: ROLE_ENGINE_REVIEWER },
		{ prefix: 'Ревью среза', role: ROLE_ENGINE_REVIEWER }
	];

	/** The boilerplate a subagent prompt may open with, which ends at a blank line or a `---` line and says nothing of the role. */
	private static final PREAMBLE: EReg = ~/^IMPORTANT: Override[\s\S]*?(\n\n|\n---\n)\s*/;

	private static final PROMPT_SLICE: EReg = new EReg('(?:slice|Slice|среза|срезу)\\s+($SLICE_SHAPE)\\b', '');
	private static final DESCRIPTION_SLICE: EReg = new EReg('\\b($SLICE_SHAPE)\\b', '');
	private static final LEADING: EReg = ~/^(cd \S+|export [^;&\n]+|[A-Za-z_][A-Za-z0-9_]*=\S+)\s*(&&|;|\n)\s*/;
	private static final BLANKS: EReg = ~/\s+/g;
	private static final RTK: EReg = ~/^rtk (proxy )?/;
	private static final ENV: EReg = ~/^([A-Za-z_][A-Za-z0-9_]*=\S+\s+)+(?![&;])/;
	private static final HXQ: EReg = ~/^(?:\S*\/)?(?:hxq|apq)(?:\.js)?\s+([a-z-]+)/;
	private static final NODE_APQ: EReg = ~/^node\s+\S*bin\/apq\.js\s+([a-z-]+)/;
	private static final NODE_DEV: EReg = ~/^node\s+\S*bin\/dev\.js\s+([a-z-]+)/;
	private static final GIT: EReg = ~/^git\s+(?:-C\s+\S+\s+)?([a-z-]+)/;
	private static final REPO_HX: EReg = ~/\/(src|test|tools\/src)\/\S+\.hx$/;
	private static final WRITE_OP: EReg = ~/\b(?:hxq|apq(?:\.js)?)\s+(?:patch|replace-node|add-member|add-element|set-doc|new)\b/;

	/**
	 * The reading of the transcript `text` of the agent `id`; `description` is the agent's one-line task, the fallback for the
	 * slice id when its prompt names none. A line that is not JSON is skipped.
	 */
	public static function read(id: String, text: String, description: Null<String>): AgentReading {
		final lines: Array<String> = text.split('\n');
		var next: Int = 0;
		return readLines(id, () -> next < lines.length ? lines[next++] : null, description);
	}

	/**
	 * The reading of the transcript file `path` of the agent `id`, one line at a time: the file is never held whole, so a
	 * transcript of any size reads in the memory of its largest line.
	 */
	public static function readFile(id: String, path: String, description: Null<String>): AgentReading {
		return withLines(path, nextLine -> readLines(id, nextLine, description));
	}

	/** The reading of the transcript whose lines `nextLine` yields in order, null at the end. A line that is not JSON is skipped. */
	public static function readLines(id: String, nextLine: () -> Null<String>, description: Null<String>): AgentReading {
		final agent: AgentReading = {
			id: id,
			role: ROLE_OTHER,
			slice: null,
			tools: [],
			turns: [],
			hxReads: [],
			hxWrites: [],
			scriptWrites: [],
			deniedReads: [],
			deniedWrites: [],
			writeChars: 0,
			indentChars: 0
		};
		final pending: Map<String, PendingCall> = [];
		final byMessage: Map<String, Int> = [];
		var promptSeen: Bool = false;
		eachMessage(nextLine, (entry, message) -> {
			switch entry.type {
				case 'assistant': readAssistant(agent, entry, message, pending, byMessage);
				case 'user':
					if (!promptSeen) {
						promptSeen = true;
						final prompt: String = textOf(message.content);
						agent.role = roleOfPrompt(prompt);
						agent.slice = sliceOfPrompt(prompt) ?? sliceOfDescription(description);
					}
					readResults(agent, message.content, pending);
				case _:
			}
		});
		return agent;
	}

	/** The slice id the prompt `prompt` names (`slice <ID>` or its Russian spelling), or null. */
	public static function sliceOfPrompt(prompt: String): Null<String> {
		return PROMPT_SLICE.match(prompt) ? PROMPT_SLICE.matched(1) : null;
	}

	/** The text of every user message of the transcript at `path`, in order: the prompt, each agent message, each tool result. */
	public static function userTexts(path: String): Array<String> {
		return withLines(path, nextLine -> {
			final texts: Array<String> = [];
			eachMessage(
				nextLine,
				(entry, message) ->
					if (entry.type == 'user')
						texts.push(
							JValueTools.string(message.content) ?? blocksOf(message.content)
								.map(block -> block.text ?? JValueTools.string(block.content) ?? '')
								.join('')
						)
			);
			texts;
		});
	}

	/** The first slice-shaped word of an agent's one-line task, or null. */
	public static function sliceOfDescription(description: Null<String>): Null<String> {
		return description != null && DESCRIPTION_SLICE.match(description) ? DESCRIPTION_SLICE.matched(1) : null;
	}

	/** The role the opening of the prompt `prompt` names, after any subagent boilerplate; `ROLE_OTHER` for an unknown opening. */
	public static function roleOfPrompt(prompt: String): String {
		final opening: String = (PREAMBLE.match(prompt) ? PREAMBLE.matchedRight() : prompt).ltrim();
		for (entry in ROLE_PREFIXES) if (opening.startsWith(entry.prefix)) return entry.role;
		return ROLE_OTHER;
	}

	/** `command` without the `cd`, `export`, `VAR=value` and `rtk` prefixes that precede the program it runs. */
	public static function normalize(command: String): String {
		var line: String = command.trim();
		for (_ in 0...PREFIX_ROUNDS) line = ENV.replace(RTK.replace(LEADING.replace(line, ''), ''), '');
		return line;
	}

	/** The row key of a shell command line (already normalized): `hxq <sub>`, `dev <sub>`, `git <sub>` or `sh <program>`. */
	public static function bashKey(line: String): String {
		if (HXQ.match(line)) return 'hxq ${HXQ.matched(1)}';
		if (NODE_APQ.match(line)) return 'hxq ${NODE_APQ.matched(1)}';
		if (NODE_DEV.match(line)) return 'dev ${NODE_DEV.matched(1)}';
		if (GIT.match(line)) return 'git ${GIT.matched(1)}';
		final program: String = BLANKS.split(line)[0];
		return 'sh ${program.substr(program.lastIndexOf('/') + 1)}';
	}

	/** The number of leading space and tab characters on the lines of `text`. */
	public static function indentation(text: String): Int {
		var total: Int = 0;
		for (line in text.split('\n')) total += line.length - line.ltrim().length;
		return total;
	}

	/** `calls` with `call` added, keeping only the `BIGGEST_CALLS` largest answers, the largest first. */
	public static function keepBiggest(calls: Array<BigCall>, call: BigCall): Void {
		calls.push(call);
		calls.sort((a, b) -> Compare.compareInt(b.outChars, a.outChars));
		if (calls.length > BIGGEST_CALLS) calls.pop();
	}

	/** A tool stat of no calls. */
	public static function emptyStat(): ToolStat {
		return {
			calls: 0,
			inChars: 0,
			outChars: 0,
			over2k: 0,
			over5k: 0,
			biggest: []
		};
	}

	/** `stat`'s counts and sizes added to `sum`; the largest calls are the caller's to merge. */
	public static function addStat(sum: ToolStat, stat: ToolStat): Void {
		sum.calls += stat.calls;
		sum.inChars += stat.inChars;
		sum.outChars += stat.outChars;
		sum.over2k += stat.over2k;
		sum.over5k += stat.over5k;
	}

	private static inline function sample(segment: Null<String>): Null<String> {
		return segment?.substr(0, SAMPLE_LENGTH);
	}

	private static function readAssistant(
		agent: AgentReading, entry: TranscriptEntry, message: TranscriptMessage, pending: Map<String, PendingCall>,
		byMessage: Map<String, Int>
	): Void {
		for (block in blocksOf(message.content)) if (block.type == 'tool_use') readCall(agent, block, pending, entry.cwd);
		final usage: Null<TranscriptUsage> = message.usage;
		final id: Null<String> = message.id;
		final model: String = message.model ?? '';
		if (usage == null || id == null || model.startsWith('<')) return;
		final at: Float = js.lib.Date.parse(entry.timestamp ?? '');
		final created: Null<TranscriptCacheCreation> = usage.cacheCreation;
		final turn: TurnReading = {
			model: model,
			start: at,
			end: at,
			input: usage.inputTokens ?? 0,
			output: usage.outputTokens ?? 0,
			cacheRead: usage.cacheReadInputTokens ?? 0,
			write5m: created == null ? usage.cacheCreationInputTokens ?? 0 : created.ephemeral5mInputTokens ?? 0,
			write1h: created?.ephemeral1hInputTokens ?? 0
		};
		final seen: Null<Int> = byMessage[id];
		if (seen == null) {
			byMessage[id] = agent.turns.length;
			agent.turns.push(turn);
		} else {
			// one API message is written once per content block, each copy carrying the same usage: the last copy is complete
			turn.start = agent.turns[seen].start;
			agent.turns[seen] = turn;
		}
	}

	private static function readCall(agent: AgentReading, block: Block, pending: Map<String, PendingCall>, cwd: Null<String>): Void {
		final input: Input = block.input ?? { json: '{}' };
		final name: String = block.name ?? '';
		final command: String = input.command ?? '';
		final line: String = normalize(command);
		final key: String = switch name {
			case BASH: bashKey(line);
			case 'Read': (input.filePath ?? '').endsWith('.hx') ? 'Read .hx' : 'Read other';
			case _: pluginKey(name);
		};
		final what: String = name == BASH ? line : input.filePath ?? input.json;
		pending[block.id ?? ''] = {
			key: key,
			inChars: input.json.length,
			call: BLANKS.replace(what, ' ').trim().substr(0, CALL_LENGTH),
			access: accessOf(name, input, cwd, agent.slice)
		};
		final payload: String = switch name {
			case BASH: WRITE_OP.match(line) ? command : '';
			case 'Edit', 'Write': (input.newString ?? '') + (input.content ?? '');
			case _: '';
		};
		agent.writeChars += payload.length;
		agent.indentChars += indentation(payload);
	}

	private static function readResults(agent: AgentReading, content: Null<JValue>, pending: Map<String, PendingCall>): Void {
		for (block in blocksOf(content)) {
			final call: Null<PendingCall> = block.type == 'tool_result' ? pending[block.toolUseId ?? ''] : null;
			if (call == null) continue;
			final stat: ToolStat = agent.tools[call.key] ?? emptyStat();
			final answer: String = textOf(block.content);
			final size: Int = answer.length;
			stat.calls++;
			stat.inChars += call.inChars;
			stat.outChars += size;
			if (size > OVER_SMALL * CHARS_PER_TOKEN) stat.over2k++;
			if (size > OVER_LARGE * CHARS_PER_TOKEN) stat.over5k++;
			keepBiggest(stat.biggest, { outChars: size, call: call.call });
			agent.tools[call.key] = stat;
			record(agent, call.access, block.isError == true && answer.startsWith(HOOK_DENIAL));
		}
	}

	/** The text of a message content: the string itself, or the `text` parts of a block list joined. */
	private static function textOf(content: Null<JValue>): String {
		return JValueTools.string(content) ?? blocksOf(content).map(block -> block.text ?? '').join('');
	}

	private static function parse(line: String): Null<TranscriptEntry> {
		return try TranscriptEntryParser.parse(line) catch (_: Exception) null;
	}

	/** The content blocks of a message content, none when the content is a plain string. */
	private static function blocksOf(content: Null<JValue>): Array<Block> {
		return JValueTools.items(content).map(blockOf);
	}

	/** The row key of a call to a tool that is not the shell or a file read: a workflow or other MCP call, else the tool's name. */
	private static function pluginKey(name: String): String {
		if (name.startsWith(WORKFLOW_PREFIX)) return 'wf ${name.substr(WORKFLOW_PREFIX.length)}';
		return name.startsWith(MCP_PREFIX) ? 'mcp ${name.substr(MCP_PREFIX.length)}' : name;
	}

	/** What a call would be as a way round hxq: the matching shell segment, or the tool and path of an `Edit` / `Write`. */
	private static function accessOf(name: String, input: Input, cwd: Null<String>, slice: Null<String>): Access {
		final command: String = input.command ?? '';
		final path: String = input.filePath ?? '';
		return switch name {
			case BASH:
				{
					read: sample(ShellHxAccess.readSegment(command, cwd, slice)),
					write: sample(ShellHxAccess.writeSegment(command, cwd, slice)),
					script: sample(ShellHxAccess.scriptSegment(command, cwd, slice))
				};
			case 'Edit', 'Write':
				{ read: null, write: REPO_HX.match(path) && ShellHxAccess.isRepoPath(path, slice) ? '$name $path' : null, script: null };
			case _: { read: null, write: null, script: null };
		};
	}

	/** Count `access` as a way round hxq, or as an attempt the gate hook denied (which never ran). */
	private static function record(agent: AgentReading, access: Access, denied: Bool): Void {
		final read: Null<String> = access.read;
		final write: Null<String> = access.write;
		final script: Null<String> = access.script;
		if (read != null) (denied ? agent.deniedReads : agent.hxReads).push(read);
		if (write != null) (denied ? agent.deniedWrites : agent.hxWrites).push(write);
		if (script != null) (denied ? agent.deniedWrites : agent.scriptWrites).push(script);
	}

	/** The block `value` holds, as far as the audit reads it. */
	private static function blockOf(value: JValue): Block {
		final input: Null<JValue> = JValueTools.field(value, 'input');
		return {
			type: JValueTools.stringAt(value, 'type'),
			id: JValueTools.stringAt(value, 'id'),
			name: JValueTools.stringAt(value, 'name'),
			input: input == null ? null : inputOf(input),
			toolUseId: JValueTools.stringAt(value, 'tool_use_id'),
			isError: JValueTools.isTrue(JValueTools.field(value, 'is_error')),
			text: JValueTools.stringAt(value, 'text'),
			content: JValueTools.field(value, 'content')
		};
	}

	/** The tool call input `value`, as far as the audit reads it. */
	private static function inputOf(value: JValue): Input {
		return {
			command: JValueTools.stringAt(value, 'command'),
			filePath: JValueTools.stringAt(value, 'file_path'),
			newString: JValueTools.stringAt(value, 'new_string'),
			content: JValueTools.stringAt(value, 'content'),
			json: JValueWriter.write(value, JsonFormat.instance.compactWriteOptions)
		};
	}

	/** `read` over the lines of the file at `path`, the file closed whether it returns or throws. */
	private static function withLines<T>(path: String, read: (() -> Null<String>) -> T): T {
		final input: FileInput = File.read(path, false);
		try {
			final out: T = read(lineReader(input));
			input.close();
			return out;
		} catch (exception: Exception) {
			input.close();
			throw exception;
		}
	}

	/** `visit` on every line `nextLine` yields that is a JSON entry with a message, in order; any other line is skipped. */
	private static function eachMessage(nextLine: () -> Null<String>, visit: (TranscriptEntry, TranscriptMessage) -> Void): Void {
		while (true) {
			final line: Null<String> = nextLine();
			if (line == null) break;
			final entry: Null<TranscriptEntry> = line == '' ? null : parse(line);
			final message: Null<TranscriptMessage> = entry?.message;
			if (entry != null && message != null) visit(entry, message);
		}
	}

	/**
	 * The lines of `input` one call at a time, null at its end. It reads 64 KiB chunks (`FileInput.readLine` is one system call per
	 * byte on node) and decodes each line's own bytes, so a line straddling chunks keeps its multi-byte characters and no line string
	 * is a slice that pins a chunk. A trailing carriage return is dropped.
	 */
	private static function lineReader(input: FileInput): () -> Null<String> {
		final chunk: Bytes = Bytes.alloc(CHUNK_BYTES);
		var start: Int = 0;
		var end: Int = 0;
		var ended: Bool = false;
		var carry: BytesBuffer = new BytesBuffer();
		return () -> {
			while (true) {
				var cut: Int = start;
				while (cut < end && chunk.get(cut) != NEWLINE) cut++;
				if (cut < end) {
					final line: String = decodeLine(chunk, start, cut, carry);
					carry = new BytesBuffer();
					start = cut + 1;
					return line;
				}
				carry.addBytes(chunk, start, end - start);
				start = end;
				final got: Int = ended ? 0 : try input.readBytes(chunk, 0, CHUNK_BYTES) catch (_: Eof) 0;
				if (got == 0) {
					ended = true;
					if (carry.length == 0) return null;
					final last: String = decodeLine(chunk, 0, 0, carry);
					carry = new BytesBuffer();
					return last;
				}
				start = 0;
				end = got;
			}
			return null;
		};
	}

	/** The line made of what `carry` holds followed by `chunk[from...to]`, without a trailing carriage return. */
	private static function decodeLine(chunk: Bytes, from: Int, to: Int, carry: BytesBuffer): String {
		carry.addBytes(chunk, from, to - from);
		final bytes: Bytes = carry.getBytes();
		final length: Int = bytes.length > 0 && bytes.get(bytes.length - 1) == CARRIAGE_RETURN ? bytes.length - 1 : bytes.length;
		return bytes.getString(0, length);
	}

}
