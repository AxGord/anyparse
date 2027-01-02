package unit.dev;

import dev.Battery;
import dev.Land;
import dev.LandCandidate;
import dev.LandHold;
import dev.LandLock;
import dev.LandTrain;
import devkit.Cmd.cmd;
import devkit.ExecLedger;
import devkit.Summary.Outcome;
import haxe.Exception;
import haxe.io.Path;
import js.Node;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/** What happens while a landing runs, each step passing when absent. */
private typedef Steps = {

	/** Runs in the build of the candidate. */
	@:optional
	var build: () -> Void;

	/** The battery. */
	@:optional
	var judge: () -> Outcome;

	/** A step after main has moved. */
	@:optional
	var after: () -> Outcome;

	/** The seconds the landing waits for the lock it takes itself; absent for one under its caller's lock. */
	@:optional
	var wait: Int;

}

/** A scratch repository with a one-commit branch to land, and the landings it has on record. */
private typedef Scene = { final dir: TempDir; final repo: String; final train: LandTrain; }

/** What a landing answered. */
private typedef Landing = {

	final status: Int;
	final output: String;
	final builds: Int;

	/** The rows the landing left in the exec ledger, by name. */
	final rows: Array<String>;

}

/**
 * `dev.LandTrain` around `dev land`: the record a landing keeps of itself, how the others read it, and who goes first when a landing
 * opens while another one is in flight or a commit waits. How a commit waits for a landing is in `MainCommitTest`.
 */
@:nullSafety(Strict) final class LandTrainTest extends Test {

	private static final BRANCH: String = 'batch/hxqb-S1';

	@:pin('control')
	@:killer('M-LAND-TRAIN-NEVER-OPENS', 'M-LAND-TRAIN-MADE-UNSAID', 'M-LAND-TRAIN-JUDGED-UNSAID', 'M-LAND-TRAIN-LANDED-READS-FAILED')
	public function testALandingIsOnRecordFromBeforeItsFirstStepToWhatMainGot(): Void {
		inScene(scene -> {
			final base: String = head(scene.repo);
			final seen: Array<LandRecord> = [];
			function look(): Outcome {
				for (record in scene.train.records()) seen.push(record);
				return Passed;
			}
			final run: Landing = land(scene, { build: look, judge: look, after: look });
			Assert.equals(0, run.status, run.output);
			Assert.same(['open', 'open', 'judged'], seen.map(record -> '${record.state}'));
			Assert.isNull(seen[0]?.candidate);
			final landed: String = head(scene.repo);
			Assert.equals(landed, seen[1]?.candidate);
			final last: Array<LandRecord> = scene.train.records();
			Assert.equals(1, last.length);
			Assert.equals('S1', last[0]?.slice);
			Assert.equals(Node.process.pid, last[0]?.pid);
			Assert.equals(base, last[0]?.stands);
			Assert.equals(Landed, last[0]?.state);
			Assert.equals(landed, last[0]?.landed);
			Assert.isNull(scene.train.inFlight());
			Assert.equals('', cmd('git -C ${scene.repo} status --porcelain').run().out, 'the records are no files of the checkout');
		});
	}

	public function testALandingThatStopsIsOnRecordAsFailed(): Void {
		inScene(scene -> {
			Assert.equals(1, land(scene, { judge: () -> Failed('the battery is red') }).status);
			final last: Null<LandRecord> = scene.train.records()[0];
			Assert.equals(LandState.Failed, last?.state);
			Assert.isNull(last?.landed);
		});
	}

	@:pin('control')
	@:killer('M-LAND-TRAIN-LANDED-READS-FAILED')
	public function testALandingWhoseLastStepsFailIsStillLanded(): Void {
		inScene(scene -> {
			Assert.equals(1, land(scene, { after: () -> Failed('after main has moved') }).status);
			final last: Null<LandRecord> = scene.train.records()[0];
			Assert.equals(Landed, last?.state);
			Assert.equals(head(scene.repo), last?.landed);
		});
	}

	@:pin('control')
	@:killer('M-LAND-TRAIN-THROW-LEAVES-OPEN')
	public function testAThrowEndsTheRecordToo(): Void {
		inScene(scene -> {
			final candidate: LandCandidate = new LandCandidate(scene.repo, scene.dir.file('candidate'));
			Assert.raises(() -> scene.train.during('S1', candidate, () -> throw new Exception('a step died')), Exception);
			Assert.equals(LandState.Failed, scene.train.records()[0]?.state);
		});
	}

	@:pin('control')
	@:killer('M-LAND-TRAIN-DEAD-IN-FLIGHT', 'M-LAND-TRAIN-OLD-BELIEVED')
	public function testARecordIsInFlightOnlyWhileItsProcessCanStillBeTheLanding(): Void {
		inScene(scene -> {
			final mine: Int = Node.process.pid;
			LandTrainSeam.landing(scene.train, 'DEAD', 99999999);
			LandTrainSeam.landing(scene.train, 'OLD', mine, Judged, (LandHold.HELD_SECONDS + 60) * 1000.0);
			LandTrainSeam.landing(scene.train, 'DONE', mine, Landed);
			Assert.isNull(scene.train.inFlight());
			Assert.same(['DEAD failed', 'DONE landed', 'OLD failed'], states(scene.train));
			LandTrainSeam.landing(scene.train, 'LIVE', mine, Judged);
			Assert.stringContains('LIVE', scene.train.inFlight() ?? '');
		});
	}

	public function testWhatIsNoRecordStopsNobody(): Void {
		inScene(scene -> {
			FileSystem.createDirectory(scene.train.landings);
			File.saveContent('${scene.train.landings}/S0-1.json', '{"slice":');
			Assert.same([], scene.train.records());
			Assert.isNull(scene.train.ahead());
		});
	}

	@:pin('control')
	@:killer('M-LAND-TRAIN-PRUNES-STOOD', 'M-LAND-TRAIN-PRUNES-NONE')
	public function testAnEndedRecordGoesWhenTheNextLandingOpensUnlessOneInFlightStandsOnIt(): Void {
		inScene(scene -> {
			final mine: Int = Node.process.pid;
			LandTrainSeam.landing(scene.train, 'GONE', mine, Landed);
			LandTrainSeam.landing(scene.train, 'STOOD', mine, Failed);
			LandTrainSeam.landing(scene.train, 'DEAD', 99999999);
			LandTrainSeam.landing(scene.train, 'STACKED', mine, Open, 0, 'STOOD-candidate');
			scene.train.during('S1', new LandCandidate(scene.repo, scene.dir.file('candidate')), () -> {});
			Assert.same(['S1 failed', 'STACKED open', 'STOOD failed'], states(scene.train));
		});
	}

	@:pin('control')
	@:killer('M-LAND-HOLD-AHEAD-IGNORED', 'M-LAND-TRAIN-AHEAD-FORGETS-COMMIT')
	public function testUnderItsCallersLockALandingStopsAtOnceWhenAnotherNeedsThatLock(): Void {
		inScene(scene -> {
			final base: String = head(scene.repo);
			final mine: Int = Node.process.pid;
			final plants: Map<String, () -> Void> = [
				'${scene.train.landings}/S0-$mine.json' => LandTrainSeam.landing.bind(scene.train, 'S0', mine, Judged, 0, 'base'),
				'${scene.train.commits}/$mine.json' => LandTrainSeam.commit.bind(scene.train, 'changelog', mine)
			];
			for (file => plant in plants) {
				plant();
				final text: String = File.getContent(file);
				final run: Landing = land(scene, {});
				Assert.equals(LandLock.BUSY, run.status, run.output);
				Assert.equals(0, run.builds);
				Assert.same([LandHold.STEP], run.rows);
				Assert.equals(text, File.getContent(file), 'what was there is not touched');
				Assert.equals(base, head(scene.repo));
				FileSystem.deleteFile(file);
			}
			Assert.same([], scene.train.records(), 'a landing that never ran leaves no record');
			Assert.equals(0, land(scene, {}).status);
		});
	}

	/** The process the mark names ends when the landing lets the lock go, as a commit that took its turn does. */
	@:pin('control')
	@:killer('M-LAND-HOLD-COMMIT-NOT-LET-FIRST')
	public function testALandingThatOpensLetsTheWaitingCommitGoFirst(): Void {
		inScene(scene -> {
			final taken: String = scene.dir.file('taken');
			LandTrainSeam.commit(scene.train, 'changelog', LandTrainSeam.until(taken));
			final grants: String = scene.dir.file('grants');
			final run: Landing = withRunner(
				scene.dir, ['echo granted >> \'$grants\''], ['touch \'$taken\''],
				() -> land(scene, { wait: 60 })
			);
			Assert.equals(0, run.status, run.output);
			Assert.equals('granted\ngranted\n', File.getContent(grants), 'the lock was let go and taken again');
			Assert.stringContains('the commit of `changelog`', run.output);
			Assert.equals(1, run.rows.filter(row -> row == LandHold.STEP).length, 'both waits are one row');
		});
	}

	@:pin('control')
	@:killer('M-LAND-LOCK-BLOCKED-TIMEOUT-NOT-BUSY')
	public function testACommitThatNeverTakesItsTurnEndsTheWaitAsABusyLock(): Void {
		inScene(scene -> {
			LandTrainSeam.commit(scene.train, 'changelog', Node.process.pid);
			final run: Landing = withRunner(scene.dir, [], [], () -> land(scene, { wait: 1 }));
			Assert.equals(LandLock.BUSY, run.status, run.output);
			Assert.equals(0, run.builds);
			Assert.stringContains('waits to go on main first, for more than 1 s', run.output);
		});
	}

	public function testEveryWorktreeOfARepositoryReadsTheSameRecords(): Void {
		inScene(scene -> {
			final other: String = scene.dir.file('other');
			cmd('git -C ${scene.repo} worktree add --quiet --detach $other').run().check();
			Assert.equals(scene.train.landings, new LandTrain(other).landings);
		});
	}

	@:pin('control')
	@:killer('M-LAND-TRAIN-DEAD-MARK-STAYS', 'M-LAND-TRAIN-LIVE-MARK-PRUNED')
	public function testTheMarkOfADeadCommitGoesWhenTheNextLandingOpensAndALiveOneStays(): Void {
		inScene(scene -> {
			final mine: Int = Node.process.pid;
			LandTrainSeam.commit(scene.train, 'dead', 99999999);
			LandTrainSeam.commit(scene.train, 'live', mine);
			scene.train.during('S1', new LandCandidate(scene.repo, scene.dir.file('candidate')), () -> {});
			Assert.same(['$mine.json'], FileSystem.readDirectory(scene.train.commits));
		});
	}

	/** `<slice> <state>` of every landing on record. */
	private static function states(train: LandTrain): Array<String> {
		return train.records().map(record -> '${record.slice} ${record.state}');
	}

	/** `run` with the pool's `wf-run` of `LockRunner.at` in place of the installed one. */
	private static function withRunner(dir: TempDir, held: Array<String>, ending: Array<String>, run: () -> Landing): Landing {
		final scripts: String = dir.file('plugin/scripts');
		FileSystem.createDirectory(scripts);
		FileSystem.rename(LockRunner.at(dir, held, ending), '$scripts/wf-run');
		final box: Array<Landing> = [];
		CliFixture.withEnv('WF_PLUGIN_ROOT', dir.file('plugin'), () -> box.push(run()));
		return box[0];
	}

	private static function inScene(body: Scene -> Void): Void {
		TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			FileSystem.createDirectory(repo);
			git(repo, ['init', '-q', '-b', 'main']);
			commit(repo, 'a.txt', 'base');
			git(repo, ['checkout', '-q', '-b', BRANCH]);
			commit(repo, 'b.txt', 'side');
			git(repo, ['checkout', '-q', 'main']);
			body({ dir: dir, repo: repo, train: new LandTrain(repo) });
		});
	}

	/** `dev land` of the scene's branch. */
	private static function land(scene: Scene, steps: Steps): Landing {
		final repo: String = scene.repo;
		final cache: String = scene.dir.file('cache');
		final logs: String = scene.dir.file('logs');
		for (made in [cache, logs]) FileSystem.createDirectory(made);
		File.saveContent('$cache/${Battery.keyOf(repo, 'HEAD')}-suite.txt', '1 2\n');
		final rowsBefore: Int = ExecLedger.under(cache).rows().length;
		final wait: Null<Int> = steps.wait;
		final printed: Array<String> = [];
		var builds: Int = 0;
		final status: Int = Land.land({
			repo: repo,
			branch: BRANCH,
			logs: logs,
			message: null,
			lock: wait == null ? null : LandHold.ofPool('land S1', wait, repo),
			battery: {
				allowBlast: false,
				snapshot: false,
				allow: [],
				full: false,
				leased: null,
				cache: cache,
				every: Land.FULL_EVERY
			},
			compile: (tree, log, _) -> {
				builds++;
				final build: Null<() -> Void> = steps.build;
				if (build != null) build();
				Passed;
			},
			format: { rewrite: (tree, files) -> Passed, changes: (tree, base, files) -> '', settled: (tree, files) -> Passed },
			probeFold: (tree, slice, note) -> {
				final after: Null<() -> Outcome> = steps.after;
				after == null ? Passed : after();
			},
			exec: (words, tree, log) -> {
				final judge: Null<() -> Outcome> = steps.judge;
				judge == null ? Passed : judge();
			},
			merged: Land.mergedPaths,
			print: line -> printed.push(line)
		});
		return {
			status: status,
			output: printed.join('\n'),
			builds: builds,
			rows: ExecLedger.under(cache).rows().slice(rowsBefore).map(row -> row.row)
		};
	}

	private static function head(repo: String): String {
		return cmd('git -C $repo rev-parse HEAD').run().check().out.trim();
	}

	/** `path` written and committed in `repo` as `subject`. */
	private static function commit(repo: String, path: String, subject: String): Void {
		FileSystem.createDirectory(Path.directory('$repo/$path'));
		File.saveContent('$repo/$path', '$subject\n');
		git(repo, ['add', '.']);
		git(repo, ['commit', '-q', '-m', subject]);
	}

	private static function git(repo: String, words: Array<String>): Void {
		cmd('git -c user.name=land -c user.email=land@example.com -c commit.gpgsign=false -C $repo $words').run().check();
	}

}
