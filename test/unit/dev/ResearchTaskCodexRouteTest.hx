package unit.dev;

import devkit.Command;
import devkit.Result;
import sys.FileSystem;
import sys.io.File;
import unit.dev.WorkflowRoutes.WorkflowState;

/**
 * A research line's investigate and verify stages on a Codex row (the user, 2026-12-21, asked for research's read-only
 * stages on Codex): each runs as an exec through the engine's wf-codex runner as a read-only agent type, the run's final
 * message becomes the stage's own deliverable file, and a failed run falls back to the stage's Claude spawn.
 */
@:nullSafety(Strict) final class ResearchTaskCodexRouteTest extends Test {

	private static final FLOW: String = '.claude/workflows/research-task.yaml';
	private static final STAGES: Array<String> = ['investigate', 'verify'];

	private static final REPORT: String = '## Question check\nsame-question: yes\n\n## Asks\nnone\n\n## For the parent\nnone\n\n'
		+ '## For the user\n### 1. The answer\n### 2. Question check\n### 3. Headline numbers\n'
		+ '### 4. What would make the answer wrong\n### 5. The choices\n### 6. Proposed lines\nnone';

	/** The line reader both briefs prescribe: `rg` is a default reader of the Codex read-only gate, `awk` is not. */
	private static final READ_LINE: String = "rg -UP '^  - id: {{context.slice}}$(?:\\n(?!  - |\\S).*)*' \"{{context.queue_file}}\"";

	private static final MAX_ROUTE: Int = 20;

	/** Writes the PreToolUse payload of a Bash call (`argv[1]` the command, `argv[2]` the cwd) that the Codex gate reads on stdin. */
	private static final GATE_PAYLOAD: String = 'process.stdout.write(JSON.stringify({hook_event_name: "PreToolUse", tool_name: "Bash", '
		+ 'tool_input: {command: process.argv[1]}, cwd: process.argv[2]}))';

	public function testEachStageRowPicksTheCodexExecOrTheClaudeSpawn(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(FLOW);
		utest.Assert.equals('investigate_brief', states['prepare']?.fields['on_success']);
		utest.Assert.equals('investigate_executor', states['investigate_brief']?.fields['on_success']);
		utest.Assert.equals('verify_brief', states['check']?.cases['0']);
		utest.Assert.equals('verify_executor', states['verify_brief']?.fields['on_success']);
		for (stage in STAGES) {
			final route: Null<WorkflowState> = states['${stage}_executor'];
			if (route == null) {
				utest.Assert.fail('missing executor route for $stage');
				continue;
			}
			final command: String = WorkflowRoutes.blockOf(route, 'command');
			for (model => target in ['codex:test' => '${stage}_codex', 'opus' => stage, 'sonnet' => stage]) {
				final code: Null<Int> = Command.of(['sh', '-c', command]).env('MODEL', model).run().status;
				utest.Assert.equals(target, WorkflowRoutes.nextOf(route, code ?? -1), '$stage on $model');
			}
			final setup: Null<WorkflowState> = states['${stage}_codex'];
			utest.Assert.equals(stage, setup?.contextSet['codex_stage']);
			utest.Assert.equals('codex_inputs', setup?.fields['on_success']);
			utest.Assert.equals('true', states[stage]?.fields['claude_fallback'], '$stage is the Claude rerun of its Codex run');
		}
		// A Codex investigator delivers no context key and leaves no agent to message: a stale report_text would overwrite
		// its report.md, and a repair or the fix round reruns the stage by its row.
		utest.Assert.equals('', states['investigate_codex']?.contextSet['report_text']);
		utest.Assert.equals('', states['investigate_codex']?.contextSet['investigator_agent']);
		utest.Assert.equals('', states['verify_codex']?.contextSet['verifier_agent']);
		for (name => route in ['check_failed' => 'again', 'report_missing' => 'again', 'fix_round' => 'rerun'])
			utest.Assert.equals('investigate_executor', states[name]?.transitions[route], '$name reruns by the row');
		utest.Assert.equals('verify_executor', states['verify_missing']?.transitions['again']);
		for (name in ['check_failed', 'fix_round'])
			utest.Assert.stringContains('`investigator_agent` is empty', states[name]?.text ?? '', '$name names the Codex branch');
	}

	@:pin('guard')
	public function testACodexStageWritesItsDeliverableFromTheRunsFinalMessage(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(FLOW);
		final run: WorkflowState = stateIn(states, 'codex_run');
		final result: WorkflowState = stateIn(states, 'codex_result');
		final back: WorkflowState = stateIn(states, 'codex_back');
		final check: WorkflowState = stateIn(states, 'check');
		final verdict: WorkflowState = stateIn(states, 'verify_end');
		final reportEnd: WorkflowState = stateIn(states, 'investigate_codex_end');
		final verifyEnd: WorkflowState = stateIn(states, 'verify_codex_end');
		TempDir.with(dir -> {
			FileSystem.createDirectory(dir.file('scripts'));
			FileSystem.createDirectory(dir.file('tree/.claude'));
			FileSystem.createDirectory(dir.file('project/bin'));
			File.saveContent(dir.file('project/bin/apq.js'), '');
			final runner: String = dir.file('scripts/wf-codex');
			File.saveContent(
				runner,
				"#!/bin/sh\ncase \"$1\" in --failure-mode) echo \"$MODE\"; exit 0;; esac\nprintf '%s\\n' \"$@\" > \"$ARGS_FILE\"\n"
				+ "while [ $# -gt 1 ]; do case \"$1\" in --result) result=$2;; --last-message) last=$2;; esac; shift; done\n"
				+ "[ -z \"$REPLY\" ] || printf '%s\\n' \"$REPLY\" > \"$last\"\n"
				+ "echo '{\"account\":\"acc\",\"model\":\"codex:x\",\"tokens\":{\"total\":17}}' > \"$result\"\necho 17\n"
			);
			utest.Assert.isTrue(Command.of(['chmod', '+x', runner]).run().ok);
			final logs: String = dir.file('tree-logs');
			final record: String = '$logs/codex-runs-s.txt';
			function exec(state: WorkflowState, env: Map<String, String>): Result {
				var command: Command = Command.of(['sh', '-c', WorkflowRoutes.blockOf(state, 'command')])
					.env('WF_PLUGIN_ROOT', dir.path)
					.env('WT', dir.file('tree'))
					.env('PROJECT', dir.file('project'))
					.env('RUNS', record)
					.env('LAST', '$record.last');
				for (key => value in env) command = command.env(key, value);
				return command.run();
			}
			function next(state: WorkflowState, done: Result): Null<String> {
				return WorkflowRoutes.nextOf(state, done.status ?? -1);
			}
			function runStage(stage: String, reply: String): Result {
				return exec(run, [
					'S' => stage,
					'CHAIN' => '',
					'A' => 'acc',
					'M' => 'codex:x',
					'E' => 'high',
					'BRIEF' => 'brief',
					'ARGS_FILE' => dir.file('args'),
					'REPLY' => reply
				]);
			}
			for (stage in STAGES) {
				final refusal: Result = runStage(stage, REPORT);
				utest.Assert.equals(1, refusal.status, stage);
				utest.Assert.stringContains('missing declared readers', refusal.err);
				utest.Assert.isFalse(FileSystem.exists(dir.file('args')), stage);
			}
			File.saveContent(dir.file('tree/.claude/read-only-commands.yaml'), 'read: [apq]');

			final investigated: Result = runStage('investigate', REPORT);
			utest.Assert.equals(0, investigated.status, investigated.err);
			utest.Assert.stringContains('--agent-type\nworkflow:recon\n', File.getContent(dir.file('args')));
			utest.Assert.stringContains('investigate codex:x@acc tokens=17 exit=0', File.getContent(record));
			utest.Assert.equals('investigate_codex_end', next(result, exec(result, ['S' => 'investigate'])));
			utest.Assert.equals('check', next(reportEnd, exec(reportEnd, [])));
			utest.Assert.equals('$REPORT\n', File.getContent('$logs/report.md'));
			utest.Assert.equals('verify_brief', next(check, exec(check, ['REPORT_TEXT' => ''])));
			utest.Assert.stringContains('report shape OK', File.getContent('$logs/check.txt'));

			utest.Assert.equals(0, runStage('verify', 'verdict: FIXES\nright-question: yes').status);
			utest.Assert.stringContains('--agent-type\nworkflow:reviewer\n', File.getContent(dir.file('args')));
			utest.Assert.equals('verify_codex_end', next(result, exec(result, ['S' => 'verify'])));
			utest.Assert.equals('verify_end', next(verifyEnd, exec(verifyEnd, [])));
			utest.Assert.equals('fix_round', next(verdict, exec(verdict, [])));

			utest.Assert.equals(0, runStage('investigate', 'not a report').status);
			utest.Assert.equals('investigate_codex_end', next(result, exec(result, ['S' => 'investigate'])));
			utest.Assert.equals('check', next(reportEnd, exec(reportEnd, [])));
			utest.Assert.equals('check_failed', next(check, exec(check, ['REPORT_TEXT' => ''])));
			utest.Assert.stringContains('REPORT SHAPE:', File.getContent('$logs/check.txt'), 'the repair run reads the shape errors');

			utest.Assert.equals(0, runStage('verify', '').status);
			utest.Assert.isFalse(FileSystem.exists('$record.last'), 'a run with no final message leaves no earlier answer');
			utest.Assert.equals('codex_failure_policy', next(result, exec(result, ['S' => 'verify'])));
			for (stage in STAGES) {
				utest.Assert.equals(stage, next(back, exec(back, ['S' => stage, 'MODE' => 'claude'])));
				utest.Assert.equals('codex_blocked', next(back, exec(back, ['S' => stage, 'MODE' => 'wait'])));
			}
		});
	}

	@:pin('guard')
	public function testBothBriefsReadTheLineAndTheCodeThroughReadersTheCodexGateAllows(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(FLOW);
		for (brief in ['investigate_brief', 'verify_brief']) {
			final text: String = states[brief]?.text ?? '';
			utest.Assert.stringContains(READ_LINE, text, '$brief names the line reader');
			utest.Assert.equals(-1, text.indexOf("awk '"), '$brief prescribes no awk');
			utest.Assert.equals(-1, text.indexOf('APQ_BIN={{project_root}}/bin/apq.js apq'), '$brief leaves the engine to its executor');
		}
		for (stage in STAGES)
			utest.Assert.stringContains('Run plain `apq …`: the launcher exports APQ_BIN', states['${stage}_codex']?.text ?? '');
		TempDir.with(dir -> {
			final queue: String = dir.file('queue.yaml');
			File.saveContent(
				queue, 'tasks:\n  - id: RES-X\n    text: |-\n      one\n      - not a task\n\n  - id: RES-X-2\n    text: b\narchive: []\n'
			);
			function lineReader(id: String): String {
				return READ_LINE.split('{{context.slice}}').join(id).split('{{context.queue_file}}').join(queue);
			}
			for (id => line in [
				'RES-X' => '  - id: RES-X\n    text: |-\n      one\n      - not a task\n',
				'RES-X-2' => '  - id: RES-X-2\n    text: b\n'
			]) utest.Assert.equals(line, Command.of(['sh', '-c', lineReader(id)]).run().out, 'the reader prints exactly $id');
			final root: Null<String> = Sys.getEnv('WF_PLUGIN_ROOT');
			final gate: String = '$root/hooks/codex-gate.mjs';
			if (root == null || !FileSystem.exists(gate)) {
				Sys.stderr().writeString(
					'ResearchTaskCodexRouteTest.testBothBriefsReadTheLineAndTheCodeThroughReadersTheCodexGateAllows skipped its Codex '
					+ 'gate check: WF_PLUGIN_ROOT names no workflow plugin (a workflow exec sets it)\n'
				);
				utest.Assert.pass();
				return;
			}
			FileSystem.createDirectory(dir.file('.claude'));
			File.saveContent(dir.file('.claude/read-only-commands.yaml'), 'read:\n  - apq\n');
			function denied(agent: String, command: String): Bool {
				final payload: Command = Command.of(['node', '-e', GATE_PAYLOAD, command, dir.path]);
				return payload.pipe(Command.of(['node', gate]).env('WF_AGENT_TYPE', agent))
					.run()
					.out.indexOf('"permissionDecision":"deny"') >= 0;
			}
			for (agent in ['workflow:recon', 'workflow:reviewer']) {
				utest.Assert.isFalse(denied(agent, lineReader('RES-X')), '$agent reads its line');
				utest.Assert.isFalse(denied(agent, 'apq owner "who answers" src'), '$agent runs plain apq');
				utest.Assert.isTrue(denied(agent, 'APQ_BIN=/p/bin/apq.js apq owner q src'), 'an inline engine is refused');
				utest.Assert.isTrue(denied(agent, 'awk \'/x/\' $queue'), 'awk is no reader');
			}
		});
	}

	public function testARepairThatFallsBackToClaudeStillCarriesTheFeedback(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(FLOW);
		final exits: Map<String, Int> = [
			'investigate_executor' => 10,
			'codex_result' => 77,
			'codex_failure_policy' => 10,
			'codex_back' => 10
		];
		for (from => route in ['check_failed' => 'again', 'fix_round' => 'rerun']) {
			final path: Array<String> = [from];
			var at: String = states[from]?.transitions[route] ?? '';
			while (states.exists(at) && at != 'investigate' && path.length < MAX_ROUTE) {
				path.push(at);
				at = WorkflowRoutes.nextOf(stateIn(states, at), exits[at] ?? 0) ?? '';
			}
			utest.Assert.same([
				from,
				'investigate_executor',
				'investigate_codex',
				'codex_inputs',
				'codex_run_mode',
				'codex_run',
				'codex_result',
				'codex_failure_policy',
				'codex_back'
			], path);
			utest.Assert.equals('investigate', at, 'a failed Codex $route reruns on the Claude spawn');
		}
		// Both investigators render the one brief, so the repair inputs reach the Claude fallback as they reach Codex.
		final shared: String = states['investigate_brief']?.text ?? '';
		utest.Assert.stringContains('logs/check.txt starts `REPORT SHAPE:`', shared);
		utest.Assert.stringContains('logs/verify.md is `verdict: FIXES`', shared);
		for (spawn in ['investigate', 'investigate_codex'])
			utest.Assert.stringContains('{{context.investigate_brief}}', states[spawn]?.text ?? '', '$spawn renders the shared brief');
	}

	private static function stateIn(states: Map<String, WorkflowState>, name: String): WorkflowState {
		final state: Null<WorkflowState> = states[name];
		if (state == null) throw 'missing research-task state $name';
		return state;
	}

}
