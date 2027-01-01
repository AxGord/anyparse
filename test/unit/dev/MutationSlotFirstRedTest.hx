package unit.dev;

import dev.MutationSlot;
import sys.io.File;
import unit.cli.CliFixture;

/**
 * When the killer-first run of a generated mutant's track may end, and in which order it takes its fixtures. The runner is a
 * script that keeps the suite runner's contract: it runs the tests its `APQ_TEST` names in that order, and ends at the first
 * red one when `APQ_TEST_FAIL_FAST` asks for it.
 */
@:nullSafety(Strict) final class MutationSlotFirstRedTest extends Test {

	/** The cheap class goes first though the track names it last, and the costly one never starts. */
	@:pin('control')
	@:killer('M-SLOT-FIRST-RED-RUNS-ON', 'M-SLOT-CLASS-TIMES-UNREAD', 'M-KILLER-ORDER-NO-COST')
	public function testAGeneratedMutantsKillerRunEndsAtItsFirstRedFixture(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', MutantTrack.track(dir, { red: [MutantTrack.CHEAP, MutantTrack.COSTLY] }));
			Assert.same([[MutantTrack.CHEAP]], MutantTrack.runs(dir, 'mutant'));
			Assert.same([[MutantTrack.CHEAP]], MutantTrack.runs(dir, 'base'));
		});
	}

	/** Nothing is left out for a mutant no fixture catches: every reached fixture, then every slice of the filter. */
	@:pin('guard')
	public function testAMutantNothingCatchesRunsEverything(): Void {
		TempDir.with(dir -> {
			Assert.equals('SURVIVED', MutantTrack.track(dir, { red: [] }));
			final ran: Array<Array<String>> = MutantTrack.runs(dir, 'mutant');
			Assert.same([MutantTrack.CHEAP, MutantTrack.COSTLY], ran[0]);
			Assert.equals(3, ran.length);
			Assert.same([], MutantTrack.runs(dir, 'base'));
		});
	}

	/** A track that expects a failure by name proves it over every fixture it names. */
	@:pin('control')
	@:killer('M-SLOT-NAMED-TRACK-STOPS')
	public function testATrackExpectingAFailureByNameRunsWhole(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', MutantTrack.track(dir, { red: [MutantTrack.CHEAP, MutantTrack.COSTLY], expected: MutantTrack.CHEAP }));
			Assert.same([[MutantTrack.COSTLY, MutantTrack.CHEAP]], MutantTrack.runs(dir, 'mutant'));
		});
	}

	/**
	 * A fixture red without the mutant ends no run: its class goes last and the run is repeated, in the tree of the track both
	 * times, while the question whether it is red by itself is asked of the tree without the patch.
	 */
	@:pin('control')
	@:killer('M-SLOT-RED-WITHOUT-UNASKED', 'M-SLOT-RED-WITHOUT-ON-PATCHED-TREE')
	public function testAFixtureRedWithoutTheMutantEndsNoRun(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', MutantTrack.track(dir, { red: [MutantTrack.COSTLY], redBase: [MutantTrack.CHEAP] }));
			Assert.same([[MutantTrack.CHEAP], [MutantTrack.COSTLY]], MutantTrack.runs(dir, 'mutant'));
			Assert.same([[MutantTrack.CHEAP], [MutantTrack.COSTLY]], MutantTrack.runs(dir, 'base'));
			Assert.equals('b\nb\n', File.getContent(dir.file('schema/tree.mutant')));
			Assert.equals('a\na\n', File.getContent(dir.file('schema/tree.base')));
		});
	}

	/** With no other red fixture the whole run answers, as it does for a track that never stops. */
	@:pin('control')
	@:killer('M-SLOT-STOPS-ON-KNOWN-RED')
	public function testAMutantRedOnlyWhereTheBaseIsRunsWhole(): Void {
		TempDir.with(dir -> {
			final whole: Array<String> = [MutantTrack.COSTLY, MutantTrack.CHEAP];
			Assert.equals('SURVIVED', MutantTrack.track(dir, { red: [], redBase: [MutantTrack.CHEAP] }));
			final ran: Array<Array<String>> = MutantTrack.runs(dir, 'mutant');
			Assert.same([[MutantTrack.CHEAP], whole, whole], ran.slice(0, 3));
			Assert.equals(5, ran.length, 'a survivor of the killer run goes on to the slices of its filter');
			Assert.same([[MutantTrack.CHEAP], whole], MutantTrack.runs(dir, 'base'), 'its class is not asked again');
		});
	}

	/** The fixture an earlier gate's run of this mutant ended at goes first, whatever its class costs. */
	@:pin('control')
	@:killer('M-SLOT-PRIOR-KILLER-UNREAD', 'M-KILLER-ORDER-PRIOR-UNPLACED')
	public function testTheKillerOfAnEarlierRunGoesFirst(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', MutantTrack.track(dir, { red: [MutantTrack.CHEAP, MutantTrack.COSTLY], first: MutantTrack.COSTLY }));
			Assert.same([[MutantTrack.COSTLY]], MutantTrack.runs(dir, 'mutant'));
		});
	}

	/** Whether the prefix is green without a mutant is one question for every mutant that asks it. */
	public function testMutantsRunningTheSameFixturesAskOnceForTheTreeWithoutThem(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', MutantTrack.track(dir, { red: [MutantTrack.CHEAP], names: ['F', 'G'] }));
			Assert.same([[MutantTrack.CHEAP], [MutantTrack.CHEAP]], MutantTrack.runs(dir, 'mutant'));
			Assert.same([[MutantTrack.CHEAP]], MutantTrack.runs(dir, 'base'));
		});
	}

	/**
	 * A red run that names no fixture has no class to be asked without the mutant, so the whole run answers, asked as a whole.
	 */
	public function testARedRunNamingNoFixtureIsAnsweredByTheWholeRun(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', MutantTrack.track(dir, { red: [MutantTrack.CHEAP], marks: ['unreported'] }));
			Assert.same([[MutantTrack.CHEAP], [MutantTrack.COSTLY, MutantTrack.CHEAP]], MutantTrack.runs(dir, 'mutant'));
			Assert.same([[MutantTrack.COSTLY, MutantTrack.CHEAP]], MutantTrack.runs(dir, 'base'));
		});
	}

	/**
	 * Where the patch does not come off, nothing is known of the tree without it: no run ends early, none is made there, and a red
	 * run proves no kill.
	 */
	public function testATreeWhosePatchDoesNotComeOffEndsNoRun(): Void {
		TempDir.with(dir -> {
			Assert.equals('RUN-FAIL', MutantTrack.track(dir, { red: [MutantTrack.CHEAP], marks: ['spoil.mutant'] }));
			Assert.stringContains('the same run without the mutant reads RUN-FAIL', MutantTrack.detail(dir));
			Assert.same([
				[MutantTrack.CHEAP],
				[MutantTrack.COSTLY, MutantTrack.CHEAP],
				[MutantTrack.COSTLY, MutantTrack.CHEAP]
			], MutantTrack.runs(dir, 'mutant'));
			Assert.same([], MutantTrack.runs(dir, 'base'));
		});
	}

	/** A tree the patch does not go back on is no longer the track's, so the track has no verdict of a run. */
	public function testATreeWhosePatchDoesNotGoBackOnFailsTheTrack(): Void {
		TempDir.with(dir -> {
			Assert.equals('RUN-FAIL', MutantTrack.track(dir, { red: [MutantTrack.CHEAP], marks: ['spoil.base'] }));
			Assert.stringContains('its patch was not re-applied', MutantTrack.detail(dir));
		});
	}

	/** Such a build holds its cut whatever the switch says, so nothing could be asked of it without the cut. */
	public function testATrackBuiltOnItsOwnRunsWhole(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', MutantTrack.track(dir, { red: [], redBase: [MutantTrack.CHEAP, MutantTrack.COSTLY], own: true }));
			Assert.same([[MutantTrack.COSTLY, MutantTrack.CHEAP]], MutantTrack.runs(dir, 'base'));
		});
	}

	/** The slot says what it is doing while it runs without the mutant, which may take as long as the run before it. */
	public function testTheRunWithoutTheMutantIsASignOfLife(): Void {
		TempDir.with(dir -> {
			final saved: Null<String> = Sys.getEnv(MutationSlot.PROGRESS_VAR);
			Sys.putEnv(MutationSlot.PROGRESS_VAR, dir.file('progress'));
			CliFixture.always(() -> Sys.putEnv(MutationSlot.PROGRESS_VAR, saved), () -> {
				Assert.equals('KILLED', MutantTrack.track(dir, { red: [MutantTrack.CHEAP] }));
			});
			Assert.equals('arms: F running without its cut', File.getContent(dir.file('schema/progress.base')));
		});
	}

}
