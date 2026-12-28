package unit.dev;

import dev.CloudBrief;
import dev.GateReuse;
import dev.LandCloud;
import devkit.Command;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.dev.WorkflowRoutes.WorkflowState;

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

	/** The review of the gated commit with this verdict, as `slice-review` files it. */
	final review: (verdict: String) -> String;

	/** Pushes `files` as the branch `name` of `origin`. */
	final publish: (name: String) -> Void;

	/** Runs the command of a state of `slice-pipeline`, with these variables beside the line's own. */
	final run: (state: String, env: Map<String, String>) -> Result;

}

/**
 * A line sent to a cloud session goes from the claim to the land on what the session returned: the states' real commands run on
 * a scratch repository whose `origin` holds the result branch, and the review in it is filed by `slice-review`'s own state.
 */
@:nullSafety(Strict) final class CloudResultRouteTest extends Test {

	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final REVIEW: String = '.claude/workflows/slice-review.yaml';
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
			Assert.contains(name, CloudBrief.returned(), 'a session is not told to return $name');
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

	@:pin('guard')
	public function testOnlyALineWithItsDirectoryIsLookedForOnOrigin(): Void {
		withLine(line -> {
			goes('cloud_result', line, 'cloud_route', line.tree);
			FileSystem.deleteDirectory('${line.tree}-cloud');
			goes('prepare', line, 'cloud_route');
			utest.Assert.equals('cloud_route', WorkflowRoutes.statesOf(PIPELINE)['claim']?.transitions['prepare']);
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
		withLine(line -> {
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
			final baseline: Null<WorkflowState> = WorkflowRoutes.statesOf(WORKER)['baseline_kept'];
			utest.Assert.equals('rebaseline_start', baselineAfter(baseline, line.tree), 'never measured over the slice itself');
			git(line.tree, ['reset', '-q', '--hard', line.base]);
			utest.Assert.equals('isolate', baselineAfter(baseline, line.tree));
		});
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
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
		utest.Assert.equals('fix_tree', states['triage']?.transitions['fixes']);
		utest.Assert.equals('fix_tree', states['land_red_owner']?.cases['0']);
		utest.Assert.equals('owner_tree', states['owner_look']?.transitions['fix']);
		utest.Assert.equals('*fix_tree', states['owner_tree']?.fields['command']);
		utest.Assert.equals('owner_fix', states['owner_tree']?.fields['on_success']);
		utest.Assert.stringContains('If `worker_agent` is empty', states['owner_fix']?.text ?? '');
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

	/** Runs `state` for `line` and asserts the state it leads to and what it says on the way. */
	private static function goes(expected: String, line: CloudLine, state: String, says: String = '', ?env: Map<String, String>): Void {
		final ran: Result = line.run(state, env ?? []);
		final from: Null<WorkflowState> = WorkflowRoutes.statesOf(PIPELINE)[state];
		utest.Assert.equals(expected, from == null ? null : WorkflowRoutes.nextOf(from, ran.status ?? -1), ran.out + ran.err);
		utest.Assert.stringContains(says, ran.out);
	}

	/** Where the worker's entry goes for the branch in `tree`, which has no recorded baseline. */
	private static function baselineAfter(state: Null<WorkflowState>, tree: String): Null<String> {
		return state == null ? null : WorkflowRoutes.nextOf(
			state,
			Command.of(['sh', '-c', WorkflowRoutes.blockOf(state, 'command')])
				.at(tree)
				.run()
				.status
			?? -1
		);
	}

	/** Asserts that the line's worktree stands on its branch and holds the gated change over the gate's base. */
	private static function holdsTheSlice(line: CloudLine): Void {
		utest.Assert.equals(LOCAL, asked(line.tree, ['symbolic-ref', '--short', 'HEAD']));
		utest.Assert.equals(line.base, asked(line.tree, ['rev-parse', 'HEAD^']));
		utest.Assert.equals('class A { var gated: Int; }\n', File.getContent('${line.tree}/a.hx'));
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
			GateReuse.write(file, {
				tree: tip,
				base: base,
				tip: tip,
				passed: true,
				toolchain: '',
				node: '',
				fork: '',
				allow: [],
				rows: [],
				tests: 1,
				assertions: 1,
				impact: 1,
				sweep: sweep,
				timings: null,
				vouched: []
			});
			return File.getContent(file);
		});
	}

	/** The review of the commit in `tree` as `slice-review` files it. */
	private static function reviewOf(tree: String, tip: String, verdict: String): String {
		final writer: Null<WorkflowState> = WorkflowRoutes.statesOf(REVIEW)['write_review'];
		if (writer == null) return '';
		Command.of(['sh', '-c', WorkflowRoutes.blockOf(writer, 'command')])
			.at(tree)
			.env('REVIEW_LESSONS', '')
			.env('REVIEW_TEXT', 'session a1\n$verdict\nNotes: none, MERGE after them')
			.env('REVIEW_TIP', tip)
			.env('VERDICT', verdict)
			.check();
		return File.getContent('$tree-logs/$REVIEW_FILE');
	}

	/** Gives `body` a line whose slice was gated in another clone and whose directory says so; nothing is published yet. */
	private static function withLine(body: (line: CloudLine) -> Void): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
		TempDir.with(scratch -> {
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
				REVIEW_FILE => reviewOf(cloud, tip, 'MERGE'),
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
				review: verdict -> reviewOf(cloud, tip, verdict),
				publish: name -> TempDir.with(result -> {
					Command.of(['git', 'init', '-q', '-b', 'result', result.path]).check();
					for (file => text in files) File.saveContent(result.file(file), text);
					LiveGitTree.commit(result.path, 'result');
					git(result.path, ['push', '-q', '--force', origin, 'HEAD:refs/heads/$name']);
				}),
				run: (name, env) -> {
					final state: Null<WorkflowState> = states[name];
					var command: Command = Command.of([
						'sh',
						'-c',
						state == null ? 'echo "no such state"; exit 1' : WorkflowRoutes.blockOf(state, 'command')
					])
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
		});
	}

	/** What git answers in `tree`, without the last line break. */
	private static function asked(tree: String, words: Array<String>): String {
		return Command.of(['git'].concat(words)).at(tree).lines().join('\n');
	}

}
