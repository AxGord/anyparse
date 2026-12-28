package unit.dev;

import dev.MainPush;
import devkit.Args;
import devkit.Command;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.dev.ReleaseStandIn.StepRun;

using StringTools;

/** What `dev main-push --watch` makes of the CI of the main it pushed. */
@:nullSafety(Strict) final class MainCiTest extends Test {

	/** A queue CLI that keeps the row it was given beside the queue. */
	private static final KEEPS_THE_ROW: String = '#!/bin/sh\nprintf "%s\\n" "$$3" >> "$$1.added"\n';

	private static final LOG: String = 'suite\tTest\tstarting\nsuite\tTest\tshard 3: 1 failure\n'
		+ 'suite\tTest\t##[error]Process completed with exit code 1.\nsuite\tPost\tcleaning up\n';

	public function testAGreenRunIsWaitedForAndFilesNothing(): Void {
		inWorld((world, queue) -> {
			final at: String = landed(world);
			world.runs = [world.mainRun(7, at, 'in_progress')];
			world.meanwhile = [() -> world.runs = [world.mainRun(7, at, 'completed', 'success')]];
			final run: StepRun = watched(world, queue);
			Assert.stringContains('the CI of $at is green: https://github.com/run/7', run.out);
			Assert.equals(0, run.status);
			Assert.equals(1, world.pauses);
			Assert.equals('', added(queue));
		});
	}

	@:pin('control')
	@:killer('M-MAIN-CI-NOT-URGENT')
	public function testARedRunIsOneUrgentLine(): Void {
		inWorld((world, queue) -> {
			final at: String = landed(world);
			ended(world, at, 'failure', ['suite=failure', 'package=success']);
			final run: StepRun = watched(world, queue);
			final row: String = added(queue);
			Assert.equals(1, run.status);
			Assert.stringContains('the CI of $at is red: https://github.com/run/7', run.out);
			Assert.stringContains('filed MAIN-CI-RED-${at.substr(0, 9).toUpperCase()}', run.out);
			Assert.stringContains('"priority":"urgent"', row);
			Assert.stringContains('The job `suite` ended as `failure`. The end of its log:', row);
			Assert.equals(1, row.trim().split('\n').length);
		});
	}

	@:pin('control')
	@:killer('M-MAIN-CI-LOG-TO-THE-END')
	public function testTheLineShowsTheLogUpToTheErrorAndNotTheCleanup(): Void {
		inWorld((world, queue) -> {
			ended(world, landed(world), 'failure', ['suite=failure']);
			Assert.equals(1, watched(world, queue).status);
			final row: String = added(queue);
			Assert.stringContains('shard 3: 1 failure', row);
			Assert.isFalse(row.contains('cleaning up'), row);
		});
	}

	@:pin('control')
	@:killer('M-MAIN-CI-NAMES-A-STOPPED-JOB')
	public function testTheLineNamesTheJobThatFailedAndNotOneItStopped(): Void {
		inWorld((world, queue) -> {
			ended(world, landed(world), 'failure', ['shard 0=cancelled', 'shard 1=failure']);
			world.logs['2'] = LOG;
			Assert.equals(1, watched(world, queue).status);
			Assert.stringContains(
				'The job `shard 1` ended as `failure`. Not green either: `shard 0` (cancelled). The end of its log:', added(queue)
			);
		});
	}

	@:pin('control')
	@:killer('M-MAIN-CI-INFORMATION-COUNTS')
	public function testAnInformationalJobNeverCounts(): Void {
		inWorld((world, queue) -> {
			ended(world, landed(world), 'failure', ['speed (informational)=failure', 'suite=success']);
			Assert.equals(0, watched(world, queue).status);
			Assert.equals('', added(queue));
		});
	}

	@:pin('control')
	@:killer('M-MAIN-CI-REPLACED-IS-RED')
	public function testARunANewerPushReplacedIsNotRed(): Void {
		inWorld((world, queue) -> {
			final at: String = landed(world);
			ended(world, at, 'cancelled', ['suite=cancelled']);
			world.runs.unshift(world.mainRun(8, 'newer', 'in_progress'));
			final run: StepRun = watched(world, queue);
			Assert.stringContains('a newer push has its own: https://github.com/run/8', run.out);
			Assert.equals(0, run.status);
			Assert.equals('', added(queue));
		});
	}

	/** A job past its time limit ends its run as `cancelled`. */
	@:pin('control')
	@:killer('M-MAIN-CI-STOPPED-PASSES')
	public function testAStoppedRunWithNoNewerPushIsRed(): Void {
		inWorld((world, queue) -> {
			ended(world, landed(world), 'cancelled', ['suite=cancelled']);
			Assert.equals(1, watched(world, queue).status);
			Assert.stringContains('The job `suite` ended as `cancelled`', added(queue));
		});
	}

	public function testARunThatBrokeBeforeItsFirstJobIsRed(): Void {
		inWorld((world, queue) -> {
			ended(world, landed(world), 'startup_failure', []);
			Assert.equals(1, watched(world, queue).status);
			Assert.stringContains('GitHub could not start the workflow', added(queue));
		});
	}

	@:pin('control')
	@:killer('M-MAIN-CI-FILED-TWICE')
	public function testAMainThatStaysRedHasOneOpenLine(): Void {
		inWorld((world, queue) -> {
			File.saveContent(queue, 'tasks:\n  - id: MAIN-CI-RED-EARLIER\n    status: pending\n');
			ended(world, landed(world), 'failure', ['suite=failure']);
			final run: StepRun = watched(world, queue);
			Assert.stringContains('MAIN-CI-RED-EARLIER is open', run.out);
			Assert.equals(1, run.status);
			Assert.equals('', added(queue));
		});
	}

	public function testALineOfARepairedMainDoesNotHideTheNextRedRun(): Void {
		inWorld((world, queue) -> {
			File.saveContent(queue, 'tasks:\n  - id: MAIN-CI-RED-EARLIER\n    status: done\n  - id: OTHER-WORK\n    status: pending\n');
			ended(world, landed(world), 'failure', ['suite=failure']);
			Assert.stringContains('filed MAIN-CI-RED-', watched(world, queue).out);
		});
	}

	@:pin('control')
	@:killer('M-MAIN-CI-GIVES-UP-AT-ONCE')
	public function testARunGitHubDoesNotShowYetIsWaitedFor(): Void {
		inWorld((world, queue) -> {
			final at: String = landed(world);
			world.ghFails = true;
			world.meanwhile = [
				() -> world.ghFails = false,
				() -> world.runs = [world.mainRun(7, at, 'completed', 'success')]
			];
			Assert.equals(0, watched(world, queue).status);
		});
	}

	public function testWithoutGitHubTheWaitEndsAndMainStaysPushed(): Void {
		inWorld((world, queue) -> {
			final at: String = landed(world);
			world.ghFails = true;
			final run: StepRun = watched(world, queue);
			Assert.stringContains('the CI of $at is not known: gh failed', run.out);
			Assert.equals(1, run.status);
			Assert.equals(29, world.pauses);
			Assert.equals(at, world.onOrigin('main'));
			Assert.equals('', added(queue));
		});
	}

	public function testAPushThatStartsNoRunIsNamed(): Void {
		inWorld((world, queue) -> {
			final at: String = landed(world);
			world.runs = [world.mainRun(6, 'earlier', 'completed', 'success')];
			final run: StepRun = watched(world, queue);
			Assert.stringContains('the CI of $at is not known: GitHub shows no run of ci.yml for it', run.out);
			Assert.equals(1, run.status);
		});
	}

	public function testARunThatNeverEndsIsNamed(): Void {
		inWorld((world, queue) -> {
			final at: String = landed(world);
			world.runs = [world.mainRun(7, at, 'in_progress')];
			final run: StepRun = watched(world, queue);
			Assert.stringContains('the CI of $at did not end in time: https://github.com/run/7', run.out);
			Assert.equals(1, run.status);
			Assert.equals('', added(queue));
		});
	}

	/** Twenty asks fail, one is answered, twenty more fail: no thirty of them in a row. */
	public function testAnAnswerBetweenTwoOutagesStartsThePatienceAnew(): Void {
		inWorld((world, queue) -> {
			final at: String = landed(world);
			world.ghFails = true;
			world.runs = [world.mainRun(7, at, 'in_progress')];
			world.meanwhile = [
				for (ask in 1...42)
					() -> {
						world.ghFails = ask != 20 && ask != 41;
						if (ask == 41) world.runs = [world.mainRun(7, at, 'completed', 'success')];
					}
			];
			Assert.equals(0, watched(world, queue).status);
		});
	}

	public function testAFailedRunIsRedAlsoWhenANewerPushHasItsOwn(): Void {
		inWorld((world, queue) -> {
			ended(world, landed(world), 'failure', ['suite=failure']);
			world.runs.unshift(world.mainRun(8, 'newer', 'in_progress'));
			Assert.equals(1, watched(world, queue).status);
			Assert.stringContains('The job `suite` ended as `failure`', added(queue));
		});
	}

	public function testALineTheQueueRefusesIsSaid(): Void {
		inWorld((world, queue) -> {
			File.saveContent(cliBeside(queue), '#!/bin/sh\necho "the id is taken" >&2\nexit 1\n');
			ended(world, landed(world), 'failure', ['suite=failure']);
			final run: StepRun = watched(world, queue);
			Assert.stringContains('is not filed: the queue CLI refused it: the id is taken', run.out);
			Assert.equals(1, run.status);
		});
	}

	public function testALogWithoutAnErrorMarkIsShownToItsEnd(): Void {
		inWorld((world, queue) -> {
			ended(world, landed(world), 'failure', ['suite=failure']);
			world.logs['1'] = 'suite\tTest\tstarting\nsuite\tTest\tthe machine went away\n';
			Assert.equals(1, watched(world, queue).status);
			Assert.stringContains('starting\\nthe machine went away', added(queue));
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PUSH-TAKEN-UNWATCHED')
	public function testAPushThatFailedHereButWasTakenIsWatched(): Void {
		inWorld((world, queue) -> {
			final at: String = landed(world);
			world.loseAnswers();
			ended(world, at, 'failure', ['suite=failure']);
			final run: StepRun = watched(world, queue);
			Assert.stringContains('origin/main has $at already', run.out);
			Assert.stringContains('the CI of $at is red: https://github.com/run/7', run.out);
			Assert.equals(1, run.status);
			Assert.equals(1, added(queue).trim().split('\n').length);
			Assert.stringContains('The job `suite` ended as `failure`', added(queue));
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PUSH-SENT-FORGOTTEN')
	public function testATakenPushIsWatchedAlsoWhenOriginIsAwayForATry(): Void {
		inWorld((world, queue) -> {
			final at: String = landed(world);
			world.loseAnswers();
			ended(world, at, 'failure', ['suite=failure']);
			world.meanwhile = [
				() -> world.git(['remote', 'set-url', 'origin', '${world.origin}.gone']),
				() -> world.git(['remote', 'set-url', 'origin', world.origin])
			];
			Assert.equals(1, watched(world, queue).status);
			Assert.stringContains('The job `suite` ended as `failure`', added(queue));
		});
	}

	/** The process whose push brought the later commit watches the CI of that one. */
	@:pin('control')
	@:killer('M-MAIN-PUSH-LATER-WATCHED')
	public function testATakenPushThatALaterOneFollowedIsNotWatched(): Void {
		inWorld((world, queue) -> {
			final at: String = landed(world);
			world.loseAnswers();
			ended(world, at, 'failure', ['suite=failure']);
			world.meanwhile = [
				() -> {
					world.commit('a.txt', 'c', 'a later land');
					world.pushUnseen();
					world.git(['reset', '--quiet', '--hard', at]);
				}
			];
			final run: StepRun = watched(world, queue);
			Assert.equals('origin/main has $at already\n', run.out);
			Assert.equals(0, run.status);
			Assert.equals('', added(queue));
		});
	}

	/** The run of `at` ended with `jobs`, the first of which has a log. */
	private static function ended(world: ReleaseStandIn, at: String, conclusion: String, jobs: Array<String>): Void {
		world.runs = [world.mainRun(7, at, 'completed', conclusion)];
		world.jobs = jobs;
		world.logs['1'] = LOG;
	}

	/** Lands a commit on main; answers it. */
	private static function landed(world: ReleaseStandIn): String {
		world.commit('a.txt', 'b', 'a land');
		return world.head();
	}

	private static function watched(world: ReleaseStandIn, queue: String): StepRun {
		return world.captured(() -> MainPush.run(new Args(['--watch', '--queue', queue, '--queue-cli', cliBeside(queue)]), world.world()));
	}

	/** The rows the queue CLI was given, one a line. */
	private static function added(queue: String): String {
		return FileSystem.exists('$queue.added') ? File.getContent('$queue.added') : '';
	}

	private static function cliBeside(queue: String): String {
		return Path.join([Path.directory(queue), 'wf-queue']);
	}

	private static function inWorld(use: (world: ReleaseStandIn, queue: String) -> Void): Void {
		TempDir.with(dir -> {
			final queue: String = dir.file('queue.yaml');
			File.saveContent(queue, 'tasks: []\n');
			File.saveContent(cliBeside(queue), KEEPS_THE_ROW);
			Command.of(['chmod', '+x', cliBeside(queue)]).check();
			use(new ReleaseStandIn(dir), queue);
		});
	}

}
