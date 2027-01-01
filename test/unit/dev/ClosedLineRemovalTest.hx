package unit.dev;

import anyparse.grammar.json.JValueTools;
import devkit.Command;
import devkit.Result;
import haxe.PosInfos;
import sys.FileSystem;
import sys.io.File;
import unit.dev.WorkflowStates.WorkflowState;

using StringTools;

/** Where a finished line's things stand in the scratch project. */
private typedef FinishedLine = {

	/** The repository the line was worked in. */
	final project: String;

	/** The folder that holds its worktree and its logs. */
	final trees: String;

	/** The folder its report is kept in. */
	final kept: String;

	/** What the queue CLI wrote when it marked the line. */
	final mark: String;

}

/**
 * The end of a line removes its worktree and scratch logs, which may hold gigabytes: what decides the end (the report kept,
 * the line marked) finishes without waiting for the removal, and a removal cut short is finished by the next one.
 * Both flows' real commands run here on a scratch repository, with a queue CLI that marks a line once, like the engine's,
 * and an `rm` that can hang or fail.
 */
@:nullSafety(Strict) final class ClosedLineRemovalTest extends Test {

	private static final RESEARCH: String = '.claude/workflows/research-task.yaml';
	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final LINE: String = 'CLOSED-LINE-REMOVAL-TEST';
	private static final SESSION: String = 'session';

	/** Past any honest run of a closing command here, far under the hanging `rm`. */
	private static final CAP_MS: Int = 15000;

	private static final RM: String =
		'#!/bin/sh\ncase "$$RM_MODE" in\nhang) exec sleep 60 > /dev/null 2>&1 < /dev/null;;\nfail) exit 1;;\nesac\nexec /bin/rm "$$@"\n';

	private static final QUEUE: String =
		'#!/bin/sh\nif [ -f "$$1.marked" ]; then echo "$$3 is done, expected running" >&2; exit 2; fi\necho "$$2 $$3" > "$$1.marked"\n';

	@:pin('guard')
	public function testAResearchLineClosesWhileItsRemovalHangs(): Void {
		withLine(RESEARCH, 'close', (line, run) -> {
			final closed: Result = run('close', 'hang');
			utest.Assert.equals(0, closed.status, closed.out + closed.err);
			utest.Assert.equals('--done $LINE\n', File.getContent(line.mark));
			utest.Assert.equals('report\n', File.getContent('${line.kept}/report.md'));
		});
	}

	@:pin('guard')
	public function testALandedSliceIsCleanedWhileItsRemovalHangs(): Void {
		withLine(PIPELINE, 'cleanup', (line, run) -> {
			final cleaned: Result = run('cleanup', 'hang');
			utest.Assert.equals(0, cleaned.status, cleaned.out + cleaned.err);
			utest.Assert.equals('report\n', File.getContent('${line.kept}/report.md'));
			utest.Assert.notEquals(0, run('', 'fail').status);
			utest.Assert.isTrue(FileSystem.readDirectory(line.trees).length > 0, 'the first removal is cut short');
			utest.Assert.equals(0, run('', '').status);
			utest.Assert.same([], FileSystem.readDirectory(line.trees));
		});
	}

	@:pin('guard')
	public function testTheRemovalIsAStepThatCannotFailTheSession(): Void {
		for (flow => ends in [RESEARCH => ['close', 'present'], PIPELINE => ['cleanup', 'done']]) WorkflowStates.with(flow, states -> {
			final removal: Null<WorkflowState> = removalAfter(states, ends[0]);
			utest.Assert.notNull(removal, '$flow: a detached step follows ${ends[0]}');
			if (removal != null) for (code in [0, 1])
				utest.Assert.equals(ends[1], WorkflowStates.nextOf(removal, code), '$flow: exit $code of the removal');
		});
	}

	@:pin('guard')
	public function testAResearchCloseRunAgainFinishesARemovalCutShort(): Void {
		withLine(RESEARCH, 'close', (line, run) -> {
			utest.Assert.equals(0, run('close', '').status);
			run('', 'fail');
			utest.Assert.isTrue(FileSystem.readDirectory(line.trees).length > 0, 'the first removal is cut short');
			final again: Result = run('close', '');
			utest.Assert.equals(0, again.status, again.out + again.err);
			final removed: Result = run('', '');
			utest.Assert.equals(0, removed.status, removed.out + removed.err);
			utest.Assert.same([], FileSystem.readDirectory(line.trees));
			utest.Assert.equals('note\n', File.getContent('${line.kept}/notes/a.txt'), 'the whole small folder is kept before it goes');
			final trees: Result = Command.of(['git', 'worktree', 'list']).at(line.project).check();
			utest.Assert.isFalse(trees.out.contains(LINE), trees.out);
		});
	}

	@:pin('guard')
	public function testACloseByAnotherSessionOfTheSameLineStillMarksIt(): Void {
		withLine(RESEARCH, 'close', (line, run) -> {
			final closer: String = '${line.kept}/closed-by.txt';
			FileSystem.createDirectory(line.kept);
			File.saveContent(closer, 'other\n');
			final closed: Result = run('close', '');
			utest.Assert.equals(0, closed.status, closed.out + closed.err);
			utest.Assert.equals('--done $LINE\n', File.getContent(line.mark));
			utest.Assert.equals('$SESSION\n', File.getContent(closer));
		});
	}

	@:pin('guard')
	public function testAnEditedResearchTreeStaysWithItsLogs(): Void {
		withLine(RESEARCH, 'close', (line, run) -> {
			File.saveContent('${line.trees}/$LINE/edited.txt', 'edited');
			utest.Assert.equals(0, run('close', '').status);
			final kept: Result = run('', '');
			utest.Assert.equals(0, kept.status, kept.out + kept.err);
			utest.Assert.stringContains('$LINE and its logs: not clean', kept.out);
			utest.Assert.isTrue(FileSystem.exists('${line.trees}/$LINE/edited.txt'));
			utest.Assert.isTrue(FileSystem.exists('${line.trees}/$LINE-logs/report.md'));
		});
	}

	/** The detached state the `ending` state goes to on success, or null when it goes to another kind of state. */
	private static function removalAfter(states: Map<String, WorkflowState>, ending: String): Null<WorkflowState> {
		final end: Null<WorkflowState> = states[ending];
		final next: Null<WorkflowState> = end == null ? null : states[WorkflowStates.nextOf(end, 0) ?? ''];
		return next != null && JValueTools.field(next.loaded, 'detach') != null ? next : null;
	}

	/**
	 * A finished line in a scratch project: `body` gets its places and a runner of one state's command, `''` for the
	 * removal after `ending`, with an `rm` that hangs, fails or works.
	 */
	private static function withLine(
		flow: String, ending: String, body: (line: FinishedLine, run: (state: String, rm: String) -> Result) -> Void, ?pos: PosInfos
	): Void {
		WorkflowStates.with(
			flow, states -> TempDir.with(scratch -> {
				final project: String = LiveGitTree.make(scratch);
				final queue: String = scratch.file('queue.yaml');
				final scripts: String = scratch.file('scripts');
				final trees: String = scratch.file('wt');
				final tree: String = '$trees/$LINE';
				Command.of(['git', 'worktree', 'add', '-q', '-b', 'batch/hxqb-$LINE', tree]).at(project).check();
				FileSystem.createDirectory('$tree-logs/notes');
				File.saveContent('$tree-logs/report.md', 'report\n');
				File.saveContent('$tree-logs/notes/a.txt', 'note\n');
				FileSystem.createDirectory(scripts);
				File.saveContent('$scripts/rm', RM);
				File.saveContent('$scripts/wf-queue', QUEUE);
				Command.of(['chmod', '+x', '$scripts/rm', '$scripts/wf-queue']).check();
				File.saveContent(queue, '');
				body({
					project: project,
					trees: trees,
					kept: '$project/.claude/backups/slice-logs/$LINE',
					mark: '$queue.marked'
				}, (name, rm) -> {
					final state: Null<WorkflowState> = name == '' ? removalAfter(states, ending) : states[name];
					if (state == null) throw '$flow has no state "$name" here';
					return WorkflowStates.shell(state)
						.at(project)
						.env('PATH', '$scripts:${Sys.getEnv('PATH')}')
						.env('WF_PLUGIN_ROOT', scratch.path)
						.env('WF_PROJECT_ROOT', project)
						.env('WF_SESSION_ID', SESSION)
						.env('SLICE', LINE)
						.env('WT', tree)
						.env('QUEUE', queue)
						.env('LAND_TABLE', '')
						.env('RM_MODE', rm)
						.timeout(CAP_MS)
						.run();
				});
			}),
			pos
		);
	}

}
