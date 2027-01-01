package unit.dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;
import dev.CloudResult;
import dev.Dev;
import dev.GateReuse;
import dev.ProseRound;
import devkit.Command;
import haxe.PosInfos;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import unit.dev.CloudResultFixture.CloudRun;

/** A fix round of a cloud run: the list of its review and the files the round wrote before it amended the commit. */
private typedef AnsweredList = { final fixes: String; final wrote: Array<String>; }

/**
 * A FIXES list a cloud run answered in prose: the pipeline's own state lets the round pass, `dev cloud-result` takes its word, and
 * the pipeline of the machine that lands takes the result.
 */
@:nullSafety(Strict) final class ProseRoundTest extends Test {

	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final SESSION: String = 'abc123';
	private static final DOCS: String = '1. [docs] name the flag in README.md\n2. [report] the report names the wrong count';
	private static final PASSED: String = 'FIXES answered in prose, no re-review';
	private static final REVIEWED: String = 'a1';
	private static final GATED: String = 'b2';
	private static final JUDGE_PASSES: String = 'echo \'{"target":"look_route"}\'';
	private static final JUDGE_REVIEWS: String = 'echo \'{"target":"review"}\'';

	/** Takes a list once, as the engine's judge does. */
	private static final JUDGE_ONCE: String =
		'[ ! -f tree.log/fix_scope.seen ] || { $JUDGE_REVIEWS; exit; }; touch tree.log/fix_scope.seen; $JUDGE_PASSES';

	@:pin('guard')
	public function testARoundThePipelineLetPassAsProseIsReadyAndTaken(): Void {
		withRound({ fixes: DOCS, wrote: ['README.md'] }, (run, target) -> {
			Assert.equals('look_route', target);
			Assert.equals('RESULT: READY\n', given(run));
			run.taken(taken -> {
				Assert.isTrue(taken.ok, taken.out + taken.err);
				Assert.equals('-\n-\n-\n$PASSED\n', taken.out);
			});
		});
	}

	/** What sends the round to a review is what the result says, so the next reader need not find it out. */
	@:pin('guard')
	public function testARoundTheJudgeSendsToAReviewIsStoppedWithItsReason(): Void {
		stoppedFor(
			{ fixes: '1. [docs] name the flag in README.md\n2. test the flag', wrote: ['README.md'] },
			_ -> 'an item of the FIXES list asks for more than prose'
		);
		stoppedFor({ fixes: DOCS, wrote: ['README.md', 'a.hx'] }, run -> 'more than prose changed since ${run.tip}, in README.md, a.hx');
		stoppedFor({ fixes: DOCS, wrote: [] }, run -> 'nothing changed since ${run.tip}');
	}

	@:pin('guard')
	public function testACommitMadeAfterTheRoundPassedIsStopped(): Void {
		withRound({ fixes: DOCS, wrote: ['README.md'] }, (run, _) -> {
			CloudResultFixture.record('${GateReuse.logsOf(run.tree)}/${GateReuse.FILE}', run.base, run.base, true, null);
			final said: String = given(run) ?? '';
			Assert.stringContains('the prose round was let through at ', said);
			Assert.stringContains(', the gate judged ${run.base}', said);
			run.taken(taken -> Assert.isFalse(taken.ok));
		});
	}

	/** Each run of the command asks the judge anew, which takes a list once. */
	@:pin('guard')
	public function testAStopOverSuchARoundIsAskedForAgainAndThenHonoured(): Void {
		withRound({ fixes: DOCS, wrote: ['README.md'] }, (run, _) -> {
			Assert.stringContains('the normal end', CliFixture.captureStderr(() -> Assert.isNull(given(run, ['--stopped', 'owner look']))));
			Assert.equals('RESULT: STOPPED it breaks a rule\n', given(run, ['--stopped', 'it breaks a rule']));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-PROSE-ROUND-UNREAD')
	public function testAPassedRoundStandsForAMerge(): Void {
		withStandIn(JUDGE_PASSES, run -> Assert.equals('RESULT: READY\n', given(run)));
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-KEEPS-THE-PROSE-ROUND')
	public function testTheRecordGoesOutWithTheResult(): Void {
		withStandIn(JUDGE_PASSES, run -> {
			Assert.notNull(given(run));
			Assert.contains(ProseRound.FILE, run.names());
		});
	}

	@:pin('control')
	@:killer('M-PROSE-ROUND-JUDGE-UNHEARD')
	public function testARoundTheJudgeDoesNotLetPassAgainIsRefused(): Void {
		judges(JUDGE_REVIEWS, 'asked again, the workflow engine finds more than prose');
	}

	@:pin('control')
	@:killer('M-PROSE-ROUND-JUDGE-DEAD')
	public function testAJudgeThatFailsIsNamed(): Void {
		judges('echo "fail no such state" >&2; exit 1', 'does not judge the prose round: fail no such state');
	}

	@:pin('control')
	@:killer('M-PROSE-ROUND-LIST-SEEN')
	public function testTheJudgeIsAskedTheSameListTwice(): Void {
		withRecord(JUDGE_ONCE, [], dir -> for (_ in 0...2) Assert.isNull(ProseRound.refusal(dir, REVIEWED, GATED)));
	}

	@:pin('control')
	@:killer('M-PROSE-ROUND-NO-ENGINE')
	public function testWithoutTheEngineThatJudgedItNoRoundPasses(): Void {
		refuses(['engine' => '/nowhere'], 'the workflow engine that judged the prose round is not at "/nowhere" any more');
	}

	@:pin('control')
	@:killer('M-PROSE-ROUND-NO-RECORD')
	public function testARoundWithoutARecordIsRefused(): Void {
		TempDir.with(dir -> Assert.stringContains('there is no ${ProseRound.FILE}', ProseRound.refusal(dir.path, REVIEWED, GATED) ?? ''));
	}

	@:pin('control')
	@:killer('M-PROSE-ROUND-REFUSED')
	public function testTheReasonOfThePipelineIsTold(): Void {
		refuses(['refused' => 'more than prose changed'], 'more than prose changed');
	}

	@:pin('control')
	@:killer('M-PROSE-ROUND-OTHER-REVIEW')
	public function testARoundThatAnsweredAnotherReviewIsRefused(): Void {
		refuses(['fix_reviewed_sha' => 'c3'], 'the prose round let through answers the review of c3, not of $REVIEWED');
	}

	@:pin('control')
	@:killer('M-PROSE-ROUND-OTHER-TIP')
	public function testARoundOfAnotherCommitThanTheGatedOneIsRefused(): Void {
		refuses(['reviewed_sha' => 'c3'], 'the prose round was let through at c3, the gate judged $GATED');
	}

	@:pin('control')
	@:killer('M-PROSE-ROUND-MUTE-RECORD')
	public function testARecordThatDoesNotSayItPassedIsRefused(): Void {
		TempDir.with(dir -> for (text in ['{"vars":{"context":{}}}', 'no document']) {
			File.saveContent(dir.file(ProseRound.FILE), text);
			Assert.equals('${ProseRound.FILE} does not say that the round passed', ProseRound.refusal(dir.path, REVIEWED, GATED));
		});
	}

	/** Runs the command for the slice of `run` and gives the account it pushed. */
	private static function given(run: CloudRun, ?more: Array<String>): Null<String> {
		final argv: Array<String> = ['cloud-result', CloudResultFixture.ID, '--repo', run.tree, '--wt', run.tree];
		Assert.notNull(CliFixture.captureStdout(() -> Dev.run(argv.concat(more ?? []))));
		return run.pushed(CloudResult.RUN);
	}

	/**
	 * Gives `body` a slice whose FIXES list `round` answered and whose new commit passed its gate, with the state `fix_scope` led to. Main
	 * stands in a checkout of its own, as the pipeline's project does.
	 */
	private static function withRound(round: AnsweredList, body: (run: CloudRun, target: Null<String>) -> Void, ?pos: PosInfos): Void {
		WorkflowExec.withEngine(
			root -> CloudResultFixture.with(run -> {
				final logs: String = '${run.tree}-logs';
				final main: String = '${run.tree}-main';
				CloudResultFixture.tell(run.tree, ['worktree', 'add', '-q', main, 'main']);
				Assert.stringContains('verdict FIXES', CloudResultFixture.review(run.tree, run.tip, 'FIXES'));
				Command.of(['touch', '-t', '202001010000', '$logs/${CloudResult.REVIEW}']).check();
				for (file in round.wrote) File.saveContent('${run.tree}/$file', 'fixed\n');
				// an amend that changes nothing still makes another commit once the second has passed
				if (round.wrote.length > 0) for (words in [['add', '-A'], ['commit', '-q', '--amend', '--no-edit']])
					CloudResultFixture.tell(run.tree, words);
				final tip: String = CloudResultFixture.git(run.tree, ['rev-parse', 'HEAD']);
				CloudResultFixture.record('${GateReuse.logsOf(run.tree)}/${GateReuse.FILE}', run.base, tip, true, null);
				WorkflowExec.finished(logs, SESSION, ['verdict' => 'FIXES', 'fixes' => round.fixes, 'review_tip' => run.tip]);
				final reply: JValue = WorkflowExec.run(root, PIPELINE, 'fix_scope', {
					cwd: main,
					env: ['STATE_DIR' => logs],
					visits: [],
					context: ['review_session' => SESSION, 'wt' => run.tree]
				});
				body(run, JValueTools.stringAt(reply, 'target'));
			}),
			pos
		);
	}

	/** Asserts that a passed round whose record holds `changed` instead is refused for `why`. */
	private static function refuses(changed: Map<String, String>, why: String): Void {
		withRecord(JUDGE_PASSES, changed, dir -> Assert.equals(why, ProseRound.refusal(dir, REVIEWED, GATED)));
	}

	/** Asserts that a passed round is refused for `why` by the judge `judge`. */
	private static function judges(judge: String, why: String): Void {
		withRecord(judge, [], dir -> Assert.stringContains(why, ProseRound.refusal(dir, REVIEWED, GATED) ?? ''));
	}

	/** Gives `body` a directory with the record of a passed round, `changed` standing in it, whose engine is the shell text `judge`. */
	private static function withRecord(judge: String, changed: Map<String, String>, body: (dir: String) -> Void): Void {
		TempDir.with(scratch -> {
			final context: Map<String, String> = recordIn(scratch.path, judge, REVIEWED, GATED);
			for (key => value in changed) context[key] = value;
			save(scratch.path, context);
			body(scratch.path);
		});
	}

	/** Gives `body` a slice with a green gate and a FIXES review, and the record of its passed round by the judge `judge`. */
	private static function withStandIn(judge: String, body: (run: CloudRun) -> Void): Void {
		CloudResultFixture.with(run -> {
			Assert.stringContains('verdict FIXES', CloudResultFixture.review(run.tree, run.tip, 'FIXES'));
			final dir: String = '${run.tree}${ProseRound.LOGS_SUFFIX}';
			FileSystem.createDirectory(dir);
			save(dir, recordIn(dir, judge, run.tip, run.tip));
			body(run);
		});
	}

	/** Puts an engine whose judge is the shell text `judge`, run beside its mark of a list, into `dir`; gives the context of its record. */
	private static function recordIn(dir: String, judge: String, reviewed: String, tip: String): Map<String, String> {
		final script: String = '$dir/engine/scripts/wf-validate';
		FileSystem.createDirectory('$dir/engine/scripts');
		File.saveContent(script, '#!/bin/sh\ncd "$dir" || exit 1\n$judge\n');
		Command.of(['chmod', '+x', script]).check();
		FileSystem.createDirectory('$dir/tree.log');
		return [
			'wt' => '$dir/tree',
			'engine' => '$dir/engine',
			'fix_reviewed_sha' => reviewed,
			'reviewed_sha' => tip,
			'refused' => ''
		];
	}

	private static function save(dir: String, context: Map<String, String>): Void {
		final vars: JValue = JObject([JValueTools.entry('context', WorkflowExec.object(context))]);
		File.saveContent('$dir/${ProseRound.FILE}', JValueWriter.write(JObject([JValueTools.entry('vars', vars)])));
	}

	/** Asserts that `round` is sent to a review and that its result is a stop for `why`, which the machine that lands does not take. */
	private static function stoppedFor(round: AnsweredList, why: (run: CloudRun) -> String): Void {
		withRound(round, (run, target) -> {
			Assert.equals('review', target);
			Assert.stringContains('RESULT: STOPPED the gate is green, the review says FIXES: ${why(run)}', given(run) ?? '');
			run.taken(taken -> Assert.isFalse(taken.ok));
		});
	}

}
