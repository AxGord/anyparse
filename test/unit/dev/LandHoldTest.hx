package unit.dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import anyparse.proc.Sleep;
import dev.Battery;
import dev.Land;
import dev.LandArgs;
import dev.LandHold;
import dev.LandLock;
import dev.LandStrays;
import devkit.Args.UsageError;
import devkit.Cmd.cmd;
import devkit.ExecLedger;
import devkit.Summary;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import unit.dev.WorkflowStates.WorkflowState;

using StringTools;
using Lambda;

/** What a `dev land` run that takes the lock itself left behind. */
private typedef Landing = {

	final status: Int;
	final output: String;

	/** The subjects of main's commits, newest first. */
	final main: Array<String>;

	/** The same as the lock's holder read them before it let the lock go; empty when it never had it. */
	final atRelease: Array<String>;

	final builds: Int;

	/** The commits whose whole suite the land started. */
	final suites: Array<String>;

	/** The arguments the pool's command was asked with. */
	final asked: String;

	/** The rows the land left in the exec ledger. */
	final rows: Array<LedgerRow>;

}

/**
 * `dev land --lock-wait`: the landing takes the `anyparse-land` lock in its own process around every step it runs, and its wait
 * is a step of the table and a row of the ledger.
 */
@:nullSafety(Strict) final class LandHoldTest extends Test {

	private static inline final WAITED_MS: Float = 900;
	private static inline final WORK_MS: Int = 2500;

	/** More asks than a paced wait of one second makes, its pause being half of one. */
	private static inline final MANY_ASKS: Int = 10;

	/** The whole wait of a landing that lets another go first, in seconds: more than a slow machine needs. */
	private static inline final WAIT_SECONDS: Int = 60;

	/** What goes first ends past this many milliseconds: a whole second, which no rounding of the seconds left hides. */
	private static inline final FIRST_GOES_MS: Int = 1000;

	private static final BRANCH: String = 'batch/hxqb-S1';
	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';

	@:pin('control')
	@:killer('M-LAND-HOLD-SKIPPED')
	public function testTheStepsStartAfterTheGrantAndMainHasMovedBeforeTheRelease(): Void {
		final run: Landing = land(repo -> [commitOn(repo, 'taken meanwhile')]);
		Assert.equals(0, run.status, run.output);
		Assert.same(['side', 'taken meanwhile', 'base'], run.main, 'the candidate grew from the main of the grant');
		Assert.same(run.main, run.atRelease, 'the lock is held until main has moved');
		Assert.stringContains('--lock ${LandLock.NAME} --wait-timeout 20 --label land S1', run.asked);
	}

	@:pin('control')
	@:killer('M-LAND-HOLD-WAIT-UNREAD')
	public function testTheWaitIsARowOfItsOwnAheadOfTheSteps(): Void {
		// longer than the wait `LandLock.hold` keeps silent about, however fast the stand-in starts
		final run: Landing = land(_ -> ['sleep 2']);
		Assert.equals(0, run.status, run.output);
		final first: Null<LedgerRow> = run.rows[0];
		Assert.equals(LandHold.STEP, first?.row);
		Assert.equals('land', first?.phase);
		Assert.isTrue((first?.wallMs ?? 0) >= WAITED_MS, 'the wait is the row\'s wall: ${first?.wallMs}');
		Assert.equals(1, run.rows.count(row -> row.row == LandHold.STEP));
		Assert.stringContains('waiting for the ${LandLock.NAME} lock', run.output);
	}

	@:pin('control')
	@:killer('M-LAND-HOLD-BUSY-IS-A-FAILURE')
	public function testALockNotFreeInTimeLandsNothingAndExitsBusy(): Void {
		final run: Landing = land(_ -> ['exit ${LandLock.BUSY}']);
		Assert.equals(LandLock.BUSY, run.status, run.output);
		Assert.same(['base'], run.main);
		Assert.equals(0, run.builds);
		Assert.stringContains('a landing holds the ${LandLock.NAME} lock for more than 20 s', run.output);
		Assert.same([LandHold.STEP], run.rows.map(row -> row.row));
	}

	@:pin('control')
	@:killer('M-LAND-STRAYS-UNREAD', 'M-LAND-STRAYS-UNNAMED')
	public function testAFileWrittenInMainDuringTheWaitStopsTheLandAndIsNamed(): Void {
		final run: Landing = land(repo -> [
			'mkdir -p \'$repo/src\' && echo x > \'$repo/src/stray one.txt\'',
			'echo x > \'$repo/two.txt\''
		]);
		Assert.equals(LandStrays.EXIT, run.status, run.output);
		for (path in ['src/', 'two.txt']) Assert.stringContains('\nstray $path', run.output);
		Assert.same(['base'], run.main);
		Assert.equals(0, run.builds);
		Assert.same([LandHold.STEP, LandStrays.STEP], run.rows.map(row -> row.row));
	}

	public function testACheckoutGitCannotListIsNoCleanOne(): Void {
		TempDir.with(dir -> {
			final strays: LandStrays = new LandStrays(dir.file('no-checkout'), []);
			Assert.isTrue(strays.check().match(NotRun(_)));
			Assert.isFalse(strays.found);
		});
	}

	/** A landing waits for another one, whose whole suite may end red meanwhile: the record it leaves refuses this one. */
	public function testASuiteThatEndedRedDuringTheWaitRefusesTheLand(): Void {
		final run: Landing = land(repo -> {
			final records: String = '$repo/../cache/post-land';
			['mkdir -p \'$records\'', 'echo FAILED > \'$records/abc12345.red\''];
		});
		Assert.equals(1, run.status, run.output);
		Assert.stringContains('abc12345', run.output);
		Assert.equals('post-red', run.rows[run.rows.length - 1].row);
		Assert.same(['base'], run.main);
		Assert.equals(0, run.builds);
	}

	/** The run another landing started may die during the wait: this one starts it again and lands. */
	public function testASuiteLostDuringTheWaitIsStartedAgainByTheLand(): Void {
		final run: Landing = land(repo -> {
			final records: String = '$repo/../cache/post-land';
			['mkdir -p \'$records\'', 'echo log > \'$records/abc12345.running\''];
		});
		Assert.equals(0, run.status, run.output);
		Assert.same(['abc12345'], run.suites);
		Assert.same(['side', 'base'], run.main);
	}

	public function testAFileGoneBeforeTheGrantStopsNothing(): Void {
		final run: Landing = land(repo -> {
			final passing: String = '$repo/passing.txt';
			File.saveContent(passing, 'x\n');
			['rm \'$passing\''];
		});
		Assert.equals(0, run.status, run.output);
		Assert.same(['side', 'base'], run.main);
	}

	public function testAPoolThatFailsIsAFailedLandNotABusyOne(): Void {
		final run: Landing = land(_ -> ['echo no pool >&2', 'exit 3']);
		Assert.equals(1, run.status, run.output);
		Assert.same(['base'], run.main);
		Assert.equals(0, run.builds);
		Assert.stringContains('no pool', run.output);
	}

	@:pin('control')
	@:killer('M-LAND-LOCK-WORK-BOUND-IGNORED')
	public function testTheHolderLivesAsLongAsTheWorkItIsToldOf(): Void {
		Assert.same([], held(WORK_MS * 2), 'nothing is said of a lock held to the end');
	}

	@:pin('control')
	@:killer('M-LAND-LOCK-LOSS-SILENT')
	public function testALockThatEndedBeforeTheWorkIsSaid(): Void {
		final said: Array<String> = held(1);
		Assert.equals(1, said.length);
		Assert.stringContains('lock ended before the work under it did', said[0] ?? '');
	}

	/** What goes first is read from live processes, so a wait that asked without a pause would start them by the thousand. */
	@:pin('control')
	@:killer('M-LAND-LOCK-BLOCKED-POLL-SPINS')
	public function testAWaitForWhatGoesFirstAsksAtAMeasuredPace(): Void {
		TempDir.with(dir -> {
			var asks: Int = 0;
			var worked: Bool = false;
			Assert.raises(
				() -> LandLock.holdUnless(LockRunner.at(dir, []), 1, 'test', line -> {}, () -> {
					asks++;
					'another';
				}, () -> worked = true),
				LandLockBusy
			);
			Assert.isFalse(worked);
			Assert.isTrue(asks > 1 && asks < MANY_ASKS, 'asked $asks times within a second');
		});
	}

	@:pin('control')
	@:killer('M-LAND-ARGS-LOCK-WAIT-UNREAD')
	public function testTheWaitIsReadAndNoOptionTakesNoLock(): Void {
		Assert.equals(30, new LandArgs([LandHold.OPTION, '30', BRANCH]).lockWait);
		Assert.equals(0, new LandArgs([LandHold.OPTION, '0', BRANCH]).lockWait, 'only a lock that is free is taken');
		Assert.isNull(new LandArgs([BRANCH]).lockWait);
		for (wrong in ['soon', '-1', '4h']) Assert.raises(() -> new LandArgs([LandHold.OPTION, wrong, BRANCH]), UsageError);
	}

	/** An engine that held the lock for an exec that asks for it too would leave the land waiting for its own caller. */
	@:pin('guard')
	public function testThePipelineLeavesTheLockToTheLand(): Void {
		WorkflowStates.with(PIPELINE, states -> {
			final land: WorkflowState = WorkflowStates.named(states, 'land');
			Assert.stringContains('dev.js land "batch/hxqb-$$SLICE" ${LandHold.OPTION} ', land.fields['command'] ?? '');
			Assert.same(JArray([JString('${LandLock.NAME}-{{context.slice}}')]), JValueTools.at(land.loaded, 'resource.locks'));
			Assert.equals('50', JValueTools.text(JValueTools.at(land.loaded, 'resource.priority')));
			Assert.equals('land_timeout', WorkflowStates.nextOf(land, LandLock.BUSY));
			Assert.equals('land_stray', WorkflowStates.nextOf(land, LandStrays.EXIT));
		});
	}

	@:pin('control')
	@:killer('M-LAND-HOLD-TAKER-DROPPED')
	public function testTheCommandAsksForTheLockBeforeItLooksAtTheBranch(): Void {
		TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			FileSystem.createDirectory(repo);
			git(repo, ['init', '-q', '-b', 'main']);
			git(repo, ['commit', '-q', '--allow-empty', '-m', 'base']);
			final plugin: String = engineAt(dir, 'plugin', ['exit ${LandLock.BUSY}']);
			final argv: Array<String> = [BRANCH, Land.NO_BATTERY, '--repo', repo, '--logs', dir.file('logs')];
			CliFixture.withEnv('WF_PLUGIN_ROOT', plugin, () -> {
				Assert.equals(LandLock.BUSY, Land.main(argv.concat([LandHold.OPTION, '5'])));
				Assert.stringContains('--wait-timeout 5 --label land S1', File.getContent(dir.file('args')));
				File.saveContent('$repo/stray.txt', 'x\n');
				Assert.equals(1, Land.main(argv), 'without the option the steps run under the caller\'s lock, and there is no such branch');
			});
		});
	}

	public function testWhatTheWorkThrewIsNoRefusalOfTheLock(): Void {
		final summary: Summary = new Summary();
		final hold: LandHold = new LandHold((say, work) -> work(), () -> null, summary, line -> {});
		Assert.raises(() -> hold.during(() -> throw new LandLockBusy('thrown by the work')), LandLockBusy);
		Assert.isFalse(hold.busy);
		Assert.equals(1, summary.steps().length);
		Assert.isTrue(summary.passed(), 'the lock was granted');
	}

	public function testOutsideAWorkflowTheInstalledEngineGivesTheLock(): Void {
		TempDir.with(dir -> {
			final installed: String = engineAt(dir, '.claude/plugins/cache/market/workflow/0.1.0', []);
			CliFixture.withEnvironment(
				['WF_PLUGIN_ROOT' => null, 'HOME' => dir.path],
				() -> Assert.equals(Path.join([installed, 'scripts', 'wf-run']), LandLock.installed())
			);
		});
	}

	/** Both waits share the one budget the caller gave, so nobody waits longer than it was told to. */
	@:pin('control')
	@:killer('M-LAND-LOCK-WAITS-HAVE-A-BUDGET-EACH')
	public function testTheWaitForTheLockGetsWhatTheWaitForWhatGoesFirstLeft(): Void {
		TempDir.with(dir -> {
			final budgets: String = dir.file('budgets');
			final wfRun: String = LockRunner.at(dir, ['echo "$4" >> \'$budgets\'']);
			var asked: Null<Float> = null;
			LandLock.holdUnless(wfRun, WAIT_SECONDS, 'test', line -> {}, () -> {
				final now: Float = Date.now().getTime();
				final since: Float = asked ?? now;
				asked = since;
				now - since > FIRST_GOES_MS ? null : 'another';
			}, () -> {});
			final waits: Array<Null<Int>> = File.getContent(budgets).rtrim().split('\n').map(Std.parseInt);
			Assert.equals(2, waits.length);
			Assert.equals(WAIT_SECONDS, waits[0]);
			Assert.isTrue((waits[1] ?? WAIT_SECONDS) < WAIT_SECONDS, 'the second wait was for ${waits[1]} s');
		});
	}

	/** A workflow engine at `root` under `dir` whose `wf-run` is the stand-in `LockRunner.at` makes; answers its root. */
	private static function engineAt(dir: TempDir, root: String, held: Array<String>, ?ending: Array<String>): String {
		final scripts: String = dir.file('$root/scripts');
		FileSystem.createDirectory(scripts);
		FileSystem.rename(LockRunner.at(dir, held, ending), Path.join([scripts, 'wf-run']));
		return dir.file(root);
	}

	/** What `LandLock.hold` says over work of `WORK_MS` that it was told takes at most `bound` seconds. */
	private static function held(bound: Int): Array<String> {
		return TempDir.with(dir -> {
			final said: Array<String> = [];
			LandLock.hold(LockRunner.at(dir, []), 0, 'test', line -> said.push(line), () -> Sleep.pause(WORK_MS), bound);
			said;
		});
	}

	/** A one-file slice landed while another holds the lock and runs what `before` answers for the repository. */
	private static function land(before: (repo: String) -> Array<String>): Landing {
		return TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			FileSystem.createDirectory(repo);
			git(repo, ['init', '-q', '-b', 'main']);
			File.saveContent('$repo/.gitignore', 'bin/*.out\n');
			git(repo, ['add', '.']);
			git(repo, ['commit', '-q', '-m', 'base']);
			git(repo, ['checkout', '-q', '-b', BRANCH]);
			File.saveContent('$repo/b.txt', 'b\n');
			git(repo, ['add', '.']);
			git(repo, ['commit', '-q', '-m', 'side']);
			git(repo, ['checkout', '-q', 'main']);
			final cache: String = dir.file('cache');
			final logs: String = dir.file('logs');
			for (made in [cache, logs]) FileSystem.createDirectory(made);
			final last: String = dir.file('at-release');
			final plugin: String = engineAt(dir, 'plugin', before(repo), ['git -C \'$repo\' log --format=%s > \'$last\'']);
			final printed: Array<String> = [];
			final started: Array<String> = [];
			var builds: Int = 0;
			var status: Int = -1;
			CliFixture.withEnv(
				'WF_PLUGIN_ROOT', plugin,
				() -> status = Land.land({
					repo: repo,
					branch: BRANCH,
					logs: logs,
					message: null,
					lock: LandHold.ofPool('land S1', 20, repo),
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
						Passed;
					},
					format: { rewrite: (tree, files) -> Passed, changes: (tree, base, files) -> '', settled: (tree, files) -> Passed },
					exec: (words, tree, log) -> {
						if (words.contains('--repo')) File.saveContent('$cache/${Battery.keyOf(repo, 'HEAD')}-suite.txt', '1 2\n');
						Passed;
					},
					merged: Land.mergedPaths,
					postLand: (_, sha, _, suite) -> {
						if (suite) started.push(sha);
						return Passed;
					},
					print: line -> printed.push(line)
				})
			);
			final landed: Landing = {
				status: status,
				output: printed.join('\n'),
				main: cmd('git -C $repo log --format=%s').run().lines(),
				atRelease: FileSystem.exists(last) ? cmd('cat $last').run().lines() : [],
				builds: builds,
				suites: started,
				asked: File.getContent(dir.file('args')),
				rows: ExecLedger.under(cache).rows()
			};
			landed;
		});
	}

	/** The shell line that commits a new file to `repo` with the message `subject`. */
	private static function commitOn(repo: String, subject: String): String {
		return 'echo c > \'$repo/c.txt\' && git -C \'$repo\' add c.txt && '
			+ 'git -c user.name=other -c user.email=other@example.com -c commit.gpgsign=false -C \'$repo\' commit -q -m \'$subject\'';
	}

	private static function git(repo: String, words: Array<String>): Void {
		cmd('git -c user.name=land -c user.email=land@example.com -c commit.gpgsign=false -C $repo $words').run().check();
	}

}
