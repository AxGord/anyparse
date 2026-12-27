package unit.dev;

import dev.Release;
import dev.ReleaseNetwork;
import devkit.Args.UsageError;
import haxe.Exception;
import sys.io.File;
import unit.dev.ReleaseStandIn.StepRun;

using StringTools;

/** `dev release`: each step of a release on a checkout with a local origin, npm, haxelib and GitHub being stand-ins. */
@:nullSafety(Strict) final class ReleaseTest extends Test {

	/** The section a test lands for 1.1.0. */
	private static final SECTION: String = '## 1.1.0 (${ReleaseStandIn.TODAY})\n\nFaster.\n\n### Fixed\n\n- a crash\n';

	/** The jobs of a run in which all went well. */
	private static final GREEN_JOBS: Array<String> = [
		'version=success',
		'npm=success',
		'clean install by npm on ubuntu-latest=success',
		'clean install by haxelib on windows-latest=success'
	];

	@:pin('control')
	@:killer('M-RELEASE-LINE-ANY-ID')
	public function testAQueueLineCarriesItsVersionInItsId(): Void {
		inWorld(world -> {
			final named: StepRun = world.step(['line', 'RELEASE-1-20-3']);
			Assert.equals('1.20.3\n', named.out);
			Assert.equals(0, named.status);
			for (id in [
				'RELEASE-WORKFLOW',
				'RELEASE-1-2',
				'RELEASE-1-2-3-4',
				'RELEASE-1-02-3',
				'ENG-RELEASE-1-2-3',
				''
			]) refused(world.step(['line', id]), 'names no version');
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-VERSION-FORM')
	public function testAVersionOfAnotherFormIsRefusedByEveryStep(): Void {
		inWorld(world -> for (version in ['1.1', '1.01.0', 'v1.1.0', '1.1.0-rc1'])
			refused(world.step(['stand', version]), 'is not a version of the form 1.2.3'));
	}

	@:pin('control')
	@:killer('M-RELEASE-STAND-ALWAYS-FRESH')
	public function testASecondStartGoesOnFromThePushedTag(): Void {
		inWorld(world -> {
			final fresh: StepRun = world.step(['stand', '1.1.0']);
			Assert.equals('v1.1.0 is not on origin\n', fresh.out);
			Assert.equals(0, fresh.status);
			final at: String = world.tagged();
			final pushed: StepRun = world.step(['stand', '1.1.0']);
			Assert.equals('v1.1.0 is on origin at $at\n', pushed.out);
			Assert.equals(Release.TAGGED, pushed.status);
		});
	}

	public function testAVersionNobodyHasPassesThePreflightAndPrintsThePublishedCommit(): Void {
		inWorld(world -> {
			final run: StepRun = world.step(['preflight', '1.1.0']);
			Assert.equals('', run.err);
			Assert.equals('${world.head()}\n', run.out);
			Assert.equals(0, run.status);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-NOT-NEWER')
	public function testAVersionNotNewerThanTheLastReleaseIsRefused(): Void {
		inWorld(world -> refused(world.step(['preflight', '0.9.0']), '0.9.0 is not newer than 1.0.0'));
	}

	@:pin('control')
	@:killer('M-RELEASE-NPM-UNPUBLISHED')
	public function testAVersionNpmOnceHadIsRefused(): Void {
		inWorld(world -> {
			world.unpublished.push('1.1.0');
			refused(world.step(['preflight', '1.1.0']), 'npm had anyparse-cli@1.1.0');
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-HAXELIB-UNASKED')
	public function testAVersionHaxelibHasIsRefused(): Void {
		inWorld(world -> {
			world.haxelib.push('1.1.0');
			refused(world.step(['preflight', '1.1.0']), 'haxelib has anyparse 1.1.0');
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-TAG-EXISTS')
	public function testAPushedTagIsRefusedByThePreflight(): Void {
		inWorld(world -> {
			world.tagged();
			refused(world.step(['preflight', '1.1.0']), 'v1.1.0 is on origin');
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-LOCAL-TAG')
	public function testATagOnlyTheCheckoutHasIsRefused(): Void {
		inWorld(world -> {
			world.git(['tag', 'v1.1.0']);
			refused(world.step(['preflight', '1.1.0']), 'git tag -d v1.1.0');
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-MOVE-IN-PLACE')
	public function testAPushedTagMayMoveOnceMainHasAFix(): Void {
		inWorld(world -> {
			world.tagged();
			refused(world.step(['preflight', '1.1.0', '--move']), 'land the fix and push it first');
			world.commit('a.txt', 'fixed', 'the fix');
			world.git(['push', '--quiet', 'origin', 'main']);
			Assert.equals(0, world.step(['preflight', '1.1.0', '--move']).status);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-OTHER-BRANCH')
	public function testACheckoutOnAnotherBranchIsRefused(): Void {
		inWorld(world -> {
			world.git(['checkout', '--quiet', '-b', 'side']);
			refused(world.step(['preflight', '1.1.0']), 'the checkout is on `side`');
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-DIRTY-TREE')
	public function testAnUncommittedChangeIsRefused(): Void {
		inWorld(world -> {
			File.saveContent('${world.repo}/a.txt', 'edited');
			refused(world.step(['preflight', '1.1.0']), 'uncommitted changes, first `M a.txt`');
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-MAIN-BEHIND')
	public function testAMainBehindItsOriginIsRefused(): Void {
		inWorld(world -> {
			world.git(['reset', '--quiet', '--hard', 'HEAD~1']);
			refused(world.step(['preflight', '1.1.0']), 'main lacks 1 commit(s) of origin');
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-MAIN-AHEAD')
	public function testAnUnpushedCommitIsRefused(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'more', 'not pushed');
			refused(world.step(['preflight', '1.1.0']), 'origin lacks 1 commit(s) of main');
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-CHANGELOG-COUNTS')
	public function testAnUnpushedChangelogIsAReleasePickedUp(): Void {
		inWorld(world -> {
			world.commit('CHANGELOG.md', ReleaseStandIn.CHANGELOG.replace('## 1.0.0', '$SECTION\n## 1.0.0'), 'changelog');
			Assert.equals(0, world.step(['preflight', '1.1.0']).status);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-REGISTRY-ERROR-IS-NO')
	public function testAHaxelibThatDoesNotAnswerIsNoAnswer(): Void {
		inWorld(world -> {
			world.tagged();
			world.published.push('1.1.0');
			world.missing = 503;
			Assert.raises(() -> world.step(['prove', '1.1.0']), Exception);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-NPM-ERROR-IS-NO')
	public function testAnNpmThatDoesNotAnswerIsNoAnswer(): Void {
		inWorld(world -> {
			world.npmStatus = 503;
			Assert.raises(() -> world.step(['by-hand', '1.0.0']), Exception);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-SECTION-UNCHECKED')
	public function testOnlyASectionOfThisVersionAndDayLands(): Void {
		inWorld(world -> {
			final before: String = world.head();
			for (text in [
				SECTION.replace('1.1.0', '1.2.0'),
				SECTION.replace(ReleaseStandIn.TODAY, '2026-03-03'),
				'Faster.\n',
				'${SECTION}\n## 1.0.9 (2026-03-01)\n\nMore.\n'
			]) refused(landed(world, text), 'not one section headed `## 1.1.0 (${ReleaseStandIn.TODAY})`');
			Assert.equals(before, world.head());
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-SECTION-WITHOUT-NOTE')
	public function testASectionWithoutAParagraphDoesNotLand(): Void {
		inWorld(world -> refused(landed(world, '## 1.1.0 (${ReleaseStandIn.TODAY})\n\n### Fixed\n'), 'has no paragraph'));
	}

	@:pin('control')
	@:killer('M-RELEASE-SECTION-TWICE')
	public function testTheSectionLandsAboveTheOlderOneAndASecondTimeNothingDoes(): Void {
		inWorld(world -> {
			Assert.equals(0, landed(world, SECTION).status);
			Assert.equals(ReleaseStandIn.CHANGELOG.replace('## 1.0.0', '$SECTION\n## 1.0.0'), File.getContent('${world.repo}/CHANGELOG.md'));
			final once: String = world.head();
			final again: StepRun = landed(world, SECTION);
			Assert.equals('main has this text of 1.1.0\n', again.out);
			Assert.equals(0, again.status);
			Assert.equals(once, world.head());
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-PUSH-UNGUARDED')
	public function testMainIsNotPushedWithoutTheListOfNamesToKeepOut(): Void {
		inWorld(world -> {
			Assert.equals(0, landed(world, SECTION).status);
			world.scrubList = '';
			final before: String = world.onOrigin('main');
			refused(world.step(['push', '1.1.0']), 'ANYPARSE_SCRUB_LIST is not set');
			Assert.equals(before, world.onOrigin('main'));
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-PUSH-SCRUB-IGNORED')
	public function testAMatchOfTheScrubGuardStopsThePush(): Void {
		inWorld(world -> {
			Assert.equals(0, landed(world, SECTION.replace('a crash', 'a crash of Hush')).status);
			final before: String = world.onOrigin('main');
			refused(world.step(['push', '1.1.0']), 'nothing is pushed');
			Assert.equals(before, world.onOrigin('main'));
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-PUSH-WITHOUT-TEXT')
	public function testAMainWithoutTheSectionIsNoRelease(): Void {
		inWorld(world -> refused(world.step(['push', '1.1.0']), 'has no text for 1.1.0'));
	}

	public function testThePushPublishesMainAndPrintsItsCommitEachTime(): Void {
		inWorld(world -> {
			Assert.equals(0, landed(world, SECTION).status);
			for (_ in 0...2) {
				final run: StepRun = world.step(['push', '1.1.0']);
				Assert.equals('${world.head()}\n', run.out);
				Assert.equals(0, run.status);
				Assert.equals(world.head(), world.onOrigin('main'));
			}
		});
	}

	public function testTheUserIsShownTheCommitAndBothTexts(): Void {
		inWorld(world -> {
			final at: String = world.ready();
			final run: StepRun = world.step(['ready', '1.1.0', '--commit', at]);
			final lines: Array<String> = run.out.split('\n');
			Assert.equals('Release anyparse 1.1.0 from ${at.substr(0, 7)} "changelog"?', lines[0]);
			Assert.equals(0, run.status);
			Assert.equals(Release.NO_TAG, lines[1]);
			Assert.stringContains('the tag v1.1.0 is pushed at $at', run.out);
			Assert.stringContains('Faster. https://github.com/AxGord/anyparse/releases/tag/v1.1.0', run.out);
			Assert.isFalse(run.out.contains('Trusted Publisher'));
			Assert.isFalse(run.out.contains('Landed after'));
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-READY-SINCE-IGNORED')
	public function testTheUserIsShownWhatLandedAfterTheTextWasBegun(): Void {
		inWorld(world -> {
			final begun: String = world.head();
			world.commit('a.txt', 'late', 'a late fix');
			final at: String = world.ready();
			Assert.stringContains(' a late fix\n', world.step(['ready', '1.1.0', '--commit', at, '--since', begun]).out);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-READY-NPM-STEP')
	public function testTheUserIsToldOfTheNpmStepUntilTheWorkflowHasPublished(): Void {
		inWorld(world -> {
			world.byWorkflow = false;
			final run: StepRun = world.step(['ready', '1.1.0', '--commit', world.ready()]);
			Assert.stringContains('npm needs one step of yours first', run.out.split('\n')[0]);
			Assert.stringContains('under Trusted Publisher', run.out);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-READY-MOVE-UNSAID')
	public function testTheUserIsToldThatATagMovesAndFromWhere(): Void {
		inWorld(world -> {
			final old: String = world.tagged();
			world.commit('a.txt', 'fixed', 'the fix');
			final lines: Array<String> = world.step(['ready', '1.1.0', '--commit', world.head()]).out.split('\n');
			Assert.stringContains('The tag v1.1.0 moves there from $old', lines[0]);
			Assert.equals(old, lines[1]);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-READY-OLD-DATE')
	public function testTheUserIsToldThatTheTextIsOfAnotherDay(): Void {
		inWorld(world -> {
			final run: StepRun = world.step(['ready', '1.0.0', '--commit', world.head()]);
			Assert.stringContains('The text is dated 2026-01-02, not today', run.out.split('\n')[0]);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-TAG-AGAIN')
	public function testTheTagIsPushedAtTheCommitOnceAndASecondTimeStands(): Void {
		inWorld(world -> {
			final at: String = world.ready();
			for (said in ['v1.1.0 is pushed at $at\n', 'v1.1.0 is on origin at $at\n']) {
				final run: StepRun = world.step(['tag', '1.1.0', '--commit', at, '--replace', Release.NO_TAG]);
				Assert.equals(said, run.out);
				Assert.equals(0, run.status);
			}
			Assert.equals(at, world.onOrigin('refs/tags/v1.1.0'));
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-TAG-UNSHOWN')
	public function testATagThatIsNotWhereTheUserSawItIsLeftAlone(): Void {
		inWorld(world -> {
			final old: String = world.tagged();
			world.commit('a.txt', 'fixed', 'the fix');
			world.git(['push', '--quiet', 'origin', 'main']);
			refused(world.step(['tag', '1.1.0', '--commit', world.head()]), 'the user was shown none');
			Assert.equals(old, world.onOrigin('refs/tags/v1.1.0'));
			Assert.equals(0, world.step(['tag', '1.1.0', '--commit', world.head(), '--replace', old]).status);
			Assert.equals(world.head(), world.onOrigin('refs/tags/v1.1.0'));
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-TAG-NPM-HAS')
	public function testTheTagOfAVersionNpmHasIsNotMoved(): Void {
		inWorld(world -> {
			final old: String = world.tagged();
			world.published.push('1.1.0');
			world.commit('a.txt', 'fixed', 'the fix');
			world.git(['push', '--quiet', 'origin', 'main']);
			refused(world.step(['tag', '1.1.0', '--commit', world.head(), '--replace', old]), 'npm has 1.1.0 already');
			Assert.equals(old, world.onOrigin('refs/tags/v1.1.0'));
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-TAG-NPM-LATE')
	public function testTheTagOfARunThatPublishedIsNotMovedBeforeNpmShowsIt(): Void {
		inWorld(world -> {
			final old: String = world.tagged();
			world.runs = [world.pushRun(7, old, 'completed', 'failure')];
			world.jobs = ['npm=success', 'haxelib=failure'];
			world.commit('a.txt', 'fixed', 'the fix');
			world.git(['push', '--quiet', 'origin', 'main']);
			refused(world.step(['tag', '1.1.0', '--commit', world.head(), '--replace', old]), 'published 1.1.0 to npm');
			Assert.equals(old, world.onOrigin('refs/tags/v1.1.0'));
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-TAG-OFF-MAIN')
	public function testACommitThatIsNotPublishedIsNotTagged(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'more', 'not pushed');
			refused(world.step(['tag', '1.1.0', '--commit', world.head()]), 'is not on origin/main');
			Assert.equals('', world.onOrigin('refs/tags/v1.1.0'));
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-WATCH-UNFINISHED')
	public function testTheWatchLastsUntilTheRunEnds(): Void {
		inWorld(world -> {
			final at: String = world.tagged();
			world.meanwhile = [
				() -> world.runs = [world.pushRun(7, at, 'in_progress')],
				() -> world.runs = [world.pushRun(7, at, 'completed', 'success')]
			];
			final run: StepRun = world.step(['watch', '1.1.0']);
			Assert.equals('', run.err);
			Assert.equals(0, run.status);
			Assert.equals(2, world.pauses);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-WATCH-ONE-ASK')
	public function testTheWatchOutlastsAnAnswerThatFailsAndGivesUpWithoutARun(): Void {
		inWorld(world -> {
			final at: String = world.tagged();
			world.ghFails = true;
			world.meanwhile = [
				() -> {},
				() -> {
					world.ghFails = false;
					world.runs = [world.pushRun(7, at, 'completed', 'success')];
				}
			];
			Assert.equals(0, world.step(['watch', '1.1.0']).status);
			world.runs = [];
			final none: StepRun = world.step(['watch', '1.1.0']);
			Assert.equals(Release.NO_RUN, none.status);
			Assert.stringContains('no run of release.yml appeared for v1.1.0', none.err);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-RED-IS-GREEN')
	public function testARedRunNamesItsFailedJobsAndWhatToDo(): Void {
		inWorld(world -> {
			world.runs = [world.pushRun(7, world.tagged(), 'completed', 'failure')];
			world.jobs = ['version=success', 'test / tests on Windows=failure', 'npm=skipped'];
			final run: StepRun = world.step(['watch', '1.1.0']);
			refused(run, 'failed: test / tests on Windows (https://github.com/run/7)');
			Assert.stringContains('nothing is published', run.err);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-RERUN-GOING')
	public function testARunStillGoingIsNotStartedAgain(): Void {
		inWorld(world -> {
			world.runs = [world.pushRun(7, world.tagged(), 'in_progress')];
			Assert.equals(0, world.step(['rerun', '1.1.0']).status);
			Assert.same([], world.started);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-RERUN-NOT-SEEN')
	public function testARerunIsWaitedForUntilGitHubShowsIt(): Void {
		inWorld(world -> {
			final at: String = world.tagged();
			world.runs = [world.pushRun(7, at, 'completed', 'failure')];
			world.meanwhile = [() -> {}, () -> world.runs = [world.pushRun(7, at, 'queued')]];
			Assert.equals(0, world.step(['rerun', '1.1.0']).status);
			Assert.same(['run rerun 7 --failed --repo AxGord/anyparse'], world.started);
			Assert.equals(2, world.pauses);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-BY-HAND-WITHOUT-NPM')
	public function testARunByHandStartsOnlyForAVersionNpmHas(): Void {
		inWorld(world -> {
			final at: String = world.tagged();
			world.runs = [world.pushRun(7, at, 'completed', 'failure')];
			refused(world.step(['by-hand', '1.1.0']), 'npm does not show 1.1.0');
			Assert.same([], world.started);
			world.published.push('1.1.0');
			world.meanwhile = [() -> {}, () -> world.runs.unshift(world.handRun(8, 'queued'))];
			final run: StepRun = world.step(['by-hand', '1.1.0']);
			Assert.stringContains('https://github.com/run/8', run.out);
			Assert.equals(0, run.status);
			Assert.equals(2, world.pauses);
			Assert.same([
				'workflow run release.yml -f version=1.1.0 -f skip_npm=true --repo AxGord/anyparse'
			], world.started);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-PROVE-NPM', 'M-RELEASE-PROVE-HAXELIB', 'M-RELEASE-PROVE-TEXT', 'M-RELEASE-PROVE-INSTALLS')
	public function testAReleaseIsOutWhenEveryPlaceShowsIt(): Void {
		inWorld(world -> {
			world.runs = [world.pushRun(7, world.tagged(), 'completed', 'success')];
			world.jobs = GREEN_JOBS.slice(0, 2);
			world.pages = ['v1.1.0' => 'Another text.'];
			final nothing: StepRun = world.step(['prove', '1.1.0']);
			Assert.equals(1, nothing.status);
			for (missing in [
				'npm does not show',
				'haxelib does not show',
				'is not the section',
				'the clean installs are not all green'
			]) Assert.stringContains(missing, nothing.err);
			world.jobs = GREEN_JOBS.concat(['clean install by npm on windows-latest=failure']);
			Assert.stringContains('the clean installs are not all green', world.step(['prove', '1.1.0']).err);
			world.published.push('1.1.0');
			world.haxelib.push('1.1.0');
			world.jobs = GREEN_JOBS;
			world.pages = ['v1.1.0' => 'Faster.\r\n'];
			final out: StepRun = world.step(['prove', '1.1.0']);
			Assert.equals('', out.err);
			Assert.stringContains('anyparse 1.1.0 is out', out.out);
			Assert.equals(0, out.status);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-PROVE-PAGE')
	public function testAReleasePageOfAnotherTagIsNoProof(): Void {
		inWorld(world -> {
			world.runs = [world.pushRun(7, world.tagged(), 'completed', 'success')];
			world.pages = ['v1.0.0' => 'Faster.'];
			refused(world.step(['prove', '1.1.0']), 'GitHub has no release v1.1.0');
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-GET-BODY')
	public function testAGetAnswersTheBodyItFetched(): Void {
		TempDir.with(dir -> {
			File.saveContent(dir.file('page'), 'text');
			Assert.equals('text', ReleaseNetwork.of(dir.path).get('file://${dir.file('page')}').body);
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-MAIN-OTHER-TREE')
	public function testMainRunsAStepOnTheTreeItIsGiven(): Void {
		inWorld(world -> {
			world.tagged();
			Assert.equals(Release.TAGGED, Release.main(['stand', '1.1.0', '--repo', world.repo]));
		});
	}

	public function testThePreflightReadsWhatOthersPushed(): Void {
		inWorld(world -> {
			world.commit('a.txt', 'theirs', 'pushed by another');
			world.pushUnseen();
			world.git(['reset', '--quiet', '--hard', 'HEAD~1']);
			refused(world.step(['preflight', '1.1.0']), 'main lacks 1 commit(s) of origin');
		});
	}

	public function testTheLastReleaseIsTheHighestVersionAmongTheTags(): Void {
		inWorld(world -> {
			world.git([
				'push',
				'--quiet',
				'origin',
				'main:refs/tags/v1.10.0',
				'main:refs/tags/v1.9.0',
				'main:refs/tags/vnext'
			]);
			refused(world.step(['preflight', '1.9.5']), '1.9.5 is not newer than 1.10.0');
		});
	}

	public function testAPushGitHubRefusesStopsTheRelease(): Void {
		inWorld(world -> {
			Assert.equals(0, landed(world, SECTION).status);
			world.close('refs/heads');
			refused(world.step(['push', '1.1.0']), 'the push of main failed');
			world.close('refs/tags');
			final at: String = world.ready();
			refused(world.step(['tag', '1.1.0', '--commit', at]), 'the push of v1.1.0 failed');
		});
	}

	public function testAStepWithoutItsCommitIsAMisuse(): Void {
		inWorld(world -> for (words in [['tag', '1.1.0'], ['tag', '1.1.0', '--commit', '']])
			Assert.raises(() -> world.step(words), UsageError));
	}

	public function testAStepThatNeedsTheTagRefusesWithoutIt(): Void {
		inWorld(world -> {
			refused(world.step(['ready', '1.1.0', '--commit', world.head()]), 'has no text for 1.1.0');
			refused(world.step(['watch', '1.1.0']), 'v1.1.0 is not on origin');
			refused(world.step(['rerun', '1.1.0']), 'v1.1.0 has no run to rerun');
			refused(world.step(['prove', '1.1.0']), 'v1.1.0 is not on origin');
		});
	}

	public function testTheTagOfARunThatPublishedNothingMovesOnToAFixAnotherPushed(): Void {
		inWorld(world -> {
			final old: String = world.tagged();
			world.runs = [world.pushRun(7, old, 'completed', 'failure')];
			world.jobs = ['test=failure', 'npm=skipped'];
			world.commit('a.txt', 'fixed', 'the fix');
			world.pushUnseen();
			final run: StepRun = world.step(['tag', '1.1.0', '--commit', world.head(), '--replace', old]);
			Assert.equals('v1.1.0 is pushed at ${world.head()}\n', run.out);
			Assert.equals(0, run.status);
		});
	}

	public function testTheWatchNeverGivesUpOnARunThatIsGoing(): Void {
		inWorld(world -> {
			final at: String = world.tagged();
			world.runs = [world.pushRun(7, at, 'in_progress')];
			world.meanwhile = [ for (_ in 0...50) () -> {} ];
			world.meanwhile.push(() -> world.runs = [world.pushRun(7, at, 'completed', 'success')]);
			final run: StepRun = world.step(['watch', '1.1.0']);
			Assert.stringContains('https://github.com/run/7', run.out);
			Assert.equals(0, run.status);
			Assert.equals(51, world.pauses);
		});
	}

	public function testAWatchWithoutARunSaysWhetherGitHubAnswered(): Void {
		inWorld(world -> {
			world.tagged();
			world.ghFails = true;
			Assert.raises(() -> world.step(['watch', '1.1.0']), Exception);
			Assert.equals(30, world.pauses);
			world.meanwhile = [() -> world.ghFails = false];
			Assert.equals(Release.NO_RUN, world.step(['watch', '1.1.0']).status);
		});
	}

	public function testAGreenRunIsNotStartedAgain(): Void {
		inWorld(world -> {
			world.runs = [world.pushRun(7, world.tagged(), 'completed', 'success')];
			final run: StepRun = world.step(['rerun', '1.1.0']);
			Assert.stringContains('https://github.com/run/7', run.out);
			Assert.equals(0, run.status);
			Assert.same([], world.started);
		});
	}

	public function testARerunThatEndedBeforeItWasSeenIsStillANewAttempt(): Void {
		inWorld(world -> {
			final at: String = world.tagged();
			world.runs = [world.pushRun(7, at, 'completed', 'failure')];
			world.meanwhile = [() -> world.runs = [world.pushRun(7, at, 'completed', 'failure', 2)]];
			final run: StepRun = world.step(['rerun', '1.1.0']);
			Assert.stringContains('https://github.com/run/7', run.out);
			Assert.equals(0, run.status);
		});
	}

	public function testARunByHandIsNotStartedBesideOneThatIsGoing(): Void {
		inWorld(world -> {
			world.published.push('1.1.0');
			world.runs = [world.pushRun(7, world.tagged(), 'in_progress')];
			final run: StepRun = world.step(['by-hand', '1.1.0']);
			Assert.stringContains('https://github.com/run/7', run.out);
			Assert.equals(0, run.status);
			Assert.same([], world.started);
		});
	}

	public function testARunByHandThatNeverShowsIsRefused(): Void {
		inWorld(world -> {
			world.published.push('1.1.0');
			world.runs = [world.pushRun(7, world.tagged(), 'completed', 'failure')];
			refused(world.step(['by-hand', '1.1.0']), 'the run by hand does not show on GitHub');
		});
	}

	@:pin('control')
	@:killer('M-RELEASE-PUSH-REFUSES-LATE')
	public function testThePushTakesWhatLandedBesideTheChangelog(): Void {
		inWorld(world -> {
			final begun: String = world.step(['preflight', '1.1.0']).out.trim();
			Assert.equals(0, landed(world, SECTION).status);
			world.commit('a.txt', 'late', 'landed meanwhile');
			final run: StepRun = world.step(['push', '1.1.0']);
			Assert.equals('${world.head()}\n', run.out);
			Assert.equals(0, run.status);
			Assert.equals(world.head(), world.onOrigin('main'));
			Assert.stringContains(' landed meanwhile\n', world.step(['ready', '1.1.0', '--commit', world.head(), '--since', begun]).out);
		});
	}

	private static function inWorld(use: ReleaseStandIn -> Void): Void {
		TempDir.with(dir -> use(new ReleaseStandIn(dir)));
	}

	/** `dev release changelog` with `text`, without the land lock, which no scratch checkout has. */
	private static function landed(world: ReleaseStandIn, text: String): StepRun {
		final file: String = '${world.repo}/../section.md';
		File.saveContent(file, text);
		return world.step(['changelog', '1.1.0', '--text', file, '--unlocked']);
	}

	private static function refused(run: StepRun, reason: String): Void {
		Assert.equals(1, run.status);
		Assert.stringContains(reason, run.err);
	}

}
