package unit.dev;

import anyparse.grammar.json.JEntry;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;
import devkit.Command;
import haxe.PosInfos;
import sys.FileSystem;
import sys.io.File;

/** What the engine's fixture runner gives an exec state. */
typedef ExecFixture = {

	/** The directory the session runs in. */
	final cwd: String;

	final env: Map<String, String>;
	final visits: Map<String, String>;
	final context: Map<String, String>;

	/** Values of the templates that name neither a context key nor a visit, such as the `stdout` of the step before. */
	@:optional
	final vars: Map<String, String>;

	/** The main checkout of the session's project, `cwd` when absent. */
	@:optional
	final projectRoot: String;

	/** A directory of stand-ins found before every other program. */
	@:optional
	final bin: String;

}

/**
 * The one answer to "how does a test run one exec state of a tracked workflow": through the workflow engine's own fixture runner, so
 * an aliased command, the state's own `env:`, its route and its context writes are the ones a session gets.
 */
@:nullSafety(Strict) final class WorkflowExec {

	/**
	 * Runs `body` with the workflow engine's root. A plain suite run outside a workflow names no engine: the test passes and says on
	 * stderr that it skipped, since the runner counts a warning as a failure.
	 */
	public static function withEngine(body: (root: String) -> Void, ?pos: PosInfos): Void {
		final root: String = Sys.getEnv('WF_PLUGIN_ROOT') ?? '';
		if (root != '') {
			body(root);
			return;
		}
		Sys.stderr().writeString('${pos?.className}.${pos?.methodName} skipped: WF_PLUGIN_ROOT names no workflow engine\n');
		Assert.pass();
	}

	/** Runs `state` of the file `workflow` in the engine at `root` and gives its reply: `result`, `target` and `context_set`. */
	public static function run(root: String, workflow: String, state: String, fixture: ExecFixture): JValue {
		final vars: Array<JEntry> = [
			JValueTools.entry('visits', object(fixture.visits)),
			JValueTools.entry('context', object(fixture.context))
		];
		final more: Null<Map<String, String>> = fixture.vars;
		if (more != null) for (key => value in more) vars.push(JValueTools.entry(key, JString(value)));
		final projectRoot: Null<String> = fixture.projectRoot;
		if (projectRoot != null) vars.push(JValueTools.entry('project_root', JString(projectRoot)));
		final given: Array<JEntry> = [
			JValueTools.entry('cwd', JString(fixture.cwd)),
			JValueTools.entry('env', object(fixture.env)),
			JValueTools.entry('vars', JObject(vars))
		];
		final bin: Null<String> = fixture.bin;
		if (bin != null) given.push(JValueTools.entry('bin', JString(bin)));
		var reply: JValue = JNull;
		TempDir.with(dir -> {
			final file: String = dir.file('fixture.json');
			File.saveContent(file, JValueWriter.write(JObject(given)));
			final asked: Command = Command.of([
				'$root/scripts/wf-validate',
				'--exec-state',
				FileSystem.absolutePath(workflow),
				state,
				'--fixture',
				file
			]);
			reply = JValueParser.parse(asked.check().out);
		});
		return reply;
	}

	/** A JSON object whose values are all strings. */
	public static function object(fields: Map<String, String>): JValue {
		return JObject([ for (key => value in fields) JValueTools.entry(key, JString(value)) ]);
	}

	/** Writes the state file of a workflow session `id` that ended with `context` into `dir`. */
	public static function finished(dir: String, id: String, context: Map<String, String>): Void {
		File.saveContent('$dir/$id.json', JValueWriter.write(JObject([
			JValueTools.entry('outcome', JString('completed')),
			JValueTools.entry('stack', JArray([object(['current_state' => 'finish'])])),
			JValueTools.entry('context', object(context))
		])));
	}

	/** What the state printed on `stream` (`stdout` or `stderr`) in the reply of `run`. */
	public static function printed(reply: JValue, stream: String = 'stdout'): String {
		return JValueTools.text(JValueTools.at(reply, 'result.$stream')) ?? '';
	}

}
