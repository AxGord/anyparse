package unit.dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;
import devkit.Command;
import sys.io.File;
import unit.dev.WorkflowStates.WorkflowState;

using StringTools;

/** A verification round uses its own model row even when a previous Claude reviewer is warm. */
@:nullSafety(Strict) final class CodexVerifyRouteTest extends Test {

	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final REVIEW: String = '.claude/workflows/slice-review.yaml';

	@:pin('guard')
	public function testReviewPromptNamesVerbatimDiffCommandsForBothExecutors(): Void {
		WorkflowStates.with(REVIEW, states -> {
			final prompt: String = states['read']?.text ?? '';
			utest.Assert.stringContains('`git diff {{context.review_base}}...{{context.review_tip}} -- CLAUDE.md` in Codex', prompt);
			utest.Assert.stringContains(
				'`rtk proxy git diff {{context.review_base}}...{{context.review_tip}} -- CLAUDE.md` in Claude', prompt
			);
			utest.Assert.stringContains('For verbatim diffs of non-.hx files', prompt);
			utest.Assert.stringContains('`git diff` in Codex and `rtk proxy git diff` in Claude', prompt);
		});
	}

	@:pin('guard')
	public function testVerificationRunsOnItsOwnCodexRow(): Void {
		WorkflowExec.withEngine(root -> {
			final routed: JValue = WorkflowExec.run(root, PIPELINE, 'review_route', {
				cwd: Sys.getCwd(),
				env: [],
				visits: ['review' => '2'],
				context: [
					'wt' => '',
					'model_review' => 'opus',
					'model_review_verify' => 'codex:test',
					'reviewer_agent' => 'previous-reviewer',
					'verdict' => 'FIXES'
				]
			});
			utest.Assert.equals('review_verify_codex', JValueTools.stringAt(routed, 'target'));
		});
	}

	@:pin('guard')
	public function testReviewCheckpointSurvivesFailedPublicationAndRejectsAnIncompleteReport(): Void {
		WorkflowExec.withEngine(root -> TempDir.with(dir -> {
			final wt: String = dir.file('tree');
			final logs: String = dir.file('tree-logs');
			final report: String = '$logs/review.md';
			Command.of(['git', 'init', '-q', wt]).check();
			function commit(message: String): String {
				Command.of([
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
					'-m',
					message
				])
					.at(wt)
					.check();
				return Command.of(['git', 'rev-parse', 'HEAD']).at(wt).check().out.trim();
			}
			function published(tip: String, text: String, lessons: String): Null<String> {
				return JValueTools.stringAt(
					WorkflowExec.run(root, REVIEW, 'write_review', {
						cwd: wt,
						env: [],
						visits: [],
						context: [
							'review_tip' => tip,
							'review_text' => text,
							'review_lessons' => lessons,
							'verdict' => ''
						]
					}),
					'target'
				);
			}
			function asked(failedVisit: String): String {
				return WorkflowExec.printed(WorkflowExec.run(root, PIPELINE, 'review_verify_codex', {
					cwd: wt,
					env: [],
					visits: ['review' => '3'],
					context: ['wt' => wt, 'failed_review_visit' => failedVisit]
				}));
			}
			final tip: String = commit('reviewed');
			utest.Assert.equals('finish', published(tip, 'session abc123\nFIXES\nFix the fixture.', ''));
			final checkpoint: String = File.getContent(report);
			final currentTip: String = commit('fix');
			sys.FileSystem.createDirectory('$logs/review-lessons.json');
			utest.Assert.equals('write_failed', published(currentTip, 'session def456\nMERGE', '{}'));
			utest.Assert.equals(checkpoint, File.getContent(report));
			utest.Assert.stringContains('$tip..HEAD', asked(''));
			utest.Assert.stringContains('Review the whole slice', asked('2'));
			utest.Assert.stringContains('$tip..HEAD', asked('1'));
			File.saveContent(report, 'session def456\nMERGE\n');
			utest.Assert.stringContains('Review the whole slice', asked(''));
		}));
	}

	@:pin('guard')
	public function testParentRetryReadsTheRefreshedStageRow(): Void {
		WorkflowExec.withEngine(root -> {
			final states: Map<String, WorkflowState> = WorkflowStates.of(root, PIPELINE);
			utest.Assert.equals('codex_refresh', states['codex_blocked']?.transitions['retry']);
			utest.Assert.equals('{{context.executor}}', states['codex_refresh']?.contextSet['executor']);
			utest.Assert.equals('codex_inputs', states['codex_refresh']?.fields['on_success']);
			TempDir.with(dir -> {
				final chain: String = '[{"account":"repaired","model":"new","effort":"high"}]';
				// the engine's fixture runner gives every state the session id `fixture`
				File.saveContent(dir.file('fixture.json'), JValueWriter.write(JObject([
					JValueTools.entry('context', WorkflowExec.object([
						'codex_stage' => 'review_verify',
						'codex_account' => 'removed',
						'codex_model' => 'codex:stale',
						'codex_chain' => 'removed',
						'accounts_review_verify' => 'repaired',
						'model_review_verify' => 'codex:new',
						'effort_review_verify' => 'high',
						'codex_account_chain_review_verify' => chain,
						'accounts_review' => 'other-stage'
					]))
				])));
				final inputs: JValue = WorkflowExec.run(root, PIPELINE, 'codex_inputs', {
					cwd: dir.path,
					env: ['STATE_DIR' => sys.FileSystem.fullPath(dir.path)],
					visits: [],
					context: []
				});
				utest.Assert.equals('codex:new\nhigh\nrepaired\n$chain', WorkflowExec.printed(inputs).trim());
				utest.Assert.equals('codex_run_mode', JValueTools.stringAt(inputs, 'target'));
			});
		});
	}

}
