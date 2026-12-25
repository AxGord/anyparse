package unit.dev;

import anyparse.grammar.json.JEntry;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Result;
import sys.FileSystem;
import sys.io.File;
import unit.dev.WorkflowRoutes.WorkflowState;

using StringTools;

/**
 * Every review brief names one exact range as the slice: the base and tip the review session's first state measured, so a
 * commit main brought into a kept branch is never cited as a hunk of the slice.
 */
@:nullSafety(Strict) final class ReviewScopeTest extends Test {

	private static inline final SESSION: String = 'abc123';
	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final REVIEW: String = '.claude/workflows/slice-review.yaml';

	/** A branch that merged main: its range holds the slice's own file and nothing main landed, before or after the merge. */
	@:pin('guard')
	public function testTheRangeOfABranchThatMergedMainLeavesOutWhatMainBrought(): Void {
		final collect: Null<WorkflowState> = WorkflowRoutes.statesOf(REVIEW)['collect'];
		if (collect == null) {
			utest.Assert.fail('slice-review has no collect state');
			return;
		}
		utest.Assert.equals('{{stdout_lines.0}}', collect.contextSet['review_tip']);
		utest.Assert.equals('{{stdout_lines.1}}', collect.contextSet['review_base']);
		final command: String = WorkflowRoutes.blockOf(collect, 'command');
		TempDir.with(dir -> {
			final tree: String = dir.file('.wt/anyparse/SCOPE');
			FileSystem.createDirectory('$tree-logs/slice-gate');
			FileSystem.createDirectory(tree);
			cmd('git init -q -b main').at(tree).check();
			land(tree, 'README.md', 'base');
			cmd('git checkout -q -b batch/hxqb-SCOPE').at(tree).check();
			land(tree, 'slice.txt', 'slice');
			cmd('git checkout -q main').at(tree).check();
			land(tree, 'CLAUDE.md', 'a rule main landed');
			final merged: String = revision(tree, 'main');
			cmd('git checkout -q batch/hxqb-SCOPE').at(tree).check();
			cmd('git -c user.name=t -c user.email=t@t merge -q --no-edit main').at(tree).check();
			cmd('git checkout -q main').at(tree).check();
			land(tree, 'later.txt', 'main went on');
			cmd('git checkout -q batch/hxqb-SCOPE').at(tree).check();
			final printed: Array<String> = Command.of(['sh', '-c', command])
				.at(tree)
				.env('WF_PROJECT_ROOT', FileSystem.absolutePath('.'))
				.check()
				.lines();
			utest.Assert.same([revision(tree, 'HEAD'), merged], printed.slice(0, 2));
			final range: String = '${printed[1]}...${printed[0]}';
			utest.Assert.same(['slice.txt'], cmd('git diff --name-only $range').at(tree).check().lines());
		});
	}

	@:pin('guard')
	public function testTheRangeStatePrintsTheReviewSessionsBaseAndTip(): Void {
		final base: String = ''.rpad('a', 40);
		final tip: String = ''.rpad('b', 40);
		withRange((range, run) -> {
			final named: Result = run(session(['review_base' => base, 'review_tip' => tip]));
			utest.Assert.equals('review_route', WorkflowRoutes.nextOf(range, named.status ?? -1));
			utest.Assert.stringContains('The slice is exactly `git diff $base...$tip`', named.out);
			utest.Assert.equals('{{stdout_lines.0}}', range.contextSet['review_scope']);
			utest.Assert.equals(1, named.lines().length);
		});
	}

	/** A session that recorded only one end of the range stops the stage; an ended or missing one is replaced by a new one. */
	@:pin('guard')
	public function testAReviewSessionWithNoRangeNeverReachesABrief(): Void {
		withRange((range, run) -> {
			final baseless: Result = run(session(['review_tip' => ''.rpad('b', 40)]));
			utest.Assert.equals('codex_setup_failed', WorkflowRoutes.nextOf(range, baseless.status ?? -1));
			utest.Assert.stringContains('recorded no base and tip', baseless.err);
			final ended: Result = run(JObject([JValueTools.entry('outcome', JString('completed'))]));
			utest.Assert.equals('review', WorkflowRoutes.nextOf(range, ended.status ?? -1));
			final missing: Result = run(null);
			utest.Assert.equals('review', WorkflowRoutes.nextOf(range, missing.status ?? -1));
			utest.Assert.stringContains('has already ended', missing.err);
		});
	}

	@:pin('guard')
	public function testEveryReviewBriefNamesTheRange(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
		utest.Assert.equals('review_range', states['review']?.transitions['started']);
		for (name in ['review_codex', 'review_verify_codex', 'review_spawn', 'review_warm'])
			utest.Assert.stringContains('{{context.review_scope}}', states[name]?.text ?? '', name);
		for (name in ['review_verify_codex', 'review_warm'])
			utest.Assert.stringContains('a hunk they brought is not the slice\'s', states[name]?.text ?? '', name);
		final read: String = WorkflowRoutes.statesOf(REVIEW)['read']?.text ?? '';
		utest.Assert.stringContains('The slice is exactly `git diff {{context.review_base}}...{{context.review_tip}}`', read);
	}

	/** Runs review_range's command against the state file `run` is given, or none for null. */
	private static function withRange(body: (range: WorkflowState, run: Null<JValue> -> Result) -> Void): Void {
		final found: Null<WorkflowState> = WorkflowRoutes.statesOf(PIPELINE)['review_range'];
		if (found == null) {
			utest.Assert.fail('slice-pipeline has no review_range state');
			return;
		}
		final range: WorkflowState = found;
		final command: String = WorkflowRoutes.blockOf(range, 'command');
		TempDir.with(dir -> body(range, record -> {
			final file: String = dir.file('$SESSION.json');
			if (record != null)
				File.saveContent(file, JValueWriter.write(record));
			else if (FileSystem.exists(file))
				FileSystem.deleteFile(file);
			return Command.of(['sh', '-c', command])
				.env('STATE_DIR', FileSystem.fullPath(dir.path))
				.env('R', SESSION)
				.run();
		}));
	}

	/** The state file of a running review session that holds `context`. */
	private static function session(context: Map<String, String>): JValue {
		final entries: Array<JEntry> = [ for (key => value in context) JValueTools.entry(key, JString(value)) ];
		return JObject([JValueTools.entry('context', JObject(entries))]);
	}

	/** Writes `file` in `tree` and commits it on the branch checked out there. */
	private static function land(tree: String, file: String, text: String): Void {
		File.saveContent('$tree/$file', '$text\n');
		LiveGitTree.commit(tree, file);
	}

	private static function revision(tree: String, name: String): String {
		return cmd('git rev-parse $name').at(tree).check().out.trim();
	}

}
