package unit.dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;
import dev.CloudClaim;
import dev.CloudRound;
import dev.GateReuse;
import dev.LandCloud;
import dev.MergeBrief;
import dev.ProseRound;
import devkit.Command;
import devkit.Result;
import haxe.PosInfos;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import unit.dev.WorkflowStates.WorkflowState;

/** A queue line whose slice was gated and reviewed on another machine, and what this machine holds of it. */
private typedef CloudLine = {

	/** The main checkout; its `origin` is a bare repository beside it. */
	final project: String;

	/** Where the line's worktree would stand; `<tree>-cloud` is the directory that says the line went to a cloud session. */
	final tree: String;

	/** The commit the gate judged the slice over: main's head at the claim. */
	final base: String;

	/** The commit the gate judged, which only the other machine holds. */
	final tip: String;

	/** The files the session returned, by name. */
	final files: Map<String, String>;

	/** A folder of programs that stand before the machine's own on `PATH`. */
	final shims: String;

	/** The states of `slice-pipeline` by name. */
	final states: Map<String, WorkflowState>;

	/** The review of the gated commit with this verdict, as `slice-review` files it. */
	final review: (verdict: String) -> String;

	/** Pushes `files` as the branch `name` of `origin`. */
	final publish: (name: String) -> Void;

	/** Runs the command of a state of `slice-pipeline`, with these variables beside the line's own. */
	final run: (state: String, env: Map<String, String>) -> Result;

}

/**
 * A line sent to a cloud session goes from the claim to the land on what the session returned: the states' real commands run on
 * a scratch repository whose `origin` holds the result branch, and the review in it is held to the one `slice-review`'s own state files.
 */
@:nullSafety(Strict) final class CloudResultRouteTest extends Test {

	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final WORKER: String = '.claude/workflows/slice-worker.yaml';
	private static final LINE: String = 'CLOUD-RESULT-TEST';
	private static final BRANCH: String = 'cloud/$LINE-result';
	private static final LOCAL: String = 'batch/hxqb-$LINE';
	private static final COUNTS: String = 'review-rounds: 2\ntokens-worker: 176895\ntokens-review: 40000\n';
	private static final RUN: String = 'run.md';
	private static final REVIEW_FILE: String = 'review.md';
	private static final TABLE: String = 'printed-table.txt';
	private static final ECHO: String = '#!/bin/sh\necho "$$@"\n';
	private static final NOTHING: String = '#!/bin/sh\nexit 0\n';
	private static final FAILS: String = '#!/bin/sh\nexit 1\n';

	@:pin('guard')
	public function testAReadyResultGoesToTheOwnersCheckAndMakesNothingHere(): Void {
		withLine(line -> {
			line.files['setup.sh'] = 'echo never read';
			line.publish(BRANCH);
			goes('look_route', line, 'cloud_result', '2\n176895\n40000\n');
			utest.Assert.equals('report\n', File.getContent('${line.tree}-logs/report.md'));
			utest.Assert.equals(line.files[REVIEW_FILE], File.getContent('${line.tree}-logs/$REVIEW_FILE'));
			utest.Assert.equals('PASS\n', File.getContent('${line.tree}-logs/slice-gate/$TABLE'));
			utest.Assert.isTrue(FileSystem.exists('${line.tree}-cloud/${LandCloud.PATCH}'));
			utest.Assert.isFalse(FileSystem.exists('${line.tree}-cloud/setup.sh'), 'only the named files are read');
			utest.Assert.isFalse(FileSystem.exists(line.tree), 'no worktree');
			utest.Assert.equals('refs/heads/main', asked(line.project, ['for-each-ref', '--format=%(refname)']), 'no branch, no ref');
		});
	}

	@:pin('guard')
	public function testCountsTheRunDoesNotNameAreNotKnownAndLessonsMayBeAbsent(): Void {
		withLine(line -> {
			line.files[RUN] = 'RESULT: READY\n\nTokens: worker a1 (opus, high): 176895\nreview-rounds: two\n';
			line.files.remove('lessons.json');
			line.publish(BRANCH);
			FileSystem.createDirectory('${line.tree}-logs');
			File.saveContent('${line.tree}-logs/lessons.json', 'of an earlier run');
			goes('look_route', line, 'cloud_result', '-\n-\n-\n');
			utest.Assert.isFalse(FileSystem.exists('${line.tree}-logs/lessons.json'));
		});
	}

	@:pin('guard')
	public function testAStoppedResultGoesToTheParentWithItsReason(): Void {
		withLine(line -> {
			line.files.clear();
			line.files[RUN] = 'RESULT: STOPPED the suite is red on the base\n';
			line.publish(BRANCH);
			goes('cloud_ask', line, 'cloud_result', 'STOPPED the suite is red on the base');
		});
	}

	@:pin('guard')
	public function testAResultUnderAnotherNameIsAbsentAndTheNameIsShown(): Void {
		withLine(line -> {
			line.publish('${BRANCH}2');
			goes('cloud_ask', line, 'cloud_result', 'refs/heads/${BRANCH}2');
		});
	}

	@:pin('guard')
	public function testAReadyResultWithoutOneOfItsFilesIsRefusedByName(): Void {
		withLine(line -> for (name in [
			LandCloud.PATCH,
			GateReuse.FILE,
			GateReuse.SWEEP,
			'report.md',
			REVIEW_FILE,
			TABLE,
			RUN
		]) {
			final text: String = line.files[name] ?? '';
			line.files.remove(name);
			line.publish(BRANCH);
			goes('cloud_ask', line, 'cloud_result', name);
			line.files[name] = text;
		});
	}

	@:pin('guard')
	public function testAGateThatLeftNoSnapshotReturnsNone(): Void {
		withLine(line -> {
			line.files[GateReuse.FILE] = recordOf(line.base, line.tip, null);
			line.files.remove(GateReuse.SWEEP);
			line.publish(BRANCH);
			goes('look_route', line, 'cloud_result');
		});
	}

	/** Only the two lines `slice-review` itself writes last are read: the word MERGE in the reviewer's prose approves nothing. */
	@:pin('guard')
	public function testOnlyARecordedMergeOfTheGatedCommitIsApproved(): Void {
		withLine(line -> {
			final record: String = line.files[GateReuse.FILE] ?? '';
			function refused(): Void {
				line.publish(BRANCH);
				goes('cloud_ask', line, 'cloud_result', 'review.md says');
			}
			line.files[GateReuse.FILE] = recordOf(line.base, line.base, null);
			refused();
			line.files[GateReuse.FILE] = record;
			line.files[REVIEW_FILE] = line.review('FIXES');
			refused();
			line.files[REVIEW_FILE] = 'session a1\nVERDICT: MERGE\n<!-- reviewed-tip ${line.tip} -->\n';
			refused();
			goes('look_route', line, 'cloud_result', '', ['CLOUD_REVIEW' => 'MERGE ${line.tip}']);
			goes('cloud_ask', line, 'cloud_result', 'review.md says', ['CLOUD_REVIEW' => 'MERGE ${line.base}']);
		});
	}

	/** What `dev cloud-claim` answers by is held by `CloudClaimRouteTest`. */
	@:pin('guard')
	public function testTheClaimAsksTheQueueLineWhereItGoes(): Void {
		withLine(line -> {
			final queue: Map<String, String> = ['QUEUE' => 'queue.yaml'];
			shim(line, 'node', '#!/bin/sh\necho "$$@" > ${line.shims}/asked\n');
			goes('cloud_mark', line, 'cloud_route', line.tree, queue);
			utest.Assert.equals(
				'bin/dev.js cloud-claim $LINE --wt ${line.tree} --queue queue.yaml\n', File.getContent('${line.shims}/asked')
			);
			goes('cloud_result', line, 'cloud_mark');
			shim(line, 'node', '#!/bin/sh\nexit 10\n');
			goes('prepare', line, 'cloud_route', '', queue);
			utest.Assert.equals('cloud_route', line.states['claim']?.transitions['prepare']);
		});
	}

	/** The whole way of a round: from the triage here, through origin, to the fix round of the session that takes it. */
	@:pin('guard')
	public function testARoundSentHereGoesOnFromTheReturnedCommitInTheCloud(): Void {
		withLine(line -> {
			shim(line, 'node', ECHO);
			shim(line, 'haxe', NOTHING);
			returned(line);
			final logs: String = '${line.project}/../anyparse-land/batch-hxqb-$LINE';
			FileSystem.createDirectory(logs);
			File.saveContent('$logs/${MergeBrief.ROUND}', '### `C.f`\n');
			git(line.project, ['branch', LOCAL]);
			final input: String = '${line.tree}-logs/round';
			goes('cloud_round_sent', line, 'cloud_round', 'bin/dev.js cloud-round $LINE --push $input', roundOf('Settle C.f.'));
			utest.Assert.equals('cloud_round', line.states['triage']?.transitions['cloud_round']);
			utest.Assert.equals('Settle C.f.\n\n### `C.f`\n', File.getContent('$input/${CloudRound.FIXES}'));
			utest.Assert.equals(COUNTS, File.getContent('$input/${CloudRound.COUNTS}'));
			utest.Assert.equals('', asked(line.project, ['branch', '--list', LOCAL]), 'the second patch is not passed over for this branch');
			goes('cloud_result', line, 'cloud_mark', '', []);
			File.saveContent('${line.shims}/names', 'literal:hidden name\n');
			final names: Array<String> = ['--private-names', '${line.shims}/names', '--repo', line.project];
			final pushed: String = CliFixture.captureStdout(() -> CloudRound.main([LINE, '--push', input].concat(names)));
			final sent: String = asked(line.project, ['rev-parse', CloudRound.refOf(LINE)]);
			utest.Assert.equals('pushed $sent to ${CloudRound.branchOf(LINE)}\n', pushed);
			final clone: String = asked(line.project, ['rev-parse', '--show-toplevel']);
			final root: String = '${Path.directory(clone)}/.wt/anyparse/$LINE';
			final put: String = CliFixture.captureStdout(() -> CloudRound.main([LINE, '--take', sent, '--repo', line.project]));
			utest.Assert.equals('$root-cloud\n', put);
			final there: Map<String, String> = ['WT_ROOT' => '', 'WF_PROJECT_ROOT' => clone, 'WT' => root];
			final queue: String = '${line.shims}/queue.yaml';
			File.saveContent(queue, 'tasks:\n  - id: $LINE\n    status: running\n');
			utest.Assert.equals(0, CloudClaim.main([LINE, '--wt', root, '--queue', queue, '--repo', line.project]));
			there['QUEUE'] = queue;
			goes('cloud_mark', line, 'cloud_route', root, there);
			FileSystem.deleteFile('${line.shims}/node');
			goes('fix_tree', line, 'cloud_mark', '', there);
			goes('fixes', line, 'fix_tree', 'made $root', there);
			utest.Assert.equals(line.base, asked(root, ['rev-parse', 'HEAD^']));
			utest.Assert.equals('class A { var gated: Int; }\n', File.getContent('$root/a.hx'));
			utest.Assert.equals('Settle C.f.\n\n### `C.f`\n', File.getContent('$root-logs/cloud/${CloudRound.FIXES}'));
			utest.Assert.equals(COUNTS, File.getContent('$root-logs/${CloudRound.KEPT_COUNTS}'));
			final fixes: String = line.states['fixes']?.text ?? '';
			utest.Assert.stringContains('after `cloud_mark`: `read {{context.wt}}-logs/cloud/${CloudRound.FIXES} whole', fixes);
		});
	}

	@:pin('guard')
	public function testOnlyAReturnedSliceNobodyWorksHereGoesBackToTheCloud(): Void {
		withLine(line -> {
			shim(line, 'node', ECHO);
			returned(line);
			goes('cloud_round_failed', line, 'cloud_round', 'cloud_fixes is empty', roundOf(''));
			FileSystem.createDirectory(line.tree);
			goes('cloud_round_failed', line, 'cloud_round', 'a fix round of the slice began here', roundOf('one'));
			FileSystem.deleteDirectory(line.tree);
			shim(line, 'node', FAILS);
			git(line.project, ['branch', LOCAL]);
			goes('cloud_round_failed', line, 'cloud_round', '', roundOf('one'));
			utest.Assert.notEquals('', asked(line.project, ['branch', '--list', LOCAL]), 'a round that did not go out takes nothing away');
			for (file in FileSystem.readDirectory('${line.tree}-cloud')) FileSystem.deleteFile('${line.tree}-cloud/$file');
			FileSystem.deleteDirectory('${line.tree}-cloud');
			goes('cloud_round_failed', line, 'cloud_round', 'the slice is worked here', roundOf('one'));
		});
	}

	/** The queue sends no line to the cloud twice, so the parent is asked and told what to start. */
	@:pin('guard')
	public function testASentRoundEndsInAQuestionThatSaysWhatToStart(): Void {
		WorkflowStates.with(PIPELINE, states -> {
			final sent: Null<WorkflowState> = states['cloud_round_sent'];
			utest.Assert.equals('parent', sent?.fields['ask']);
			utest.Assert.stringContains('node bin/dev.js cloud-brief {{context.slice}} --out <file>', sent?.text ?? '');
			utest.Assert.equals('cloud_result', sent?.transitions['arrived']);
			utest.Assert.equals('released', sent?.transitions['release']);
		});
	}

	/** Each count is the sum over both runs, or not known when one of them did not name it. */
	@:pin('guard')
	public function testTheCountsOfBothRunsAddUp(): Void {
		withLine(line -> {
			line.files[CloudRound.COUNTS] = 'review-rounds: 1\ntokens-worker: 5\ntokens-review: -\n';
			line.publish(BRANCH);
			goes('look_route', line, 'cloud_result', '3\n176900\n-\n');
			line.files[RUN] = 'RESULT: READY\ntokens-worker: 7\n';
			line.publish(BRANCH);
			goes('look_route', line, 'cloud_result', '-\n12\n-\n');
			line.files.remove(CloudRound.COUNTS);
			line.publish(BRANCH);
			goes('look_route', line, 'cloud_result', '-\n7\n-\n');
		});
	}

	@:pin('guard')
	public function testTheLandReadsTheReturnedDirectoryAndTheTreesTheGateUses(): Void {
		withLine(line -> {
			shim(line, 'node', ECHO);
			final env: Map<String, String> = [
				'ANYPARSE_INFRA_TREES' => '/infra/a /infra/b',
				'ROUNDS' => '1',
				'CLOUD_ROUNDS' => '2'
			];
			final cloud: String = line.run('land', env).out;
			utest.Assert.stringContains('land $LOCAL ', cloud);
			utest.Assert.stringContains('--cloud ${line.tree}-cloud --warm-infra /infra/a --warm-infra /infra/b', cloud);
			utest.Assert.stringContains('--rounds 3', cloud);
			env['CLOUD_ROUNDS'] = '-';
			utest.Assert.notContains('--rounds', line.run('land', env).out.split(' '), 'a sum with an unknown part is left out');
			env['CLOUD_ROUNDS'] = '';
			FileSystem.deleteDirectory('${line.tree}-cloud');
			final local: String = line.run('land', env).out;
			utest.Assert.stringContains('--rounds 1', local);
			for (flag in ['--cloud', '--warm-infra']) utest.Assert.notContains(flag, local.split(' '), local);
		});
	}

	/** The worktree of a fix round holds the gated commit on the base of its gate, wherever main stands by then. */
	@:pin('guard')
	public function testAFixRoundGetsTheWorktreeTheClaimDidNotMake(): Void {
		WorkflowStates.with(
			WORKER, worker -> withLine(line -> {
				shim(line, 'haxe', NOTHING);
				File.saveContent('${line.project}/later.txt', 'main moved');
				LiveGitTree.commit(line.project, 'later');
				returned(line);
				goes('fixes', line, 'fix_tree');
				holdsTheSlice(line);
				utest.Assert.equals('Here <here@example.invalid>', asked(line.tree, ['log', '-1', '--format=%an <%ae>']));
				utest.Assert.isFalse(FileSystem.exists('${line.tree}-cloud'), 'the line is a local one from here on');
				utest.Assert.isTrue(FileSystem.exists('${line.tree}-logs/cloud/${LandCloud.PATCH}'));
				goes('fixes', line, 'fix_tree');
				final baseline: Null<WorkflowState> = worker['baseline_kept'];
				utest.Assert.equals('rebaseline_start', baselineAfter(baseline, line.tree), 'never measured over the slice itself');
				git(line.tree, ['reset', '-q', '--hard', line.base]);
				utest.Assert.equals('isolate', baselineAfter(baseline, line.tree));
			})
		);
	}

	@:pin('guard')
	public function testAFixRoundTakesTheBranchTheLandLeft(): Void {
		withLine(line -> {
			shim(line, 'haxe', NOTHING);
			returned(line);
			git(line.project, ['fetch', '-q', '${line.project}/../cloud', '$LOCAL:$LOCAL']);
			File.saveContent('${line.tree}-cloud/${LandCloud.PATCH}', 'not read');
			goes('fixes', line, 'fix_tree');
			holdsTheSlice(line);
			utest.Assert.equals(line.tip, asked(line.tree, ['rev-parse', 'HEAD']));
		});
	}

	@:pin('guard')
	public function testAPatchThatDoesNotApplyLeavesNoTreeAndNoBranch(): Void {
		withLine(line -> {
			shim(line, 'haxe', NOTHING);
			returned(line);
			File.saveContent('${line.tree}-cloud/${LandCloud.PATCH}', 'no patch at all');
			goes('fix_tree_failed', line, 'fix_tree', 'does not apply');
			utest.Assert.isFalse(FileSystem.exists(line.tree));
			utest.Assert.equals('', asked(line.project, ['branch', '--list', LOCAL]));
		});
	}

	@:pin('guard')
	public function testEveryFixRoundAfterALandPassesTheStepThatMakesTheWorktree(): Void {
		WorkflowStates.with(PIPELINE, states -> {
			utest.Assert.equals('fix_tree', states['triage']?.transitions['fixes']);
			utest.Assert.equals('fix_tree', states['land_red_owner']?.cases['0']);
			utest.Assert.equals('owner_tree', states['owner_look']?.transitions['fix']);
			utest.Assert.notNull(states['fix_tree']?.fields['command']);
			utest.Assert.equals(states['fix_tree']?.fields['command'], states['owner_tree']?.fields['command']);
			utest.Assert.equals('owner_fix', states['owner_tree']?.fields['on_success']);
			utest.Assert.stringContains('If `worker_agent` is empty', states['owner_fix']?.text ?? '');
		});
	}

	@:pin('guard')
	public function testTheRemoteBranchGoesWithTheLogsAndAFailedRemovalIsTold(): Void {
		withLine(line -> {
			line.publish(BRANCH);
			final notes: String = '${line.project}/.claude/backups/slice-logs/lessons-pending.txt';
			FileSystem.createDirectory(Path.directory(notes));
			utest.Assert.equals(0, line.run('drop_logs', []).status);
			utest.Assert.equals('', asked(line.project, ['ls-remote', '--heads', 'origin']));
			utest.Assert.isFalse(FileSystem.exists('${line.tree}-cloud'));
			utest.Assert.isFalse(FileSystem.exists(notes));
			git(line.project, ['remote', 'set-url', 'origin', '${line.tree}-nowhere']);
			utest.Assert.equals(0, line.run('drop_logs', []).status);
			utest.Assert.isFalse(FileSystem.exists(notes), 'an ordinary line asks origin nothing');
			FileSystem.createDirectory('${line.tree}-logs/cloud');
			utest.Assert.equals(0, line.run('drop_logs', []).status, 'the close is never red over it');
			utest.Assert.stringContains(BRANCH, File.getContent(notes));
		});
	}

	@:pin('guard')
	public function testTheBranchOfARoundGoesWithTheResults(): Void {
		withLine(line -> {
			FileSystem.createDirectory('${line.project}/.claude/backups/slice-logs');
			for (name in [BRANCH, CloudRound.branchOf(LINE), CloudRound.branchOf('OTHER')]) line.publish(name);
			for (id in [LINE, 'OTHER']) git(line.project, ['update-ref', CloudRound.refOf(id), 'HEAD']);
			utest.Assert.equals(0, line.run('drop_logs', []).status);
			utest.Assert.stringContains(CloudRound.branchOf('OTHER'), asked(line.project, ['ls-remote', '--heads', 'origin']));
			utest.Assert.equals(1, Command.of(['git', 'ls-remote', '--heads', 'origin']).at(line.project).lines().length);
			utest.Assert.equals(
				CloudRound.refOf('OTHER'), asked(line.project, ['for-each-ref', '--format=%(refname)', 'refs/cloud-rounds'])
			);
		});
	}

	/** A line landed on its cloud review alone has no local round, and a count the session did not name leaves its trailer out. */
	@:pin('guard')
	public function testAFirstCloudLandCountsOnlyWhatTheSessionNamed(): Void {
		withLine(line -> {
			shim(line, 'node', ECHO);
			final env: Map<String, String> = [
				'ROUNDS' => '',
				'CLOUD_ROUNDS' => '2',
				'TOKENS_WORKER' => '1000',
				'TOKENS_REVIEW' => '500'
			];
			final known: String = line.run('land', env).out;
			utest.Assert.stringContains('--rounds 2 --tokens 1500 --cloud', known);
			for (part in ['TOKENS_WORKER', 'TOKENS_REVIEW']) {
				final unknown: Map<String, String> = env.copy();
				unknown[part] = '-';
				final out: String = line.run('land', unknown).out;
				utest.Assert.stringContains('--rounds 2 --cloud', out, '$part is not known');
				utest.Assert.notContains('--tokens', out.split(' '), out);
			}
		});
	}

	@:pin('guard')
	public function testTheQueueNoteAddsTheCloudReviewsToTheLocalOnes(): Void {
		withLine(line -> {
			shim(line, 'node', NOTHING);
			FileSystem.createDirectory('${line.shims}/scripts');
			shim(line, 'scripts/wf-queue', ECHO);
			File.saveContent('${line.project}/landed.txt', 'landed');
			LiveGitTree.commit(line.project, 'slice\n\nSlice: $LINE');
			for (reviews in [
				{ local: '', cloud: '2', noted: '2' },
				{ local: '', cloud: '-', noted: '?' },
				{ local: '1', cloud: '2', noted: '3' },
				{ local: '1', cloud: '', noted: '1' }
			]) goes('bookkeeping', line, 'mark_landed', 'review MERGE, ${reviews.noted} review(s);', [
				'WF_PLUGIN_ROOT' => line.shims,
				'QUEUE' => 'queue.yaml',
				'VERDICT' => 'MERGE',
				'ROUNDS' => reviews.local,
				'CLOUD_ROUNDS' => reviews.cloud
			]);
		});
	}

	/** Until the tree is built the result stays where the next attempt looks for it. */
	@:pin('guard')
	public function testAFixRoundWhoseBuildFailedGoesOnFromTheSameCommit(): Void {
		withLine(line -> {
			shim(line, 'haxe', FAILS);
			returned(line);
			goes('fix_tree_failed', line, 'fix_tree', 'bin/dev.js build failed');
			holdsTheSlice(line);
			final made: String = asked(line.tree, ['rev-parse', 'HEAD']);
			utest.Assert.isTrue(FileSystem.exists('${line.tree}-cloud/${LandCloud.PATCH}'));
			shim(line, 'haxe', NOTHING);
			goes('fixes', line, 'fix_tree');
			utest.Assert.equals(made, asked(line.tree, ['rev-parse', 'HEAD']));
			utest.Assert.isFalse(FileSystem.exists('${line.tree}-cloud'));
			utest.Assert.isTrue(FileSystem.exists('${line.tree}-logs/cloud/${LandCloud.PATCH}'));
		});
	}

	/** The second result is read in the same session; the engine sets the keys of a command that ended with 0, and of no other. */
	@:pin('guard')
	public function testWhatWasSaidOfTheFirstResultIsNotReadForTheSecond(): Void {
		WorkflowStates.with(PIPELINE, states -> {
			utest.Assert.same(['land_resolve' => '', 'cloud_review' => '', 'cloud_fixes' => ''], states['cloud_round']?.contextSet);
			utest.Assert.equals('cloud_round_failed', states['cloud_round']?.fields['on_error'], 'a failed push sets none of them');
			utest.Assert.same([], [ for (key in states['cloud_round_failed']?.contextSet ?? []) key ]);
			utest.Assert.equals('cloud_round', states['cloud_round_failed']?.transitions['retry']);
		});
	}

	/** The branch a fix round leaves is another one than the land met, on this machine as well. */
	@:pin('guard')
	public function testAFixRoundForgetsTheChoicesOfTheLandBeforeIt(): Void {
		WorkflowStates.with(PIPELINE, states -> for (name in ['fix_tree', 'owner_tree'])
			utest.Assert.same(['land_resolve' => ''], states[name]?.contextSet, name));
	}

	/** The commits of the round stayed in the cloud, so its record is held against the marks, the gate and the reader of the tags. */
	@:pin('guard')
	public function testAFixesReviewIsTakenOnlyWithTheRecordOfItsProseRound(): Void {
		WorkflowExec.withEngine(root -> withLine(line -> {
			final env: Map<String, String> = ['WF_PLUGIN_ROOT' => root];
			line.files[REVIEW_FILE] = line.review('FIXES');
			function answers(changed: Map<String, String>, state: String, says: String): Void {
				final context: Map<String, String> = [
					'fix_reviewed_sha' => line.tip,
					'reviewed_sha' => line.tip,
					'fixes' => '1. [docs] name the flag\n2. [report] the report names another',
					'refused' => ''
				];
				for (key => value in changed) context[key] = value;
				final vars: JValue = JObject([JValueTools.entry('context', WorkflowExec.object(context))]);
				line.files[ProseRound.FILE] = JValueWriter.write(JObject([JValueTools.entry('vars', vars)]));
				line.publish(BRANCH);
				goes(state, line, 'cloud_result', says, env);
			}
			answers([], 'look_route', '2\n176895\n40000\nFIXES answered in prose, no re-review\n');
			answers(['refused' => 'more than prose changed'], 'cloud_ask', 'FIXES ${line.tip}\': more than prose changed');
			answers(['fix_reviewed_sha' => line.base], 'cloud_ask', 'answers the review of ${line.base}');
			answers(['reviewed_sha' => line.base], 'cloud_ask', 'was let through at ${line.base}, the gate judged ${line.tip}');
			answers(['fixes' => '1. [docs] name the flag\n2. test the flag'], 'cloud_ask', 'asks for more than prose');
			env['WF_PLUGIN_ROOT'] = '${line.tree}-no-engine';
			answers([], 'cloud_ask', 'the workflow engine here did not read the tags of the FIXES list');
			env['WF_PLUGIN_ROOT'] = root;
			line.files[ProseRound.FILE] = 'no document';
			line.publish(BRANCH);
			goes('cloud_ask', line, 'cloud_result', 'does not read', env);
			line.files.remove(ProseRound.FILE);
			line.publish(BRANCH);
			goes('cloud_ask', line, 'cloud_result', 'there is no ${ProseRound.FILE}', env);
			final verdict: Null<String> = line.states['cloud_result']?.contextSet['verdict'];
			utest.Assert.equals('{{stdout_lines.3}}', verdict, 'the line the verdict is printed on');
		}));
	}

	/** What a review learned reaches the slice's logs, where the land and the cleanup read it; what an earlier result left there goes. */
	@:pin('guard')
	public function testWhatTheReviewLearnedGoesToTheLogsAndReplacesTheEarlierOnes(): Void {
		withLine(line -> {
			final learned: Map<String, String> = [
				'review-lessons.json' => '{"lessons":[]}',
				'probe-additions.json' => '{"invocations":[]}',
				'review-probe/fx/a b.hx' => 'class B {}\n'
			];
			for (name => text in learned) line.files[name] = text;
			line.publish(BRANCH);
			goes('look_route', line, 'cloud_result');
			for (name => text in learned) {
				final file: String = '${line.tree}-logs/$name';
				utest.Assert.equals(text, FileSystem.exists(file) ? File.getContent(file) : null, name);
				line.files.remove(name);
			}
			line.publish(BRANCH);
			goes('look_route', line, 'cloud_result');
			for (name => _ in learned) utest.Assert.isFalse(FileSystem.exists('${line.tree}-logs/$name'), '$name of the earlier result');
		});
	}

	/** The branch is data of another machine: a link in it could lead a later reader of the logs anywhere. */
	@:pin('guard')
	public function testALinkAmongTheReturnedProbesIsPlainText(): Void {
		withLine(line -> {
			line.files['probe-additions.json'] = '{"invocations":[]}';
			line.files['review-probe/A.hx'] = 'class A {}\n';
			line.publish(BRANCH);
			TempDir.with(scratch -> {
				final copy: String = scratch.file('copy');
				git(line.project, [
					'clone',
					'-q',
					'-b',
					BRANCH,
					asked(line.project, ['remote', 'get-url', 'origin']),
					copy
				]);
				Command.of(['ln', '-s', '../report.md', 'review-probe/link']).at(copy).check();
				LiveGitTree.commit(copy, 'a link');
				git(copy, ['push', '-q', 'origin', 'HEAD']);
			});
			goes('look_route', line, 'cloud_result');
			utest.Assert.equals('../report.md', File.getContent('${line.tree}-logs/review-probe/link'));
		});
	}

	/** The review the other tests of a cloud result read, `dev cloud-result`'s own among them, has the form `slice-review` gives one. */
	@:pin('control')
	@:killer('M-CLOUD-RESULT-FIXTURE-REVIEW-FORM')
	public function testTheReviewOfTheFixtureIsTheOneSliceReviewFiles(): Void {
		WorkflowExec.withEngine(root -> TempDir.with(scratch -> {
			final tree: String = LiveGitTree.make(scratch);
			final tip: String = asked(tree, ['rev-parse', 'HEAD']);
			for (verdict in ['MERGE', 'FIXES', 'REJECT']) {
				final filed: JValue = WorkflowExec.run(root, '.claude/workflows/slice-review.yaml', 'write_review', {
					cwd: tree,
					env: [],
					visits: [],
					context: [
						'review_lessons' => '',
						'review_text' => CloudResultFixture.prose(verdict),
						'review_tip' => tip,
						'verdict' => verdict
					]
				});
				utest.Assert.equals('finish', JValueTools.stringAt(filed, 'target'), WorkflowExec.printed(filed, 'stderr'));
				final text: String = File.getContent('$tree-logs/$REVIEW_FILE');
				utest.Assert.equals(text, CloudResultFixture.review(tree, tip, verdict));
			}
		}));
	}

	/** Runs `state` for `line` and asserts the state it leads to and what it says on the way. */
	private static function goes(expected: String, line: CloudLine, state: String, says: String = '', ?env: Map<String, String>): Void {
		final ran: Result = line.run(state, env ?? []);
		final from: Null<WorkflowState> = line.states[state];
		utest.Assert.equals(expected, from == null ? null : WorkflowStates.nextOf(from, ran.status ?? -1), ran.out + ran.err);
		utest.Assert.stringContains(says, ran.out);
	}

	/** Where the worker's entry goes for the branch in `tree`, which has no recorded baseline. */
	private static function baselineAfter(state: Null<WorkflowState>, tree: String): Null<String> {
		return state == null ? null : WorkflowStates.nextOf(state, WorkflowStates.shell(state).at(tree).run().status ?? -1);
	}

	/** Asserts that the line's worktree stands on its branch and holds the gated change over the gate's base. */
	private static function holdsTheSlice(line: CloudLine): Void {
		utest.Assert.equals(LOCAL, asked(line.tree, ['symbolic-ref', '--short', 'HEAD']));
		utest.Assert.equals(line.base, asked(line.tree, ['rev-parse', 'HEAD^']));
		utest.Assert.equals('class A { var gated: Int; }\n', File.getContent('${line.tree}/a.hx'));
	}

	/** What the state `cloud_round` reads of the session: the triage's list and the counts of the runs so far. */
	private static function roundOf(fixes: String): Map<String, String> {
		return [
			'FIXES' => fixes,
			'ROUNDS' => '2',
			'TOKENS_WORKER' => '176895',
			'TOKENS_REVIEW' => '40000'
		];
	}

	/** Puts the returned files where `cloud_result` leaves them. */
	private static function returned(line: CloudLine): Void {
		for (name => text in line.files) File.saveContent('${line.tree}-cloud/$name', text);
	}

	/** Puts a stand-in for `program` before the machine's own. */
	private static function shim(line: CloudLine, program: String, text: String): Void {
		final file: String = '${line.shims}/$program';
		File.saveContent(file, text);
		Command.of(['chmod', '+x', file]).check();
	}

	private static function git(tree: String, words: Array<String>): Void {
		Command.of(['git'].concat(words)).at(tree).check();
	}

	/** The record a green gate of `tip` over `base` leaves, as the gate writes it. */
	private static function recordOf(base: String, tip: String, sweep: Null<String>): String {
		return TempDir.with(dir -> {
			final file: String = dir.file(GateReuse.FILE);
			CloudResultFixture.record(file, base, tip, true, sweep);
			return File.getContent(file);
		});
	}

	/** Gives `body` a line whose slice was gated in another clone and whose directory says so; nothing is published yet. */
	private static function withLine(body: (line: CloudLine) -> Void, ?pos: PosInfos): Void {
		WorkflowStates.with(
			PIPELINE, states -> TempDir.with(scratch -> {
				final project: String = LiveGitTree.make(scratch);
				final cloud: String = scratch.file('cloud');
				final origin: String = scratch.file('origin.git');
				final shims: String = scratch.file('shims');
				final tree: String = scratch.file('wt/$LINE');
				Command.of(['git', 'init', '-q', '--bare', origin]).check();
				git(project, ['remote', 'add', 'origin', origin]);
				git(project, ['config', 'user.name', 'Here']);
				git(project, ['config', 'user.email', 'here@example.invalid']);
				Command.of(['git', 'clone', '-q', project, cloud]).check();
				git(cloud, ['checkout', '-q', '-b', LOCAL]);
				File.saveContent('$cloud/a.hx', 'class A { var gated: Int; }\n');
				LiveGitTree.commit(cloud, 'slice');
				for (dir in [shims, '$tree-cloud']) FileSystem.createDirectory(dir);
				final base: String = asked(project, ['rev-parse', 'HEAD']);
				final tip: String = asked(cloud, ['rev-parse', 'HEAD']);
				final files: Map<String, String> = [
					RUN => 'RESULT: READY\n$COUNTS',
					LandCloud.PATCH => Command.of(['git', 'format-patch', '-1', '--stdout', '--binary']).at(cloud).text(),
					GateReuse.FILE => recordOf(base, tip, '/elsewhere/${GateReuse.SWEEP}'),
					GateReuse.SWEEP => '{}',
					'report.md' => 'report\n',
					REVIEW_FILE => CloudResultFixture.review(cloud, tip, 'MERGE'),
					TABLE => 'PASS\n',
					'lessons.json' => '{"lessons":[]}'
				];
				body({
					project: project,
					tree: tree,
					base: base,
					tip: tip,
					files: files,
					shims: shims,
					states: states,
					review: verdict -> CloudResultFixture.review(cloud, tip, verdict),
					publish: name -> TempDir.with(result -> {
						Command.of(['git', 'init', '-q', '-b', 'result', result.path]).check();
						for (file => text in files) {
							final target: String = result.file(file);
							FileSystem.createDirectory(Path.directory(target));
							File.saveContent(target, text);
						}
						LiveGitTree.commit(result.path, 'result');
						git(result.path, ['push', '-q', '--force', origin, 'HEAD:refs/heads/$name']);
					}),
					run: (name, env) -> {
						var command: Command = WorkflowStates.shell(WorkflowStates.named(states, name))
							.at(project)
							.env('PATH', '$shims:${Sys.getEnv('PATH') ?? ''}')
							.env('TMPDIR', scratch.path)
							.env('WF_PROJECT_ROOT', project)
							.env('WT_ROOT', scratch.file('wt'))
							.env('SLICE', LINE)
							.env('WT', tree)
							.env('CLOUD_REVIEW', '')
							.env('GATE_FLAGS', '')
							.env('LAND_RESOLVE', '');
						for (key => value in env) command = command.env(key, value);
						return command.run();
					}
				});
			}),
			pos
		);
	}

	/** What git answers in `tree`, without the last line break. */
	private static function asked(tree: String, words: Array<String>): String {
		return Command.of(['git'].concat(words)).at(tree).lines().join('\n');
	}

}
