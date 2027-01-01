package unit.dev;

import anyparse.grammar.json.JEntry;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JValueTools;
import anyparse.query.SourceText;
import anyparse.runtime.Span;
import devkit.Command;
import haxe.PosInfos;
import sys.FileSystem;

using Lambda;

/** One state of a workflow as the engine loads it: a YAML alias stands for what it names, and no comment of the file is left. */
typedef WorkflowState = {

	final name: String;

	/** The keys of the state that hold one value (`type`, `command`, `prompt`, `on_success`, ...); a number or a boolean as text. */
	final fields: Map<String, String>;

	/** `cases:` — exit code to the next state. */
	final cases: Map<String, String>;

	/** `transitions:` — the label an ask state offers to the state it goes to. */
	final transitions: Map<String, String>;

	/** `context_set:` — key to the value template. */
	final contextSet: Map<String, String>;

	/** Every string of the state at any depth, one after the other: where a read of `context.<key>` can stand, template or script. */
	final text: String;

	/** The whole state, for a key that holds a map (`env`, `detach`, `human`, `delivers`, ...). */
	final loaded: JValue;

}

/**
 * The one answer to "what does a state of a tracked workflow declare": the states of a file as the workflow engine's own loader reads
 * them, so no test reads the YAML itself. To run an exec state and see where it goes, ask `WorkflowExec`.
 */
@:nullSafety(Strict) final class WorkflowStates {

	/**
	 * Prints the states of the file `argv[2]` as JSON, by the loader under
	 * the plugin root `argv[1]`; a file it refuses ends 1 with its reason.
	 */
	private static final LOADER: String = '
const [root, file] = process.argv.slice(1);
const fs = await import("node:fs"), os = await import("node:os"), path = await import("node:path");
const { Loader } = await import(path.join(root, "build/loader.js"));
const { TrustStore } = await import(path.join(root, "build/trust.js"));
const { workflowDirs } = await import(path.join(root, "build/workflow-dirs.js"));
const global = fs.mkdtempSync(path.join(os.tmpdir(), "wf-states-"));
const say = console.error;
console.error = () => {};
try {
	const loader = new Loader(workflowDirs().bundled, global, path.dirname(file), TrustStore.describeOnly());
	const workflow = loader.getFile(file);
	if (workflow) process.stdout.write(JSON.stringify(workflow.states));
	else {
		say(loader.broken().find(found => found.file === file)?.reason ?? "no workflow is loaded from " + file);
		process.exitCode = 1;
	}
} finally {
	fs.rmSync(global, { recursive: true, force: true });
}
';

	/**
	 * Gives `body` the states of `file` by name; where no workflow engine is
	 * named the test passes with a note, as `WorkflowExec.withEngine` says.
	 */
	public static function with(file: String, body: (states: Map<String, WorkflowState>) -> Void, ?pos: PosInfos): Void {
		WorkflowExec.withEngine(root -> body(of(root, file)), pos);
	}

	/** The states of `file` by name, as the engine at `root` loads them; a file it does not load throws with the loader's reason. */
	public static function of(root: String, file: String): Map<String, WorkflowState> {
		final read: Command = Command.of(['node', '--input-type=module', '-e', LOADER, root, FileSystem.absolutePath(file)]);
		return [ for (state in entries(JValueParser.parse(read.check().out))) state.key => stateOf(state) ];
	}

	/** The shell run of the command `state` holds, as the engine would start it but with the caller's environment alone. */
	public static function shell(state: WorkflowState): Command {
		final command: Null<String> = state.fields['command'];
		if (command == null) throw 'the state ${state.name} runs no command';
		return Command.of(['sh', '-c', command]);
	}

	/** Every state this one can go to. */
	public static function targetsOf(state: WorkflowState): Array<String> {
		final named: Array<Null<String>> = [
			for (field in ['default', 'on_error', 'on_timeout', 'on_success', 'on_exhausted']) state.fields[field]
		];
		return [
			for (target in named.concat([ for (target in state.cases) target ]).concat([ for (target in state.transitions) target ]))
				if (target != null) target
		];
	}

	/** The state `state` goes to when its step ends with `code`. */
	public static function nextOf(state: WorkflowState, code: Int): Null<String> {
		return state.cases['$code']
			?? (code == 0 ? state.fields['on_success'] : null)
			?? state.fields['default'] ?? state.fields['on_error'];
	}

	/**
	 * Whether `state` names `context.<key>` as a whole word in any of its strings: a template, an optional one, or a script that takes the
	 * session as an object.
	 */
	public static function reads(state: WorkflowState, key: String): Bool {
		return SourceText.mentionsIdent(state.text, new Span(0, state.text.length), 'context.$key');
	}

	/** The state `name` of `states`; a name none of them has throws. */
	public static function named(states: Map<String, WorkflowState>, name: String): WorkflowState {
		return states[name] ?? throw 'the workflow has no state $name';
	}

	private static function stateOf(state: JEntry): WorkflowState {
		return {
			name: state.key,
			fields: scalars(state.value),
			cases: scalars(JValueTools.field(state.value, 'cases')),
			transitions: scalars(JValueTools.field(state.value, 'transitions')),
			contextSet: scalars(JValueTools.field(state.value, 'context_set')),
			text: strings(state.value).join('\n'),
			loaded: state.value
		};
	}

	/** The entries of the map `value` that hold one value, as text. */
	private static function scalars(value: Null<JValue>): Map<String, String> {
		final held: Map<String, String> = [];
		for (entry in entries(value)) {
			final text: Null<String> = JValueTools.text(entry.value);
			if (text != null) held[entry.key] = text;
		}
		return held;
	}

	/** Every string in `value`, in the order of the document. */
	private static function strings(value: JValue): Array<String> {
		return switch value {
			case JString(text): [text];
			case JArray(items): items.flatMap(strings);
			case JObject(entries): entries.flatMap(entry -> strings(entry.value));
			case _: [];
		}
	}

	private static function entries(value: Null<JValue>): Array<JEntry> {
		return switch value {
			case JObject(held): held;
			case _: [];
		}
	}

}
