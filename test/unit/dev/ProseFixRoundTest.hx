package unit.dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;
import devkit.Command;
import haxe.PosInfos;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** One fix round as `fix_scope` meets it: the list it answered and what changed since the reviewed tip. */
private typedef FixRound = {

	/** The review session's recorded `fixes`. */
	final fixes: String;

	/** The files the round wrote before it amended the slice commit; none leaves the commit as it was. */
	final wrote: Array<String>;

	/** The verdict the review session recorded, FIXES when absent. */
	@:optional
	final verdict: String;

	/** Visits of `blocked` since that verdict, none when absent. */
	@:optional
	final blocked: Int;

	/** Whether the worker's report is older than the filed review. */
	@:optional
	final staleReport: Bool;

	/** Whether main took a code commit and the round rebased the slice onto it. */
	@:optional
	final mainMoved: Bool;

	/** Whether the workflow engine is one without the rule. */
	@:optional
	final noEngine: Bool;

}

/** What the engine's fixture runner gives an exec state. */
private typedef ExecFixture = {
	final cwd: String;
	final env: Map<String, String>;
	final visits: Map<String, String>;
	final context: Map<String, String>;
}

/**
 * A fix round that answers a list of prose items with a prose-only change goes to the land gate check with no new
 * review; every other round is reviewed. Each case runs the state as the workflow engine does, on a scratch repo with
 * a slice worktree.
 */
@:nullSafety(Strict) final class ProseFixRoundTest extends Test {

	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final WORKER: String = '.claude/workflows/slice-worker.yaml';
	private static final LANDS: String = 'look_route';
	private static final REVIEWED: String = 'review';

	private static final DOCS: String =
		'1. [docs] name the flag in README.md\n2. [docs] docs/guide/a.md: say what it skips,\n   with an example';

	private static final REPORT: String = '1. [report] the report names the wrong count';
	private static final WITH_TEST: String = '1. [docs] name the flag in README.md\n2. add a test for the flag';
	private static final CODE: String = 'src/Main.hx';
	private static final README: String = 'README.md';
	private static final GUIDE: String = 'docs/guide/a.md';
	private static final CO_AUTHOR: String = 'Co-Authored-By: Worker <worker@example.invalid>';
	private static final FINISHED: String = 'slice\n\n$CO_AUTHOR';
	private static final SESSION: String = 'abc123';

	@:pin('guard')
	public function testADocsOnlyListWithAProseOnlyFixIsNotReviewedAgain(): Void {
		routes(LANDS, { fixes: DOCS, wrote: [README, GUIDE] });
		routes(LANDS, { fixes: DOCS, wrote: [GUIDE], mainMoved: true });
	}

	@:pin('guard')
	public function testAListWithATestItemIsReviewed(): Void {
		routes(REVIEWED, { fixes: WITH_TEST, wrote: [README] });
	}

	@:pin('guard')
	public function testAFixThatTouchesCodeIsReviewed(): Void {
		routes(REVIEWED, { fixes: DOCS, wrote: [README, CODE] });
		routes(REVIEWED, { fixes: DOCS, wrote: [CODE], mainMoved: true });
		routes(REVIEWED, { fixes: DOCS, wrote: ['CLAUDE.md'] });
	}

	@:pin('guard')
	public function testAReportOnlyListNeedsARewrittenReportAndNoAmendedCommit(): Void {
		routes(LANDS, { fixes: REPORT, wrote: [] });
		routes(REVIEWED, { fixes: REPORT, wrote: [], staleReport: true });
		routes(REVIEWED, { fixes: DOCS, wrote: [] });
	}

	/** A round a parent call opened out of `blocked` and a MERGE verdict have no list to answer. */
	@:pin('guard')
	public function testTheListCountsOnlyForTheRoundItsVerdictOpened(): Void {
		routes(REVIEWED, { fixes: DOCS, wrote: [README], blocked: 1 });
		routes(REVIEWED, { fixes: DOCS, wrote: [README], verdict: 'MERGE' });
	}

	@:pin('guard')
	public function testAnEngineWithoutTheRuleMeansAReview(): Void {
		routes(REVIEWED, { fixes: DOCS, wrote: [README], noEngine: true });
	}

	/**
	 * The owner's `fix` after a skipped review changes no count and no recorded review: the keys the skip wrote are what
	 * sends that prose-only round, and a land's, to a review.
	 */
	@:pin('guard')
	public function testAnOwnerFixAfterTheSkipIsReviewed(): Void {
		withScratch((root, dir) -> {
			final tree: String = sliceIn(dir);
			final context: Map<String, String> = roundOf(dir, tree, { fixes: DOCS, wrote: [README] });
			function round(visits: Map<String, String>): JValue return execState(root, dir, PIPELINE, 'fix_scope', {
				cwd: '$dir/main',
				env: ['STATE_DIR' => dir],
				visits: visits,
				context: context
			});
			final first: JValue = round(['fixes' => '1']);
			utest.Assert.equals(LANDS, JValueTools.stringAt(first, 'target'));
			final kept: Null<JValue> = JValueTools.field(first, 'context_set');
			for (key in ['verdict', 'skipped_review']) context[key] = JValueTools.stringAt(kept, key) ?? '';
			write(tree, GUIDE, 'the owner asked');
			git(tree, ['commit', '-qa', '--amend', '--no-edit']);
			utest.Assert.equals(REVIEWED, JValueTools.stringAt(round(['fixes' => '1', 'owner_look' => '1', 'owner_fix' => '1']), 'target'));
			utest.Assert.equals(REVIEWED, JValueTools.stringAt(round(['fixes' => '2', 'land' => '1']), 'target'));
			context['skipped_review'] = '';
			utest.Assert.equals(LANDS, JValueTools.stringAt(round(['fixes' => '1', 'owner_fix' => '1']), 'target'));
		});
	}

	/** The count `fix_scope` compares is the one the verdict's own state recorded. */
	@:pin('guard')
	public function testTheVerdictRecordsTheRoundsBeforeIt(): Void {
		withScratch((root, dir) -> {
			recordReview(dir, ['verdict' => 'FIXES']);
			final kept: Null<JValue> = JValueTools.field(
				execState(root, dir, PIPELINE, 'review_end', {
					cwd: dir,
					env: ['STATE_DIR' => dir],
					visits: ['fixes' => '1', 'blocked' => '2'],
					context: ['review_session' => SESSION]
				}),
				'context_set'
			);

			utest.Assert.equals('2', JValueTools.stringAt(kept, 'blocked_before'));
		});
	}

	/** A round that changed no file keeps the slice's finished commit; a loose edit or an unfinished commit still needs a message. */
	@:pin('guard')
	public function testAWorkerRoundWithNoChangeKeepsItsCommit(): Void {
		withScratch((root, dir) -> {
			final tree: String = sliceIn(dir);
			final tip: String = headOf(tree);
			function commit(): Null<String> return JValueTools.stringAt(
				execState(root, dir, WORKER, 'commit', {
					cwd: tree,
					env: [],
					visits: [],
					context: []
				}),
				'target'
			);
			utest.Assert.equals('sync_gate', commit());
			utest.Assert.equals(tip, headOf(tree));
			write(tree, README, 'loose');
			utest.Assert.equals('commit_failed', commit());
			for (unfinished in [
				'work in progress',
				'slice\n\nThe last line of this paragraph is text, not a trailer\n$CO_AUTHOR'
			]) {
				git(tree, ['commit', '-qa', '--amend', '-m', unfinished]);
				utest.Assert.equals('commit_failed', commit());
			}
			git(tree, [
				'commit',
				'-q',
				'--amend',
				'-m',
				'slice\n\nCo-Authored-By: Worker\n <worker@example.invalid>'
			]);
			utest.Assert.equals('sync_gate', commit());
		});
	}

	@:pin('guard')
	public function testTheReviewerIsToldBothTags(): Void {
		final prompt: String = WorkflowRoutes.statesOf('.claude/workflows/slice-review.yaml')['verdict']?.text ?? '';
		utest.Assert.stringContains('Start an item with `[docs] ` only when', prompt);
		utest.Assert.stringContains('or with `[report] ` only when', prompt);
	}

	/**
	 * Files the review `round` answers, plays the round in `tree` and gives the pipeline's context keys as the finished
	 * worker leaves them.
	 */
	private static function roundOf(dir: String, tree: String, round: FixRound): Map<String, String> {
		final reviewed: String = headOf(tree);
		File.saveContent('$tree-logs/review.md', round.fixes);
		File.saveContent('$tree-logs/report.md', 'report');
		Command.of(['touch', '-t', '202001010000', '$tree-logs/review.md']).check();
		if (round.staleReport == true) Command.of(['touch', '-t', '201901010000', '$tree-logs/report.md']).check();
		for (file in round.wrote) write(tree, file, 'fixed');
		if (round.wrote.length > 0) {
			git(tree, ['add', '-A']);
			git(tree, ['commit', '-q', '--amend', '--no-edit']);
		}
		if (round.mainMoved == true) {
			write('$dir/main', 'src/Other.hx', 'landed');
			git('$dir/main', ['add', '-A']);
			git('$dir/main', ['commit', '-q', '-m', 'another slice']);
			git(tree, ['rebase', '-q', 'main']);
		}
		recordReview(dir, [
			'verdict' => round.verdict ?? 'FIXES',
			'fixes' => round.fixes,
			'review_tip' => reviewed
		]);
		return ['review_session' => SESSION, 'wt' => tree, 'blocked_before' => ''];
	}

	/** Asserts where `fix_scope` sends `round`. */
	private static function routes(expected: String, round: FixRound, ?pos: PosInfos): Void {
		withScratch((root, dir) -> {
			final tree: String = sliceIn(dir);
			final context: Map<String, String> = roundOf(dir, tree, round);
			final reply: JValue = execState(root, dir, PIPELINE, 'fix_scope', {
				cwd: '$dir/main',
				env: [
					'STATE_DIR' => dir,
					'WF_PLUGIN_ROOT' => round.noEngine == true ? '$dir/no-engine' : root
				],
				visits: ['blocked' => '${round.blocked ?? 0}'],
				context: context
			});
			utest.Assert.equals(expected, JValueTools.stringAt(reply, 'target'), JValueWriter.write(reply), pos);
			final verdict: Null<String> = JValueTools.stringAt(JValueTools.field(reply, 'context_set'), 'verdict');
			utest.Assert.equals(expected == LANDS ? 'FIXES answered in prose, no re-review' : null, verdict, pos);
		}, pos);
	}

	/** Runs one exec state through the engine's own fixture runner and gives its reply. */
	private static function execState(root: String, dir: String, workflow: String, state: String, fixture: ExecFixture): JValue {
		final vars: JValue = JObject([
			JValueTools.entry('visits', object(fixture.visits)),
			JValueTools.entry('context', object(fixture.context))
		]);
		writeJson('$dir/fixture.json', JObject([
			JValueTools.entry('cwd', JString(fixture.cwd)),
			JValueTools.entry('env', object(fixture.env)),
			JValueTools.entry('vars', vars)
		]));
		return JValueParser.parse(
			Command.of([
				'$root/scripts/wf-validate',
				'--exec-state',
				FileSystem.absolutePath(workflow),
				state,
				'--fixture',
				'$dir/fixture.json'
			])
				.check()
				.out
		);
	}

	/** The state file of a review session that ended with `context`. */
	private static function recordReview(dir: String, context: Map<String, String>): Void {
		writeJson('$dir/$SESSION.json', JObject([
			JValueTools.entry('outcome', JString('completed')),
			JValueTools.entry('stack', JArray([object(['current_state' => 'finish'])])),
			JValueTools.entry('context', object(context))
		]));
	}

	private static function object(fields: Map<String, String>): JValue {
		return JObject([ for (key => value in fields) JValueTools.entry(key, JString(value)) ]);
	}

	private static function writeJson(file: String, document: JValue): Void {
		File.saveContent(file, JValueWriter.write(document));
	}

	/** A main checkout and a slice worktree beside it, holding one finished slice commit; gives the worktree. */
	private static function sliceIn(dir: String): String {
		final main: String = '$dir/main';
		final tree: String = '$dir/.wt/anyparse/PROSE';
		Command.of(['git', 'init', '-q', '-b', 'main', main]).check();
		for (file in [CODE, README, GUIDE]) write(main, file, 'base');
		git(main, ['add', '-A']);
		git(main, ['commit', '-q', '-m', 'base']);
		git(main, ['worktree', 'add', '-q', '-b', 'batch/hxqb-PROSE', tree]);
		for (file in [CODE, GUIDE]) write(tree, file, 'slice');
		git(tree, ['commit', '-qa', '-m', FINISHED]);
		FileSystem.createDirectory('$tree-logs');
		return tree;
	}

	private static function write(tree: String, file: String, text: String): Void {
		FileSystem.createDirectory(Path.directory('$tree/$file'));
		File.saveContent('$tree/$file', '$text\n');
	}

	private static function headOf(tree: String): String {
		return Command.of(['git', 'rev-parse', 'HEAD']).at(tree).check().out.trim();
	}

	private static function git(tree: String, args: Array<String>): Void {
		final identity: Array<String> = [
			'git',
			'-c',
			'user.name=Slice Test',
			'-c',
			'user.email=slice@example.invalid',
			'-c',
			'commit.gpgsign=false'
		];
		Command.of(identity.concat(args)).at(tree).check();
	}

	/**
	 * Runs `body` with the workflow engine's root and a scratch directory. A plain suite run outside a workflow names no
	 * engine: the test passes and says on stderr that it skipped, since the runner counts a warning as a failure.
	 */
	private static function withScratch(body: (root: String, dir: String) -> Void, ?pos: PosInfos): Void {
		final root: Null<String> = Sys.getEnv('WF_PLUGIN_ROOT');
		if (root == null || root == '') {
			Sys.stderr()
				.writeString('ProseFixRoundTest.${pos?.methodName ?? 'withScratch'} skipped: WF_PLUGIN_ROOT names no workflow engine\n');
			utest.Assert.pass();
			return;
		}
		final engine: String = root;
		TempDir.with(dir -> body(engine, FileSystem.fullPath(dir.path)));
	}

}
