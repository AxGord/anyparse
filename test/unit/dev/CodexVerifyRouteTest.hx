package unit.dev;

import devkit.Command;
import devkit.Result;
import sys.io.File;
import unit.dev.WorkflowRoutes.WorkflowState;

using StringTools;

/** A verification round uses its own model row even when a previous Claude reviewer is warm. */
@:nullSafety(Strict) final class CodexVerifyRouteTest extends Test {

	@:pin('guard')
	public function testReviewPromptNamesVerbatimDiffCommandsForBothExecutors(): Void {
		final prompt: String = WorkflowRoutes.statesOf('.claude/workflows/slice-review.yaml')['read']?.text ?? '';
		utest.Assert.stringContains('`git diff <base>..HEAD -- CLAUDE.md` in Codex', prompt);
		utest.Assert.stringContains('`rtk proxy git diff <base>..HEAD -- CLAUDE.md` in Claude', prompt);
		utest.Assert.stringContains('For verbatim diffs of non-.hx files', prompt);
		utest.Assert.stringContains('`git diff` in Codex and `rtk proxy git diff` in Claude', prompt);
	}

	@:pin('guard')
	public function testVerificationRunsOnItsOwnCodexRow(): Void {
		final route: Null<WorkflowState> = WorkflowRoutes.statesOf('.claude/workflows/slice-pipeline.yaml')['review_route'];
		if (route == null) {
			utest.Assert.fail('missing review_route');
			return;
		}
		final review: WorkflowState = route;
		TempDir.with(dir -> {
			File.saveContent(dir.file('abc123.json'), '{}');
			final result: Result = Command.of(['sh', '-c', WorkflowRoutes.blockOf(review, 'command')])
				.env('STATE_DIR', dir.path)
				.env('R', 'abc123')
				.env('ROUND', '2')
				.env('MODEL', 'opus')
				.env('VERIFY_MODEL', 'codex:test')
				.env('REVIEWER', 'previous-reviewer')
				.env('VERDICT', 'FIXES')
				.run();
			utest.Assert.equals('review_verify_codex', WorkflowRoutes.nextOf(review, result.status ?? -1));
		});
	}

	@:pin('guard')
	public function testReviewCheckpointSurvivesFailedPublicationAndRejectsAnIncompleteReport(): Void {
		final writer: Null<WorkflowState> = WorkflowRoutes.statesOf('.claude/workflows/slice-review.yaml')['write_review'];
		final verify: Null<WorkflowState> = WorkflowRoutes.statesOf('.claude/workflows/slice-pipeline.yaml')['review_verify_codex'];
		if (writer == null || verify == null) {
			utest.Assert.fail('missing review checkpoint states');
			return;
		}
		final publish: String = WorkflowRoutes.blockOf(writer, 'command');
		final read: String = WorkflowRoutes.blockOf(verify, 'command');
		TempDir.with(dir -> {
			final wt: String = dir.file('tree');
			final logs: String = dir.file('tree-logs');
			final report: String = '$logs/review.md';
			Command.of(['git', 'init', '-q', wt]).check();
			final commit: Command = Command.of([
				'git',
				'-c',
				'user.name=Review Test',
				'-c',
				'user.email=review@example.invalid',
				'-c',
				'commit.gpgsign=false',
				'commit',
				'-q',
				'--allow-empty',
				'-m'
			])
				.at(wt);
			Command.of(commit.argv.concat(['reviewed'])).at(wt).check();
			final gitHead: Command = Command.of(['git', 'rev-parse', 'HEAD']).at(wt);
			final tip: String = gitHead.check().out.trim();
			final write: Command = Command.of(['sh', '-c', publish]).at(wt).env('REVIEW_LESSONS', '');
			final check: Command = Command.of(['sh', '-c', read]).at(wt).env('WT', wt).env('FAILED', '').env('ROUND', '3');
			utest.Assert.isTrue(write.env('REVIEW_TIP', tip)
				.env('REVIEW_TEXT', 'session abc123\nFIXES\nFix the fixture.')
				.run()
				.ok);
			final checkpoint: String = File.getContent(report);
			Command.of(commit.argv.concat(['fix'])).at(wt).check();
			final currentTip: String = gitHead.check().out.trim();
			sys.FileSystem.createDirectory('$logs/review-lessons.json');
			final failed: Result = write.env('REVIEW_TIP', currentTip)
				.env('REVIEW_TEXT', 'session def456\nMERGE')
				.env('REVIEW_LESSONS', '{}')
				.run();
			utest.Assert.equals('write_failed', WorkflowRoutes.nextOf(writer, failed.status ?? -1));
			utest.Assert.equals(checkpoint, File.getContent(report));
			utest.Assert.stringContains('$tip..HEAD', check.check().out);
			utest.Assert.stringContains('Review the whole slice', check.env('FAILED', '2').check().out);
			utest.Assert.stringContains('$tip..HEAD', check.env('FAILED', '1').check().out);
			File.saveContent(report, 'session def456\nMERGE\n');
			utest.Assert.stringContains('Review the whole slice', check.check().out);
		});
	}

	@:pin('guard')
	public function testParentRetryReadsTheRefreshedStageRow(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf('.claude/workflows/slice-pipeline.yaml');
		final inputs: Null<WorkflowState> = states['codex_inputs'];
		if (inputs == null) {
			utest.Assert.fail('missing Codex input selection');
			return;
		}
		utest.Assert.equals('codex_refresh', states['codex_blocked']?.transitions['retry']);
		utest.Assert.equals('{{context.executor}}', states['codex_refresh']?.contextSet['executor']);
		utest.Assert.equals('codex_inputs', states['codex_refresh']?.fields['on_success']);
		utest.Assert.equals('codex_run_mode', inputs.fields['on_success']);
		final select: String = WorkflowRoutes.blockOf(inputs, 'command');
		TempDir.with(dir -> {
			final chain: String = '[{"account":"repaired","model":"new","effort":"high"}]';
			File.saveContent(
				dir.file('abc123.json'),
				'{"context":{"codex_stage":"review_verify","codex_account":"removed","codex_model":"codex:stale","codex_chain":"removed",'
				+ '"accounts_review_verify":"repaired","model_review_verify":"codex:new","effort_review_verify":"high",'
				+ '"codex_account_chain_review_verify":"[{\\"account\\":\\"repaired\\",\\"model\\":\\"new\\",\\"effort\\":\\"high\\"}]"'
				+ ',"accounts_review":"other-stage"}}'
			);
			final result: Result = Command.of(['sh', '-c', select])
				.env('STATE_DIR', dir.path)
				.env('WF_SESSION_ID', 'abc123')
				.check();
			utest.Assert.equals('codex:new\nhigh\nrepaired\n$chain', result.out.trim());
		});
	}

}
