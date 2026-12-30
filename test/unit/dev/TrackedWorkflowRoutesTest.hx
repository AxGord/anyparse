package unit.dev;

import anyparse.ds.Set;
import dev.LandRedOwner;
import devkit.Command;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.dev.WorkflowRoutes.WorkflowState;

using StringTools;

/**
 * The routes of the tracked `.claude/workflows/*.yaml` held as data (read by `WorkflowRoutes`).
 *
 * The engine applies an exec state's `context_set` only when the step exits 0, so a key it writes does not exist on a route
 * the state leaves by another case, `default`, `on_error` or `on_timeout`. `testNoFailureRouteReadsAKeyItsStateSetsOnSuccess`
 * walks every state reachable from such an exit and reports the first whose text mentions `context.<key>` before another
 * state writes the key; a route that comes back to the state itself ends there. It cannot see a key set by an agent's own
 * `transition set:` or `context_set` call, a key preloaded at `start`, a read through `{{stdout}}`, a key an earlier
 * successful visit left, or whether a path is taken at all (every transition of an ask state counts).
 *
 * The two scenario tests follow the chain a session takes, applying `context_set` on exit 0 only, so a route that depends
 * on a key set on a non-zero exit goes wrong there as it did in a session.
 */
@:nullSafety(Strict) final class TrackedWorkflowRoutesTest extends Test {

	private static inline final HAND_LANDED: String = 'the parent landed it by hand out of triage: the table of the land that did not end 0 is '
		+ 'empty, and the reader prints it or falls back';

	private static inline final LOCK_MODE_KEPT: String =
		'the command of review_lock is `true`: its error route exists only because the engine requires one, and keeps the mode already set';

	private static inline final FLAGS_ACCUMULATE: String = 'an accumulator: a failed round reads the flags an earlier round or the parent left; '
		+ 'worker_end sets them from a finished worker only';

	private static inline final DESIGN_MARKER_ONLY: String = 'reads the verdict only for a `design=yes` marker, which the recorded verdict '
		+ 'never carries: a stale value from an earlier round answers the same';

	private static inline final LAST_REPORT: String =
		'prints the last successful sync report; the failure prompts carry the live output of the failing step as {{stdout}}';

	private static inline final CAME_FROM_TEXT: String =
		'names where the worker came from in a prompt; stale or empty after a failed step, part of the sync_from defect below';

	private static inline final RESUME_ROUTES_BY_STALE_KEY: String =
		'DEFECT, own queue line: sync_resume routes the resumed worker by sync_from, which a failed or conflicting step never sets';

	private static inline final SPLITTER_DELIVERS: String =
		'the design route passes split_design or split_retry, whose splitter delivers split_lines by its own context_set';

	private static inline final LAND_OWNED_ROUND: String = 'land_red_owner writes a fix round\'s keys only on the route that skips the '
		+ 'parent; on its failure route triage reaches fixes only through the parent, whose answer names the fix list and clears '
		+ 'fmt_race_files itself, as before the route existed';

	private static inline final COUNT_KEPT: String = 'the count prints `-` and ends 0 whatever it cannot read, so only a killed step '
		+ 'leaves the count of the round before: at most a grown agent is asked once more, or a note names an older number';

	private static final ROOT: String = '.claude/workflows';
	private static final PIPELINE: String = '$ROOT/slice-pipeline.yaml';
	private static final COMMIT_MODE: String = '--commit';
	private static final SWEEP_NEXT_REVIEW: Int = 10;
	private static final MAX_PATH: Int = 40;
	private static final MIN_SPLIT_OUTPUT: Int = 262144;
	private static final ENDS: Array<String> = ['review', 'recon_route', 'land'];

	/**
	 * `<file>:<state>/<key>/<reader>`: a state on a failure route of `<state>` that reads `<key>`, which `<state>` sets only on
	 * exit 0, and why that read is harmless (or a defect awaiting its own line). An entry no route reads any more fails.
	 */
	private static final TOLERATED: Map<String, String> = [
		'slice-campaign.yaml:land/land_table/bookkeeping' => HAND_LANDED,
		'slice-pipeline.yaml:land/land_table/bookkeeping' => HAND_LANDED,
		'slice-pipeline.yaml:land/land_table/cleanup' => HAND_LANDED,
		'slice-pipeline.yaml:land/land_table/mark_landed' => HAND_LANDED,
		'slice-pipeline.yaml:review_lock/lock_mode/sweep_lock' => LOCK_MODE_KEPT,
		'slice-pipeline.yaml:review_lock/lock_mode/sweep_next' => LOCK_MODE_KEPT,
		'slice-pipeline.yaml:review_end/verdict/review_route' => DESIGN_MARKER_ONLY,
		'slice-pipeline.yaml:review_end/blocked_before/fix_scope' => 'fix_scope compares the count only for a review session that '
			+ 'recorded a FIXES verdict, which review_end read together with it',
		'slice-pipeline.yaml:fix_scope/verdict/review_route' => DESIGN_MARKER_ONLY,
		'slice-pipeline.yaml:fix_scope/verdict/mark_landed' => 'the round fix_scope sends to review meets review_end, which records a '
			+ 'new verdict, before any land',
		'slice-pipeline.yaml:review_end/verdict/mark_landed' => 'the shared Codex result and fallback states route a review by its stage, '
			+ 'so the review cannot reach the worker-only fmt-race path to land',
		'slice-pipeline.yaml:review_tokens/tokens_review/land' => COUNT_KEPT,
		'slice-pipeline.yaml:review_tokens/tokens_review/mark_landed' => COUNT_KEPT,
		'slice-pipeline.yaml:review_tokens/tokens_review/mark_landed_by_hand' => COUNT_KEPT,
		'slice-pipeline.yaml:worker_tokens/tokens_worker/decided' => COUNT_KEPT,
		'slice-pipeline.yaml:worker_tokens/tokens_worker/fixes' => COUNT_KEPT,
		'slice-pipeline.yaml:worker_tokens/tokens_worker/gate_fix' => COUNT_KEPT,
		'slice-pipeline.yaml:worker_tokens/tokens_worker/land' => COUNT_KEPT,
		'slice-pipeline.yaml:worker_tokens/tokens_worker/mark_landed' => COUNT_KEPT,
		'slice-pipeline.yaml:worker_tokens/tokens_worker/mark_landed_by_hand' => COUNT_KEPT,
		'slice-pipeline.yaml:worker_tokens/tokens_worker/owner_fix' => COUNT_KEPT,
		'slice-pipeline.yaml:worker_end/gate_flags/decided' => FLAGS_ACCUMULATE,
		'slice-pipeline.yaml:worker_end/gate_flags/fixes' => FLAGS_ACCUMULATE,
		'slice-pipeline.yaml:worker_end/gate_flags/gate_fix' => FLAGS_ACCUMULATE,
		'slice-pipeline.yaml:worker_end/gate_flags/owner_fix' => FLAGS_ACCUMULATE,
		'slice-pipeline.yaml:worker_end/gate_flags/land' => FLAGS_ACCUMULATE,
		'slice-pipeline.yaml:worker_end/gate_flags/regate' => FLAGS_ACCUMULATE,
		'slice-pipeline.yaml:worker_end/gate_flags/round_not_started' => FLAGS_ACCUMULATE,
		'slice-worker.yaml:sync_start/sync_report/fix' => LAST_REPORT,
		'slice-worker.yaml:sync_start/sync_report/implement' => LAST_REPORT,
		'slice-worker.yaml:sync_start_run/sync_report/fix' => LAST_REPORT,
		'slice-worker.yaml:sync_start_run/sync_report/implement' => LAST_REPORT,
		'slice-worker.yaml:sync_gate/sync_report/fix' => LAST_REPORT,
		'slice-worker.yaml:sync_gate/sync_report/implement' => LAST_REPORT,
		'slice-worker.yaml:sync_gate_run/sync_report/fix' => LAST_REPORT,
		'slice-worker.yaml:sync_gate_run/sync_report/implement' => LAST_REPORT,
		'slice-worker.yaml:sync_start/sync_from/sync_conflict' => CAME_FROM_TEXT,
		'slice-worker.yaml:sync_start/sync_from/sync_failed' => CAME_FROM_TEXT,
		'slice-worker.yaml:sync_start/sync_from/sync_resume' => RESUME_ROUTES_BY_STALE_KEY,
		'slice-worker.yaml:sync_start_run/sync_from/sync_conflict' => CAME_FROM_TEXT,
		'slice-worker.yaml:sync_start_run/sync_from/sync_failed' => CAME_FROM_TEXT,
		'slice-worker.yaml:sync_start_run/sync_from/sync_resume' => RESUME_ROUTES_BY_STALE_KEY,
		'slice-worker.yaml:sync_gate/sync_from/sync_conflict' => CAME_FROM_TEXT,
		'slice-worker.yaml:sync_gate/sync_from/sync_failed' => CAME_FROM_TEXT,
		'slice-worker.yaml:sync_gate/sync_from/sync_resume' => RESUME_ROUTES_BY_STALE_KEY,
		'slice-worker.yaml:sync_gate_run/sync_from/sync_conflict' => CAME_FROM_TEXT,
		'slice-worker.yaml:sync_gate_run/sync_from/sync_failed' => CAME_FROM_TEXT,
		'slice-worker.yaml:sync_gate_run/sync_from/sync_resume' => RESUME_ROUTES_BY_STALE_KEY,
		'slice-pipeline.yaml:recon_split/split_lines/split_apply' => SPLITTER_DELIVERS,
		'slice-pipeline.yaml:worker_split/split_lines/split_apply' => SPLITTER_DELIVERS,
		'slice-pipeline.yaml:split_codex_end/split_lines/split_apply' => 'a failed split answer reaches apply only after a new Codex '
			+ 'answer or a Claude splitter delivery',
		'slice-pipeline.yaml:land_red_owner/fmt_race_files/fmt_race_skip' => LAND_OWNED_ROUND,
		'slice-pipeline.yaml:land_red_owner/red_owner_fix/fixes' => LAND_OWNED_ROUND,
		'slice-pipeline.yaml:land_red_owner/red_owner_fix/round_not_started' => LAND_OWNED_ROUND
	];

	public function testNoFailureRouteReadsAKeyItsStateSetsOnSuccess(): Void {
		var checked: Int = 0;
		final used: Set<String> = new Set<String>();
		for (file in workflowFiles()) {
			final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(file);
			for (name => state in states) for (key in state.contextSet.keys()) for (target in WorkflowRoutes.failureTargets(state)) {
				checked++;
				for (reader in WorkflowRoutes.readersOn(states, name, target, key)) {
					final entry: String = '${Path.withoutDirectory(file)}:$name/$key/$reader';
					if (TOLERATED.exists(entry))
						used.add(entry);
					else
						utest.Assert.fail('$file: $name sets `$key` only on exit 0, but its route via $target reads it in $reader: $entry');
				}
			}
		}
		for (entry in TOLERATED.keys()) utest.Assert.isTrue(used.has(entry), 'TOLERATED entry no route reads any more: $entry');
		utest.Assert.isTrue(checked > 0, 'some state of the folder sets a context key and has a failure route');
	}

	public function testARoundThatEndsWithoutAFmtRaceGoesToReview(): Void {
		utest.Assert.same([
			'worker_end',
			'fmt_race_skip',
			'review_lock',
			'sweep_probe',
			'sweep_next',
			'fix_scope',
			'review'
		], follow(WorkflowRoutes.statesOf(PIPELINE), 'worker_end', ['fmt_race_skip' => 10, 'fix_scope' => 10]));
	}

	public function testTheSweepLockNoteReachesTheParentOnEveryRefusalExit(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
		final lock: Null<WorkflowState> = states['sweep_lock'];
		final ask: Null<WorkflowState> = states['sweep_ask'];
		final wait: Null<WorkflowState> = states['sweep_wait'];
		if (lock == null || ask == null || wait == null) {
			utest.Assert.fail('sweep_lock, sweep_wait and sweep_ask exist');
			return;
		}
		utest.Assert.equals('sweep_wait', WorkflowRoutes.nextOf(lock, 11));
		utest.Assert.equals('sweep_ask', wait.fields['on_exhausted']);
		utest.Assert.equals('sweep_ask', WorkflowRoutes.nextOf(lock, 12));
		utest.Assert.equals('sweep_ask', WorkflowRoutes.nextOf(lock, 13));
		utest.Assert.isTrue(ask.text.contains('{{stdout}}'), 'the ask prints the output of the step that sent it');
		utest.Assert.isFalse(WorkflowRoutes.reads(ask, 'lock_note'), 'no context key stands between the lock and the ask');
		final stray: Null<WorkflowState> = states['land_stray'];
		utest.Assert.isTrue(stray != null && stray.text.contains('{{stdout}}'), 'the stray-files ask prints the land output');
	}

	/** The verdict is read by `review_end` from the review session's record; no reviewer message carries a route to land. */
	public function testOnlyARecordedVerdictLeavesTheReviewForLandFixesOrReject(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
		final end: Null<WorkflowState> = states['review_end'];
		final branch: Null<WorkflowState> = states['review_branch'];
		if (end == null || branch == null) {
			utest.Assert.fail('review_end and review_branch exist');
			return;
		}
		utest.Assert.equals('review_branch', WorkflowRoutes.nextOf(end, 0));
		utest.Assert.equals('review_running', WorkflowRoutes.nextOf(end, 3));
		utest.Assert.equals('review_dead', WorkflowRoutes.nextOf(end, 4));
		utest.Assert.equals('review_dead', WorkflowRoutes.nextOf(end, 99));
		utest.Assert.equals('look_route', WorkflowRoutes.nextOf(branch, 0));
		utest.Assert.equals('fixes', WorkflowRoutes.nextOf(branch, 1));
		utest.Assert.equals('reject', WorkflowRoutes.nextOf(branch, 2));
		utest.Assert.equals('review_dead', WorkflowRoutes.nextOf(branch, 4));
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
					WorkflowRoutes.targetsOf(state).contains(verdictRoute), '$name must not route to $verdictRoute itself'
				);
		}
	}

	/**
	 * A land whose battery is red only on rows the branch owns reaches `fixes` through one exec, with the fix list `dev land` left in
	 * its logs; every other failed land reaches the parent's triage with the land's own output and exit status.
	 */
	@:pin('guard')
	public function testALandRedOnlyOnRowsTheBranchOwnsGoesToFixesWithNoParentTurn(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
		final land: Null<WorkflowState> = states['land'];
		final owner: Null<WorkflowState> = states['land_red_owner'];
		if (land == null || owner == null) {
			utest.Assert.fail('land and land_red_owner exist');
			return;
		}
		utest.Assert.equals('land_red_owner', WorkflowRoutes.nextOf(land, 1));
		utest.Assert.equals('exec', owner.fields['type']);
		utest.Assert.equals('fix_tree', WorkflowRoutes.nextOf(owner, 0));
		utest.Assert.equals('fixes', states['fix_tree']?.fields['on_success']);
		utest.Assert.equals('triage', WorkflowRoutes.nextOf(owner, 1));
		utest.Assert.equals('', owner.contextSet['fmt_race_files']);
		utest.Assert.isTrue(WorkflowRoutes.reads(states['fixes'] ?? owner, 'red_owner_fix'), 'the fix round reads the land\'s fix list');
		final command: String = WorkflowRoutes.blockOf(owner, 'command');
		TempDir.with(dir -> {
			function run(): Result return Command.of(['sh', '-c', command])
				.env('TMPDIR', dir.path)
				.env('SLICE', 'S1')
				.env('LAND_OUT', 'the land table')
				.env('LAND_ERR', '')
				.env('LAND_EXIT', '3')
				.run();
			final other: Result = run();
			utest.Assert.equals(3, other.status, 'a land with no fix list goes on to triage with its own exit status');
			utest.Assert.stringContains('the land table', other.out);
			final logs: String = dir.file('anyparse-land/batch-hxqb-S1');
			FileSystem.createDirectory(logs);
			File.saveContent(Path.join([logs, LandRedOwner.FIXES_FILE]), 'fix the branch\n');
			final owned: Result = run();
			utest.Assert.equals(0, owned.status, owned.err);
			utest.Assert.equals('fix the branch\n', owned.out);
		});
	}

	/** A land that fails before `dev land` has written anything leaves no earlier land's fix list for land_red_owner to route by. */
	@:pin('guard')
	public function testALandThatFailsEarlyLeavesNoEarlierFixList(): Void {
		final land: Null<WorkflowState> = WorkflowRoutes.statesOf(PIPELINE)['land'];
		if (land == null) {
			utest.Assert.fail('land exists');
			return;
		}
		final command: String = WorkflowRoutes.blockOf(land, 'command');
		TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			final shims: String = dir.file('shims');
			final logs: String = dir.file('tmp/anyparse-land/batch-hxqb-S1');
			FileSystem.createDirectory(logs);
			FileSystem.createDirectory(shims);
			utest.Assert.isTrue(Command.of(['git', 'init', '-q', repo]).run().ok);
			final fixes: String = Path.join([logs, LandRedOwner.FIXES_FILE]);
			File.saveContent(fixes, 'an earlier land\'s fix list\n');
			// `dev land` itself fails at once, as it does on a missing ANYPARSE_HXFORMAT_FORK
			final node: String = Path.join([shims, 'node']);
			File.saveContent(node, '#!/bin/sh\nexit 9\n');
			utest.Assert.isTrue(Command.of(['chmod', '+x', node]).run().ok);
			final ran: Result = Command.of(['sh', '-c', command])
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
			utest.Assert.isFalse(FileSystem.exists(fixes), 'the earlier land\'s fix list is gone before dev land runs');
		});
	}

	public function testAFreshLineGoesToReconRoute(): Void {
		utest.Assert.same(
			['prepare', 'sweep_probe', 'sweep_next', 'recon_route'], follow(WorkflowRoutes.statesOf(PIPELINE), 'prepare', [])
		);
	}

	/** A classified split of the recon or the worker is checked and added by execs alone: no state on the way asks the parent. */
	public function testAMechanicalSplitIsAddedWithNoParentTurn(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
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
	}

	/**
	 * A design split spawns one splitter on the `split` model row; a refused list goes back once, then to the parent.
	 */
	public function testADesignSplitSpawnsTheSplitterAndARefusalGoesBackOnce(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
		final take: Null<WorkflowState> = states['recon_split'];
		final design: Null<WorkflowState> = states['split_design'];
		final apply: Null<WorkflowState> = states['split_apply'];
		final retry: Null<WorkflowState> = states['split_retry'];
		final refused: Null<WorkflowState> = states['split_refused'];
		if (take == null || design == null || apply == null || retry == null || refused == null) {
			utest.Assert.fail('recon_split, split_design, split_apply, split_retry and split_refused exist');
			return;
		}
		utest.Assert.equals('split_design', WorkflowRoutes.nextOf(take, 14));
		utest.Assert.equals('split_executor', WorkflowRoutes.nextOf(design, 0));
		utest.Assert.equals('split_design', WorkflowRoutes.nextOf(retry, 0));
		utest.Assert.stringContains('key: split_lines', states['split_spawn']?.fields['delivers'] ?? '');
		utest.Assert.equals('split_apply', states['split_spawn']?.transitions['delivered']);
		utest.Assert.equals('split_apply', states['split_codex_end']?.fields['on_success']);
		utest.Assert.equals('split_retry', WorkflowRoutes.nextOf(apply, 1));
		utest.Assert.equals('1', retry.fields['max_visits']);
		utest.Assert.equals('split_refused', retry.fields['on_exhausted']);
		utest.Assert.equals('parent', refused.fields['ask']);
	}

	/**
	 * A stage whose row is a Codex one runs as an exec and comes back to its Claude spawn on a usage limit or a run that
	 * stops short; a Claude row keeps its Agent spawn. A fix round's driver takes the Codex branch before any step that
	 * would link or message an agent.
	 */
	public function testACodexStageRunsAsAnExecAndFallsBackToItsClaudeSpawn(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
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
		for (stage in ['recon', 'split']) {
			final route: Null<WorkflowState> = states['${stage}_executor'];
			if (route == null) {
				utest.Assert.fail('missing executor route for $stage');
				continue;
			}
			final command: String = WorkflowRoutes.blockOf(route, 'command');
			for (model => target in ['codex:test' => '${stage}_codex', 'opus' => '${stage}_spawn']) {
				final code: Null<Int> = Command.of(['sh', '-c', command]).env('MODEL', model).env('S', 'session').run().status;
				utest.Assert.equals(target, WorkflowRoutes.nextOf(route, code ?? -1));
			}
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
			utest.Assert.isTrue(branch >= 0 && branch < text.indexOf('link_agent('), '$name names the Codex branch before any link_agent');
		}
	}

	@:pin('guard')
	public function testReviewModelSelectsTheInitialReviewer(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
		final route: Null<WorkflowState> = states['review_route'];
		if (route == null) {
			utest.Assert.fail('review_route exists');
			return;
		}
		final reviewRoute: WorkflowState = route;
		final command: String = WorkflowRoutes.blockOf(reviewRoute, 'command');
		function target(model: String, round: String): Null<String> {
			final result: Result = Command.of(['sh', '-c', command])
				.env('REVIEWER', '')
				.env('VERDICT', '')
				.env('MODEL', model)
				.env('VERIFY_MODEL', 'opus')
				.env('ROUND', round)
				.run();
			return WorkflowRoutes.nextOf(reviewRoute, result.status ?? -1);
		}
		utest.Assert.equals('review_codex', target('codex:gpt-6.2-sol', '1'));
		utest.Assert.equals('review_spawn', target('opus', '1'));
		utest.Assert.equals('review_spawn', target('codex:gpt-6.2-sol', '2'));
	}

	@:pin('guard')
	public function testACodexReviewRecordsItsTokensAndRoutesItsVerdictOrFallback(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
		final run: Null<WorkflowState> = states['codex_run'];
		final result: Null<WorkflowState> = states['codex_result'];
		final end: Null<WorkflowState> = states['review_end'];
		final back: Null<WorkflowState> = states['codex_back'];
		if (run == null || result == null || end == null || back == null) {
			utest.Assert.fail('missing Codex review state');
			return;
		}
		utest.Assert.equals('{{stdout_lines.0}}', run.contextSet['tokens_codex']);
		final runCommand: String = WorkflowRoutes.blockOf(run, 'command');
		final resultCommand: String = WorkflowRoutes.blockOf(result, 'command');
		final backCommand: String = WorkflowRoutes.blockOf(back, 'command');
		final endCommand: String = WorkflowRoutes.blockOf(end, 'command');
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
				"#!/bin/sh\ncase \"$1\" in --failure-mode) echo \"$MODE\"; exit 0;; esac\nprintf '%s\\n' \"$@\" > \"$ARGS_FILE\"\nprintf "
				+ "'%s\\n' \"$APQ_BIN\" > \"$ENGINE_FILE\"\nwhile [ $# -gt 1 ]; do case \"$1\" in --result) result=$2;; --last-message) "
				+ "last=$2;; esac; shift; done\necho VERDICT > \"$last\"; echo '{\"account\":\"second\",\"model\":\"codex:verify\","
				+ "\"tokens\":{\"total\":17},\"limited_accounts\":[\"first\",\"second\"]}' > \"$result\"\necho 17; exit \"$RUNNER_EXIT\"\n"
			);
			utest.Assert.isTrue(Command.of(['chmod', '+x', runner]).run().ok);
			final record: String = dir.file('runs.txt');
			final session: String = dir.file('abc123.json');
			final chain: String = '[{"account":"first","model":"small"},{"account":"second","model":"verify"}]';
			function runCodex(stage: String, code: String): Result {
				return Command.of(['sh', '-c', runCommand])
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
				final routed: Result = Command.of(['sh', '-c', resultCommand])
					.env('RUNS', record)
					.env('S', 'review_verify')
					.run();
				return states['codex_result']?.cases[Std.string(routed.status)] ?? states['codex_result']?.fields['default'];
			}
			function fallback(mode: String): Null<Int> {
				return Command.of(['sh', '-c', backCommand])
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
			utest.Assert.equals(
				'FIXES', Command.of(['sh', '-c', endCommand]).env('STATE_DIR', dir.path).env('R', 'abc123').run().out.trim()
			);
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
	}

	/** Everything `tag` starts is public and stays so: the only way there is the user's own answer. */
	@:pin('guard')
	public function testAReleaseIsTaggedOnlyPastTheUsersAnswer(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf('$ROOT/release.yaml');
		final before: Array<String> = [ for (name => state in states) if (WorkflowRoutes.targetsOf(state).contains('tag')) name ];
		utest.Assert.same(['go'], before);
		utest.Assert.equals('tag', states['go']?.transitions['release']);
		utest.Assert.equals(true, states['go']?.fields.exists('human'), 'go is a human wait');
		for (name => state in states) if (name != 'tag')
			utest.Assert.isFalse(WorkflowRoutes.blockOf(state, 'command').contains('release tag'), '$name pushes no tag');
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
			final next: Null<String> = WorkflowRoutes.nextOf(state, code);
			if (next == null) break;
			path.push(next);
			at = next;
		}
		return path;
	}

	private static function workflowFiles(): Array<String> {
		final out: Array<String> = [];
		if (FileSystem.exists(ROOT)) for (entry in FileSystem.readDirectory(ROOT)) if (entry.endsWith('.yaml')) out.push('$ROOT/$entry');
		return out;
	}

}
