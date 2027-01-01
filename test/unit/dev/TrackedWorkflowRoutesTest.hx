package unit.dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import dev.LandRedOwner;
import dev.MergeBrief;
import devkit.Command;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.dev.WorkflowStates.WorkflowState;

using StringTools;

/**
 * The routes of the tracked `.claude/workflows/*.yaml` held as data, read by `WorkflowStates`.
 *
 * The scenario tests follow the chain a session takes, applying `context_set` on exit 0 only, so a route that depends
 * on a key set on a non-zero exit goes wrong there as it did in a session. That no failure route reads such a key is the
 * engine's own check, run by `dev.WorkflowsRow`.
 */
@:nullSafety(Strict) final class TrackedWorkflowRoutesTest extends Test {

	private static final ROOT: String = '.claude/workflows';
	private static final PIPELINE: String = '$ROOT/slice-pipeline.yaml';
	private static final COMMIT_MODE: String = '--commit';
	private static final SWEEP_NEXT_REVIEW: Int = 10;
	private static final MAX_PATH: Int = 40;
	private static final MIN_SPLIT_OUTPUT: Int = 262144;
	private static final ENDS: Array<String> = ['review', 'recon_route', 'land'];

	public function testARoundThatEndsWithoutAFmtRaceGoesToReview(): Void {
		WorkflowStates.with(
			PIPELINE,
			states -> utest.Assert.same([
				'worker_end',
				'fmt_race_skip',
				'review_lock',
				'sweep_probe',
				'sweep_next',
				'fix_scope',
				'review'
			], follow(states, 'worker_end', ['fmt_race_skip' => 10, 'fix_scope' => 10]))
		);
	}

	public function testTheSweepLockNoteReachesTheParentOnEveryRefusalExit(): Void {
		WorkflowStates.with(PIPELINE, states -> {
			final lock: Null<WorkflowState> = states['sweep_lock'];
			final ask: Null<WorkflowState> = states['sweep_ask'];
			final wait: Null<WorkflowState> = states['sweep_wait'];
			if (lock == null || ask == null || wait == null) {
				utest.Assert.fail('sweep_lock, sweep_wait and sweep_ask exist');
				return;
			}
			utest.Assert.equals('sweep_wait', WorkflowStates.nextOf(lock, 11));
			utest.Assert.equals('sweep_ask', wait.fields['on_exhausted']);
			utest.Assert.equals('sweep_ask', WorkflowStates.nextOf(lock, 12));
			utest.Assert.equals('sweep_ask', WorkflowStates.nextOf(lock, 13));
			utest.Assert.isTrue(ask.text.contains('{{stdout}}'), 'the ask prints the output of the step that sent it');
			utest.Assert.isFalse(WorkflowStates.reads(ask, 'lock_note'), 'no context key stands between the lock and the ask');
			final stray: Null<WorkflowState> = states['land_stray'];
			utest.Assert.isTrue(stray != null && stray.text.contains('{{stdout}}'), 'the stray-files ask prints the land output');
		});
	}

	/** The verdict is read by `review_end` from the review session's record; no reviewer message carries a route to land. */
	public function testOnlyARecordedVerdictLeavesTheReviewForLandFixesOrReject(): Void {
		WorkflowStates.with(PIPELINE, states -> {
			final end: Null<WorkflowState> = states['review_end'];
			final branch: Null<WorkflowState> = states['review_branch'];
			if (end == null || branch == null) {
				utest.Assert.fail('review_end and review_branch exist');
				return;
			}
			utest.Assert.equals('review_branch', WorkflowStates.nextOf(end, 0));
			utest.Assert.equals('review_running', WorkflowStates.nextOf(end, 3));
			utest.Assert.equals('review_dead', WorkflowStates.nextOf(end, 4));
			utest.Assert.equals('review_dead', WorkflowStates.nextOf(end, 99));
			utest.Assert.equals('look_route', WorkflowStates.nextOf(branch, 0));
			utest.Assert.equals('fixes', WorkflowStates.nextOf(branch, 1));
			utest.Assert.equals('reject', WorkflowStates.nextOf(branch, 2));
			utest.Assert.equals('review_dead', WorkflowStates.nextOf(branch, 4));
			final dead: Null<WorkflowState> = states['review_dead'];
			utest.Assert.isTrue(
				dead != null && dead.text.contains('set: {reviewer_agent: "", failed_review_visit:'),
				'a dead review is redone by a fresh reviewer: respawn clears the warm-round marker review_route reads'
			);
			for (name in ['review', 'review_spawn', 'review_warm']) {
				final state: Null<WorkflowState> = states[name];
				if (state == null) {
					utest.Assert.fail('$name exists');
					continue;
				}
				for (verdictRoute in ['land', 'fixes', 'reject'])
					utest.Assert.isFalse(
						WorkflowStates.targetsOf(state).contains(verdictRoute), '$name must not route to $verdictRoute itself'
					);
			}
		});
	}

	/**
	 * A land whose battery is red only on rows the branch owns reaches `fixes` through one exec, with the fix list `dev land` left in
	 * its logs; every other failed land reaches the parent's triage with the land's own output and exit status.
	 */
	@:pin('guard')
	public function testALandRedOnlyOnRowsTheBranchOwnsGoesToFixesWithNoParentTurn(): Void {
		WorkflowExec.withEngine(root -> {
			final states: Map<String, WorkflowState> = WorkflowStates.of(root, PIPELINE);
			final land: Null<WorkflowState> = states['land'];
			final owner: Null<WorkflowState> = states['land_red_owner'];
			if (land == null || owner == null) {
				utest.Assert.fail('land and land_red_owner exist');
				return;
			}
			utest.Assert.equals('land_red_owner', WorkflowStates.nextOf(land, 1));
			utest.Assert.equals('exec', owner.fields['type']);
			utest.Assert.equals('fixes', states['fix_tree']?.fields['on_success']);
			utest.Assert.equals('', owner.contextSet['fmt_race_files']);
			utest.Assert.isTrue(WorkflowStates.reads(states['fixes']
			?? owner, 'red_owner_fix'), 'the fix round reads the land\'s fix list');
			TempDir.with(dir -> {
				function run(): JValue return WorkflowExec.run(root, PIPELINE, 'land_red_owner', {
					cwd: dir.path,
					env: ['TMPDIR' => FileSystem.fullPath(dir.path)],
					visits: [],
					context: ['slice' => 'S1'],
					vars: ['stdout' => 'the land table', 'stderr' => '', 'exit_code' => '3']
				});
				final other: JValue = run();
				utest.Assert.equals('triage', JValueTools.stringAt(other, 'target'), 'a land with no fix list goes on to triage');
				utest.Assert.equals('3', JValueTools.text(JValueTools.at(other, 'result.exit_code')), 'with the exit status of the land');
				utest.Assert.stringContains('the land table', WorkflowExec.printed(other));
				final logs: String = dir.file('anyparse-land/batch-hxqb-S1');
				FileSystem.createDirectory(logs);
				File.saveContent(Path.join([logs, LandRedOwner.FIXES_FILE]), 'fix the branch\n');
				final owned: JValue = run();
				utest.Assert.equals('fix_tree', JValueTools.stringAt(owned, 'target'), WorkflowExec.printed(owned, 'stderr'));
				utest.Assert.equals('fix the branch', WorkflowExec.printed(owned).trim());
			});
		});
	}

	/** A land that fails before `dev land` has written anything leaves no earlier land's fix list for land_red_owner to route by. */
	@:pin('guard')
	public function testALandThatFailsEarlyLeavesNoEarlierFixList(): Void {
		WorkflowStates.with(
			PIPELINE, states -> TempDir.with(dir -> {
				final land: Null<WorkflowState> = states['land'];
				if (land == null) {
					utest.Assert.fail('land exists');
					return;
				}
				final repo: String = dir.file('repo');
				final shims: String = dir.file('shims');
				final logs: String = dir.file('tmp/anyparse-land/batch-hxqb-S1');
				FileSystem.createDirectory(logs);
				FileSystem.createDirectory(shims);
				utest.Assert.isTrue(Command.of(['git', 'init', '-q', repo]).run().ok);
				final fixes: String = Path.join([logs, LandRedOwner.FIXES_FILE]);
				final round: String = Path.join([logs, MergeBrief.ROUND]);
				for (file in [fixes, round]) File.saveContent(file, 'an earlier land\'s fix list\n');
				// `dev land` itself fails at once, as it does on a missing ANYPARSE_HXFORMAT_FORK
				final node: String = Path.join([shims, 'node']);
				File.saveContent(node, '#!/bin/sh\nexit 9\n');
				utest.Assert.isTrue(Command.of(['chmod', '+x', node]).run().ok);
				final ran: Result = WorkflowStates.shell(land)
					.at(repo)
					.env('PATH', '$shims:${Sys.getEnv('PATH') ?? ''}')
					.env('TMPDIR', dir.file('tmp'))
					.env('WF_PROJECT_ROOT', repo)
					.env('WT', dir.file('wt'))
					.env('SLICE', 'S1')
					.env('GATE_FLAGS', '')
					.env('LAND_RESOLVE', '')
					.run();
				utest.Assert.equals(9, ran.status, ran.out + ran.err);
				for (file in [fixes, round])
					utest.Assert.isFalse(FileSystem.exists(file), 'the earlier land\'s $file is gone before dev land runs');
			})
		);
	}

	public function testAFreshLineGoesToReconRoute(): Void {
		WorkflowStates.with(
			PIPELINE, states -> utest.Assert.same(['prepare', 'sweep_probe', 'sweep_next', 'recon_route'], follow(states, 'prepare', []))
		);
	}

	/** A classified split of the recon or the worker is checked and added by execs alone: no state on the way asks the parent. */
	public function testAMechanicalSplitIsAddedWithNoParentTurn(): Void {
		WorkflowStates.with(PIPELINE, states -> {
			final fromRecon: Array<String> = follow(states, 'recon_end', ['recon_end' => 12]);
			final fromWorker: Array<String> = follow(states, 'worker_end', ['worker_end' => 6]);
			utest.Assert.same(['recon_end', 'recon_split', 'split_apply', 'split_done'], fromRecon);
			utest.Assert.same(['worker_end', 'worker_split', 'split_apply', 'split_done'], fromWorker);
			for (name in fromRecon.concat(fromWorker)) if (name != 'split_done')
				utest.Assert.equals('exec', states[name]?.fields['type'], '$name runs with no agent and no parent');
			// The engine keeps only the tail of an output past max_output (default 10 KB), and a cut list is no JSON.
			for (name in ['recon_split', 'worker_split'])
				utest.Assert.isTrue(
					(Std.parseInt(states[name]?.fields['max_output'] ?? '') ?? 0) >= MIN_SPLIT_OUTPUT, '$name prints a whole list'
				);
		});
	}

	/**
	 * A design split spawns one splitter on the `split` model row; a refused list goes back once, then to the parent.
	 */
	public function testADesignSplitSpawnsTheSplitterAndARefusalGoesBackOnce(): Void {
		WorkflowStates.with(PIPELINE, states -> {
			final take: Null<WorkflowState> = states['recon_split'];
			final design: Null<WorkflowState> = states['split_design'];
			final apply: Null<WorkflowState> = states['split_apply'];
			final retry: Null<WorkflowState> = states['split_retry'];
			final refused: Null<WorkflowState> = states['split_refused'];
			if (take == null || design == null || apply == null || retry == null || refused == null) {
				utest.Assert.fail('recon_split, split_design, split_apply, split_retry and split_refused exist');
				return;
			}
			utest.Assert.equals('split_design', WorkflowStates.nextOf(take, 14));
			utest.Assert.equals('split_executor', WorkflowStates.nextOf(design, 0));
			utest.Assert.equals('split_design', WorkflowStates.nextOf(retry, 0));
			utest.Assert.equals('split_lines', JValueTools.string(JValueTools.at(states['split_spawn']?.loaded, 'delivers.key')));
			utest.Assert.equals('split_apply', states['split_spawn']?.transitions['delivered']);
			utest.Assert.equals('split_apply', states['split_codex_end']?.fields['on_success']);
			utest.Assert.equals('split_retry', WorkflowStates.nextOf(apply, 1));
			utest.Assert.equals('1', retry.fields['max_visits']);
			utest.Assert.equals('split_refused', retry.fields['on_exhausted']);
			utest.Assert.equals('parent', refused.fields['ask']);
		});
	}

	/**
	 * A stage whose row is a Codex one runs as an exec and comes back to its Claude spawn on a usage limit or a run that
	 * stops short; a Claude row keeps its Agent spawn. A fix round's driver takes the Codex branch before any step that
	 * would link or message an agent.
	 */
	public function testACodexStageRunsAsAnExecAndFallsBackToItsClaudeSpawn(): Void {
		WorkflowExec.withEngine(root -> {
			final states: Map<String, WorkflowState> = WorkflowStates.of(root, PIPELINE);
			utest.Assert.same(['plan_route', 'plan_spawn'], follow(states, 'plan_route', []));
			utest.Assert.same(['plan_route', 'work_spawn'], follow(states, 'plan_route', ['plan_route' => 10]));
			for (name => stage in [
				'plan_codex' => 'plan',
				'work_codex' => 'execute',
				'fix_codex' => 'fix',
				'recon_codex' => 'recon',
				'split_codex' => 'split',
				'review_codex' => 'review',
				'review_verify_codex' => 'review_verify'
			]) {
				final setup: Null<WorkflowState> = states[name];
				utest.Assert.equals(stage, setup?.contextSet['codex_stage']);
				utest.Assert.equals(null, setup?.contextSet['codex_chain']);
				utest.Assert.equals('codex_inputs', setup?.fields['on_success']);
			}
			utest.Assert.same([
				'work_codex',
				'codex_inputs',
				'codex_run_mode',
				'codex_run',
				'codex_result',
				'codex_limit_mode',
				'codex_limited',
				'codex_back',
				'work_spawn'
			], follow(states, 'work_codex', ['codex_result' => 76, 'codex_back' => 11]));
			utest.Assert.same([
				'fix_codex',
				'codex_inputs',
				'codex_run_mode',
				'codex_run_wait',
				'codex_result',
				'codex_failure_policy',
				'codex_blocked'
			], follow(states, 'fix_codex', ['codex_run_mode' => 10, 'codex_result' => 77, 'codex_failure_policy' => 1]));
			for (stage in ['recon', 'split']) for (model => target in ['codex:test' => '${stage}_codex', 'opus' => '${stage}_spawn']) {
				final routed: JValue = WorkflowExec.run(root, PIPELINE, '${stage}_executor', {
					cwd: Sys.getCwd(),
					env: [],
					visits: [],
					context: ['model_$stage' => model, 'recon_session' => 'session']
				});
				utest.Assert.equals(target, JValueTools.stringAt(routed, 'target'));
			}
			utest.Assert.equals('codex_wait', states['codex_limit_mode']?.cases['10']);
			utest.Assert.equals('codex_inputs', states['codex_wait']?.fields['on_success']);
			for (run in ['codex_run', 'codex_run_wait']) utest.Assert.equals('codex_failure_policy', states[run]?.fields['on_timeout']);
			for (spawn in [
				'plan_spawn',
				'work_spawn',
				'fix_spawn',
				'review_spawn',
				'recon_spawn',
				'split_spawn'
			]) utest.Assert.equals('true', states[spawn]?.fields['claude_fallback']);
			for (state in states) utest.Assert.isFalse(state.contextSet.exists('executor_fallback'), state.name);
			for (name in ['fixes', 'owner_fix', 'decided', 'gate_fix', 'round_not_started']) {
				final text: String = states[name]?.text ?? '';
				utest.Assert.equals('fix_codex', states[name]?.transitions['codex'], '$name has the Codex branch');
				final branch: Int = text.indexOf('`transition` `codex`');
				utest.Assert.isTrue(
					branch >= 0 && branch < text.indexOf('link_agent('), '$name names the Codex branch before any link_agent'
				);
			}
		});
	}

	@:pin('guard')
	public function testReviewModelSelectsTheInitialReviewer(): Void {
		WorkflowExec.withEngine(root -> {
			function target(model: String, round: String): Null<String> {
				final routed: JValue = WorkflowExec.run(root, PIPELINE, 'review_route', {
					cwd: Sys.getCwd(),
					env: [],
					visits: ['review' => round],
					context: [
						'wt' => '',
						'reviewer_agent' => '',
						'verdict' => '',
						'model_review' => model,
						'model_review_verify' => 'opus'
					]
				});
				return JValueTools.stringAt(routed, 'target');
			}
			utest.Assert.equals('review_codex', target('codex:gpt-6.2-sol', '1'));
			utest.Assert.equals('review_spawn', target('opus', '1'));
			utest.Assert.equals('review_spawn', target('codex:gpt-6.2-sol', '2'));
		});
	}

	@:pin('guard')
	public function testACodexReviewRecordsItsTokensAndRoutesItsVerdictOrFallback(): Void {
		WorkflowStates.with(PIPELINE, states -> {
			final run: WorkflowState = WorkflowStates.named(states, 'codex_run');
			final result: WorkflowState = WorkflowStates.named(states, 'codex_result');
			final end: WorkflowState = WorkflowStates.named(states, 'review_end');
			final back: WorkflowState = WorkflowStates.named(states, 'codex_back');
			utest.Assert.equals('{{stdout_lines.0}}', run.contextSet['tokens_codex']);
			TempDir.with(dir -> {
				FileSystem.createDirectory(dir.file('scripts'));
				FileSystem.createDirectory(dir.file('tree/.claude'));
				FileSystem.createDirectory(dir.file('tree/bin'));
				FileSystem.createDirectory(dir.file('project/bin'));
				final worktreeEngine: String = dir.file('tree/bin/apq.js');
				final projectEngine: String = dir.file('project/bin/apq.js');
				final readers: String = dir.file('tree/.claude/read-only-commands.yaml');
				File.saveContent(worktreeEngine, '');
				File.saveContent(projectEngine, '');
				final runner: String = dir.file('scripts/wf-codex');
				File.saveContent(
					runner,
					"#!/bin/sh\ncase \"$1\" in --failure-mode) echo \"$MODE\"; exit 0;; esac\nprintf '%s\\n' \"$@\" > \"$ARGS_FILE\"\n"
					+ "printf '%s\\n' \"$APQ_BIN\" > \"$ENGINE_FILE\"\n"
					+ "while [ $# -gt 1 ]; do case \"$1\" in --result) result=$2;; --last-message) last=$2;; esac; shift; done\n"
					+ "echo VERDICT > \"$last\"; echo '{\"account\":\"second\",\"model\":\"codex:verify\",\"tokens\":{\"total\":17},"
					+ "\"limited_accounts\":[\"first\",\"second\"]}' > \"$result\"\necho 17; exit \"$RUNNER_EXIT\"\n"
				);
				utest.Assert.isTrue(Command.of(['chmod', '+x', runner]).run().ok);
				final record: String = dir.file('runs.txt');
				final session: String = dir.file('abc123.json');
				final chain: String = '[{"account":"first","model":"small"},{"account":"second","model":"verify"}]';
				function runCodex(stage: String, code: String): Result {
					return WorkflowStates.shell(run)
						.env('WF_PLUGIN_ROOT', dir.path)
						.env('STATE_DIR', dir.path)
						.env('WT', dir.file('tree'))
						.env('PROJECT', dir.file('project'))
						.env('APQ_BIN', 'inherited-engine')
						.env('RUNS', record)
						.env('R', 'abc123')
						.env('S', stage)
						.env('CHAIN', chain)
						.env('A', 'first,second')
						.env('M', 'codex:small')
						.env('E', 'high')
						.env('BRIEF', 'verify')
						.env('ARGS_FILE', dir.file('args'))
						.env('ENGINE_FILE', dir.file('engine'))
						.env('RUNNER_EXIT', code)
						.run();
				}
				function runReview(code: String, tokens: String): Null<String> {
					final reading: Result = runCodex('review_verify', code);
					utest.Assert.equals(0, reading.status, reading.err);
					utest.Assert.equals('$tokens\nsecond\ncodex:verify', reading.out.trim());
					final routed: Result = WorkflowStates.shell(result).env('RUNS', record).env('S', 'review_verify').run();
					return WorkflowStates.nextOf(result, routed.status ?? -1);
				}
				function fallback(mode: String): Null<Int> {
					return WorkflowStates.shell(back)
						.env('WF_PLUGIN_ROOT', dir.path)
						.env('STATE_DIR', dir.path)
						.env('R', 'abc123')
						.env('S', 'review_verify')
						.env('MODE', mode)
						.run()
						.status;
				}
				for (stage in ['recon', 'split', 'review', 'review_verify']) {
					final refusal: Result = runCodex(stage, '0');
					utest.Assert.equals(1, refusal.status, stage);
					utest.Assert.stringContains('missing declared readers: $readers', refusal.err);
					utest.Assert.isFalse(FileSystem.exists(dir.file('args')), stage);
				}
				File.saveContent(readers, 'read: [apq]');
				File.saveContent(session, '{"outcome":"completed","stack":[{}],"context":{"verdict":"FIXES"}}');
				utest.Assert.equals('review_end', runReview('0', '17'));
				utest.Assert.equals(worktreeEngine, File.getContent(dir.file('engine')).trim());
				utest.Assert.stringContains('--chain\n$chain\n', File.getContent(dir.file('args')));
				utest.Assert.stringContains('--agent-type\nworkflow:reviewer\n', File.getContent(dir.file('args')));
				utest.Assert.stringContains('review_verify codex:verify@second tokens=17 exit=0', File.getContent(record));
				utest.Assert.equals('FIXES', WorkflowStates.shell(end).env('STATE_DIR', dir.path).env('R', 'abc123').run().out.trim());
				utest.Assert.equals(14, fallback('claude'));
				File.saveContent(session, '{}');
				FileSystem.deleteFile(worktreeEngine);
				utest.Assert.equals('codex_limit_mode', runReview('76', '34'));
				utest.Assert.equals(projectEngine, File.getContent(dir.file('engine')).trim());
				utest.Assert.equals('first,second', File.getContent('$record.wait').trim());
				utest.Assert.equals('codex_failure_policy', runReview('0', '51'));
				utest.Assert.equals(13, fallback('claude'));
				utest.Assert.equals(1, fallback('wait'));
			});
		});
	}

	/** Everything `tag` starts is public and stays so: the only way there is the user's own answer. */
	@:pin('guard')
	public function testAReleaseIsTaggedOnlyPastTheUsersAnswer(): Void {
		WorkflowStates.with('$ROOT/release.yaml', states -> {
			final before: Array<String> = [ for (name => state in states) if (WorkflowStates.targetsOf(state).contains('tag')) name ];
			utest.Assert.same(['go'], before);
			utest.Assert.equals('tag', states['go']?.transitions['release']);
			utest.Assert.notNull(JValueTools.field(states['go']?.loaded, 'human'), 'go is a human wait');
			for (name => state in states) if (name != 'tag')
				utest.Assert.isFalse((state.fields['command'] ?? '').contains('release tag'), '$name pushes no tag');
		});
	}

	/** The states a chain visits from `start`, each leaving by its scripted exit (0 when unscripted) until one of `ENDS`. */
	private static function follow(states: Map<String, WorkflowState>, start: String, exits: Map<String, Int>): Array<String> {
		final context: Map<String, String> = [];
		final path: Array<String> = [start];
		var at: String = start;
		while (!ENDS.contains(at) && path.length < MAX_PATH) {
			final state: Null<WorkflowState> = states[at];
			if (state == null) break;
			// `sweep_next` ends 10 exactly when its MODE is the commit mode: the command's own contract.
			final code: Int = at == 'sweep_next' ? (context['lock_mode'] == COMMIT_MODE ? SWEEP_NEXT_REVIEW : 0) : exits[at] ?? 0;
			if (code == 0) for (key => value in state.contextSet) context[key] = value;
			final next: Null<String> = WorkflowStates.nextOf(state, code);
			if (next == null) break;
			path.push(next);
			at = next;
		}
		return path;
	}

}
