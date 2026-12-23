package unit.dev;

import dev.ArmSweep;
import dev.BaselineWarm.WarmStart;
import dev.GateReuse;
import dev.Land;
import dev.LandFmtRace;
import dev.LandFormat;
import dev.LandRedOwner;
import dev.LandSweep;
import dev.SuiteImpact.SuiteScope;
import devkit.Args.UsageError;
import devkit.Cmd.cmd;
import devkit.Summary.Outcome;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** What a `Land.land` run over a scratch repository left behind. */
private typedef Landing = {

	var status: Int;
	var output: String;

	/** The flags of every battery the run started. */
	var flags: Array<Array<String>>;

	/** The commits whose whole suite the landing started, the commit the scope was asked against, the classes it listed. */
	var started: Array<String>;

	/** The commits the baseline warm was started for. */
	var warmed: Array<String>;

	/** The commits an arm sweep was started for. */
	var swept: Array<String>;

	/** One entry per probe-fold step call: the slice it was given and how many whole-suite starts had happened by then. */
	var folded: Array<String>;

	var impactBase: String;
	var selected: String;

	/** The snapshot key of the commit `main` ends at. */
	var headAfter: String;

	/**
	 * The commit `main` was at before the run and its snapshot key; when a battery made the snapshot, the commit of the tree
	 * it ran over and whether that tree outlived it.
	 */
	var headBefore: String;

	var base: String;
	var builtFrom: String;
	var builtTreeLeft: Bool;

	/** Whether the landings were counted. */
	var tallied: Bool;

	var builds: Int;

	/** The trees the binaries were built in. */
	var compiled: Array<String>;

	/** The binary the stand-in build writes, as main's checkout holds it after the landing; empty when it holds none. */
	var engine: String;

	/** What the landing's own battery ran over; empty fields when it ran none. */
	var judged: Judged;

	/** The suite weights main's checkout holds after the landing; empty for none. */
	var weights: String;

	/** Whether the candidate tree outlived the landing. */
	var candidateLeft: Bool;

	var merging: Bool;
	var dirty: String;
	var merged: Bool;

	/** Whether `main` is at another commit than before the run. */
	var moved: Bool;

	/** The parents of the commit `main` ends at. */
	var parents: Int;

	/** The commits `main` ends with. */
	var commits: Int;

	/** The message and the author of the head commit. */
	var message: String;

	var author: String;

	/** The status and the output of a second landing of the same branch right after the first. */
	var againStatus: Int;

	var againOutput: String;

	/** The contents, after the run, of the paths the setup asked to read. */
	var files: Map<String, String>;

	/** The merge brief the run wrote, or empty. */
	var brief: String;

	/** The log of the `prose-refs` row, or empty. */
	var proseLog: String;

	/** The fix list the land left for a fix round of a battery red only on rows the branch owns, or empty. */
	var redOwnerFixes: String;

}

/** The tree a landing's own battery ran over, its HEAD then, and the suite weights it found there. */
private typedef Judged = { var tree: String; var head: String; var weights: String; }

/** The battery a landing asks for: whether in full, and the landings the count already holds. */
private typedef Battery = {

	var full: Bool;
	var landed: Int;

	/** Whether the script is red. */
	@:optional
	var fails: Bool;

	/** What a red script leaves in its log. */
	@:optional
	var redLog: String;

	/**
	 * Whether the cache lacks the snapshot of the commit landed onto; whether the battery that makes it is red but still
	 * leaves a snapshot, or leaves none.
	 */
	@:optional
	var noSnapshot: Bool;

	@:optional
	var baseRed: Bool;

	@:optional
	var baseFails: Bool;

	/** The battery table the base's snapshot keeps, when it keeps one. */
	@:optional
	var baseRows: String;

	/** Whether the paths of the merge cannot be read. */
	@:optional
	var unreadable: Bool;

}

/** One file written whole. */
private typedef Edit = { final path: String; final content: String; }

/** What a scratch repository holds beside the one commit of the branch. */
private typedef Setup = {

	/** The text of `.gitattributes`. */
	@:optional
	var attributes: String;

	/** Files in the base commit, and files the branch's commit writes beside its own. */
	@:optional
	var base: Array<Edit>;

	@:optional
	var onSide: Array<Edit>;

	/** One more commit on the branch per edit. */
	@:optional
	var moreCommits: Array<Edit>;

	/** One commit on `main` after the branch point. */
	@:optional
	var onMain: Array<Edit>;

	/** Whether `main` already holds the branch's patch as a commit of its own, made by hand, with no trailer. */
	@:optional
	var handPicked: Bool;

	/** Whether `main` already holds the branch's commit. */
	@:optional
	var preLanded: Bool;

	/** Whether a worktree holds the branch, its gate's logs beside it holding a record. */
	@:optional
	var gated: Bool;

	/** The message of the branch's commit, and the `-m` of the landing. */
	@:optional
	var sideMessage: String;

	@:optional
	var message: String;

	/** The trailers the landing marks its commit with beside `Slice`. */
	@:optional
	var trailers: Array<String>;

	/** The places the landing settles for the merge driver (`--resolve`). */
	@:optional
	var resolve: Array<String>;

	/** What the user does in the repository while the binaries are built, and whether the branch is landed a second time. */
	@:optional
	var during: (repo: String) -> Void;

	@:optional
	var again: Bool;

	/** The writer runs of the `fmt` step; the ones that rewrite nothing when absent. */
	@:optional
	var format: FormatTools;

	/** The paths whose contents the run reports. */
	@:optional
	var read: Array<String>;

	/** Documents of the skills directory the landing reads beside the repository's own prose. */
	@:optional
	var skills: Array<Edit>;

	/** The scope the merge needs, or none for a land with no scope seam. */
	@:optional
	var impact: SuiteScope;

	/** The baseline warm seam: `starts` or `throws`; no seam when absent. */
	@:optional
	var warm: String;

	/** Whether the probe-fold seam is wired (it records its calls); no seam when absent. */
	@:optional
	var fold: Bool;

	/** Whether an earlier land's whole suite ended red. */
	@:optional
	var redRecord: Bool;

	/** The suite weights main's checkout holds before the landing. */
	@:optional
	var weights: String;

	/** The suite weights the landing's battery writes into its tree, as a green unfiltered suite does. */
	@:optional
	var measured: String;

}

/**
 * `dev land` over a scratch repository: a slice of one commit lands on `main` linearly with its `Slice` trailer, made and
 * judged in a candidate tree first, so a step that does not pass — one that threw as much as one that failed, a red battery
 * as much as a conflict — leaves `main` as it was; and the battery's flags follow the lease.
 */
@:nullSafety(Strict) final class LandTest extends Test {

	/** Where a tree keeps the suite weights its shards balance on. */
	private static inline final WEIGHTS: String = dev.Shard.WEIGHTS;

	/** A merge driver that writes its own text over ours and reports the merge. */
	private static inline final DRIVER_STUB: String = "const fs = require('fs'); const a = process.argv;\n"
		+ "if (a[2] === 'merge-file') { fs.writeFileSync(a[4], 'by the driver\\n');\n"
		+ "process.stderr.write('auto-merged: ' + a[a.indexOf('--path') + 1] + ' (stub)\\n'); }\n";

	/** A merge driver that leaves one place both sides changed, as `apq merge-file` reports it. */
	private static inline final CONFLICT_STUB: String = "const fs = require('fs'); const a = process.argv;\n"
		+ "if (a[2] === 'merge-file') { fs.writeFileSync(a[4], 'conflicted\\n');\n"
		+ "process.stderr.write('merge-conflict: ' + a[a.indexOf('--path') + 1] + ' C.f (ours changed, theirs changed)\\n');\n"
		+ 'process.exitCode = 1; }\n';

	/** A merge driver that writes the choices it was handed over ours. */
	private static inline final CHOICES_STUB: String = "const fs = require('fs'); const a = process.argv;\n"
		+ "if (a[2] === 'merge-file') { const i = a.indexOf('--choices');\n"
		+ "fs.writeFileSync(a[4], i < 0 ? 'none\\n' : fs.readFileSync(a[i + 1])); }\n";

	/** The slice branch of the scratch repository; its id, `S1`, is what the trailer names. */
	private static final BRANCH: String = 'batch/hxqb-S1';

	@:pin('control')
	@:killer('M-LAND-CANDIDATE-LEFT')
	public function testABuildThatThrewLeavesMainAndNoCandidateTree(): Void {
		final run: Landing = landing(() -> throw 'the compiler could not be started');
		Assert.equals(1, run.status);
		Assert.isTrue(run.output.indexOf('not run') >= 0);
		Assert.equals(1, run.builds);
		Assert.equals('', run.engine);
		Assert.isFalse(run.merging);
		Assert.equals('', run.dirty);
		Assert.isFalse(run.merged);
		Assert.isFalse(run.moved);
		Assert.isFalse(run.candidateLeft);
	}

	public function testABuildThatFailedTakesThePickBack(): Void {
		final run: Landing = landing(() -> Failed('no good'));
		Assert.equals(1, run.status);
		Assert.isFalse(run.merging);
		Assert.equals('', run.dirty);
		Assert.isFalse(run.merged);
	}

	@:pin('control')
	@:killer('M-LAND-MAIN-BINARIES-STALE')
	public function testAGreenLandingInstallsTheCandidatesBinariesInMain(): Void {
		final run: Landing = landing(() -> Passed);
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.merged);
		Assert.equals(1, run.builds, 'main takes the candidate\'s binaries, it is not built again');
		Assert.isTrue(run.compiled[0].endsWith('/candidate'), run.compiled.join(' '));
		Assert.equals('built\n', run.engine);
		Assert.stringContains('1 file(s) of the candidate\'s build', run.output);
		Assert.isFalse(run.candidateLeft);
		Assert.stringContains('main at ${run.headAfter.substr(0, 7)}', run.output);
	}

	@:pin('control')
	@:killer('M-LAND-FMT-RACE-READ')
	public function testAFmtRowRedOnAFileOnlyMainChangedPrintsTheRaceVerdict(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', {
			full: false,
			landed: 0,
			fails: true,
			redLog: fmtRedLog('src/X.hx')
		}, { onMain: [{ path: 'src/X.hx', content: 'x\n' }] });
		Assert.equals(1, run.status);
		Assert.stringContains('\nfmt-race src/X.hx\n', run.output);
		Assert.stringContains('apq fmt --write src/X.hx', run.output);
		Assert.isFalse(run.moved);
	}

	/** The branch's own drifted file is no race of main's: the row is the branch's, and the land leaves its fix list for a round. */
	@:pin('control')
	@:killer('M-LAND-FMT-RACE-READ-OWN', 'M-LAND-RED-OWNER-FIX-LIST')
	public function testAFmtRowRedOnAFileTheBranchChangedIsTheBranchsNotARace(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', {
			full: false,
			landed: 0,
			fails: true,
			redLog: fmtRedLog('src/X.hx'),
			baseRows: 'fmt  passed      1.0s\n'
		}, {
			base: [{ path: 'src/X.hx', content: 'a\nb\nc\nd\ne\nf\ng\nh\n' }],
			onSide: [{ path: 'src/X.hx', content: 'A\nb\nc\nd\ne\nf\ng\nh\n' }],
			onMain: [{ path: 'src/X.hx', content: 'a\nb\nc\nd\ne\nf\ng\nH\n' }]
		});
		Assert.equals(1, run.status);
		Assert.isFalse(run.output.contains('fmt-race'), run.output);
		Assert.stringContains('\nred-owner branch fmt files=src/X.hx\n', run.output);
		Assert.stringContains('- fmt: ${LandFmtRace.LISTED}', run.redOwnerFixes);
		Assert.stringContains('battery.log', run.redOwnerFixes);
	}

	@:pin('control')
	@:killer('M-LAND-COMMITS-BEFORE-BATTERY')
	public function testARedBatteryLeavesMainUntouchedAndNamesTheCandidate(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0, fails: true });
		Assert.equals(1, run.status);
		Assert.isFalse(run.moved);
		Assert.equals('', run.dirty);
		Assert.isFalse(run.merging);
		Assert.equals('', run.engine, 'main keeps its binaries when it did not advance');
		Assert.isFalse(run.candidateLeft);
		Assert.stringContains('main untouched at ${run.headBefore.substr(0, 7)}, candidate ', run.output);
	}

	@:pin('control')
	@:killer('M-LAND-BATTERY-JUDGES-MAIN')
	public function testTheBatteryJudgesTheCandidateCommitMainThenAdvancesTo(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0 });
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.judged.tree.endsWith('/candidate'), run.judged.tree);
		Assert.isTrue(run.judged.head.startsWith(run.headAfter), '${run.judged.head} judged, main at ${run.headAfter}');
		Assert.isTrue(run.moved);
	}

	@:pin('control')
	@:killer('M-LAND-WEIGHTS-NOT-SEEDED')
	@:killer('M-LAND-WEIGHTS-NOT-KEPT')
	public function testTheBatteryBalancesOnMainsWeightsAndAGreenLandKeepsWhatItMeasured(): Void {
		final run: Landing = landing(
			() -> Passed, 'docs/note.md', { full: false, landed: 0 }, null, { weights: 'unit.ATest\t5\n', measured: 'unit.ATest\t7\n' }
		);
		Assert.equals(0, run.status, run.output);
		Assert.equals('unit.ATest\t5\n', run.judged.weights);
		Assert.equals('unit.ATest\t7\n', run.weights);
		Assert.stringContains('the suite weights its battery measured', run.output);
	}

	public function testARedLandKeepsMainsWeights(): Void {
		final run: Landing = landing(
			() -> Passed, 'docs/note.md', { full: false, landed: 0, fails: true },
			null, { weights: 'unit.ATest\t5\n', measured: 'unit.ATest\t7\n' }
		);
		Assert.equals(1, run.status);
		Assert.equals('unit.ATest\t5\n', run.weights);
	}

	public function testTheBatteryIsQuickUnlessAskedFull(): Void {
		Assert.same(['--quick'], Land.batteryFlags(false, false, false, null, false, []));
		Assert.same([], Land.batteryFlags(false, false, true, null, false, []));
		Assert.same(['--allow-blast', '--snapshot', '--quick'], Land.batteryFlags(true, true, false, null, false, []));
	}

	public function testTheSuiteTakesTheShardsALeaseLeavesBesideTheLightBranches(): Void {
		Assert.same(['--quick', '-n', '5'], Land.batteryFlags(false, false, false, 8, false, []));
		Assert.same(
			['--quick', '-n', '4'],
			Land.batteryFlags(false, false, false, 8, true, []), 'a client lint holds the oracle branch a second thread'
		);
		Assert.same(['--quick', '-n', '1'], Land.batteryFlags(false, false, false, 4, false, []));
		Assert.same(['--quick', '-n', '1'], Land.batteryFlags(false, false, false, 2, false, []));
		Assert.same(
			['--allow', 'corpus', '--allow', 'lint', '--quick'], Land.batteryFlags(false, false, false, null, false, ['corpus', 'lint'])
		);
	}

	/**
	 * A land hands its battery a ledger file of its own and records what the battery wrote there, its `battery` step cut by
	 * the battery's span; an earlier attempt's file in the same logs is never this land's.
	 */
	@:pin('control')
	@:killer('M-LAND-STALE-BATTERY-ROWS')
	public function testAQuietLandingRunsTheQuickBattery(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0 });
		Assert.equals(0, run.status);
		Assert.same([['--quick', '--base', run.base]], run.flags);
		Assert.isTrue(run.output.indexOf('battery quick') >= 0, run.output);
		Assert.isTrue(run.output.indexOf('ledger\tsuite\tbattery\t300') >= 0, run.output);
		Assert.isTrue(run.output.indexOf('ledger\tspan\tbattery\t400') >= 0, run.output);
		Assert.isTrue(run.output.indexOf('ledger\tbattery-overhead\tland\t') >= 0, run.output);
		Assert.equals(-1, run.output.indexOf(LandLedgerSeam.STALE_ROW), run.output);
	}

	@:pin('control')
	@:killer('M-LAND-DIVERGENCE-PATH-STAYS-QUICK')
	public function testAPathWhereShardsDivergeRunsTheFullBattery(): Void {
		final run: Landing = landing(() -> Passed, 'test/testkit/Extra.hx', { full: false, landed: 0 });
		Assert.equals(0, run.status);
		Assert.same([['--base', run.base, '--queue', LandSweep.QUEUE]], run.flags);
		Assert.isTrue(run.output.indexOf('battery full: touches test/testkit/Extra.hx') >= 0, run.output);
	}

	@:pin('control')
	@:killer('M-LAND-TENTH-LANDING-STAYS-QUICK')
	@:killer('M-LAND-RED-PROBE-FILED-IN-CANDIDATE')
	public function testTheTenthLandingRunsTheFullBattery(): Void {
		final ninth: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 8 });
		Assert.same([['--quick', '--base', ninth.base]], ninth.flags);
		final tenth: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 9 });
		Assert.same([['--base', tenth.base, '--queue', LandSweep.QUEUE]], tenth.flags, 'a full battery files in main\'s queue');
		Assert.isTrue(tenth.output.indexOf('battery full: landing 10') >= 0, tenth.output);
	}

	/** The battery is handed the land's own ledger file, and the rows it writes there come back as the land's ledger lines. */
	@:pin('control')
	@:killer('M-LAND-NO-LEDGER-FLAG')
	public function testAskedForFullTheBatteryIsFullWhateverTheMergeBrings(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: true, landed: 0 });
		Assert.same([['--base', run.base, '--queue', LandSweep.QUEUE]], run.flags);
		Assert.isTrue(run.output.indexOf('battery full: --full') >= 0, run.output);
		Assert.isTrue(run.output.indexOf('ledger\tspan\tbattery\t400') >= 0, run.output);
	}

	public function testEveryPathWhereShardsAndTheMonolithCanDivergeAsksForFull(): Void {
		for (path in [
			'test/testkit/FixtureCompileCache.hx',
			'tools/src/dev/Shard.hx',
			'tools/src/dev/ShardPlan.hx',
			'src/anyparse/query/SharedParseTier.hx',
			'src/anyparse/query/FormatConfigDiscovery.hx',
			'src/anyparse/grammar/haxe/query/HaxeQueryPlugin.hx',
			'src/anyparse/macro/QueryWalkerCodegen.hx',
			'src/anyparse/runtime/Parser.hx',
			'tools/src/dev/TestTranscript.hx',
			'test/RunTests.hx',
			'tools/src/dev/Battery.hx'
		]) Assert.notNull(Land.fullReason(['docs/a.md', path], 1, false, Land.FULL_EVERY), path);
		for (path in [
			'docs/testing.md',
			'src/anyparse/query/Linter.hx',
			'test/unit/dev/ShardPlanTest.hx',
			'tools/src/dev/Land.hx'
		]) Assert.isNull(Land.fullReason([path], 1, false, Land.FULL_EVERY), path);
	}

	public function testPathsGitCannotSayAskForFull(): Void {
		Assert.notNull(Land.fullReason(null, 1, false, Land.FULL_EVERY));
	}

	public function testTheEveryRuleIsSwitchedOffByANonPositiveInterval(): Void {
		Assert.isNull(Land.fullReason(['docs/a.md'], 10, false, 0));
		Assert.notNull(Land.fullReason(['docs/a.md'], 10, false, 10));
	}

	public function testARedBatteryNamesItsModeInTheFailure(): Void {
		final quick: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0, fails: true });
		Assert.equals(1, quick.status);
		Assert.isTrue(quick.output.indexOf('battery quick — the battery is red') >= 0, quick.output);
		final full: Landing = landing(() -> Passed, 'test/testkit/Extra.hx', { full: false, landed: 0, fails: true });
		Assert.isTrue(full.output.indexOf('battery full: touches test/testkit/Extra.hx — the battery is red') >= 0, full.output);
	}

	public function testNoBatteryCountsNoLanding(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md');
		Assert.equals(0, run.status);
		Assert.same([], run.flags);
		Assert.isFalse(run.tallied);
		Assert.isTrue(landing(() -> Passed, 'docs/note.md', { full: false, landed: 0 }).tallied);
	}

	public function testMergedPathsNobodyCanReadRunTheFullBattery(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0, unreadable: true });
		Assert.same([['--base', run.base, '--queue', LandSweep.QUEUE]], run.flags);
		Assert.isTrue(run.output.indexOf('battery full: the merged paths are unknown') >= 0, run.output);
	}

	public function testAFileRenamedOutOfTheTestKitAsksForFull(): Void {
		final run: Landing = landing(() -> Passed, 'docs/moved.md', { full: false, landed: 0 }, 'test/testkit/Old.hx');
		Assert.same([['--base', run.base, '--queue', LandSweep.QUEUE]], run.flags);
		Assert.isTrue(run.output.indexOf('battery full: touches test/testkit/Old.hx') >= 0, run.output);
	}

	public function testTheSnapshotDirectoryDefaultsUnderHome(): Void {
		Assert.equals('/x/cache', Land.cacheDir(name -> name == 'ANYPARSE_BLAST_CACHE' ? '/x/cache' : '/home/u'));
		Assert.equals('/home/me/anyparse-blast-cache', Land.cacheDir(name -> name == 'HOME' ? '/home/me' : null));
	}

	@:pin('control')
	@:killer('M-LAND-COMMIT-LOSES-AUTHOR')
	public function testASliceLandsAsOneLinearCommitOnTopOfMain(): Void {
		final run: Landing = landing(() -> Passed);
		Assert.equals(0, run.status);
		Assert.isTrue(run.merged);
		Assert.equals(1, run.parents);
		Assert.equals(2, run.commits);
		Assert.equals('land', run.author);
	}

	public function testMainThatMovedOnTakesTheSliceWithoutAMergeCommit(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, { onMain: [{ path: 'c.txt', content: 'c\n' }], read: ['c.txt'] });
		Assert.equals(0, run.status);
		Assert.isTrue(run.merged);
		Assert.equals(1, run.parents);
		Assert.equals(3, run.commits);
		Assert.equals('c\n', run.files['c.txt']);
	}

	@:pin('control')
	@:killer('M-LAND-NO-SLICE-TRAILER')
	public function testTheCommitCarriesASliceTrailerNamingTheBranchsSlice(): Void {
		final run: Landing = landing(() -> Passed);
		Assert.isTrue(run.message.startsWith('side\n'), run.message);
		Assert.isTrue(run.message.endsWith('\n\nSlice: S1'), run.message);
	}

	public function testASliceTrailerTheMessageHasIsKept(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, { sideMessage: 'side\n\nSlice: OTHER' });
		Assert.equals('side\n\nSlice: OTHER', run.message);
	}

	public function testTheMessageAskedForReplacesTheBranchsOwn(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, { message: 'asked for' });
		Assert.equals('asked for\n\nSlice: S1', run.message);
	}

	public function testTheMetricTrailersFollowTheSliceTrailer(): Void {
		final trailers: Array<String> = Land.metricTrailers('2', '150000');
		Assert.same(['Review-Rounds: 2', 'Tokens: 150000'], trailers);
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, { trailers: trailers });
		Assert.equals('side\n\nSlice: S1\nReview-Rounds: 2\nTokens: 150000', run.message);
	}

	public function testAMetricThatIsNoCountIsRefused(): Void {
		Assert.same([], Land.metricTrailers(null, null));
		Assert.raises(Land.metricTrailers.bind('two', null), devkit.Args.UsageError);
	}

	public function testTheSliceIdIsTheBranchNameWithoutItsPrefix(): Void {
		Assert.equals('LAND-2', Land.sliceId('batch/hxqb-LAND-2'));
		Assert.equals('FB2b', Land.sliceId('hxqb-FB2b'));
		Assert.equals('odd', Land.sliceId('feature/odd'));
		Assert.equals('plain', Land.sliceId('plain'));
	}

	@:pin('control')
	@:killer('M-LAND-ANY-NUMBER-OF-COMMITS')
	public function testABranchOfSeveralCommitsIsRefusedAndMainStaysPut(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, { moreCommits: [{ path: 'c.txt', content: 'c\n' }] });
		Assert.equals(1, run.status);
		Assert.isTrue(run.output.indexOf('carries 2 commits') >= 0, run.output);
		Assert.isFalse(run.moved);
		Assert.equals('', run.dirty);
		Assert.equals(0, run.builds);
	}

	public function testABranchMainAlreadyHoldsIsRefused(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, { preLanded: true });
		Assert.equals(1, run.status);
		Assert.isTrue(run.output.indexOf('has no commit the checked-out branch lacks') >= 0, run.output);
		Assert.isFalse(run.moved);
	}

	@:pin('control')
	@:killer('M-LAND-CANDIDATE-LEFT')
	public function testAConflictTakesThePickBackWithNothingLeftHanging(): Void {
		final run: Landing = landing(
			() -> Passed, 'a.txt', null, null, { onMain: [{ path: 'a.txt', content: 'main\n' }], read: ['a.txt'] }
		);
		Assert.equals(1, run.status);
		Assert.isTrue(run.output.indexOf('git could not merge a.txt') >= 0, run.output);
		Assert.isFalse(run.merging);
		Assert.isFalse(run.moved);
		Assert.equals('', run.dirty);
		Assert.equals('main\n', run.files['a.txt']);
		Assert.equals(0, run.builds);
		Assert.isFalse(run.candidateLeft);
	}

	public function testAnAppendOnlyFileBothSidesAppendedToKeepsBothLines(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, {
			attributes: 'notes.md merge=union\n',
			base: [{ path: 'notes.md', content: 'x\n' }],
			onSide: [{ path: 'notes.md', content: 'x\nside\n' }],
			onMain: [{ path: 'notes.md', content: 'x\nmain\n' }],
			read: ['notes.md']
		});
		Assert.equals(0, run.status);
		Assert.equals('x\nmain\nside\n', run.files['notes.md']);
	}

	public function testTheGrammarDriverIsNamedAndWhatItMergedIsADetailLine(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, {
			attributes: 'arms.json merge=anyparse\n',
			base: [
				{ path: 'arms.json', content: 'x\n' },
				{ path: 'bin/apq.js', content: DRIVER_STUB }
			],
			onSide: [{ path: 'arms.json', content: 'side\n' }],
			onMain: [{ path: 'arms.json', content: 'main\n' }],
			read: ['arms.json']
		});
		Assert.equals(0, run.status, run.output);
		Assert.equals('by the driver\n', run.files['arms.json']);
		Assert.isTrue(run.output.indexOf('auto-merged: arms.json (stub)') >= 0, run.output);
	}

	public function testAPlaceTheDriverLeftFailsThePickWithABrief(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, {
			attributes: 'arms.json merge=anyparse\n',
			base: [
				{ path: 'arms.json', content: 'x\n' },
				{ path: 'bin/apq.js', content: CONFLICT_STUB }
			],
			onSide: [{ path: 'arms.json', content: 'side\n' }],
			onMain: [{ path: 'arms.json', content: 'main\n' }],
			read: ['arms.json']
		});
		Assert.equals(1, run.status);
		Assert.isTrue(run.output.indexOf('1 place(s) to choose') >= 0, run.output);
		Assert.isFalse(run.merging);
		Assert.equals('main\n', run.files['arms.json']);
		Assert.isTrue(run.brief.indexOf('### `C.f` — ours changed, theirs changed') >= 0, run.brief);
		Assert.isTrue(run.brief.indexOf('--resolve \'arms.json#C.f=theirs\'') >= 0, run.brief);
	}

	public function testAResolutionReachesTheDriver(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, {
			attributes: 'arms.json merge=anyparse\n',
			base: [
				{ path: 'arms.json', content: 'x\n' },
				{ path: 'bin/apq.js', content: CHOICES_STUB }
			],
			onSide: [{ path: 'arms.json', content: 'side\n' }],
			onMain: [{ path: 'arms.json', content: 'main\n' }],
			resolve: ['arms.json#C (head)=theirs'],
			read: ['arms.json']
		});
		Assert.equals(0, run.status, run.output);
		Assert.equals('arms.json\tC (head)\ttheirs\n', run.files['arms.json']);
	}

	public function testAResolutionOfAnotherShapeIsRefused(): Void {
		Assert.equals('a.hx\tC.f#2\tboth\n', Land.choiceLine('a.hx#C.f#2=both'));
		Assert.raises(Land.choiceLine.bind('a.hx=ours'), UsageError);
		Assert.raises(Land.choiceLine.bind('a.hx#C.f=mine'), UsageError);
		Assert.equals("'/a b/it'\\''s'", Land.shellQuoted("/a b/it's"));
	}

	@:pin('control')
	@:killer('M-LAND-ARMS-REGISTRY-ASKS-FULL')
	public function testTheArmRegistryAloneAsksForNoFullBattery(): Void {
		Assert.isNull(Land.fullReason(['test/testkit/arms/anyparse.query.json', 'docs/a.md'], 1, false, Land.FULL_EVERY));
		Assert.equals(
			'touches test/testkit/Extra.hx',
			Land.fullReason(['test/testkit/arms/anyparse.query.json', 'test/testkit/Extra.hx'], 1, false, Land.FULL_EVERY)
		);
	}

	@:pin('control')
	@:killer('M-LAND-ARMS-REGISTRY-ASKS-FULL')
	public function testTheFmtOwnershipRecordAloneAsksForNoFullBattery(): Void {
		Assert.isNull(Land.fullReason(['test/testkit/fmt-ownership.json', 'docs/a.md'], 1, false, Land.FULL_EVERY));
		Assert.equals(
			'touches test/testkit/Extra.hx',
			Land.fullReason(['test/testkit/fmt-ownership.json', 'test/testkit/Extra.hx'], 1, false, Land.FULL_EVERY)
		);
	}

	@:pin('control')
	@:killer('M-LAND-ADVANCE-RESETS-HARD')
	public function testWhatTheUserEditedInMainMeanwhileOutlivesTheAdvance(): Void {
		final run: Landing = landing(
			() -> Passed, 'b.txt', null, null,
			{ during: repo -> File.saveContent('$repo/a.txt', 'user edit\n'), read: ['a.txt'] }
		);
		Assert.equals(0, run.status, run.output);
		Assert.equals('user edit\n', run.files['a.txt']);
		Assert.equals('M a.txt', run.dirty);
		Assert.isTrue(run.merged);
		Assert.isTrue(run.moved);
	}

	public function testAnAdvanceThatWouldOverwriteWhatTheUserWroteIsRefused(): Void {
		final run: Landing = landing(
			() -> Passed, 'b.txt', null, null,
			{ during: repo -> File.saveContent('$repo/b.txt', 'user edit\n'), read: ['b.txt'] }
		);
		Assert.equals(1, run.status);
		Assert.equals('user edit\n', run.files['b.txt']);
		Assert.stringContains('`git merge --ff-only` refused', run.output);
		Assert.stringContains('main untouched at ', run.output);
		Assert.isFalse(run.moved);
		Assert.equals(1, run.builds);
		Assert.isFalse(run.candidateLeft);
	}

	@:pin('control')
	@:killer('M-LAND-ADVANCE-IGNORES-MOVED-MAIN')
	public function testMainTakenBackMeanwhileIsNeverAdvanced(): Void {
		final run: Landing = landing(
			() -> Passed, 'b.txt', null, null,
			{ onMain: [{ path: 'c.txt', content: 'c\n' }], during: repo -> git(repo, ['reset', '-q', '--keep', 'HEAD~1']) }
		);
		Assert.equals(1, run.status);
		Assert.stringContains('main moved since the landing began', run.output);
		Assert.equals(1, run.commits, 'the commit the user took off main stays off');
		Assert.isFalse(run.merged);
		Assert.equals(1, run.builds);
	}

	public function testMainThatMovedOnMeanwhileIsNeverAdvanced(): Void {
		final run: Landing = landing(
			() -> Passed, 'b.txt', null, null,
			{ during: repo -> git(repo, ['commit', '-q', '--allow-empty', '-m', 'the user commits']) }
		);
		Assert.equals(1, run.status);
		Assert.stringContains('main moved since the landing began', run.output);
		Assert.equals(2, run.commits);
		Assert.equals('the user commits', run.message);
		Assert.isFalse(run.merged);
	}

	@:pin('control')
	@:killer('M-LAND-LANDED-AGAIN-PASSES')
	public function testABranchLandedAlreadyIsRefusedBeforeTheBuild(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, { again: true });
		Assert.equals(0, run.status);
		Assert.equals(1, run.againStatus);
		Assert.isTrue(run.againOutput.indexOf('`batch/hxqb-S1` is landed already as ') >= 0, run.againOutput);
		Assert.equals(1, run.builds);
		Assert.equals(2, run.commits);
	}

	@:pin('control')
	@:killer('M-LAND-LANDED-BY-PATCH-PASSES')
	public function testABranchWhosePatchMainHoldsWithNoTrailerIsRefused(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, { handPicked: true });
		Assert.equals(1, run.status);
		Assert.isTrue(run.output.indexOf('is landed already as a commit with the same patch') >= 0, run.output);
		Assert.equals(0, run.builds);
	}

	public function testTheBatteryIsPinnedToTheCommitTheLandingMergedOnto(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0 });
		Assert.equals(run.headBefore.substr(0, dev.Battery.KEY_LENGTH), run.base);
		Assert.same([['--quick', '--base', run.base]], run.flags);
		Assert.equals('', run.builtFrom, 'a base the cache holds is not made again');
	}

	public function testABaseWithoutASnapshotGetsOneFromADetachedTreeOfIt(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0, noSnapshot: true });
		Assert.equals(0, run.status);
		Assert.equals(2, run.flags.length);
		Assert.same(['--snapshot', '--quick', '--no-base', '--repo'], run.flags[0].slice(0, 4));
		Assert.equals(run.headBefore, run.builtFrom, 'the snapshot is taken of the commit landed onto, not of the landing');
		Assert.isFalse(run.builtTreeLeft);
		Assert.same(['--quick', '--base', run.base], run.flags[1]);
		Assert.isTrue(run.output.indexOf('had no snapshot — made') >= 0, run.output);
	}

	public function testASnapshotOfTheBaseThatCannotBeMadeFailsTheLanding(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', {
			full: false,
			landed: 0,
			noSnapshot: true,
			baseFails: true
		});
		Assert.equals(1, run.status);
		Assert.equals(1, run.flags.length, 'the landing\'s own battery does not run against a base nobody could snapshot');
		Assert.isTrue(run.output.indexOf('could not be made') >= 0, run.output);
		Assert.isFalse(run.builtTreeLeft);
		Assert.isFalse(run.moved, 'the base is ensured before the pick, so main is untouched');
		Assert.isFalse(run.merged);
		Assert.equals(0, run.builds);
		Assert.equals('', run.dirty);
	}

	public function testARedBatteryOfTheBaseStillServesAsTheBase(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', {
			full: false,
			landed: 0,
			noSnapshot: true,
			baseRed: true
		});
		Assert.equals(0, run.status);
		Assert.equals(2, run.flags.length);
		Assert.same(['--quick', '--base', run.base], run.flags[1]);
		Assert.isTrue(run.output.indexOf('was red — its snapshot is the base all the same') >= 0, run.output);
	}

	@:pin('control')
	@:killer('M-LAND-FMT-REWRITE-NOT-STAGED')
	@:killer('M-LAND-FMT-NOT-NAMED')
	public function testALayoutRewriteIsFoldedIntoTheCommitAndNamedInIt(): Void {
		final run: Landing = formatting(rewriting('layout', Passed));
		Assert.equals(0, run.status, run.output);
		Assert.equals('pretty\n', run.files['src/A.hx']);
		Assert.equals('', run.dirty, 'the rewrite is in the commit, not left beside it');
		Assert.equals(2, run.commits);
		Assert.isTrue(run.message.indexOf('Fmt-Applied: src/A.hx') >= 0, run.message);
		Assert.isTrue(run.message.endsWith('Slice: S1\nFmt-Applied: src/A.hx'), run.message);
		Assert.isTrue(run.output.indexOf('1 file(s) rewritten as layout') >= 0, run.output);
	}

	@:pin('control')
	@:killer('M-LAND-FMT-NON-LAYOUT-FOLDED')
	public function testARewriteBeyondLayoutFailsTheStepAndTakesThePickBack(): Void {
		final run: Landing = formatting(rewriting('declarations', Passed));
		Assert.equals(1, run.status);
		Assert.isTrue(run.output.indexOf('the writer changed more than layout in 1 file(s), first src/A.hx') >= 0, run.output);
		Assert.isFalse(run.merging);
		Assert.isFalse(run.moved);
		Assert.equals('', run.dirty);
		Assert.equals(1, run.commits);
	}

	@:pin('control')
	@:killer('M-LAND-FMT-SECOND-PASS-IGNORED')
	public function testAFileTheWriterStillRewritesFailsTheLandingAndLeavesNothing(): Void {
		final run: Landing = formatting(
			rewriting('layout', Failed('fmt --list --one-pass still reports the tree after a rewrite: src/A.hx'))
		);
		Assert.equals(1, run.status);
		Assert.isTrue(run.output.indexOf('still reports the tree after a rewrite') >= 0, run.output);
		Assert.isFalse(run.merging);
		Assert.isFalse(run.moved);
		Assert.equals('', run.dirty);
	}

	public function testAReportThatCouldNotBeReadFailsTheStep(): Void {
		final tools: FormatTools = rewriting('layout', Passed);
		final run: Landing = formatting({ rewrite: tools.rewrite, changes: (tree, base, files) -> null, settled: tools.settled });
		Assert.equals(1, run.status);
		Assert.isTrue(run.output.indexOf('could not classify the rewrite of 1 file(s)') >= 0, run.output);
		Assert.equals('', run.dirty);
		Assert.isFalse(run.moved);
	}

	public function testACanonicalPickFoldsNothingAndAddsNoTrailer(): Void {
		final run: Landing = formatting(idle());
		Assert.equals(0, run.status, run.output);
		Assert.equals('ugly\n', run.files['src/A.hx']);
		Assert.isTrue(run.message.indexOf('Fmt-Applied') < 0, run.message);
		Assert.isTrue(run.output.indexOf('already canonical') >= 0, run.output);
	}

	public function testAPickWithNoSourceOfTheScopeSkipsTheStep(): Void {
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, { format: rewriting('layout', Failed('never asked')) });
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.output.indexOf('skipped') >= 0, run.output);
	}

	public function testOnlyTheLayoutRowsOfAChangedReportCountAsLayout(): Void {
		final report: String = 'changed against 8cfd4a6: 3 file(s) — layout 1, declarations 1, text 1\n'
			+ 'M src/A.hx  layout\nM src/B.hx  declarations  +2 -2\n    ~ ClassForm:B  +1 -1\nM docs/c.md  text  +1 -0\n';
		Assert.same(['src/B.hx', 'src/D.hx'], LandFormat.nonLayout(report, ['src/A.hx', 'src/B.hx', 'src/D.hx']));
		Assert.same([], LandFormat.nonLayout(report, ['src/A.hx']));
		Assert.same(['src/A.hx'], LandFormat.nonLayout('', ['src/A.hx']));
	}

	public function testOnlyTheSourceTheFmtRowReadsIsRewritten(): Void {
		Assert.same(['src/A.hx', 'test/unit/B.hx', 'tools/src/C.hx'], LandFormat.formattable([
			'src/A.hx',
			'docs/x.md',
			'test/unit/B.hx',
			'tools/src/C.hx',
			'bin/d.hx',
			'src/e.json'
		]));
	}

	public function testTheTrailerNamesTheFirstFilesAndCountsTheRest(): Void {
		final files: Array<Edit> = [ for (i in 0...10) { path: 'src/F$i.hx', content: 'ugly\n' } ];
		final run: Landing = landing(() -> Passed, 'b.txt', null, null, { onSide: files, format: rewriting('layout', Passed) });
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(
			run.message.endsWith(
				'Fmt-Applied: src/F0.hx, src/F1.hx, src/F2.hx, src/F3.hx, src/F4.hx, src/F5.hx, src/F6.hx, src/F7.hx, and 2 more'
			),
			run.message
		);
	}

	@:pin('control')
	@:killer('M-LAND-CANDIDATE-LEFT')
	public function testAWriterThatThrowsLeavesMainAsItWas(): Void {
		final tools: FormatTools = rewriting('layout', Passed);
		final run: Landing = formatting(
			{ rewrite: tools.rewrite, changes: (tree, base, files) -> throw new Exception('boom'), settled: tools.settled }
		);
		Assert.equals(1, run.status);
		Assert.isTrue(run.output.indexOf('boom') >= 0, run.output);
		Assert.equals('', run.dirty);
		Assert.isFalse(run.moved);
		Assert.isFalse(run.merging);
		Assert.isFalse(run.candidateLeft);
	}

	public function testALandingShowsTheProseRefsRowAndItNeverFailsIt(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md');
		Assert.equals(0, run.status);
		Assert.isTrue(run.output.indexOf('prose-refs  passed') >= 0, run.output);
	}

	public function testTheProseRefsRowNamesTheProseThatStillNamesTheLandedRename(): Void {
		final run: Landing = landing(() -> Passed, 'new/moved.txt', 'old/moved.txt', {
			base: [{ path: 'docs/guide.md', content: 'see old/moved.txt here\n' }],
			skills: [{ path: 's/SKILL.md', content: 'x\nold/moved.txt\n' }]
		});
		Assert.equals(0, run.status);
		Assert.isTrue(run.output.indexOf('prose-refs  passed') >= 0, run.output);
		Assert.isTrue(run.output.indexOf('docs/guide.md:1 old/moved.txt') >= 0, run.output);
		Assert.isTrue(run.proseLog.indexOf('/skills/s/SKILL.md:2 old/moved.txt') >= 0, run.proseLog);
	}

	public function testAJsonRecordUnderTheTestKitAsksForNothingButItsHxSiblingsDo(): Void {
		for (path in [
			'test/testkit/builtin-census.json',
			'test/testkit/fmt-ownership.json',
			'test/testkit/mutation-arms.json',
			'test/testkit/arms/anyparse.check.config.json',
			'test/testkit/records/future.json'
		]) Assert.isNull(Land.fullReason([path], 1, false, Land.FULL_EVERY), path);
		Assert.notNull(Land.fullReason(['test/testkit/builtin-census.json', 'test/testkit/MutationArms.hx'], 1, false, Land.FULL_EVERY));
		Assert.notNull(Land.fullReason(['test/testkit/builtin-census.json'], 10, false, 10));
		Assert.notNull(Land.fullReason(['src/anyparse/runtime/record.json'], 1, false, Land.FULL_EVERY));
	}

	public function testTheGateRecordBesideTheBranchsWorktreeIsOfferedToTheBattery(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0 }, null, { gated: true });
		Assert.equals(0, run.status, run.output);
		final flags: Array<String> = run.flags[0];
		final at: Int = flags.indexOf('--reuse');
		Assert.isTrue(at >= 0 && flags[at + 1].endsWith('-wt${GateReuse.LOGS_SUFFIX}/${GateReuse.FILE}'), flags.join(' '));
		Assert.stringContains('offered the gate record', run.output);
	}

	@:pin('control')
	@:killer('M-LAND-IMPACT-SCOPE-IGNORED')
	public function testAnImpactLandListsOnlyTheClassesTheMergeReachesAgainstTheCommitBeforeIt(): Void {
		final run: Landing = landing(
			() -> Passed, 'docs/note.md', { full: false, landed: 0 }, null, { impact: Selected(['unit.a.ATest', 'unit.b.BTest']) }
		);
		Assert.equals(0, run.status, run.output);
		final flags: Array<String> = run.flags[0];
		final at: Int = flags.indexOf('--only');
		Assert.isTrue(at >= 0 && flags[at + 1].endsWith('suite-impact.txt'), flags.join(' '));
		Assert.equals('unit.a.ATest\nunit.b.BTest\n', run.selected);
		Assert.equals(run.headBefore, run.impactBase);
		Assert.stringContains('impact suite under the lock', run.output);
		final trimmed: Landing = landing(
			() -> Passed, 'docs/note.md', { full: false, landed: 0 }, null,
			{ impact: Trimmed('a macro depends on the change', ['unit.a.ATest'], 3) }
		);
		Assert.equals(0, trimmed.status, trimmed.output);
		Assert.equals('unit.a.ATest\n', trimmed.selected);
		Assert.same([trimmed.headAfter], trimmed.started);
		Assert.stringContains(
			'whole suite under the lock — a macro depends on the change, 3 tooling class(es) left to post-land', trimmed.output
		);
	}

	public function testAnImpactLandStartsTheWholeSuiteOfTheLandedCommit(): Void {
		final run: Landing = landing(
			() -> Passed, 'docs/note.md', { full: false, landed: 0 }, null, { impact: Selected(['unit.a.ATest']) }
		);
		Assert.equals(0, run.status, run.output);
		Assert.same([run.headAfter], run.started);
		Assert.stringContains('runs in the background', run.output);
	}

	@:pin('control')
	@:killer('M-LAND-WHOLE-SCOPE-STARTS-POST-LAND')
	public function testAChangeNoTextBoundsRunsTheWholeSuiteUnderTheLockAndStartsNothingAfter(): Void {
		final run: Landing = landing(
			() -> Passed, 'docs/note.md', { full: false, landed: 0 }, null, { impact: WholeSuite('a macro depends on the change') }
		);
		Assert.equals(0, run.status, run.output);
		Assert.isFalse(run.flags[0].contains('--only'), run.flags[0].join(' '));
		Assert.same([], run.started);
		Assert.stringContains('whole suite under the lock — a macro depends on the change', run.output);
	}

	public function testAFullBatteryRunsEveryClassWhateverTheScopeSays(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: true, landed: 0 }, null, { impact: Selected(['unit.a.ATest']) });
		Assert.equals(0, run.status, run.output);
		Assert.isFalse(run.flags[0].contains('--only'), run.flags[0].join(' '));
		Assert.same([], run.started);
		Assert.equals('', run.impactBase, 'the scope is not even asked');
	}

	public function testARedImpactBatteryStartsNoWholeSuite(): Void {
		final run: Landing = landing(
			() -> Passed, 'docs/note.md', { full: false, landed: 0, fails: true }, null, { impact: Selected(['unit.a.ATest']) }
		);
		Assert.equals(1, run.status);
		Assert.same([], run.started);
	}

	@:pin('control')
	@:killer('M-POSTLAND-RED-RECORD-REFUSES-NOTHING')
	public function testALandAfterARedWholeSuiteIsRefusedBeforeItTouchesTheTree(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0 }, null, { redRecord: true });
		Assert.equals(1, run.status);
		Assert.stringContains('ended red', run.output);
		Assert.stringContains('post-land clear deadbeef', run.output);
		Assert.isFalse(run.moved);
		Assert.equals(0, run.builds);
		Assert.same([], run.flags);
	}

	@:pin('control')
	@:killer('M-LAND-PROBE-FOLD-SLICE-BLANK')
	public function testAPassedLandStartsTheBaselineWarmAndFoldsTheProbeRowsBeforeTheBackgroundJobs(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0 }, null, { warm: 'starts', fold: true });
		Assert.equals(0, run.status, run.output);
		Assert.same(['S1 started=0'], run.folded, 'the fold is given the slice and runs before the landed commit\'s suite starts');
		Assert.stringContains('probe-fold: seam ran', run.output);
		Assert.equals(1, run.warmed.length, run.output);
		Assert.isTrue(run.warmed[0].startsWith(run.headAfter), run.warmed.join(' '));

		Assert.stringContains('measured in the background', run.output);
	}

	public function testALandThatFailedStartsNoBaselineWarm(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0, fails: true }, null, { warm: 'starts' });
		Assert.equals(1, run.status);
		Assert.same([], run.warmed);
	}

	public function testALandWithNoBatteryOrNoWarmSeamStartsNone(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0 });
		Assert.equals(0, run.status, run.output);
		Assert.same([], run.warmed);
		Assert.same([], run.folded);
	}

	@:pin('control')
	@:killer('M-SWEEP-DUE-NEVER')
	public function testTheLandingAnArmSweepFollowsStartsOneSweepOfTheLandedCommit(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: ArmSweep.EVERY - 1 });
		Assert.equals(0, run.status, run.output);
		Assert.equals(1, run.swept.length, run.output);
		Assert.isTrue(run.swept[0].startsWith(run.headAfter), run.swept.join(' '));
		Assert.stringContains('arm sweep of ', run.output);
	}

	public function testALandingNoArmSweepFollowsStartsNone(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: ArmSweep.EVERY });
		Assert.equals(0, run.status, run.output);
		Assert.same([], run.swept);
	}

	@:pin('control')
	@:killer('M-LAND-WARM-THROW-FAILS-LAND')
	public function testAWarmThatCannotStartNeverFailsOrRollsBackTheLand(): Void {
		final run: Landing = landing(() -> Passed, 'docs/note.md', { full: false, landed: 0 }, null, { warm: 'throws' });
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.moved);
		Assert.equals(1, run.warmed.length);
		Assert.stringContains('baseline warm not started: no pool', run.output);
	}

	@:pin('control')
	@:killer('M-LAND-FULL-BATTERY-SHARDS')
	public function testAFullBatteryUnderALeaseRunsOnOneShardWhateverTheLeaseHolds(): Void {
		Assert.same(['-n', '1'], Land.batteryFlags(false, false, true, 8, false, []));
		Assert.same(['-n', '1'], Land.batteryFlags(false, false, true, 4, false, []));
		Assert.same([], Land.batteryFlags(false, false, true, null, false, []));
	}

	/**
	 * Two scratch repositories made at once share no commit: a commit is its tree, parent, message and second. The base trees are
	 * compared, which differ whatever the clock says.
	 */
	@:pin('control')
	@:killer('M-LAND-REPO-SHARES-BASE')
	public function testTwoReposMadeInOneSecondShareNoCommit(): Void {
		TempDir.with(first -> TempDir.with(second -> {
			final bases: Array<String> = [];
			for (dir in [first, second]) {
				final repo: String = dir.file('repo');
				scaffold(repo, 'b.txt', null, {});
				bases.push(cmd('git -C $repo rev-parse main^{tree}').check().out.trim());
			}
			Assert.notEquals(bases[0], bases[1], 'the base trees are one');
		}));
	}

	public function testAWholeLandThatChangedSrcStartsTheHxcppBuildOfTheLandedCommit(): Void {
		final run: Landing = landing(
			() -> Passed, 'src/anyparse/core/Note.hx', { full: false, landed: 0 },
			null, { impact: WholeSuite('a macro depends on the change') }
		);
		Assert.equals(0, run.status, run.output);
		Assert.same([run.headAfter], run.started);
		Assert.stringContains('hxcpp build of', run.output);
	}

	/**
	 * A repository whose `batch/hxqb-S1` branch adds a file in one commit, landed on `main` with `build` standing in for the
	 * compiler, which writes `bin/engine.out` (ignored, as the real binaries are) into the tree it builds. `setup` shapes the
	 * repository further.
	 */
	private static function landing(
		build: () -> Outcome, added: String = 'b.txt', ?battery: Battery, ?renameFrom: String, ?setup: Setup
	): Landing {
		final shape: Setup = setup ?? {};
		return TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			scaffold(repo, added, renameFrom, shape);
			final headBefore: String = cmd('git -C $repo rev-parse HEAD').run().out.trim();
			final base: String = headBefore.substr(0, dev.Battery.KEY_LENGTH);
			final logs: String = dir.file('logs');
			LandLedgerSeam.seedStale(logs);
			final printed: Array<String> = [];
			final flags: Array<Array<String>> = [];
			var builds: Int = 0;
			final compiled: Array<String> = [];
			final cache: String = dir.file('cache');
			if (battery != null && battery.landed > 0) {
				makeDirectories('$cache/landings');
				File.saveContent('$cache/landings/${battery.landed}', '');
			}
			seedBase(battery, cache, base);
			seedRed(shape, cache);
			final started: Array<String> = [];
			final warmed: Array<String> = [];
			final swept: Array<String> = [];
			final folded: Array<String> = [];
			final bases: Array<String> = [];
			var builtFrom: String = '';
			var builtTree: String = '';
			final judged: Judged = { tree: '', head: '', weights: '' };
			seedWeights(repo, shape.weights);
			final red: Bool = battery != null && battery.fails == true;

			final unreadable: Bool = battery != null && battery.unreadable == true;
			final request: Null<BatteryRequest> = battery == null ? null : {
				allowBlast: false,
				snapshot: false,
				allow: [],
				full: battery.full,
				leased: null,
				cache: cache,
				every: Land.FULL_EVERY
			};
			final skillsDir: Null<String> = seedSkills(dir.file('skills'), shape.skills);
			function go(): Int return Land.land({
				repo: repo,
				branch: BRANCH,
				logs: logs,
				message: shape.message,
				trailers: shape.trailers,
				resolve: shape.resolve,
				skills: skillsDir,
				battery: request,
				impact: scopeSeam(shape, bases),
				postLand: (tree, sha, snapshots, suite) -> {
					started.push(sha);
					return Passed;
				},
				warm: warmSeam(shape, warmed),
				probeFold: LandFoldSeam.of(shape.fold, folded, started),
				sweep: (tree, sha) -> {
					swept.push(sha);
					return Passed;
				},
				compile: (tree, log, _) -> {
					compiled.push(tree);
					makeDirectories('$tree/bin');
					File.saveContent('$tree/bin/engine.out', 'built\n');
					return ++builds == 1 ? interfere(shape.during, repo, build) : Passed;
				},
				format: shape.format ?? idle(),
				exec: (words, tree, log) -> {
					// the battery's own ledger file is per land, so the recorded flags leave it out
					flags.push(words.filter(word -> !word.endsWith('ledger')).map(word -> word.replace('$repo/', '')));
					LandLedgerSeam.fill(words);
					final at: Int = words.indexOf('--repo');
					if (at >= 0) {
						builtTree = words[at + 1];
						builtFrom = cmd('git -C $builtTree rev-parse HEAD').run().out.trim();
					} else {
						judge(tree, shape.measured, judged);
					}
					return if (at >= 0) makeBase(battery, cache, base) else if (red) {
						File.saveContent(log, redLogOf(battery));
						Failed('the battery is red');
					} else {
						Passed;
					};
				},
				merged: tree -> unreadable ? null : Land.mergedPaths(tree),
				print: line -> printed.push(line)
			});
			final status: Int = go();
			final firstLines: Int = printed.length;
			final againStatus: Int = shape.again == true ? go() : 0;
			{
				status: status,
				againStatus: againStatus,
				againOutput: printed.slice(firstLines).join('\n'),
				output: printed.join('\n'),
				flags: flags,
				started: started,
				warmed: warmed,
				swept: swept,
				folded: folded,
				impactBase: bases[0] ?? '',
				selected: contentsOf('$logs/suite-impact.txt'),
				headAfter: cmd('git -C $repo rev-parse --short=${dev.Battery.KEY_LENGTH} HEAD').run().out.trim(),
				base: base,
				builtFrom: builtFrom,
				builtTreeLeft: FileSystem.exists(builtTree),
				headBefore: headBefore,
				tallied: FileSystem.exists('$cache/landings'),
				builds: builds,
				compiled: compiled,
				candidateLeft: FileSystem.exists('$logs/candidate'),
				engine: contentsOf('$repo/bin/engine.out'),
				judged: judged,
				weights: contentsOf('$repo/$WEIGHTS'),
				merging: cmd('git -C $repo rev-parse -q --verify CHERRY_PICK_HEAD').run().ok
					|| cmd('git -C $repo rev-parse -q --verify MERGE_HEAD').run().ok,
				dirty: cmd('git -C $repo status --porcelain').run().out.trim(),
				merged: FileSystem.exists('$repo/b.txt'),
				moved: cmd('git -C $repo rev-parse HEAD').run().out.trim() != headBefore,
				parents: cmd('git -C $repo rev-list --parents -n 1 HEAD').run().out.trim().split(' ').length - 1,
				commits: Std.parseInt(cmd('git -C $repo rev-list --count HEAD').run().out.trim()) ?? -1,
				message: cmd('git -C $repo log -1 --format=%B').run().out.trim(),
				author: cmd('git -C $repo log -1 --format=%an').run().out.trim(),
				files: [ for (path in shape.read ?? []) if (FileSystem.exists('$repo/$path')) path => File.getContent('$repo/$path') ],
				brief: contentsOf('$logs/merge-brief.md'),
				proseLog: contentsOf('$logs/prose-refs.txt'),
				redOwnerFixes: contentsOf('$logs/${LandRedOwner.FIXES_FILE}')
			};
		});
	}

	private static function redLogOf(battery: Null<Battery>): String {
		return battery?.redLog ?? '';
	}

	/** The log of a battery red on the `fmt` row alone, which lists `file`. */
	private static function fmtRedLog(file: String): String {
		return '=== fmt ===\n$file\n${LandRedOwner.filesLine([file])}\n\nbuild (parallel)  passed     49.5s\n'
			+ 'fmt               FAILED      15.8s  ${LandFmtRace.LISTED} (or exited 0)\n';
	}

	private static function write(repo: String, edits: Array<Edit>): Void {
		for (edit in edits) {
			makeDirectories(Path.directory('$repo/${edit.path}'));
			File.saveContent('$repo/${edit.path}', edit.content);
		}
	}

	private static function git(repo: String, words: Array<String>): Void {
		cmd('git -c user.name=land -c user.email=land@example.com -c commit.gpgsign=false -C $repo $words').run().check();
	}

	private static function makeDirectories(path: String): Void {
		js.Syntax.code("require('fs').mkdirSync({0}, { recursive: true })", path);
	}

	/**
	 * `main` with a base commit and the branch `batch/hxqb-S1` with the
	 * one commit `added` (a rename of `renameFrom`); `shape` adds more.
	 */
	private static function scaffold(repo: String, added: String, renameFrom: Null<String>, shape: Setup): Void {
		FileSystem.createDirectory(repo);
		git(repo, ['init', '-q', '-b', 'main']);
		File.saveContent('$repo/a.txt', 'a\n');
		// the repo's own path makes its base commit unique: two repos made in one second would otherwise share one SHA
		File.saveContent('$repo/.gitignore', 'bin/*.out\n# $repo\n');
		if (renameFrom != null) {
			makeDirectories(Path.directory('$repo/$renameFrom'));
			File.saveContent('$repo/$renameFrom', 'moved\n');
		}
		if (shape.attributes != null) File.saveContent('$repo/.gitattributes', shape.attributes);
		write(repo, shape.base ?? []);
		git(repo, ['add', '.']);
		git(repo, ['commit', '-q', '-m', 'base']);
		git(repo, ['checkout', '-q', '-b', BRANCH]);
		makeDirectories(Path.directory('$repo/$added'));
		if (renameFrom == null)
			File.saveContent('$repo/$added', 'b\n');
		else
			git(repo, ['mv', renameFrom, added]);
		write(repo, shape.onSide ?? []);
		git(repo, ['add', '.']);
		git(repo, ['commit', '-q', '-m', shape.sideMessage ?? 'side']);
		if (shape.moreCommits != null) for (edit in shape.moreCommits) {
			write(repo, [edit]);
			git(repo, ['add', '.']);
			git(repo, ['commit', '-q', '-m', 'more']);
		}
		git(repo, ['checkout', '-q', 'main']);
		if (shape.gated == true) {
			git(repo, ['worktree', 'add', '-q', '$repo-wt', BRANCH]);
			makeDirectories('$repo-wt${GateReuse.LOGS_SUFFIX}');
			File.saveContent('$repo-wt${GateReuse.LOGS_SUFFIX}/${GateReuse.FILE}', '{}');
		}
		if (shape.preLanded == true) git(repo, ['merge', '-q', '--ff-only', BRANCH]);
		if (shape.handPicked == true) {
			git(repo, ['commit', '-q', '--allow-empty', '-m', 'main moved']);
			git(repo, ['cherry-pick', BRANCH]);
		}
		if (shape.onMain == null) return;
		write(repo, shape.onMain);
		git(repo, ['add', '.']);
		git(repo, ['commit', '-q', '-m', 'main moved']);
	}

	/** `build`, after `during` — what the user does to the tree while the binaries are being built — has run in `repo`. */
	private static function interfere(during: Null<(repo: String) -> Void>, repo: String, build: () -> Outcome): Outcome {
		if (during != null) during(repo);
		return build();
	}

	/** The cache of a landing that asks for a battery holds the snapshot of `base`, unless the scenario is the cache lacking it. */
	private static function seedBase(battery: Null<Battery>, cache: String, base: String): Void {
		if (battery == null || battery.noSnapshot == true) return;
		makeDirectories(cache);
		File.saveContent('$cache/$base-suite.txt', '1 2\n');
		final rows: Null<String> = battery.baseRows;
		if (rows != null) File.saveContent('$cache/$base${LandRedOwner.ROWS_SUFFIX}', rows);
	}

	/** The battery that makes the snapshot of `base` in `cache`, as the scenario has it: red, or leaving no snapshot at all. */
	private static function makeBase(battery: Null<Battery>, cache: String, base: String): Outcome {
		final left: Bool = battery?.baseFails != true;
		if (left) {
			makeDirectories(cache);
			File.saveContent('$cache/$base-suite.txt', '1 2\n');
		}
		return left && battery?.baseRed != true ? Passed : Failed('the battery is red');
	}

	/** A writer that finds every file canonical already. */
	private static function idle(): FormatTools {
		return { rewrite: (tree, files) -> Passed, changes: (tree, base, files) -> '', settled: (tree, files) -> Passed };
	}

	/**
	 * A writer that rewrites every file it is given to `pretty`, whose `apq changed` report says `classes` of each, and whose
	 * second pass ends as `settled`.
	 */
	private static function rewriting(classes: String, settled: Outcome): FormatTools {
		return {
			rewrite: (tree, files) -> {
				for (file in files) File.saveContent('$tree/$file', 'pretty\n');
				Passed;
			},
			changes: (tree, base, files) ->
				'changed against $base: ${files.length} file(s) — $classes ${files.length}\n'
					+ [ for (file in files) 'M $file  $classes\n' ].join(''),
			settled: (tree, files) -> settled
		};
	}

	/** A landing whose branch adds `src/A.hx` in the form `ugly` and which the writer `format` then looks at. */
	private static function formatting(format: FormatTools): Landing {
		return landing(
			() -> Passed, 'b.txt', null, null, { onSide: [{ path: 'src/A.hx', content: 'ugly\n' }], format: format, read: ['src/A.hx'] }
		);
	}

	/** The skills directory `path` holding `documents`, or null when the setup has none. */
	private static function seedSkills(path: String, documents: Null<Array<Edit>>): Null<String> {
		if (documents == null) return null;
		write(path, documents);
		return path;
	}

	/** What the file at `path` holds, or empty when there is none. */
	private static function contentsOf(path: String): String {
		return FileSystem.exists(path) ? File.getContent(path) : '';
	}

	/** The record an earlier land's red whole suite leaves, when the setup asks for one. */
	private static function seedRed(shape: Setup, cache: String): Void {
		if (shape.redRecord != true) return;
		makeDirectories('$cache/post-land');
		File.saveContent('$cache/post-land/deadbeef.red', 'suite-shard: FAILED — shard 1\n');
	}

	/** The scope seam of a setup that names a scope; the commit each question is asked against is pushed on `bases`. */
	private static function scopeSeam(shape: Setup, bases: Array<String>): Null<(tree: String, base: String) -> SuiteScope> {
		final named: Null<SuiteScope> = shape.impact;
		if (named == null) return null;
		final scope: SuiteScope = named;
		return (tree, since) -> {
			bases.push(since);
			return scope;
		};
	}

	private static function warmSeam(shape: Setup, warmed: Array<String>): Null<WarmStart> {
		final mode: Null<String> = shape.warm;
		return mode == null
			? null
			: (repo, sha) -> {
				warmed.push(sha);
				if (mode == 'throws') throw new Exception('no pool');
				return Passed;
			};
	}

	/** Main's suite weights, when the setup gives some. */
	private static function seedWeights(repo: String, weights: Null<String>): Void {
		if (weights == null) return;
		makeDirectories('$repo/bin');
		File.saveContent('$repo/$WEIGHTS', weights);
	}

	/** What the battery over `tree` sees, kept in `into`; then the weights it `measured`, written as a green suite writes them. */
	private static function judge(tree: String, measured: Null<String>, into: Judged): Void {
		into.tree = tree;
		into.head = cmd('git -C $tree rev-parse HEAD').run().out.trim();
		into.weights = contentsOf('$tree/$WEIGHTS');
		if (measured != null) File.saveContent('$tree/$WEIGHTS', measured);
	}

}
