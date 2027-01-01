package unit.dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import devkit.Command;
import haxe.PosInfos;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/**
 * The review's decisions file exists before any reviewer reads it: the state that routes each review writes the
 * no-ruling line when the file is absent and never touches one the parent wrote, and every review and verify
 * brief says that line, or no file, is not a finding.
 */
@:nullSafety(Strict) final class ReviewDecisionsStubTest extends Test {

	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final NO_RULING: String = 'no parent rulings';
	private static final RULING: String = '## parent call\ndecision: keep it\nwhy: parent\n';

	@:pin('guard')
	public function testTheReviewRouteWritesTheNoRulingLineOnlyWhenTheFileIsAbsent(): Void {
		withRoute((tree, run) -> {
			final decisions: String = '$tree-logs/decisions.md';
			Assert.equals('review_spawn', JValueTools.stringAt(run('1'), 'target'));
			Assert.isTrue(FileSystem.exists(decisions));
			if (FileSystem.exists(decisions)) Assert.equals('$NO_RULING\n', File.getContent(decisions));
			Assert.same([Path.withoutDirectory(decisions)], FileSystem.readDirectory('$tree-logs'));
			File.saveContent(decisions, RULING);
			Assert.equals('review_spawn', JValueTools.stringAt(run('2'), 'target'));
			Assert.equals(RULING, File.getContent(decisions));
		});
	}

	/** A taken name is never opened or written through: neither a link to nothing nor a fifo, which would block a writer. */
	@:pin('guard')
	public function testTheReviewRouteLeavesATakenNameUnopened(): Void {
		withRoute((tree, run) -> {
			final decisions: String = '$tree-logs/decisions.md';
			final target: String = '$tree-ruling.md';
			Command.of(['ln', '-s', target, decisions]).check();
			Assert.equals('review_spawn', JValueTools.stringAt(run('1'), 'target'));
			Assert.isFalse(FileSystem.exists(target));
			FileSystem.deleteFile(decisions);
			Command.of(['mkfifo', decisions]).check();
			// a route that waits on the fifo is ended by the state's own timeout, which leads elsewhere
			Assert.equals('review_spawn', JValueTools.stringAt(run('1'), 'target'));
		});
	}

	@:pin('guard')
	public function testAFileTheRouteCannotCreateStopsTheStageAndARetryCreatesIt(): Void {
		withRoute((tree, run) -> {
			final logs: String = '$tree-logs';
			final decisions: String = '$logs/decisions.md';
			// a stand-in for the program that makes the private file refuses every user, root included
			final shims: String = '$tree-shims';
			FileSystem.createDirectory(shims);
			File.saveContent('$shims/mktemp', '#!/bin/sh\necho "mktemp: refused" >&2\nexit 1\n');
			Command.of(['chmod', '+x', '$shims/mktemp']).check();
			final refused: JValue = run('1', shims);
			Assert.equals('codex_setup_failed', JValueTools.stringAt(refused, 'target'));
			Assert.stringContains('decisions.md was not created: mktemp: refused', WorkflowExec.printed(refused, 'stderr'));
			Assert.equals('review_spawn', JValueTools.stringAt(run('1'), 'target'));
			Assert.same([Path.withoutDirectory(decisions)], FileSystem.readDirectory(logs));
			if (FileSystem.exists(decisions)) Assert.equals('$NO_RULING\n', File.getContent(decisions));
		});
	}

	@:pin('guard')
	public function testEveryReviewAndVerifyBriefSaysTheNoRulingLineIsNotAFinding(): Void {
		WorkflowStates.with(PIPELINE, states -> for (name in ['review_codex', 'review_verify_codex', 'review_spawn', 'review_warm'])
			Assert.stringContains('`$NO_RULING` there, or no file, is not a finding', states[name]?.text ?? ''));
	}

	/**
	 * Gives `body` a scratch tree and a run of review_route there: the n-th
	 * visit of the review, with the stand-ins of `bin` before every other
	 * program. The engine runs the state with the `env:` it declares, so a dropped or misbound variable reaches the command empty.
	 */
	private static function withRoute(body: (tree: String, run: (round: String, ?bin: String) -> JValue) -> Void, ?pos: PosInfos): Void {
		WorkflowExec.withEngine(
			root -> TempDir.with(dir -> {
				final tree: String = '${FileSystem.fullPath(dir.path)}/tree';
				FileSystem.createDirectory(tree);
				FileSystem.createDirectory('$tree-logs');
				body(
					tree,
					(round, ?bin) -> WorkflowExec.run(root, PIPELINE, 'review_route', {
						cwd: tree,
						env: [],
						visits: ['review' => round],
						context: [
							'wt' => tree,
							'model_review' => 'opus',
							'model_review_verify' => 'opus',
							'reviewer_agent' => '',
							'verdict' => ''
						],
						bin: bin
					})
				);
			}),
			pos
		);
	}

}
