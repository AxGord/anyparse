package unit.dev;

import dev.MainPush;
import devkit.Args;
import devkit.Command;
import devkit.Result;
import sys.FileSystem;
import sys.io.File;
import unit.dev.ReleaseStandIn.StepRun;
import unit.dev.WorkflowRoutes.WorkflowState;

/** `dev main-push` on a checkout whose origin is a bare repository beside it, and the state of `slice-pipeline` that runs it. */
@:nullSafety(Strict) final class MainPushTest extends Test {

	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';

	@:pin('control')
	@:killer('M-MAIN-PUSH-TAKES-TAGS')
	public function testAMainAheadIsPushedAndNothingElseIs(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'b', 'a land');
			world.commit('a.txt', 'c', 'a second land close to it');
			world.git(['config', 'push.followTags', 'true']);
			world.git(['tag', '-a', 'v9', '-m', 'a release nobody asked for']);
			world.git(['branch', 'other']);
			final run: StepRun = pushed(world);
			Assert.equals(0, run.status, run.out);
			Assert.stringContains('pushed ${world.head()} to origin/main', run.out);
			Assert.equals(world.head(), world.onOrigin('refs/heads/main'));
			Assert.equals('', world.onOrigin('refs/tags/v9'));
			Assert.equals('', world.onOrigin('refs/heads/other'));
		});
	}

	public function testAMainOriginHasIsNotPushedAgain(): Void {
		inWorld(world -> {
			final run: StepRun = pushed(world);
			Assert.equals('origin/main has ${world.head()} already\n', run.out);
			Assert.equals(0, run.status);
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PUSH-CARRIED-PUSHED')
	public function testAMainThatALaterPushCarriedIsNoError(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'b', 'a land');
			final land: String = world.head();
			world.commit('a.txt', 'c', 'a second land');
			final second: String = world.head();
			world.pushUnseen();
			world.git(['reset', '--quiet', '--hard', land]);
			final run: StepRun = pushed(world);
			Assert.equals('origin/main has $land already\n', run.out);
			Assert.equals(0, run.status);
			Assert.equals(second, world.onOrigin('main'));
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PUSH-ONE-TRY')
	public function testAPushThatLostTheRaceFindsItsCommitCarried(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'b', 'a land');
			world.close('refs/heads');
			world.meanwhile = [
				() -> {
					world.open();
					world.pushUnseen();
				}
			];
			final run: StepRun = pushed(world);
			Assert.stringContains('origin/main has ${world.head()} already', run.out);
			Assert.equals(0, run.status);
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PUSH-DIVERGED-TRIED')
	public function testAMainThatPartedFromThePublishedOneIsRefused(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'b', 'published');
			world.pushUnseen();
			world.git(['reset', '--quiet', '--hard', 'HEAD^']);
			world.commit('a.txt', 'c', 'another land');
			refused(world, 'only a fast-forward is pushed');
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PUSH-SCRUB-IGNORED')
	public function testAPrivateNameInTheRangeIsRefused(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'a crash of Hush', 'a land');

			refused(world, 'the scrub guard did not pass');
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PUSH-WITHOUT-LIST')
	public function testAMachineThatNamesNoListIsRefused(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'b', 'a land');
			world.scrubList = '';
			refused(world, 'ANYPARSE_SCRUB_LIST is not set');
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PUSH-SCRUB-IGNORED')
	public function testAListThatIsNotThereIsRefused(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'b', 'a land');
			world.scrubList += '.gone';
			refused(world, 'the scrub guard did not pass');
		});
	}

	public function testAPushOriginRefusesIsCarriedByTheNextOne(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'b', 'a land');
			world.close('refs/heads');
			refused(world, 'not pushed, the next main-push carries it: origin did not take it');
			world.open();
			world.commit('a.txt', 'c', 'the next land');
			Assert.equals(0, pushed(world).status);
			Assert.equals(world.head(), world.onOrigin('main'));
		});
	}

	public function testAnOriginOutOfReachIsNamed(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'b', 'a land');
			world.git(['remote', 'set-url', 'origin', '${world.origin}.gone']);
			refused(world, 'not pushed, the next main-push carries it: origin did not answer');
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PUSH-ALWAYS-WATCHES')
	public function testTheCiIsWaitedForOnlyWhenAsked(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'b', 'a land');
			world.ghFails = true;
			Assert.equals(0, pushed(world).status);
			Assert.equals(0, world.pauses);
		});
	}

	/** Every way to a landed main starts the push, no end of it leads anywhere but on, and the engine waits for none. */
	public function testThePipelinePushesAfterEveryLandAndDoesNotWait(): Void {
		final states: Map<String, WorkflowState> = WorkflowRoutes.statesOf(PIPELINE);
		Assert.equals('main_push', states['land']?.cases['0']);
		Assert.equals('main_push', states['triage']?.transitions['bookkeeping']);
		final push: Null<WorkflowState> = states['main_push'];
		if (push == null) {
			Assert.fail('slice-pipeline has no state main_push');
			return;
		}
		for (target in WorkflowRoutes.targetsOf(push)) Assert.equals('mark_landed', target);
		Assert.stringContains('result_key', push.fields['detach'] ?? '');
	}

	public function testAPushThatDidNotGoOutReachesTheParent(): Void {
		for (status in [0, 1]) TempDir.with(dir -> {
			final notes: String = dir.file('.claude/backups/slice-logs/lessons-pending.txt');
			FileSystem.createDirectory(dir.file('.claude/backups/slice-logs'));
			final shim: String = dir.file('node');
			File.saveContent(shim, '#!/bin/sh\necho "ran $$*"\nexit $status\n');
			Command.of(['chmod', '+x', shim]).check();
			final state: Null<WorkflowState> = WorkflowRoutes.statesOf(PIPELINE)['main_push'];
			final ran: Result = Command.of(['sh', '-c', state == null ? 'exit 9' : WorkflowRoutes.blockOf(state, 'command')])
				.at(dir.path)
				.env('PATH', '${dir.path}:${Sys.getEnv('PATH') ?? ''}')
				.env('SLICE', 'SOME-LINE')
				.run();
			Assert.equals(status, ran.status);
			Assert.equals('ran bin/dev.js main-push --watch\n', ran.out);
			Assert.equals(status != 0, FileSystem.exists(notes));
			if (status != 0)
				Assert.equals(
					'== SOME-LINE\nmain-push after the land (exit 1):\nran bin/dev.js main-push --watch\n', File.getContent(notes)
				);
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PUSH-RANGE-AS-ONE-DIFF')
	public function testANameALaterCommitTookOutIsRefused(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'a crash of Hush', 'a land');
			world.commit('a.txt', 'a crash', 'a later land');
			refused(world, 'the scrub guard did not pass');
		});
	}

	/** A mistyped option stops the command before it reaches any repository. */
	public function testAnUnknownOptionStopsTheCommand(): Void {
		inWorld(world -> {
			var said: String = '';
			try
				MainPush.main(['--repo', world.repo, '--wach'])
			catch (exception: UsageError)
				said = exception.message;
			Assert.equals('unknown option --wach', said);
		});
	}

	/** Asserts that main is not pushed, for the reason `why`. */
	private static function refused(world: ReleaseStandIn, why: String): Void {
		final before: String = world.onOrigin('main');
		final run: StepRun = pushed(world);
		Assert.equals(1, run.status);
		Assert.stringContains(why, run.out);
		Assert.equals(before, world.onOrigin('main'));
	}

	private static function pushed(world: ReleaseStandIn): StepRun {
		return world.captured(() -> MainPush.run(new Args([]), world.world()));
	}

	private static function inWorld(use: ReleaseStandIn -> Void): Void {
		TempDir.with(dir -> use(new ReleaseStandIn(dir)));
	}

}
