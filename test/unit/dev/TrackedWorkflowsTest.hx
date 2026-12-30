package unit.dev;

import anyparse.util.Compare;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * The tracked `.claude/workflows` folder is portable: no file of it names a path of one machine, so a checkout anywhere
 * renders the same workflows through `{{project_root}}`; an exec command reads the checkout from the quoted
 * `$WF_PROJECT_ROOT` instead, since an unquoted interpolation breaks on a path holding a space. The per-machine toggle
 * `lib/recon-arm` is the one file the folder leaves ignored, and is not read here.
 */
@:nullSafety(Strict) final class TrackedWorkflowsTest extends Test {

	private static final ROOT: String = '.claude/workflows';
	private static final MACHINE_PATHS: Array<String> = ['/Users/', '/home/', 'C:\\', '$$HOME/dev', 'mcp-workflow-engine/'];
	private static final NO_BACKGROUND_FLOWS: Array<String> = ['research-task', 'sibling-apply', 'slice-pipeline', 'slice-worker'];

	public function testNoTrackedWorkflowFileNamesAPathOfOneMachine(): Void {
		final files: Array<String> = filesUnder(ROOT);
		utest.Assert.isTrue(files.length > 0, 'the workflows folder is read from the repository root');
		for (file in files) {
			final text: String = File.getContent(file);
			for (path in MACHINE_PATHS) utest.Assert.isFalse(text.contains(path), '$file names $path');
		}
	}

	public function testNoExecCommandInterpolatesTheProjectRootUnquoted(): Void {
		for (file in filesUnder(ROOT)) if (file.endsWith('.yaml')) {
			var inCommand: Bool = false;
			for (line in File.getContent(file).split('\n')) {
				if (line.startsWith('    ') && !line.startsWith('     ')) inCommand = line.startsWith('    command:');
				if (inCommand)
					utest.Assert.isFalse(
						line.contains('{{project_root}}'), '$file: a command interpolates {{project_root}}: ${line.trim()}'
					);
			}
		}
	}

	public function testABlockedSliceWaitsForTheUserAtAHumanStateThatFreesTheSlot(): Void {
		final pipeline: String = File.getContent('$ROOT/slice-pipeline.yaml');
		final ask: String = stateBlock(pipeline, 'blocked_ask');
		utest.Assert.isTrue(ask.contains('\n    human:'), 'blocked_ask is a human wait');
		utest.Assert.isFalse(ask.contains('ask: parent'), 'a human wait is not a NEEDS-PARENT hold');
		for (route in [
			'decided: decided',
			'close: mark_closed',
			'stop: mark_stopped',
			'split: mark_split'
		]) utest.Assert.isTrue(ask.contains('      $route'), 'blocked_ask routes $route');
		utest.Assert.isTrue(stateBlock(pipeline, 'blocked').contains('      ask_user: blocked_ask'), 'blocked reaches the wait');
		utest.Assert.isTrue(stateBlock(pipeline, 'decided').contains('{{context.human_answer}}'), 'decided reads the user call');
	}

	public function testTheDispatcherRelaysAHumanWaitAndResumesItsAnsweredLine(): Void {
		final dispatch: String = File.getContent('$ROOT/slice-dispatch.yaml');
		utest.Assert.isTrue(stateBlock(dispatch, 'dispatch').contains('`resume=<P>`'), 'dispatch resumes an answered row');
		final collect: String = stateBlock(dispatch, 'collect');
		utest.Assert.isTrue(collect.contains('`AWAITING task=<ID>'), 'collect relays the question');
		utest.Assert.isTrue(collect.contains('      refill: pick'), 'an answer refills the window');
	}

	public function testEveryHumanStateHasRoutesAndNoParentAsk(): Void {
		for (file in filesUnder(ROOT)) if (file.endsWith('.yaml')) {
			final text: String = File.getContent(file);
			for (line in text.split('\n')) if (
				line.startsWith('  ') && !line.startsWith('   ') && line.endsWith(':') && !line.startsWith('  #')
			) {
				final block: String = stateBlock(text, line.trim().substr(0, line.trim().length - 1));
				if (!block.contains('\n    human:')) continue;
				utest.Assert.isTrue(block.contains('\n    transitions:'), '$file: ${line.trim()} has routes');
				utest.Assert.isFalse(block.contains('\n    ask: parent'), '$file: ${line.trim()} also asks the parent');
			}
		}
	}

	public function testLessonRecordsCarryADestAndNoTaskFlowWritesStatusIntoMemory(): Void {
		for (file in ['slice-worker', 'slice-review']) {
			final text: String = File.getContent('$ROOT/$file.yaml');
			utest.Assert.isTrue(text.contains('"kind": "<class>", "dest": "<dest>"'), '$file: a lesson record has the dest key');
			utest.Assert.isTrue(text.contains('memory (none of the others fits)'), '$file: the dest words are listed');
		}
		utest.Assert.isTrue(
			File.getContent('$ROOT/research-task.yaml').contains('`- <dest> | <repo> | <exact text or edit>`'),
			'the research close carries dest rows'
		);
		utest.Assert.isTrue(
			File.getContent('$ROOT/slice-dispatch.yaml').contains('knowledge-placement'), 'the memory-note fork cites the skill'
		);
		for (file in ['task-night-cleanup', 'task-lint-cleanup', 'task-deferred-followups']) {
			final text: String = File.getContent('$ROOT/$file.yaml').replace('\n', ' ').replace('  ', ' ');
			for (status in ['Update project memory', 'update memory', 'memory topic file'])
				utest.Assert.isFalse(text.contains(status), '$file writes status into memory: $status');
			utest.Assert.isTrue(text.contains('knowledge-placement'), '$file places a lesson through the skill');
		}
	}

	/**
	 * A brief that names `run_in_background` teaches the leak it forbids: a shell its agent leaves live at a turn end sends the
	 * wake to the main conversation. The three flows that brief agents wait in the foreground, and each agent brief states
	 * the rule instead.
	 */
	public function testNoAgentBriefNamesRunInBackgroundAndEachStatesTheForegroundRule(): Void {
		for (flow in NO_BACKGROUND_FLOWS) {
			final text: String = File.getContent('$ROOT/$flow.yaml');
			utest.Assert.isFalse(text.contains('run_in_background'), '$flow names run_in_background');
		}
		final rule: String = 'you own no live background shell';
		utest.Assert.equals(
			2, File.getContent('$ROOT/research-task.yaml').toLowerCase().split(rule).length - 1, 'investigator and verifier carry the rule'
		);
		utest.Assert.equals(
			1, File.getContent('$ROOT/slice-pipeline.yaml').toLowerCase().split(rule).length - 1, 'the splitter carries the rule'
		);
	}

	/**
	 * A reviewed MERGE reaches `land` only through `look_route`, which sends a line whose `human_gate:` is due to the `owner_look`
	 * wait; no other state may route to `land` except the retries after a land attempt, so a new route here fails this test.
	 */
	public function testALineWithAHumanGateCannotReachTheLandWithoutPassingTheWait(): Void {
		final pipeline: String = File.getContent('$ROOT/slice-pipeline.yaml');
		final branch: String = stateBlock(pipeline, 'review_branch');
		utest.Assert.isTrue(branch.contains('"0": look_route'), 'a MERGE verdict goes to the gate check');
		utest.Assert.isFalse(branch.contains(': land'), 'review_branch never routes to land itself');
		final look: String = stateBlock(pipeline, 'look_route');
		utest.Assert.isTrue(look.contains('--gate "$$SLICE"'), 'look_route asks the queue whether the gate is due');
		utest.Assert.isTrue(look.contains('"10": owner_look'), 'exit 10 (gate due) enters the owner wait');
		utest.Assert.isTrue(look.contains('"0": land'), 'exit 0 (no gate due) lands');
		utest.Assert.isTrue(look.contains('default: look_failed'), 'an unreadable queue never lands');
		final owner: String = stateBlock(pipeline, 'owner_look');
		utest.Assert.isTrue(owner.contains('\n    human:'), 'owner_look is a human wait');
		utest.Assert.isTrue(owner.contains('passes: [go]'), 'only go passes the gate');
		for (route in ['go: land', 'fix: owner_tree', 'close: mark_closed'])
			utest.Assert.isTrue(owner.contains('      $route'), 'owner_look routes $route');
		utest.Assert.isTrue(
			stateBlock(pipeline, 'owner_fix').contains('      worker_done: worker_tokens'), 'an owner fix returns through review'
		);
		final routers: Array<String> = [];
		var state: String = '';
		for (line in pipeline.split('\n')) {
			if (line.startsWith('  ') && !line.startsWith('   ') && !line.startsWith('  #') && line.endsWith(':')) state = line.trim();
			final text: String = line.trim();
			if (!text.startsWith('#') && text.endsWith(': land') && !routers.contains(state)) routers.push(state);
		}
		routers.sort(Compare.compareString);
		utest.Assert.equals(
			'fmt_race_skip:,land_stray:,land_timeout:,look_route:,owner_look:,triage:', routers.join(','), 'the states that route to land'
		);
	}

	/**
	 * A fix round names where its list comes from on every route into `fixes`: the review artifact after a review verdict (a
	 * Codex review leaves no reviewer agent to ask), the land's own list after `land_red_owner`, the triage's choice after
	 * `triage`; and a round with no worker agent spawns one instead of messaging an empty id.
	 */
	public function testAFixRoundNamesItsListOnEveryRouteAndSpawnsAMissingWorker(): Void {
		final pipeline: String = File.getContent('$ROOT/slice-pipeline.yaml');
		final fixes: String = stateBlock(pipeline, 'fixes');
		utest.Assert.isTrue(fixes.contains('-logs/review.md'), 'fixes names the review artifact');
		utest.Assert.isFalse(fixes.contains('fix list verbatim'), 'fixes names a source for the list, not an absent reviewer');
		final notStarted: String = stateBlock(pipeline, 'round_not_started');
		for (block in [fixes, notStarted]) {
			final text: String = workerText(block);
			utest.Assert.isTrue(text.contains('-logs/review.md'), 'the worker text points at review.md after a review verdict');
			utest.Assert.isTrue(text.contains('{{context.red_owner_fix}}'), 'the worker text carries the land list after land_red_owner');
			utest.Assert.isTrue(text.contains('`triage`'), 'the worker text carries the triage list after triage');
			utest.Assert.isTrue(block.contains('empty'), 'an empty worker_agent is named');
			utest.Assert.isTrue(block.contains('NO SendMessage: spawn a fresh worker'), 'an absent worker is spawned, not messaged');
		}
		utest.Assert.isTrue(fixes.contains('If `worker_agent` is empty'), 'fixes spawns when worker_agent is empty');
		utest.Assert.isTrue(
			notStarted.contains('If it is empty → NO SendMessage: spawn a fresh worker'),
			'round_not_started spawns when worker_agent is empty'
		);
		utest.Assert.isTrue(stateBlock(pipeline, 'reject').contains('-logs/review.md'), 'reject reads its reasons from review.md');
	}

	/**
	 * The design axis has no gate row, so the review session itself must
	 * load what it judges by, ask for it and give its finding a way out.
	 */
	@:pin('guard')
	public function testTheReviewerJudgesTheDesignOfTheNewCodeByThePreferenceSkills(): Void {
		final review: String = File.getContent('$ROOT/slice-review.yaml');
		final read: String = stateBlock(review, 'read');
		for (skill in ['`preferences`', '`preferences-haxe`']) utest.Assert.isTrue(read.contains(skill), 'the reviewer loads $skill');
		final axes: String = stateBlock(review, 'axes');
		utest.Assert.isTrue(axes.contains('6. Design of the new code'), 'the axes prompt asks for the design axis');
		utest.Assert.isTrue(axes.contains('`follow-up:` in review_text'), 'a finding that is no fix item is named for the parent');
		utest.Assert.isTrue(axes.contains('Pre-existing (behaviour'), 'a design defect the base had too is no pre-existing line');
		final fixes: String = stateBlock(File.getContent('$ROOT/slice-pipeline.yaml'), 'fixes');
		utest.Assert.isTrue(
			fixes.contains('A behaviour finding that fails on the'), 'only a behaviour finding leaves the round as pre-existing'
		);
		utest.Assert.isTrue(
			fixes.contains('in a function the slice changed stays on the fix list'), 'a listed shape the base had too stays in the round'
		);
		final brief: String = File.getContent('$ROOT/lib/reviewer-brief.md');
		utest.Assert.isTrue(brief.contains('\n6. Design of the new code'), 'the axis the prompt refers to is axis 6 of the brief');
		for (text in [axes, brief]) {
			utest.Assert.isTrue(
				text.contains('A finding axis 2 covers is routed by axis 2, whatever its size'), 'axis 6 never downgrades axis 2'
			);
			utest.Assert.isTrue(text.contains('read WHOLE'), 'a changed function is judged whole, not by its hunk');
			utest.Assert.isTrue(text.contains('is a FIXES item, whatever its size'), 'a listed shape is never left as a follow-up');
			utest.Assert.isTrue(text.contains('A comment justifying the shape is no'), 'a comment does not excuse a listed shape');
			utest.Assert.isTrue(
				text.contains('A listed defect in untouched code the slice only reads → a `review_lessons` record'),
				'a defect outside the slice goes to the parent, not into a round'
			);
		}
	}

	/**
	 * A sibling apply runs a writing command in a tree this project never commits to: a run that did not end by itself is
	 * restored from the backup and run once more, the restore after the retry hands the logs to the analysis, and no state
	 * commits, lands or makes a worktree.
	 */
	public function testASiblingApplyRestoresAKilledRunOnceAndNeverCommitsInTheTree(): Void {
		final flow: String = File.getContent('$ROOT/sibling-apply.yaml');
		final apply: String = stateBlock(flow, 'apply');
		for (route in ['"0": analyse', '"11": restore', '"75": no_lease', 'on_timeout: restore'])
			utest.Assert.isTrue(apply.contains('    $route'), 'apply routes $route');
		utest.Assert.isTrue(
			stateBlock(flow, 'no_lease').contains('      retry: apply'), 'no lease asks the parent and runs again without a restore'
		);
		utest.Assert.isTrue(stateBlock(flow, 'run_failed').contains('      retry: apply'), 'a failed run may run again without a restore');
		utest.Assert.isTrue(apply.contains('\n    resource:'), 'the command runs under a pool lease');
		final restore: String = stateBlock(flow, 'restore');
		for (route in ['"0": apply', '"12": analyse']) utest.Assert.isTrue(restore.contains('    $route'), 'restore routes $route');
		for (step in ['git commit', 'git push', 'worktree add', 'dev.js" land', 'dev.js land'])
			utest.Assert.isFalse(flow.contains(step), 'sibling-apply runs $step');
	}

	/**
	 * The worker and the reviewer read one list of design defects, so a shape the review returns is one the worker was
	 * told to avoid; each item names the lint rule that takes it over.
	 */
	@:pin('guard')
	public function testTheWorkerAndTheReviewerReadOneListOfDesignDefects(): Void {
		final principles: String = File.getContent('$ROOT/lib/principles.md');
		utest.Assert.isTrue(principles.contains('\n10. **Design of new code**'), 'the list is item 10 of the principles');
		for (rule in [
			'avoid-reflection',
			'node-kind-literal',
			'avoid-any',
			'avoid-dynamic',
			'hand-source-scanner',
			'prefer-helper',
			'max-parameters',
			'prefer-comprehension'
		]) utest.Assert.isTrue(principles.contains('`$rule`'), 'the list names $rule');
		final axes: String = stateBlock(File.getContent('$ROOT/slice-review.yaml'), 'axes');
		utest.Assert.isTrue(axes.contains('item 10 of the principles'), 'the reviewer judges by the list');
		utest.Assert.isTrue(
			File.getContent('$ROOT/lib/reviewer-brief.md').contains('`lib/principles.md` item 10'), 'the brief names the list'
		);
		final implement: String = stateBlock(File.getContent('$ROOT/slice-worker.yaml'), 'implement');
		utest.Assert.isTrue(implement.contains('against item 10 of'), 'the worker checks its functions against the list before the gate');
	}

	private static function filesUnder(dir: String): Array<String> {
		final out: Array<String> = [];
		if (!FileSystem.exists(dir)) return out;
		for (entry in FileSystem.readDirectory(dir)) {
			final path: String = '$dir/$entry';
			if (FileSystem.isDirectory(path))
				for (nested in filesUnder(path)) out.push(nested);
			else if (path != '$ROOT/lib/recon-arm')
				out.push(path);
		}
		return out;
	}

	private static function stateBlock(text: String, name: String): String {
		final out: Array<String> = [];
		var inside: Bool = false;
		for (line in text.split('\n')) {
			final isStateKey: Bool = line.startsWith('  ') && !line.startsWith('   ') && !line.startsWith('  #') && line.endsWith(':');
			if (isStateKey) inside = line == '  $name:';
			if (inside) out.push(line);
		}
		return '\n' + out.join('\n');
	}

	/** The text a fix round sends its worker: from its opening words to the session it hands over. */
	private static function workerText(block: String): String {
		final from: Int = block.indexOf('Review fix round:');
		final to: Int = block.indexOf('Your NEW session', from);
		return from < 0 || to < 0 ? '' : block.substring(from, to);
	}

}
