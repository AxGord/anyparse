package unit.dev;

import anyparse.grammar.json.JEntry;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JValueTools;
import devkit.Command;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import unit.dev.WorkflowRoutes.WorkflowState;

/**
 * The review's decisions file exists before any reviewer reads it: the state that routes each review writes the
 * no-ruling line when the file is absent and never touches one the parent wrote, and every review and verify
 * brief says that line, or no file, is not a finding.
 */
@:nullSafety(Strict) final class ReviewDecisionsStubTest extends Test {

	/** A route that waits on a taken name never ends by itself: the bound turns that wait into a failed assertion. */
	private static inline final ROUTE_TIMEOUT_MS: Int = 20000;

	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final NO_RULING: String = 'no parent rulings';
	private static final RULING: String = '## parent call\ndecision: keep it\nwhy: parent\n';

	/**
	 * Prints one state's `command` and `env` as JSON, read by the workflow engine's own loader under the plugin root, so
	 * the test runs what the engine runs, YAML anchors and all.
	 */
	private static final LOADED_STATE: String = '
const [root, dir, name, state] = process.argv.slice(1);
const fs = await import("node:fs"), os = await import("node:os"), path = await import("node:path");
const { Loader } = await import(path.join(root, "build/loader.js"));
const { TrustStore } = await import(path.join(root, "build/trust.js"));
const { workflowDirs } = await import(path.join(root, "build/workflow-dirs.js"));
const global = fs.mkdtempSync(path.join(os.tmpdir(), "wf-state-"));
console.error = () => {};
try {
	const found = new Loader(workflowDirs().bundled, global, dir, TrustStore.describeOnly()).get(name)?.states?.[state];
	if (found === undefined) process.exitCode = 3;
	else process.stdout.write(JSON.stringify({ command: found.command, env: found.env ?? {} }));
} finally {
	fs.rmSync(global, { recursive: true, force: true });
}
';

	@:pin('guard')
	public function testTheReviewRouteWritesTheNoRulingLineOnlyWhenTheFileIsAbsent(): Void {
		withRoute((route, tree, run) -> {
			final decisions: String = '$tree-logs/decisions.md';
			final first: Result = run('1');
			utest.Assert.equals('review_spawn', WorkflowRoutes.nextOf(route, first.status ?? -1));
			utest.Assert.isTrue(FileSystem.exists(decisions));
			if (FileSystem.exists(decisions)) utest.Assert.equals('$NO_RULING\n', File.getContent(decisions));
			utest.Assert.same([Path.withoutDirectory(decisions)], FileSystem.readDirectory('$tree-logs'));
			File.saveContent(decisions, RULING);
			final second: Result = run('2');
			utest.Assert.equals('review_spawn', WorkflowRoutes.nextOf(route, second.status ?? -1));
			utest.Assert.equals(RULING, File.getContent(decisions));
		});
	}

	/** A taken name is never opened or written through: neither a link to nothing nor a fifo, which would block a writer. */
	@:pin('guard')
	public function testTheReviewRouteLeavesATakenNameUnopened(): Void {
		withRoute((route, tree, run) -> {
			final decisions: String = '$tree-logs/decisions.md';
			final target: String = '$tree-ruling.md';
			Command.of(['ln', '-s', target, decisions]).check();
			final linked: Result = run('1');
			utest.Assert.equals('review_spawn', WorkflowRoutes.nextOf(route, linked.status ?? -1));
			utest.Assert.isFalse(FileSystem.exists(target));
			FileSystem.deleteFile(decisions);
			Command.of(['mkfifo', decisions]).check();
			final fifo: Result = run('1');
			utest.Assert.equals('review_spawn', WorkflowRoutes.nextOf(route, fifo.status ?? -1));
		});
	}

	@:pin('guard')
	public function testAFileTheRouteCannotCreateStopsTheStageAndARetryCreatesIt(): Void {
		withRoute((route, tree, run) -> {
			final logs: String = '$tree-logs';
			final decisions: String = '$logs/decisions.md';
			// a stand-in for the program that makes the private file refuses every user, root included
			final shims: String = '$tree-shims';
			FileSystem.createDirectory(shims);
			File.saveContent('$shims/mktemp', '#!/bin/sh\necho "mktemp: refused" >&2\nexit 1\n');
			Command.of(['chmod', '+x', '$shims/mktemp']).check();
			CliFixture.withEnv('PATH', '$shims:${Sys.getEnv('PATH')}', () -> {
				final refused: Result = run('1');
				utest.Assert.equals('codex_setup_failed', WorkflowRoutes.nextOf(route, refused.status ?? -1));
				utest.Assert.stringContains('decisions.md was not created: mktemp: refused', refused.err);
			});
			final retried: Result = run('1');
			utest.Assert.equals('review_spawn', WorkflowRoutes.nextOf(route, retried.status ?? -1));
			utest.Assert.same([Path.withoutDirectory(decisions)], FileSystem.readDirectory(logs));
			if (FileSystem.exists(decisions)) utest.Assert.equals('$NO_RULING\n', File.getContent(decisions));
		});
	}

	@:pin('guard')
	public function testEveryReviewAndVerifyBriefSaysTheNoRulingLineIsNotAFinding(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
		for (name in ['review_codex', 'review_verify_codex', 'review_spawn', 'review_warm'])
			utest.Assert.stringContains('`$NO_RULING` there, or no file, is not a finding', states[name]?.text ?? '');
	}

	/**
	 * Runs review_route's command, as the workflow engine loads it, on a scratch tree with the environment its `env:`
	 * binds: each template gets the value the engine would give it, so a dropped or misbound variable reaches the
	 * command empty. The loader is the engine's, found where a workflow exec finds it: under `WF_PLUGIN_ROOT`; a plain
	 * suite run outside a workflow names no engine: the test passes, since utest counts a warning as a failure, and says
	 * on stderr that it skipped the route, since the runner discards a passing test's stdout and an assertion's message.
	 */
	private static function withRoute(
		body: (route: WorkflowState, tree: String, run: String -> Result) -> Void, ?pos: haxe.PosInfos
	): Void {
		final root: Null<String> = Sys.getEnv('WF_PLUGIN_ROOT');
		if (root == null || root == '') {
			Sys.stderr().writeString(
				'ReviewDecisionsStubTest.${pos?.methodName ?? 'withRoute'} skipped: WF_PLUGIN_ROOT names no workflow engine, '
				+ 'whose loader reads review_route (a workflow exec sets it)\n'
			);
			utest.Assert.pass();
			return;
		}
		final found: Null<WorkflowState> = WorkflowRoutes.statesOf(PIPELINE)['review_route'];
		final loaded: Null<JValue> = loadedRoute(root);
		final command: Null<String> = JValueTools.stringAt(loaded, 'command');
		if (found == null || command == null) {
			utest.Assert.fail('review_route is not readable');
			return;
		}
		final route: WorkflowState = found;
		final script: String = command;
		final bindings: Array<JEntry> = switch JValueTools.field(loaded, 'env') {
			case JObject(entries): entries;
			case _: [];
		};
		TempDir.with(dir -> {
			final tree: String = dir.file('tree');
			FileSystem.createDirectory(tree);
			FileSystem.createDirectory('$tree-logs');
			body(route, tree, round -> {
				final values: Map<String, String> = [
					'{{context.wt}}' => tree,
					'{{context.model_review}}' => 'opus',
					'{{context.model_review_verify}}' => 'opus',
					'{{visits.review}}' => round
				];
				var run: Command = Command.of(['sh', '-c', script]).at(tree).timeout(ROUTE_TIMEOUT_MS);
				for (binding in bindings) run = run.env(binding.key, values[JValueTools.string(binding.value) ?? ''] ?? '');
				return run.run();
			});
		});
	}

	/** review_route's command and env as the engine's loader reads them, or null after a failed assertion that says why. */
	private static function loadedRoute(root: String): Null<JValue> {
		final read: Result = Command.of([
			'node',
			'--input-type=module',
			'-e',
			LOADED_STATE,
			root,
			FileSystem.absolutePath('.claude/workflows'),
			'slice-pipeline',
			'review_route'
		])
			.run();
		if (read.ok) return JValueParser.parse(read.out);
		utest.Assert.fail('the workflow loader did not read review_route: ${read.failure}');
		return null;
	}

}
