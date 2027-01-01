package unit.dev;

import dev.MutationCheck.TrackRow;
import dev.MutationFixtureFailure;
import dev.MutationFixtureFile;
import dev.MutationFixtureReport;
import dev.MutationSlot;
import dev.TrackTiming;
import devkit.Branches;
import devkit.Cmd.cmd;
import devkit.CpuMeter;
import devkit.Result;
import haxe.Exception;
import sys.FileSystem;
import sys.io.File;
import testkit.MutationFixtureRecording;
import unit.check.ProcessProbe;
import unit.cli.CliFixture;
import utest.TestResult;
import utest.ui.common.PackageResult;

using StringTools;

/**
 * One slot of `dev mutation-check`: the filters a killer-first track runs, when its reading answers for the filtered
 * run, the transcripts classified in this process, and a track that never reaches a build — a slot that cannot be
 * reset, a patch that does not apply, a track another slot claimed, a parent that is gone.
 */
@:nullSafety(Strict) final class MutationSlotTest extends Test {

	@:pin('control')
	@:killer('M-SLOT-VERDICT-EVIDENCE')
	public function testFilteredSlotWritesTheFixtureAndEveryDiagnostic(): Void {
		TempDir.with(dir -> {
			final fixture: String = 'unit.filtered.SampleTest';
			final marker: String = '--- mutation-verdict: uncapped KILLED ---';
			final diagnostic: String = '$fixture.testSame\n    line: 12, expected true\n$marker\nafter marker\n    line: 14, expected 5';
			final later: String = '$fixture.testZLater\n    line: 21, failed later';
			final other: Array<String> = [ for (i in 0...10) '  testEarlier$i: WARNING W' ];
			final report: String = transcript(
				false,
				[fixture]
					.concat(other)
					.concat([
						'  testSame: FAILURE FF',
						'    line: 12, expected true',
						marker,
						'after marker',
						'    line: 14, expected 5',
						'  testZLater: FAILURE F',
						'    line: 21, failed later'
					])
			);
			final stale: MutationFixtureReport = fixtureReport(1, [{ name: 'unit.StaleTest.testOld', diagnostics: ['stale report'] }]);
			final workroot: String = runFixtureSlot(dir, fixture, '$fixture.testSame', '', [
				fixture => 'unit.chatter.SampleTest\n  testSame: FAILURE F\n    line: 50, printed by a test\n$report'
			], null, null, stale);
			final cost: Null<TrackCost> = TrackTiming.read(workroot, 'F');
			Assert.equals('schema', cost?.kind);
			Assert.equals('filtered', cost?.phase);

			final verdict: Array<String> = MutationSlot.readVerdict(workroot, 'F');
			Assert.equals('KILLED', verdict[0]);
			Assert.isFalse(verdict[1].contains('$fixture.testSame'));
			final reported: Array<String> = dev.MutationVerdict.report(['$workroot/F.log', '--expect', '$fixture.testSame']);
			final uncapped: String = reported[2];
			Assert.stringContains('$fixture.testSame', uncapped);
			Assert.equals('KILLED\n$uncapped\n', File.getContent('$workroot/F.log.uncapped'));
			Assert.stringContains('$fixture.testZLater', uncapped);
			Assert.same([diagnostic, later], reported.slice(3));
			Assert.equals('$uncapped\n$diagnostic\n$later', verdict[2]);
		});
	}

	@:pin('control')
	@:killer('M-VERDICT-MERGE-DIAGNOSTICS')
	public function testSlicedSlotKeepsDiagnosticsForBothQualifiedFixtures(): Void {
		TempDir.with(dir -> {
			final left: String = 'unit.left.SampleTest';
			final right: String = 'unit.right.SampleTest';
			final failing: String = transcript(false, [left, '  testSame: FAILURE F', '    line: 12, left assertion']);
			final throwing: String = transcript(false, [right, '  testSame: ERROR E', '    right exception', 'Called from right fixture']);
			final first: String = '$left.testSame\n    line: 12, left assertion';
			final second: String = '$right.testSame\n    right exception\nCalled from right fixture';
			final sliced: String = 'unit';
			final workroot: String = runFixtureSlot(
				dir, sliced, '$left.testSame,$right.testSame', 'otherFixture', ['$sliced#1/2' => failing, '$sliced#0/2' => throwing],
				[
					'$sliced#1/2' => fixtureReport(12, [{ name: '$left.testSame', diagnostics: ['    line: 12, left assertion'] }]),
					'$sliced#0/2' => fixtureReport(12, [{
						name: '$right.testSame',
						diagnostics: ['    right exception\nCalled from right fixture']
					}], 1)
				]
			);
			final detail: String = '2 tests failed / 24 assertions: $left.testSame, $right.testSame';
			Assert.equals('sliced', TrackTiming.read(workroot, 'F')?.phase);
			Assert.same(['SURVIVED', '0 tests failed / 12 assertions'], dev.MutationVerdict.report(['$workroot/F.log.killers']));
			Assert.same(['KILLED', detail, '$second\n$first'], MutationSlot.readVerdict(workroot, 'F'));
			Assert.same(['KILLED', detail, second, first], dev.MutationVerdict.report(['$workroot/F.log.slice0', '$workroot/F.log.slice1']));
			Assert.same(['KILLED', detail, second, first], dev.MutationVerdict.report(['$workroot/F.log']));
		});
	}

	@:pin('control')
	@:killer('M-CHECK-READS-VERDICT-EVIDENCE')
	public function testMutationCheckKeepsTheSlotEvidenceInItsOutcome(): Void {
		TempDir.with(dir -> {
			final root: String = dir.file('work');
			final detail: String = '1 tests failed / 12 assertions: unit.SampleTest.testOne';
			final evidence: String = 'unit.SampleTest.testOne\n    line: 42, expected false';
			SlotWorkroot.oneTrack(root, 'F');
			MutationSlot.writeVerdict(dir.path, 'F', 'KILLED', detail, evidence);
			final executable: String = dir.file('slot.js');
			File.saveContent(executable, 'require("node:fs").copyFileSync(__dirname + "/F.verdict", process.argv.at(-1) + "/F.verdict");\n');
			final manifest: String = dir.file('manifest');
			File.saveContent(manifest, 'F | $root/F.patch | unit.SampleTest | testOne\n');
			final outcome: dev.MutationCheck.CheckOutcome = dev.MutationCheck.check({
				repo: MutationSlot.slotDir(root, 1),
				manifest: manifest,
				jobs: '1',
				keep: false,
				buildOnly: false,
				killerFirst: false,
				schema: null,
				base: 'HEAD'
			}, executable);
			Assert.equals(0, outcome.status);
			Assert.equals(detail, outcome.verdicts['F']?.detail);
			Assert.equals(evidence, outcome.verdicts['F']?.evidence);
		});
	}

	@:pin('control')
	@:killer('M-SLOT-READS-UNTERMINATED-VERDICT')
	public function testVerdictReaderKeepsUnterminatedEvidenceAndLegacyRowShape(): Void {
		TempDir.with(dir -> {
			final file: String = dir.file('F.verdict');
			File.saveContent(file, 'KILLED\nlegacy summary\n');
			Assert.same(['KILLED', 'legacy summary'], MutationSlot.readVerdict(dir.path, 'F'));
			final evidence: String = 'unit.SampleTest.testOne\n    line: 42, expected false';
			File.saveContent(file, 'KILLED\nfixture summary\n$evidence');
			Assert.same(['KILLED', 'fixture summary', evidence], MutationSlot.readVerdict(dir.path, 'F'));
		});
	}

	@:pin('control')
	@:killer('M-SLOT-RUN-FAIL-DROPS-LOG')
	public function testInconclusiveSlotNamesTheLogInATwoLineVerdict(): Void {
		TempDir.with(dir -> {
			final fixture: String = 'unit.filtered.SampleTest';
			final root: String = runFixtureSlot(dir, fixture, '$fixture.testSame', '', [fixture => 'interrupted before report\n']);
			final detail: String = 'no utest header block in the transcript ($root/F.log)';
			Assert.same(['RUN-FAIL', detail], MutationSlot.readVerdict(root, 'F'));
			Assert.equals('RUN-FAIL\n$detail\n', File.getContent('$root/F.verdict'));
		});
	}

	public function testTheKillerFilterIsEveryExpectationAsATestToken(): Void {
		Assert.equals('test:unit.A.testX,test:unit.B.testY', MutationSlot.killerTokens(' unit.A.testX, ,unit.B.testY '));
		Assert.equals('', MutationSlot.killerTokens(''));
	}

	/**
	 * Each track's verdict also rewrites the file `PROGRESS_VAR` names, which is how a gate sees the arms row move; unset, nothing is
	 * written.
	 */
	@:pin('guard')
	public function testATracksVerdictIsASignOfLifeInTheNamedProgressFile(): Void {
		TempDir.with(dir -> {
			final progress: String = dir.file('progress');
			final saved: String = Sys.getEnv(MutationSlot.PROGRESS_VAR) ?? '';
			try {
				Sys.putEnv(MutationSlot.PROGRESS_VAR, '');
				MutationSlot.writeVerdict(dir.path, 'M-A', 'KILLED', 'detail');
				Assert.isFalse(FileSystem.exists(progress));
				Sys.putEnv(MutationSlot.PROGRESS_VAR, progress);
				MutationSlot.writeVerdict(dir.path, 'M-B', 'SURVIVED', 'detail');
				Assert.equals('arms: M-B SURVIVED', File.getContent(progress));
				Assert.equals('SURVIVED\ndetail\n', File.getContent(dir.file('M-B.verdict')));
			} catch (exception: Exception) {
				Sys.putEnv(MutationSlot.PROGRESS_VAR, saved);
				throw exception;
			}
			Sys.putEnv(MutationSlot.PROGRESS_VAR, saved);
		});
	}

	public function testAKillerReadingAnswersWhenItMatchedAnExpectation(): Void {
		Assert.isTrue(MutationSlot.matchedAny(reading('KILLED', '1 tests failed / 2 assertions: a.T.x'), 'a.T.x'));
		Assert.isFalse(MutationSlot.matchedAny(reading('SURVIVED', '0 tests failed / 2 assertions'), 'a.T.x'));
		Assert.isFalse(MutationSlot.matchedAny(reading('RUN-FAIL', 'no utest header block in the transcript'), 'a.T.x'));
		Assert.isTrue(
			MutationSlot.matchedAny(reading('MISMATCH', '1 tests failed / 2 assertions: a.T.x (missing: a.T.y)'), 'a.T.x,a.T.y'),
			'one of two matched: the filtered run is the same MISMATCH'
		);
		Assert.isFalse(
			MutationSlot.matchedAny(reading('MISMATCH', '1 tests failed / 2 assertions: o.T.z (missing: a.T.x, a.T.y)'), 'a.T.x,a.T.y'),
			'none matched: red only among tests this run left out'
		);
		Assert.isFalse(
			MutationSlot.matchedAny(
				reading('MISMATCH', '1 tests failed: o.T.z (missing: a.T.x, …)', '1 tests failed: o.T.z (missing: a.T.x, a.T.y)'),
				'a.T.x,a.T.y'
			),
			'the uncapped detail is the one counted'
		);
	}

	public function testAFallbackSplitsAPlainClassListOnly(): Void {
		Assert.same(['unit.A#0/2,unit.B#0/2', 'unit.A#1/2,unit.B#1/2'], MutationSlot.fallbackTokens('unit.A,unit.B', 2));
		for (filter in ['ALL', '', 'unit.A#0/2', 'test:unit.A.x']) Assert.isNull(MutationSlot.fallbackTokens(filter, 2), filter);
	}

	public function testSlicesOfOneRunAreClassifiedAsTheirUnion(): Void {
		TempDir.with(dir -> {
			final red: String = dir.file('red');
			final green: String = dir.file('green');
			File.saveContent(red, transcript(false, ['unit.SampleTest', '  testTwo: FAILURE expected 1 but was 2']));
			File.saveContent(green, transcript(true, ['unit.OtherTest', '  testOne: OK .']));
			final one: Classified = MutationSlot.classify('SampleTest.testTwo', [green, red]);
			Assert.equals('KILLED', one.verdict);
			Assert.equals('1 tests failed / 24 assertions: unit.SampleTest.testTwo', one.detail);
			Assert.equals('SURVIVED', MutationSlot.classify('SampleTest.testTwo', [green]).verdict);
			Assert.equals('MISMATCH', MutationSlot.classify('SampleTest.testTwo, Other.testNever', [red]).verdict);
		});
	}

	public function testABuildFailureNamesItsCauseAndItsLog(): Void {
		TempDir.with(dir -> {
			final log: String = dir.file('build.log');
			File.saveContent(log, 'src/F.hx:3: characters 3-11 : Cannot inline a not final return\n');
			final cell: String = MutationSlot.buildDetail(log);
			Assert.isTrue(cell.startsWith('inline-return | '), cell);
			Assert.isTrue(cell.endsWith(' ($log)'), cell);
			Assert.equals(dir.file('none'), MutationSlot.buildDetail(dir.file('none')), 'an unreadable log is named by its path');
		});
	}

	public function testATrackThatCannotBeResetOrPatchedNamesWhy(): Void {
		TempDir.with(dir -> {
			final workroot: String = dir.file('work');
			SlotWorkroot.committedSlot(workroot);
			final slot: String = MutationSlot.slotDir(workroot, 1);
			File.saveContent(dir.file('bad.patch'), '--- a/a.txt\n+++ b/a.txt\n@@ -1 +1 @@\n-nope\n+b\n');
			SlotWorkroot.slotFiles(workroot, [
				{
					name: 'P',
					patch: dir.file('bad.patch'),
					filter: 'ALL',
					expected: '',
					killers: ''
				},
				{
					name: 'C',
					patch: dir.file('bad.patch'),
					filter: 'ALL',
					expected: '',
					killers: ''
				}
			], '${js.Node.process.pid}');
			FileSystem.createDirectory('$workroot/claims');
			FileSystem.createDirectory('$workroot/claims/C');
			Assert.equals(0, MutationSlot.run(1, workroot));
			final patched: Array<String> = MutationSlot.readVerdict(workroot, 'P');
			Assert.equals('PATCH-FAIL', patched[0]);
			Assert.stringContains('a.txt', patched[1]);
			Assert.same(['RUN-FAIL', 'no verdict written'], MutationSlot.readVerdict(workroot, 'C'), 'another slot claimed it');
			FileSystem.deleteFile('$workroot/P.verdict');
			js.Syntax.code("require('fs').rmSync({0}, { recursive: true, force: true })", '$slot/.git');
			FileSystem.deleteDirectory('$workroot/claims/P');
			Assert.equals(0, MutationSlot.run(1, workroot));
			final reset: Array<String> = MutationSlot.readVerdict(workroot, 'P');
			Assert.equals('WT-FAIL', reset[0]);
			Assert.isTrue(reset[1].startsWith('slot 1 could not be reset: '), reset[1]);
		});
	}

	public function testASlotWhoseParentIsGoneTakesNoTrack(): Void {
		// a pid no process holds, past the largest one the system hands out, and one whose process ended unreaped
		for (parent in [2147483646, ProcessProbe.zombie()]) TempDir.with(dir -> {
			final workroot: String = dir.file('work');
			FileSystem.createDirectory(workroot);
			SlotWorkroot.slotFiles(workroot, [{
				name: 'P',
				patch: dir.file('none.patch'),
				filter: 'ALL',
				expected: '',
				killers: ''
			}], '$parent');
			Assert.equals(0, MutationSlot.run(1, workroot));
			Assert.isFalse(FileSystem.exists('$workroot/claims/P'), 'no track claimed under the parent $parent');
		});
	}

	public function testRowsRoundTripThroughTheWorkroot(): Void {
		final row: TrackRow = {
			name: 'A',
			patch: '/p',
			filter: 'unit.X',
			expected: 'unit.X.t|u',
			killers: 'unit.X.k'
		};
		Assert.same([row], MutationSlot.decodeRows('${MutationSlot.encodeRow(row)}\n'));
		Assert.equals('a b ', MutationSlot.oneLine('a\nb\n'));
	}

	/** A narrow build compiles the classes a track's expectations name, a `<class>.<method>` by its class, each once. */
	@:pin('control')
	@:killer('M-NARROW-CLASSES-NONE')
	public function testANarrowBuildTakesTheClassesItsExpectationsName(): Void {
		final isClass: String -> Bool = name -> ['unit.b.B', 'unit.a.A'].contains(name);
		Assert.same(['unit.a.A', 'unit.b.B'], MutationSlot.narrowClasses(' unit.b.B.testX, unit.a.A.testY ,unit.b.B.testZ', isClass));
		Assert.same(['unit.a.A'], MutationSlot.narrowClasses('unit.a.A', isClass), 'a class-level pin names its class');
	}

	/** An expectation naming no test class leaves the whole track to the full build: a narrow build would not run it. */
	@:pin('control')
	@:killer('M-NARROW-CLASSES-SKIPS-UNKNOWN')
	public function testAnExpectationNamingNoClassLeavesTheTrackToTheFullBuild(): Void {
		final isClass: String -> Bool = name -> name == 'unit.a.A';
		Assert.isNull(MutationSlot.narrowClasses('unit.a.A.testX,unit.gone.G.testY', isClass));
		Assert.isNull(MutationSlot.narrowClasses('testX', isClass), 'a bare method has no class');
		Assert.isNull(MutationSlot.narrowClasses('AX', name -> name == 'A'), 'a bare name is not its own prefix\'s method');
		Assert.isNull(MutationSlot.narrowClasses(' , ', isClass), 'no expectation: nothing to narrow to');
	}

	/** A narrow kill settles a track only over a base where the same classes all pass, alone, on the unmutated tree. */
	@:pin('control')
	@:killer('M-NARROW-KILL-UNGUARDED')
	public function testANarrowKillIsTakenOnlyOverAPassingBase(): Void {
		final killed: Classified = reading('KILLED', '1 tests failed / 2 assertions: a.T.x');
		Assert.isTrue(MutationSlot.takesNarrowKill(killed, 'a.T.x', 'SURVIVED'));
		Assert.isFalse(MutationSlot.takesNarrowKill(killed, 'a.T.x', 'KILLED'), 'red without the cut: no kill of the arm');
		Assert.isFalse(MutationSlot.takesNarrowKill(killed, 'a.T.x', 'RUN-FAIL'), 'a base that did not run proves nothing');
		Assert.isFalse(MutationSlot.takesNarrowKill(reading('SURVIVED', '0 tests failed / 2 assertions'), 'a.T.x', 'SURVIVED'));
		Assert.isFalse(MutationSlot.takesNarrowKill(null, 'a.T.x', 'SURVIVED'));
	}

	/** A narrow build is tried only under killer-first: never in a build-only run, which asks whether the whole tree compiles. */
	@:pin('control')
	@:killer('M-NARROW-IN-BUILD-ONLY')
	public function testANarrowBuildIsTriedOnlyUnderKillerFirstAndNeverBuildOnly(): Void {
		Assert.isTrue(MutationSlot.narrows(true, false, null));
		Assert.isTrue(MutationSlot.narrows(true, false, ''), 'an empty off-switch is unset');
		Assert.isFalse(MutationSlot.narrows(true, true, null), '--check-apply keeps the full build');
		Assert.isFalse(MutationSlot.narrows(false, false, null), 'no killer-first: no narrow build');
		Assert.isFalse(MutationSlot.narrows(true, false, '1'), 'APQ_MUTATION_NO_NARROW turns it off');
	}

	/** A build that fails leaves its log under the directory `FAIL_LOGS_VAR` names, and the track's row names that file. */
	@:pin('control')
	@:killer('M-KEEP-FAIL-LOG-UNNAMED')
	public function testAFailedBuildKeepsItsLogAndTheRowNamesIt(): Void {
		TempDir.with(dir -> {
			final kept: String = dir.file('kept');
			withFailLogs(kept, () -> {
				final workroot: String = failingTrack(dir, 'P');
				final verdict: Array<String> = MutationSlot.readVerdict(workroot, 'P');
				Assert.equals('BUILD-FAIL', verdict[0]);
				Assert.stringContains(' (${kept}/P-1.log)', verdict[1]);
				final text: String = File.getContent('$kept/P-1.log');
				Assert.stringContains('arm: P\n', text);
				Assert.stringContains('command: haxe test-js-common.hxml ', text);
				Assert.stringContains('cwd: ${MutationSlot.slotDir(workroot, 1)}\n', text);
				Assert.stringContains('--- P.build.log ---\n', text);
				Assert.stringContains('+b\n', text, 'the patch that was cut in');
			});
		});
	}

	/** A later failure of the same arm adds a log of its own: a kept log is never overwritten, another arm counts apart. */
	@:pin('control')
	@:killer('M-KEEP-FAIL-LOG-OVERWRITES')
	public function testALaterFailureOfTheSameArmAddsALogOfItsOwn(): Void {
		TempDir.with(dir -> {
			final kept: String = dir.file('kept');
			withFailLogs(kept, () -> {
				Assert.stringContains(' ($kept/P-1.log)', MutationSlot.readVerdict(failingTrack(dir, 'P'), 'P')[1]);
				final first: String = File.getContent('$kept/P-1.log');
				final second: String = MutationSlot.readVerdict(failingTrack(dir, 'P'), 'P')[1];
				Assert.stringContains(' (${kept}/P-2.log)', second);
				Assert.equals(first, File.getContent('$kept/P-1.log'));
				Assert.stringContains(' (${kept}/Q-1.log)', MutationSlot.readVerdict(failingTrack(dir, 'Q'), 'Q')[1]);
			});
		});
	}

	/** Without a directory named, a failed build keeps nothing and its row names the workroot's own log. */
	public function testAFailedBuildKeepsNothingWhenNoDirectoryIsNamed(): Void {
		TempDir.with(dir -> withFailLogs('', () -> {
			final workroot: String = failingTrack(dir, 'P');
			Assert.stringContains(' (${workroot}/P.build.log)', MutationSlot.readVerdict(workroot, 'P')[1]);
		}));
	}

	/**
	 * A suite run that starts no test for the stall limit is cut, not waited out to its timeout, and the test it stopped in
	 * decides its reading: `HUNG` (a kill) inside a test one of the arm's expectations names, `MISMATCH` anywhere else; a run
	 * that finished is no hang.
	 */
	@:pin('control')
	@:killer('M-MUTSLOT-STALL-UNWATCHED')
	public function testASuiteThatStopsStartingTestsIsCutAndReadByTheTestItStoppedIn(): Void {
		stalled(log -> {
			final run: Result = MutationSlot.watchedSuite(cmd('node -e ${stuckIn('a.KillerTest.testIt')}'), log).run();
			Assert.isNull(run.status, 'cut for its silence: ${run.failure}');
			Assert.equals('MISMATCH', MutationSlot.hungOf('b.OtherTest', run, log)?.verdict);
			Assert.isNull(MutationSlot.hungOf('a.KillerTest', cmd('node -e 0').run(), log), 'a run that ended is no hang');
		});
	}

	/** A hang inside a test any expectation of the arm names is a kill. */
	@:pin('control')
	@:killer('M-MUTSLOT-HUNG-NEVER-KILLER')
	public function testAHangInAnExpectedKillerIsAKill(): Void {
		stalled(log -> {
			final run: Result = MutationSlot.watchedSuite(cmd('node -e ${stuckIn('a.SecondTest.testIt')}'), log).run();
			Assert.equals(MutationSlot.HUNG, MutationSlot.hungOf('a.FirstTest, a.SecondTest', run, log)?.verdict);
		});
	}

	/** A generated mutant expects no failure by name: a hang in any test it runs is a kill. */
	@:pin('control')
	@:killer('M-MUTSLOT-HUNG-UNEXPECTED-MISMATCH')
	public function testAHangOfATrackExpectingNothingByNameIsAKill(): Void {
		stalled(log -> {
			final run: Result = MutationSlot.watchedSuite(cmd('node -e ${stuckIn('a.AnyTest.testIt')}'), log).run();
			Assert.equals(MutationSlot.HUNG, MutationSlot.hungOf('', run, log)?.verdict);
		});
	}

	@:pin('control')
	@:killer('M-VERDICT-STRUCTURED-FIXTURES')
	public function testStructuredFixturesKeepContinuationsAndStderrSeparate(): Void {
		TempDir.with(dir -> {
			final group: String = 'unit.sample.SampleTest';
			final first: String = '$group.testOne';
			final second: String = '$group.testTwo';
			final message: String =
				'expected false\nServiceUnavailable\n  upstream: ERROR E\n--- mutation-verdict: uncapped KILLED ---\nafter marker';
			final payload: String = '    line: 42, $message';
			final later: String = '    line: 43, second fixture failed';
			final stderr: String = 'unrelated stderr\nStderrGroup\n  invented: FAILURE F\n';
			final report: String = transcript(false, [group, '  testOne: FAILURE F', payload, '  testTwo: FAILURE F', later]);
			final results: PackageResult = new PackageResult('');
			results.addResult(fixtureFailure('testOne', 42, message), true);
			results.addResult(fixtureFailure('testTwo', 43, 'second fixture failed'), true);
			final current: MutationFixtureReport = MutationFixtureRecording.report(results, 2);
			final wanted: String = '$first,$second';
			final killer: String = MutationSlot.killerTokens(first);
			final workroot: String = runFixtureSlot(dir, group, wanted, first, [killer => report], [killer => current], stderr);
			Assert.equals('killers', TrackTiming.read(workroot, 'F')?.phase);
			final log: String = '$workroot/F.log';
			final detail: String = '2 tests failed / 2 assertions: $first, $second';
			Assert.equals(report, File.getContent(log));
			Assert.equals(stderr, File.getContent('$log.stderr'));
			Assert.same(['KILLED', detail, '$first\n$payload\n$second\n$later'], MutationSlot.readVerdict(workroot, 'F'));
			Assert.same(['KILLED', detail, '$first\n$payload', '$second\n$later'], dev.MutationVerdict.report([log, '--expect', wanted]));
		});
	}

	@:pin('control')
	@:killer('M-SLOT-NARROW-EVIDENCE')
	public function testAcceptedNarrowKillKeepsReplayableEvidence(): Void {
		TempDir.with(dir -> {
			final fixture: String = 'unit.sample.SampleTest.testOne';
			final root: String = narrowRoot(dir, fixture);
			final evidence: String = '    line: 42, narrow failure';
			final record: String = dir.file('fixture-report');
			MutationFixtureFile.save(record, fixtureReport(1, [{ name: fixture, diagnostics: [evidence] }]));
			final runner: String = dir.file('runner.js');
			File.saveContent(dir.file('green.log'), transcript(true, []));
			File.saveContent(runner, [
				'const fs = require("node:fs");',
				'const mutated = fs.readFileSync("a.txt", "utf8").trim() === "b";',
				'const source = require("node:path").dirname(process.env.APQ_TEST_NARROW_RUNNER);',
				'if (mutated) fs.copyFileSync(source + "/fixture-report", process.env.APQ_MUTATION_FIXTURE_REPORT);',
				'if (mutated) process.stderr.write("narrow stderr\\n");',
				'if (!mutated) process.stdout.write(fs.readFileSync(source + "/green.log"));',
				'process.exitCode = mutated ? 1 : 0;'
			].join('\n'));
			SlotWorkroot.runWithNarrowCompiler(dir, root, runner);
			final log: String = '$root/F.log';
			final detail: String = '1 tests failed / 1 assertions: $fixture';
			final cost: Null<TrackCost> = TrackTiming.read(root, 'F');
			Assert.equals('narrow', cost?.kind);
			Assert.equals(meterReads(), cost?.cpu != null, 'the cpu of its build and its runs');
			Assert.equals('', File.getContent(log));
			Assert.equals('narrow stderr\n', File.getContent('$log.stderr'));
			Assert.same(['KILLED', detail, '$fixture\n$evidence'], MutationSlot.readVerdict(root, 'F'));
			Assert.same(['KILLED', detail, '$fixture\n$evidence'], dev.MutationVerdict.report([log, '--expect', fixture]));
		});
	}

	@:pin('control')
	@:killer('M-FIXTURE-COMBINE-REUSES-STALE-REPORT')
	public function testSlicedReplayDiscardsTheOldCombinedReport(): Void {
		TempDir.with(dir -> {
			final filter: String = 'unit';
			final group: String = 'unit.sample.SampleTest';
			final fresh: String = '$group.testCurrent';
			final diagnostic: String = '    line: 12, current assertion';
			final failing: String = transcript(false, [group, '  testCurrent: FAILURE F', diagnostic]);
			final current: MutationFixtureReport = fixtureReport(12, [{ name: fresh, diagnostics: [diagnostic] }]);
			final stale: MutationFixtureReport = fixtureReport(1, [{ name: '$group.testPrevious', diagnostics: ['old assertion'] }]);
			final workroot: String = runFixtureSlot(
				dir, filter, fresh, 'otherFixture', ['$filter#0/2' => failing, '$filter#1/2' => ''], ['$filter#0/2' => current],
				null, stale
			);
			final log: String = '$workroot/F.log';
			Assert.equals('sliced', TrackTiming.read(workroot, 'F')?.phase);
			Assert.isFalse(FileSystem.exists(log + MutationFixtureFile.SUFFIX));
			Assert.same(
				['KILLED', '1 tests failed / 12 assertions: $fresh', '$fresh\n$diagnostic'],
				dev.MutationVerdict.report([log, '--expect', fresh])
			);
		});
	}

	@:pin('control')
	@:killer('M-FIXTURE-COMBINE-REUSES-STALE-REPORT')
	public function testSlicedReplayDiscardsTheOldCombinedReportWhenASliceReportIsCorrupt(): Void {
		TempDir.with(dir -> {
			final filter: String = 'unit';
			final group: String = 'unit.sample.SampleTest';
			final fresh: String = '$group.testCurrent';
			final diagnostic: String = '    line: 12, current assertion';
			final failing: String = transcript(false, [group, '  testCurrent: FAILURE F', diagnostic]);
			final current: MutationFixtureReport = fixtureReport(12, [{ name: fresh, diagnostics: [diagnostic] }]);
			final stale: MutationFixtureReport = fixtureReport(1, [{ name: '$group.testPrevious', diagnostics: ['old assertion'] }]);
			final workroot: String = runFixtureSlot(
				dir, filter, fresh, 'otherFixture', ['$filter#0/2' => failing, '$filter#1/2' => ''], ['$filter#0/2' => current],
				null, stale, '$filter#1/2'
			);
			final log: String = '$workroot/F.log';
			Assert.equals('sliced', TrackTiming.read(workroot, 'F')?.phase);
			Assert.raises(() -> MutationFixtureFile.read('$log.slice1'));
			Assert.isFalse(FileSystem.exists(log + MutationFixtureFile.SUFFIX));
			Assert.same(
				['KILLED', '1 tests failed / 12 assertions: $fresh', '$fresh\n$diagnostic'],
				dev.MutationVerdict.report([log, '--expect', fresh])
			);
		});
	}

	/** A track says what its processes computed, so the time its slot waited shows. */
	@:pin('control')
	@:killer('M-SLOT-TRACK-UNMETERED')
	public function testATrackRecordsTheCpuOfItsRunWhereAMeterReadsIt(): Void {
		TempDir.with(dir -> {
			final workroot: String = runFixtureSlot(dir, 'unit.SampleTest', '', '', []);
			final cost: Null<TrackCost> = TrackTiming.read(workroot, 'F');
			Assert.notNull(cost?.run);
			Assert.equals(meterReads(), cost?.cpu != null);
			Assert.isFalse(FileSystem.exists('$workroot/cpu-1'), 'the meter ends with its slot');
			final idle: String = dir.file('idle');
			FileSystem.createDirectory(idle);
			SlotWorkroot.slotFiles(idle, [], '${js.Node.process.pid}');
			CpuMeter.begin(dir.file('usage'), Branches.TIME);
			CliFixture.always(CpuMeter.end, () -> {
				Assert.equals(0, MutationSlot.run(1, idle));
				Assert.notNull(CpuMeter.reading(), 'a slot ends the meter it began and not the one around it');
			});
		});
	}

	/** A run that only builds leaves the same record as one that tests, without the run it never made. */
	@:pin('control')
	@:killer('M-SLOT-BUILD-ONLY-COST')
	@:killer('M-SLOT-BUILD-ONLY-UNTIMED')
	public function testABuildOnlyTrackLeavesItsCost(): Void {
		TempDir.with(dir -> {
			final root: String = dir.file('work');
			SlotWorkroot.oneTrack(root, 'F');
			File.saveContent('$root/${MutationSlot.BUILD_ONLY}', '');
			final runner: String = dir.file('runner.js');
			File.saveContent(runner, '');
			SlotWorkroot.runWithNarrowCompiler(dir, root, runner, '0.1');
			Assert.equals('APPLIES', MutationSlot.readVerdict(root, 'F')[0]);
			final cost: Null<TrackCost> = TrackTiming.read(root, 'F');
			Assert.equals(TrackTiming.COLD, cost?.kind);
			Assert.isTrue((cost?.build ?? 0) > 0, 'a build that waited is not recorded as free');
			Assert.isNull(cost?.run);
			Assert.equals(meterReads(), cost?.cpu != null);
		});
	}

	/** A track whose arm is in the composed build compiles nothing, though its expectation names a class a narrow build could take. */
	@:pin('control')
	@:killer('M-SLOT-COMPOSED-NARROWED')
	public function testAComposedTrackMakesNoNarrowBuild(): Void {
		TempDir.with(dir -> {
			final root: String = dir.file('work');
			final schema: String = dir.file('schema');
			SlotWorkroot.oneTrack(root, 'F');
			final slot: String = MutationSlot.slotDir(root, 1);
			FileSystem.createDirectory('$slot/test/unit');
			File.saveContent('$slot/test/unit/SampleTest.hx', 'package unit;\nclass SampleTest {}\n');
			cmd('git -C $slot add test').check();
			cmd('git -C $slot -c user.name=t -c user.email=t@t commit -q -m fixture').check();
			SlotWorkroot.slotFiles(root, [{
				name: 'F',
				patch: '$root/F.patch',
				filter: 'unit.SampleTest',
				expected: 'unit.SampleTest.testOne',
				killers: ''
			}], '${js.Node.process.pid}');
			File.saveContent('$root/${MutationSlot.KILLER_FIRST}', '');
			composed(root, schema);
			File.saveContent('$schema/green.log', transcript(true, []));
			File.saveContent('$schema/test.js', 'process.stdout.write(require("node:fs").readFileSync(__dirname + "/green.log"));');
			Assert.equals(0, MutationSlot.run(1, root));
			Assert.equals('SURVIVED', MutationSlot.readVerdict(root, 'F')[0]);
			Assert.isFalse(FileSystem.exists('$root/narrow-F'));
		});
	}

	/** A slot that has a compiler server builds its track there, and the record names a server kind, whose cpu nobody can read. */
	@:pin('control')
	@:killer('M-SLOT-SERVER-BUILD-AS-COLD')
	public function testATrackOfASlotWithAServerIsRecordedAsBuiltThere(): Void {
		TempDir.with(dir -> {
			final root: String = dir.file('work');
			SlotWorkroot.oneTrack(root, 'F');
			final slot: String = MutationSlot.slotDir(root, 1);
			File.saveContent('$slot/Main.hx', 'class Main {\n\tstatic function main() {}\n}\n');
			File.saveContent('$slot/test-js-common.hxml', '-cp .\n-main Main\n');
			cmd('git -C $slot add Main.hx test-js-common.hxml').check();
			cmd('git -C $slot -c user.name=t -c user.email=t@t commit -q -m fixture').check();
			File.saveContent('$root/${MutationSlot.SERVERS}', '');
			File.saveContent('$root/${MutationSlot.BUILD_ONLY}', '');
			Assert.equals(0, MutationSlot.run(1, root));
			Assert.equals('APPLIES', MutationSlot.readVerdict(root, 'F')[0]);
			final cost: Null<TrackCost> = TrackTiming.read(root, 'F');
			Assert.equals(TrackTiming.WARM, cost?.kind);
			Assert.isNull(cost?.cpu, 'the server outlives the track');
		});
	}

	/** A narrow build red without the patch as well proves nothing of the cut, so the full build answers for the track. */
	public function testANarrowKillOverARedBaseGoesToTheFullBuild(): Void {
		TempDir.with(dir -> {
			final fixture: String = 'unit.sample.SampleTest.testOne';
			final root: String = narrowRoot(dir, fixture);
			MutationFixtureFile.save(dir.file('fixture-report'), fixtureReport(1, [{ name: fixture, diagnostics: ['    line: 42, red'] }]));
			final runner: String = dir.file('runner.js');
			File.saveContent(runner, [
				'const fs = require("node:fs");',
				'const source = require("node:path").dirname(process.env.APQ_TEST_NARROW_RUNNER);',
				'fs.copyFileSync(source + "/fixture-report", process.env.APQ_MUTATION_FIXTURE_REPORT);',
				'process.exitCode = 1;'
			].join('\n'));
			SlotWorkroot.runWithNarrowCompiler(dir, root, runner);
			Assert.equals('KILLED', MutationSlot.readVerdict(root, 'F')[0]);
			Assert.equals(TrackTiming.COLD, TrackTiming.read(root, 'F')?.kind);
		});
	}

	private static function runFixtureSlot(
		dir: TempDir, filter: String, expected: String, killers: String, reports: Map<String, String>,
		?fixtures: Map<String, MutationFixtureReport>, ?stderr: String, ?stale: MutationFixtureReport, ?corruptFixture: String
	): String {
		final root: String = dir.file('work');
		final schema: String = dir.file('schema');
		SlotWorkroot.oneTrack(root, 'F');
		SlotWorkroot.slotFiles(root, [{
			name: 'F',
			patch: '$root/F.patch',
			filter: filter,
			expected: expected,
			killers: killers
		}], '${js.Node.process.pid}');
		composed(root, schema);
		File.saveContent('$root/${MutationSlot.KILLER_FIRST}', '');
		if (stale != null) {
			File.saveContent('$root/F.log', 'Previous run output\n');
			MutationFixtureFile.save('$root/F.log${MutationFixtureFile.SUFFIX}', stale);
		}
		for (token => report in reports) File.saveContent('$schema/${token.urlEncode()}.log', report);
		if (fixtures != null) for (token => report in fixtures)
			MutationFixtureFile.save('$schema/${token.urlEncode()}.log.fixtures', report);
		if (corruptFixture != null) File.saveContent('$schema/${corruptFixture.urlEncode()}.log.fixtures', '{');
		File.saveContent('$schema/stderr', stderr ?? '');
		File.saveContent('$schema/green.log', transcript(true, []));
		File.saveContent('$schema/test.js', [
			'const fs = require("node:fs");',
			'const report = __dirname + "/" + encodeURIComponent(process.env.APQ_TEST) + ".log";',
			'const hit = fs.existsSync(report);',
			'process.stdout.write(fs.readFileSync(hit ? report : __dirname + "/green.log"));',
			'if (fs.existsSync(report + ".fixtures")) fs.copyFileSync(report + ".fixtures", process.env.APQ_MUTATION_FIXTURE_REPORT);',
			'process.stderr.write(fs.readFileSync(__dirname + "/stderr"));',
			'process.exitCode = hit ? 1 : 0;'
		].join('\n'));
		final setting: String = 'APQ_MUTATION_FALLBACK_SLICES';
		final before: Null<String> = Sys.getEnv(setting);
		Sys.putEnv(setting, '2');
		try {
			Assert.equals(0, MutationSlot.run(1, root));
		} catch (exception: Exception) {
			Sys.putEnv(setting, before);
			throw exception;
		}
		Sys.putEnv(setting, before);
		return root;
	}

	private static function reading(verdict: String, detail: String, ?full: String): Classified {
		return { verdict: verdict, detail: detail, full: full };
	}

	/** A utest transcript of one class, red or green. */
	private static function transcript(ok: Bool, rows: Array<String>): String {
		final failed: Int = ok ? 0 : 1;
		return [
			'assertations: 12',
			'successes: 12',
			'errors: 0',
			'failures: $failed',
			'warnings: 0',
			'execution time: 0.01',
			'',
			ok ? 'results: ALL TESTS OK (success: true)' : 'results: FAILED (success: false)'
		].concat(rows).join('\n')
			+ '\n';
	}

	/** `body` with the kept-log directory set to `kept` (unset when empty), the caller's value put back after. */
	private static function withFailLogs(kept: String, body: () -> Void): Void {
		final saved: String = Sys.getEnv(MutationSlot.FAIL_LOGS_VAR) ?? '';
		Sys.putEnv(MutationSlot.FAIL_LOGS_VAR, kept);
		try {
			body();
		} catch (exception: Exception) {
			Sys.putEnv(MutationSlot.FAIL_LOGS_VAR, saved);
			throw exception;
		}
		Sys.putEnv(MutationSlot.FAIL_LOGS_VAR, saved);
	}

	/**
	 * Run track `name` in a fresh workroot of `dir` whose tree has no build file, so its patch applies and its build fails;
	 * the workroot's path.
	 */
	private static function failingTrack(dir: TempDir, name: String): String {
		final workroot: String = dir.file('work-${Std.random(1000000)}');
		SlotWorkroot.oneTrack(workroot, name);
		Assert.equals(0, MutationSlot.run(1, workroot));
		return workroot;
	}

	/** A script that names `test` as the test it started, then goes silent until it exits on its own well past the stall limit. */
	private static function stuckIn(test: String): String {
		return 'require(\'fs\').writeFileSync(process.env.APQ_TEST_PROGRESS, \'$test\');setTimeout(() => process.exit(0), 20000)';
	}

	/** `body` over a track log in a scratch directory, under a stall limit of one second that is put back after it. */
	private static function stalled(body: String -> Void): Void {
		final was: Null<String> = Sys.getEnv('APQ_MUTATION_STALL_TIMEOUT');
		Sys.putEnv('APQ_MUTATION_STALL_TIMEOUT', '1');
		try {
			TempDir.with(dir -> body(dir.file('track.log')));
		} catch (exception: Exception) {
			Sys.putEnv('APQ_MUTATION_STALL_TIMEOUT', was ?? '');
			throw exception;
		}
		Sys.putEnv('APQ_MUTATION_STALL_TIMEOUT', was ?? '');
	}

	private static function fixtureReport(
		assertions: Int, fixtures: Array<MutationFixtureFailure>, errors: Int = 0
	): MutationFixtureReport {
		return {
			runs: [{
				executed: fixtures.length,
				assertions: assertions,
				successes: assertions - fixtures.length,
				failures: fixtures.length - errors,
				errors: errors,
				warnings: 0,
				ok: false,
				noTests: false,
				fixtures: fixtures
			}]
		};
	}

	private static function fixtureFailure(method: String, line: Int, message: String): TestResult {
		final result: TestResult = new TestResult();
		result.pack = 'unit.sample';
		result.cls = 'SampleTest';
		result.method = method;
		result.assertations = new List();
		result.assertations.add(Failure(message, {
			fileName: 'SampleTest.hx',
			lineNumber: line,
			className: 'unit.sample.SampleTest',
			methodName: method
		}));
		return result;
	}

	/** Whether this platform has a time(1) that reports a process tree's cpu: elsewhere a track has no reading rather than a zero. */
	private static function meterReads(): Bool {
		return Sys.systemName() == 'Mac' && FileSystem.exists(Branches.TIME);
	}

	/** The composed build `schema` of the workroot `root`, which holds the arm of its track `F`. */
	private static function composed(root: String, schema: String): Void {
		FileSystem.createDirectory(schema);
		File.saveContent('$root/${MutationSlot.SCHEMA}', schema);
		File.saveContent('$schema/candidates', 'F\n');
		File.saveContent('$schema/state', 'ready\n');
		File.saveContent('$schema/map', 'F 1\n');
	}

	/**
	 * The workroot of the one track `F` that expects `fixture` red under killer-first, its class a file of the slot's tree, so the
	 * track is tried in a narrow build first.
	 */
	private static function narrowRoot(dir: TempDir, fixture: String): String {
		final root: String = dir.file('work');
		SlotWorkroot.oneTrack(root, 'F');
		final slot: String = MutationSlot.slotDir(root, 1);
		FileSystem.createDirectory('$slot/test/unit/sample');
		File.saveContent('$slot/test/unit/sample/SampleTest.hx', 'package unit.sample;\nclass SampleTest {}\n');
		cmd('git -C $slot add test').check();
		cmd('git -C $slot -c user.name=t -c user.email=t@t commit -q -m fixture').check();
		SlotWorkroot.slotFiles(root, [{
			name: 'F',
			patch: '$root/F.patch',
			filter: 'ALL',
			expected: fixture,
			killers: fixture
		}], '${js.Node.process.pid}');
		File.saveContent('$root/${MutationSlot.KILLER_FIRST}', '');
		return root;
	}

}
