package unit.dev;

import dev.CloudResult;
import dev.CloudRound;
import dev.Dev;
import dev.GateReuse;
import dev.LandCloud;
import dev.ProseRound;
import devkit.Command;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import unit.dev.CloudResultFixture.CloudRun;

using StringTools;

/** `dev cloud-result`: line 1 of a cloud run's account follows from what the gate and the review left, and the branch holds it. */
@:nullSafety(Strict) final class CloudResultTest extends Test {

	private static final READY: String = 'RESULT: READY\n';
	private static final PLAIN: String = 'Co-Authored-By: Claude <noreply@anthropic.com>';

	/** The two runs that called the normal end a stop had a green gate and a MERGE of the gated commit. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-CLONE-INDEX')
	public function testAGreenGateAndAMergeOfItsCommitAreReady(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			ends(run, 0);
			Assert.equals(READY, run.pushed(CloudResult.RUN));
			Assert.same([
				GateReuse.FILE,
				'printed-table.txt',
				'report.md',
				CloudResult.REVIEW,
				CloudResult.RUN,
				LandCloud.PATCH
			], run.names());
			Assert.equals('', CloudResultFixture.git(run.tree, ['status', '--porcelain']));
			final taken: Result = run.taken();
			Assert.isTrue(taken.ok, taken.out + taken.err);
		});
	}

	/** One of those runs was landed on the main of its own clone, so no commit of it was ahead of that main. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-LANDED-THERE')
	public function testASliceThatStandsOnTheMainOfItsCloneIsReady(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			CloudResultFixture.tell(run.tree, ['branch', '-f', 'main', 'HEAD']);
			ends(run, 0);
			Assert.equals(READY, run.pushed(CloudResult.RUN));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-LOSES-THE-ACCOUNT')
	public function testTheAccountStandsBelowTheFirstLine(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			final notes: String = '${run.tree}-logs/notes.md';
			File.saveContent(notes, 'review-rounds: 2\n\n| state | result |\n');
			ends(run, 0, ['--notes', notes]);
			Assert.equals('${READY}review-rounds: 2\n\n| state | result |\n', run.pushed(CloudResult.RUN));
			Assert.equals('2\n-\n-\nMERGE\n', run.taken().out);
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-RED-GATE')
	public function testARedGateIsStopped(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			recorded(run, run.tip, false);
			stops(run, 'the gate is red');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-FIXES')
	public function testAnotherVerdictThanAMergeIsStopped(): Void {
		for (verdict => why in [
			'REJECT' => '',
			'FIXES' => ': the pipeline let no fix round of it pass as prose, there is no ${ProseRound.FILE}'
		]) CloudResultFixture.with(run -> {
			reviewed(run, run.tip, verdict);
			stops(run, 'the gate is green, the review says $verdict$why');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-OTHER-TIP')
	public function testAMergeOfAnotherCommitIsStopped(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			recorded(run, run.base);
			stops(run, 'the gate judged ${run.base}, the review is of ${run.tip}');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-NO-TIP')
	public function testARecordWithoutATipIsStopped(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			recorded(run, null);
			stops(run, '${GateReuse.FILE} names no tip');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-LOST-FILES')
	public function testAMissingReviewOrReportIsStoppedByName(): Void {
		for (name in [CloudResult.REVIEW, 'report.md', 'slice-gate/printed-table.txt']) CloudResultFixture.with(run -> {
			merged(run);
			FileSystem.deleteFile('${run.tree}-logs/$name');
			stops(run, 'the gate is green, but there is no ${Path.withoutDirectory(name)}');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-LOST-SNAPSHOT')
	public function testASnapshotTheRecordNamesIsNeeded(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			recorded(run, run.tip, true, '/elsewhere/${GateReuse.SWEEP}');
			stops(run, 'the gate is green, but there is no ${GateReuse.SWEEP}');
		});
	}

	/** The last commit of such a worktree is main's own. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-SENDS-THE-BASE')
	public function testARunWithoutACommitIsStoppedAndSendsNoPatch(): Void {
		CloudResultFixture.with(run -> {
			mainMoved(run);
			CloudResultFixture.tell(run.tree, ['reset', '-q', '--hard', 'main']);
			FileSystem.deleteFile('${run.tree}${GateReuse.LOGS_SUFFIX}/${GateReuse.FILE}');
			stops(run, 'no gate of this slice ended, there is no ${GateReuse.FILE}');
			Assert.isNull(run.pushed(LandCloud.PATCH));
		});
	}

	/** Without a gate's record the slice is what stands ahead of main. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-LOSES-THE-UNGATED')
	public function testAStoppedRunSendsThePatchOfAnUngatedCommit(): Void {
		CloudResultFixture.with(run -> {
			FileSystem.deleteFile('${run.tree}${GateReuse.LOGS_SUFFIX}/${GateReuse.FILE}');
			stops(run, 'the build is red', ['--stopped', 'the build is red']);
			Assert.stringContains('var gated', run.pushed(LandCloud.PATCH) ?? '');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-TWO-LINE-REASON')
	public function testARunWithoutAWorktreeSendsItsAccountAlone(): Void {
		for (tree in [[], ['--wt', '/nowhere/C-1']]) CloudResultFixture.with(run -> {
			final argv: Array<String> = [
				'cloud-result',
				CloudResultFixture.ID,
				'--repo',
				run.tree,
				'--stopped',
				'the engine\nis stale'
			];
			Assert.equals(0, said(argv.concat(tree)).status);
			Assert.equals('RESULT: STOPPED the engine is stale\n', run.pushed(CloudResult.RUN));
			Assert.same([CloudResult.RUN], run.names());
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-FOUND-REASON-WINS')
	public function testTheReasonOfTheSessionStandsBeforeTheOneOfTheFiles(): Void {
		CloudResultFixture.with(run -> {
			recorded(run, run.tip, false);
			stops(run, 'the base is red too', ['--stopped', 'the base is red too'], ['the files say: the gate is red']);
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-STOPS-AT-ONCE')
	public function testAStopOverAProvenResultIsAskedForAgain(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			asksAgain(run, ['--stopped', 'owner look']);
			ends(run, 0);
			Assert.equals(READY, run.pushed(CloudResult.RUN));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-NEVER-STOPS')
	public function testARepeatedStopOverAProvenResultIsHonoured(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			final stop: Array<String> = ['--stopped', 'it breaks a rule'];
			asksAgain(run, stop);
			stops(run, 'it breaks a rule', stop);
		});
	}

	/** A fix round makes another commit, whose stop was never answered. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-STOP-OF-ANOTHER-COMMIT')
	public function testAStopAskedForAnEarlierCommitIsNoRepeat(): Void {
		CloudResultFixture.with(run -> {
			final stop: Array<String> = ['--stopped', 'owner look'];
			merged(run);
			asksAgain(run, stop);
			final next: String = amended(run, PLAIN);
			reviewed(run, next, 'MERGE');
			recorded(run, next);
			asksAgain(run, stop);
		});
	}

	/** The machine that lands adds them to this run's counts; only the slice's logs still hold them here. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-LOSES-THE-COUNTS')
	public function testTheResultOfAFixRoundSaysWhatTheEarlierRunsCost(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			FileSystem.createDirectory('${run.tree}-logs/cloud');
			File.saveContent('${run.tree}-logs/${CloudRound.KEPT_COUNTS}', 'review-rounds: 2\n');
			ends(run, 0);
			Assert.equals('review-rounds: 2\n', run.pushed(CloudRound.COUNTS));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-BLANK-REASON')
	public function testAStopNeedsAReason(): Void {
		CloudResultFixture.with(run -> {
			Assert.stringContains('--stopped needs the reason', CliFixture.captureStderr(ends.bind(run, 2, ['--stopped', ' '])));
			Assert.isNull(run.pushed(CloudResult.RUN));
		});
	}

	/** The branch is pushed once: a second result does not take the place of the first, and the answer says how to go on. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-FORCES')
	public function testARefusedPushIsToldWithItsCommandAndTheAccount(): Void {
		CloudResultFixture.with(run -> {
			stops(run, 'one', ['--stopped', 'one']);
			ends(run, 1, ['--stopped', 'two'], ['rejected', ':refs/heads/cloud/C-1-result', 'run.md:\nRESULT: STOPPED two\n']);
			Assert.equals('RESULT: STOPPED one\n', run.pushed(CloudResult.RUN));
		});
	}

	/** The session may push no model's name, and a patch it leaves out is lost with its machine. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-NAMES-A-MODEL')
	public function testTheReturnedPatchNamesNoModel(): Void {
		CloudResultFixture.with(run -> {
			final tip: String = amended(run, 'Co-Authored-By: Claude Model 9.9 <noreply@anthropic.com>');
			reviewed(run, tip, 'MERGE');
			recorded(run, tip);
			// a stopped run can leave staged work, which the commit must not take in
			File.saveContent('${run.tree}/left.txt', 'staged');
			CloudResultFixture.tell(run.tree, ['add', 'left.txt']);
			ends(run, 0);
			// the marks name the gated commit, which is not the one the patch holds
			Assert.equals(READY, run.pushed(CloudResult.RUN));
			final patch: String = slicePatch(run);
			namesOnlyThePlain(patch, 'Model 9.9');
			final sent: String = patch.substr('From '.length, tip.length);
			for (rev in ['^{tree}', '^'])
				Assert.equals(
					CloudResultFixture.git(run.tree, ['rev-parse', '$tip$rev']),
					CloudResultFixture.git(run.tree, ['rev-parse', '$sent$rev'])
				);
			Assert.equals(tip, CloudResultFixture.git(run.tree, ['rev-parse', 'HEAD']));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-REMAKES-ALWAYS')
	public function testACommitThatNamesNoModelStaysAsItIs(): Void {
		CloudResultFixture.with(run -> {
			final tip: String = amended(run, PLAIN);
			stops(run, 'why', ['--stopped', 'why']);
			Assert.stringContains('From $tip ', run.pushed(LandCloud.PATCH) ?? '');
			Assert.equals(tip, CloudResultFixture.git(run.tree, ['rev-parse', 'HEAD']));
		});
	}

	/** The reader of the branch takes the last mark of a kind too, and nothing that is not a mark's whole line. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-FIRST-MARK')
	public function testTheLastMarkOfAReviewCounts(): Void {
		Assert.same(
			{ verdict: 'FIXES', tip: 'b2' },
			CloudResult.marksOf('MERGE\n<!-- verdict MERGE -->\n<!-- reviewed-tip b2 -->\n\n<!-- verdict FIXES -->')
		);
		Assert.same(
			{ verdict: null, tip: null },
			CloudResult.marksOf('<!-- verdict MERGE --> or not\n > <!-- verdict MERGE -->\n<!-- reviewed-tip a1 -->\r\n')
		);
		Assert.same({ verdict: null, tip: null }, CloudResult.marksOf(''));
		Assert.same({ verdict: '', tip: null }, CloudResult.marksOf('<!-- verdict MERGE -->\n<!-- verdict  -->\n'));
	}

	/** The message is printed as it goes out, the line as it stands in the account, and what the files say only when it adds to that. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-LOSES-THE-UNGATED')
	public function testTheCommandSaysTheMessageTheLineAndTheBranch(): Void {
		final message: String = 'slice\n\nwhy\n\n$PLAIN\n\n';
		final pushed: String = 'pushed to cloud/${CloudResultFixture.ID}-result\n';
		CloudResultFixture.with(run -> {
			merged(run);
			Assert.same({ status: 0, out: '$message$READY$pushed' }, said(slice(run)));
		});
		CloudResultFixture.with(run -> {
			merged(run);
			final stop: Array<String> = ['--stopped', 'it breaks a rule'];
			asksAgain(run, stop);
			Assert.same({ status: 0, out: '${message}RESULT: STOPPED it breaks a rule\n$pushed' }, said(slice(run).concat(stop)));
		});
		CloudResultFixture.with(run -> {
			FileSystem.deleteFile('${run.tree}${GateReuse.LOGS_SUFFIX}/${GateReuse.FILE}');
			final why: String = 'no gate of this slice ended, there is no ${GateReuse.FILE}';
			Assert.same({ status: 0, out: '${message}RESULT: STOPPED $why\n$pushed' }, said(slice(run)));
		});
	}

	/** git's own `replace` of a trailer takes one of several, so the co-authors are told apart here, in any case and folded too. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-MODEL-BESIDE-THE-PLAIN')
	public function testEveryOtherCoAuthorIsTakenOut(): Void {
		for (trailers in [
			'Co-Authored-By: Claude Model 9.9 <a@b>\n$PLAIN\nSlice: C-1',
			'$PLAIN\nco-authored-by: Claude\n  Model 9.9 <a@b>\nSlice: C-1',
			'Co-Authored-By: Model 9.9 <a@b>\nCo-Authored-By: Claude Model 9.9 <a@b>\nSlice: C-1'
		]) CloudResultFixture.with(run -> {
			final tip: String = amended(run, trailers);
			reviewed(run, tip, 'MERGE');
			recorded(run, tip);
			ends(run, 0);
			final patch: String = slicePatch(run);
			namesOnlyThePlain(patch, 'Model 9.9');
			Assert.stringContains('\nwhy\n\nSlice: C-1\n$PLAIN\n', patch);
		});
	}

	/** An amend is refused there, and the machine is deleted with the only copy of the work. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-NAMES-A-MODEL')
	public function testAConflictedMergeStillSendsThePatchWithoutTheModel(): Void {
		CloudResultFixture.with(run -> {
			recorded(run, amended(run, 'Co-Authored-By: Claude Model 9.9 <noreply@anthropic.com>'), false);
			mainMoved(run);
			conflicts(run, ['merge', '-q', 'main']);
			stops(run, 'the gate is red');
			namesOnlyThePlain(slicePatch(run), 'Model 9.9');
		});
	}

	/** The workflow's own sync leaves a worktree so: the head is main's commit, the slice's waits, and the record is of an older one. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-LOSES-THE-REBASED')
	public function testARebaseStoppedOnAConflictSendsTheCommitOfTheSlice(): Void {
		CloudResultFixture.with(run -> {
			recorded(run, run.base);
			mainMoved(run);
			conflicts(run, ['rebase', '-q', 'main']);
			stops(run, 'the gate is green, but there is no ${CloudResult.REVIEW}');
			Assert.stringContains('From ${run.tip} ', slicePatch(run));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-SENDS-THE-BASE')
	public function testAHeadOnAMovedMainSendsTheGatedCommitAndNotMains(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			mainMoved(run);
			CloudResultFixture.tell(run.tree, ['reset', '-q', '--hard', 'main']);
			ends(run, 0);
			Assert.equals(READY, run.pushed(CloudResult.RUN));
			Assert.stringContains('From ${run.tip} ', slicePatch(run));
		});
	}

	/** The clone's own main may lag behind the one it fetched. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-SENDS-ORIGINS-MAIN')
	public function testAHeadOnOriginsMainSendsTheGatedCommitToo(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			mainMoved(run);
			for (words in [
				['push', '-q', 'origin', 'main'],
				['reset', '-q', '--hard', 'main'],
				['branch', '-f', 'main', run.base]
			]) CloudResultFixture.tell(run.tree, words);
			ends(run, 0);
			Assert.stringContains('From ${run.tip} ', slicePatch(run));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-FAILS-WHOLE')
	public function testAGitFailureCostsThePatchAlone(): Void {
		CloudResultFixture.with(run -> {
			CloudResultFixture.tell(run.tree, ['reset', '-q', '--hard', run.base]);
			final unknown: String = 'f0'.lpad('f0', run.tip.length);
			recorded(run, unknown, false);
			stops(run, 'the gate is red', [], ['the patch is not made: ', unknown]);
			Assert.isNull(run.pushed(LandCloud.PATCH));
			Assert.notNull(run.pushed(GateReuse.FILE));
		});
	}

	/**
	 * A probe of a review is often a repository of its own, which `git add` takes for a submodule.
	 */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-LOSES-THE-PROBES')
	@:killer('M-CLOUD-RESULT-SENDS-A-PROBE-REPOSITORY')
	@:killer('M-CLOUD-RESULT-FOLLOWS-A-LINK')
	public function testWhatTheReviewLearnedIsSentWithItsProbes(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			final logs: String = '${run.tree}-logs';
			final probes: String = '$logs/review-probe';
			FileSystem.createDirectory('$probes/fx');
			File.saveContent('$logs/review-lessons.json', '{"lessons":[]}');
			File.saveContent('$logs/${CloudResult.PROBE_ROWS}', '{"invocations":[]}');
			File.saveContent('$probes/fx/a b.hx', 'class B {}\n');
			for (words in [['git', 'init', '-q', 'fx'], ['ln', '-s', '$logs/report.md', 'link.md']]) Command.of(words).at(probes).check();
			LiveGitTree.commit('$probes/fx', 'a probe');
			ends(run, 0);
			Assert.equals('{"lessons":[]}', run.pushed('review-lessons.json'));
			Assert.equals('{"invocations":[]}', run.pushed(CloudResult.PROBE_ROWS));
			Assert.equals('class B {}\n', run.pushed('review-probe/fx/a b.hx'));
			Assert.isNull(run.pushed('review-probe/link.md'), 'a link may lead out of the slice');
			final taken: Result = run.taken();
			Assert.isTrue(taken.ok, taken.out + taken.err);
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-PROBES-WITHOUT-ROWS')
	public function testProbesWithoutRowsAreNotSent(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			final probes: String = '${run.tree}-logs/review-probe';
			FileSystem.createDirectory(probes);
			File.saveContent('$probes/A.hx', 'class A {}\n');
			ends(run, 0);
			Assert.isNull(run.pushed('review-probe/A.hx'));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-RESULT-PROBES-OF-ANY-SIZE')
	@:killer('M-CLOUD-RESULT-LOSES-THE-PROBE-ROWS')
	public function testTooManyBytesOfProbesStayBehindAndTheAnswerSaysSo(): Void {
		for (over in [false, true]) CloudResultFixture.with(run -> {
			merged(run);
			final logs: String = '${run.tree}-logs';
			final probe: String = ''.rpad('x', CloudResult.PROBES_LIMIT + (over ? 1 : 0));
			FileSystem.createDirectory('$logs/review-probe');
			File.saveContent('$logs/${CloudResult.PROBE_ROWS}', '{"invocations":[]}');
			File.saveContent('$logs/review-probe/big.txt', probe);
			ends(run, 0, [], over ? ['review-probe is not sent'] : []);
			Assert.equals('{"invocations":[]}', run.pushed(CloudResult.PROBE_ROWS));
			Assert.equals(!over, run.pushed('review-probe/big.txt') == probe);
		});
	}

	/** A row that holds its files itself needs no directory of probes. */
	@:pin('control')
	@:killer('auto:dev.CloudResult.collectProbes')
	public function testRowsWithoutProbesAreSent(): Void {
		CloudResultFixture.with(run -> {
			merged(run);
			File.saveContent('${run.tree}-logs/${CloudResult.PROBE_ROWS}', '{"invocations":[]}');
			ends(run, 0);
			Assert.equals(READY, run.pushed(CloudResult.RUN));
			Assert.equals('{"invocations":[]}', run.pushed(CloudResult.PROBE_ROWS));
		});
	}

	/** Files the MERGE of the gated commit. */
	private static function merged(run: CloudRun): Void {
		reviewed(run, run.tip, 'MERGE');
	}

	/** Puts another gate record in the place of the green one. */
	private static function recorded(run: CloudRun, tip: Null<String>, passed: Bool = true, ?sweep: String): Void {
		CloudResultFixture.record('${run.tree}${GateReuse.LOGS_SUFFIX}/${GateReuse.FILE}', run.base, tip, passed, sweep);
	}

	/** Gives the slice's commit another trailer and an old date, by which a later amend shows; answers the commit. */
	private static function amended(run: CloudRun, trailer: String): String {
		Command.of(['git', 'commit', '-q', '--amend', '-m', 'slice\n\nwhy\n\n$trailer'])
			.at(run.tree)
			.env('GIT_COMMITTER_DATE', '2020-01-01T00:00:00Z')
			.check();
		return CloudResultFixture.git(run.tree, ['rev-parse', 'HEAD']);
	}

	/** Runs the command for the slice of `run` and asserts its exit status and each part of what it prints. */
	private static function ends(run: CloudRun, status: Int, ?more: Array<String>, ?says: Array<String>): Void {
		final end: { status: Int, out: String } = said(slice(run).concat(more ?? []));
		Assert.equals(status, end.status, end.out);
		if (says != null) for (part in says) Assert.stringContains(part, end.out);
	}

	/** Asserts that the pushed branch is a stop for `why`, which the workflow refuses with that reason. */
	private static function stops(run: CloudRun, why: String, ?more: Array<String>, ?says: Array<String>): Void {
		ends(run, 0, more, says);
		Assert.equals('RESULT: STOPPED $why\n', run.pushed(CloudResult.RUN));
		final taken: Result = run.taken();
		Assert.isFalse(taken.ok);
		Assert.stringContains('STOPPED $why', taken.out);
	}

	private static function said(argv: Array<String>): { status: Int, out: String } {
		var status: Int = -1;
		final out: String = CliFixture.captureStdout(() -> status = Dev.run(argv));
		return { status: status, out: out };
	}

	/** Files the review of `tip`, the head of the slice, with `verdict`. */
	private static function reviewed(run: CloudRun, tip: String, verdict: String): Void {
		Assert.stringContains('<!-- verdict $verdict -->\n<!-- reviewed-tip $tip -->\n', CloudResultFixture.review(run.tree, tip, verdict));
	}

	/** Asserts that the command pushes nothing and says what the files of `run` prove. */
	private static function asksAgain(run: CloudRun, stop: Array<String>): Void {
		Assert.stringContains('the normal end', CliFixture.captureStderr(ends.bind(run, 1, stop)));
		Assert.isNull(run.pushed(CloudResult.RUN));
	}

	/** The command line for the slice of `run`. */
	private static function slice(run: CloudRun): Array<String> {
		return ['cloud-result', CloudResultFixture.ID, '--repo', run.tree, '--wt', run.tree];
	}

	/** The pushed patch, which must be the slice's change and no other. */
	private static function slicePatch(run: CloudRun): String {
		final patch: String = run.pushed(LandCloud.PATCH) ?? '';
		Assert.stringContains('+class A { var gated: Int; }', patch);
		Assert.isFalse(patch.contains('main moved'), patch);
		return patch;
	}

	/** Asserts that `patch` names the plain co-author once, and `model` nowhere. */
	private static function namesOnlyThePlain(patch: String, model: String): Void {
		Assert.equals(2, patch.split(PLAIN).length, patch);
		Assert.isFalse(patch.contains(model), patch);
	}

	/** Moves main on by a commit that conflicts with the slice's; the worktree stays on the slice. */
	private static function mainMoved(run: CloudRun): Void {
		CloudResultFixture.tell(run.tree, ['checkout', '-q', 'main']);
		File.saveContent('${run.tree}/a.hx', 'class A { var moved: Int; }\n');
		LiveGitTree.commit(run.tree, 'main moved');
		CloudResultFixture.tell(run.tree, ['checkout', '-q', 'slice']);
	}

	/** Runs the git command that must stop on a conflict. */
	private static function conflicts(run: CloudRun, words: Array<String>): Void {
		final stopped: Result = Command.of(['git'].concat(words)).at(run.tree).run();
		Assert.isFalse(stopped.ok);
		Assert.equals('a.hx', CloudResultFixture.git(run.tree, ['diff', '--name-only', '--diff-filter=U']));
	}

}
