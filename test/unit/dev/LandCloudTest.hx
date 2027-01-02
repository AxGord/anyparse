package unit.dev;

import dev.BaseBranch.BaseGot;
import dev.BaseLint;
import dev.BatteryAsk;
import dev.GateRecord;
import dev.GateReuse;
import dev.GateTree;
import dev.Land;
import dev.LandArgs;
import dev.LandCloud;
import dev.LandFormat.FormatTools;
import dev.MergeBrief;
import dev.SuiteImpact.SuiteScope;
import devkit.Args;
import devkit.Cmd.cmd;
import devkit.CpuMeter;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;

/** What a `dev land --cloud` run left behind. */
private typedef Landing = {

	var status: Int;
	var output: String;

	/** The flags of the landing's battery; empty when none ran. */
	var flags: Array<String>;

	/** The rows that battery takes from the record it is offered. */
	var taken: Array<String>;

	/** What this machine's `dev.js` was asked, one call a line, the scratch directory cut from it. */
	var calls: String;

	/** The record the battery was offered, or null. */
	var offered: Null<GateRecord>;

	var builds: Int;

	/** Whether main's head is the slice. */
	var landed: Bool;

	/** The slice's file as main's checkout holds it, or null. */
	var file: Null<String>;

	/** The brief of a conflict, or null when none was left. */
	var brief: Null<String>;

	/** The brief of a conflict for a fix round in the cloud, or null when none was left. */
	var round: Null<String>;

	/** The status of the landing before the one that settled a conflict, or null when there was one landing. */
	var first: Null<Int>;

	/** Whether the branch exists after the run. */
	var branch: Bool;

	/** The transcript of the infra baseline and the excerpt of the scrub row, or null when none was left. */
	var baseline: Null<String>;

	var excerpt: Null<String>;

	/** Whether the detached tree of the base is still there. */
	var baseLeft: Bool;

	/** The author and the message of main's head. */
	var author: String;

	var message: String;

	/** The scratch directory of the run, as the outputs spell it. */
	var dir: String;

	/** Whether the cpu of the landing's processes was being read while it built. */
	var metered: Bool;

}

/** A repository holding a slice over its base, and what the other machine knows of it. */
private typedef Slice = {

	/** Its checkout: `main` at the base, and no branch of the slice. */
	var repo: String;

	var base: String;
	var tip: String;
	var tree: String;
	var patch: String;

}

/** How a scenario departs from a slice gated on main's head, returned as a patch, over a machine whose scrub is clean. */
private typedef Setup = {

	/** The path the slice adds; `b.txt` when absent. */
	@:optional
	var added: String;

	/** Whether the branch is here already and no patch is. */
	@:optional
	var branch: Bool;

	/** Whether neither a patch nor the branch is here. */
	@:optional
	var nothing: Bool;

	/** The text of that path in the slice; `b` when absent. */
	@:optional
	var text: String;

	/** What a commit main took after the gate writes, by path. */
	@:optional
	var moved: Map<String, String>;

	/** The revision the landing is told to stand on; main's HEAD when absent. */
	@:optional
	var onto: String;

	/** Whether the commit the gate ran on was taken off main and made anew. */
	@:optional
	var rewound: Bool;

	/** Whether the branch here holds the gated tree over main's head, whatever main took since the gate. */
	@:optional
	var uprooted: Bool;

	/** What the record says other than it should. */
	@:optional
	var record: GateRecord -> Void;

	/** The patch the session returned in place of the slice's own. */
	@:optional
	var patch: String;

	/** Whether a branch stands here under whose name the slice's cannot be made. */
	@:optional
	var taken: Bool;

	/** Whether the session returned no corpus snapshot. */
	@:optional
	var unswept: Bool;

	/** What this machine's `scrub-guard` does: `red`, or `bare` when it has no token list. */
	@:optional
	var scrub: String;

	/** Whether the branch an earlier round's red land made is still here beside the patch. */
	@:optional
	var stale: Bool;

	/** Whether the infra baseline recorded here names a tree, and an earlier land of these logs found no base lint. */
	@:optional
	var unlinted: Bool;

	/** Whether recording the infra baseline fails here. */
	@:optional
	var baselineRed: Bool;

	/** Whether the base names a merge driver for the slice's file, one that leaves a single place unless it is handed choices. */
	@:optional
	var driver: Bool;

	/** The places a second land over the same directories settles; one land when absent. */
	@:optional
	var resolve: Array<String>;

	/** Whether the land is one of a slice gated on this machine. */
	@:optional
	var local: Bool;

	/** Whether the land asks for the full battery, which runs under a lease here. */
	@:optional
	var full: Bool;

	/** Whether the land reads the cpu of its processes, which no other scenario looks at and every git call pays for. */
	@:optional
	var metered: Bool;

	@:optional
	var infra: Array<String>;

	@:optional
	var allow: Array<String>;

}

/**
 * `dev land --cloud`: a commit a slice gate judged on another machine lands on that gate's record when it is the very tree over
 * the very base and main still holds that base, wherever main moved since, and only after this machine ran the rows a checkout
 * with nothing private skips.
 */
@:nullSafety(Strict) final class LandCloudTest extends Test {

	private static final BRANCH: String = 'cloud/S1';
	private static final PRIVATE_VAR: String = 'ANYPARSE_PRIVATE';

	/** Why an earlier land found no base lint. */
	private static final EARLIER: String = 'the machine was out of memory';

	/** The file of the base both sides may change, a line apart or the same one. */
	private static final SHARED: String = 'shared.txt';

	/** A file main takes after the gate. */
	private static final TOOK: String = 'c.txt';

	/** A `bin/apq.js` whose merge writes the choices it is handed over ours, and without any leaves one place both sides changed. */
	private static final DRIVER: String = 'const fs = require("fs"), a = process.argv, i = a.indexOf("--choices");
if (a[2] === "merge-file") {
  fs.writeFileSync(a[4], i < 0 ? "conflicted\\n" : fs.readFileSync(a[i + 1]));
  if (i < 0) {
    process.stderr.write("merge-conflict: " + a[a.indexOf("--path") + 1] + " C.f (ours changed, theirs changed)\\n");
    process.exitCode = 1;
  }
}
';

	/** The repositories made so far, by the slice's file and text: a landing works on a copy of one. */
	private final _slices: Map<String, Slice> = [];

	private var _declared: String = '';

	/** The corpus fork this machine declares; a landing here runs with none, so no row reads the state of a real checkout. */
	private var _fork: Null<String> = null;

	/** The directory of `_slices`, there once one is made. */
	private var _kit: Null<TempDir> = null;

	/** The landing of `plain`, once a test asked for it. */
	private var _plain: Null<Landing> = null;

	public function setup(): Void {
		_declared = Sys.getEnv(PRIVATE_VAR) ?? '';
		_fork = Sys.getEnv(GateTree.FORK_VAR);
		Sys.putEnv(PRIVATE_VAR, '');
		Sys.putEnv(GateTree.FORK_VAR, '');
	}

	public function teardown(): Void {
		Sys.putEnv(PRIVATE_VAR, _declared);
		Sys.putEnv(GateTree.FORK_VAR, _fork);
	}

	public function teardownClass(): Void {
		_kit?.dispose();
		_kit = null;
		_plain = null;
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-RECORD-NOT-OFFERED')
	public function testAPatchGatedElsewhereLandsAndTheBatteryIsOfferedItsRecord(): Void {
		final run: Landing = plain();
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.landed && run.branch);
		final at: Int = run.flags.indexOf('--reuse');
		Assert.isTrue(at >= 0 && run.flags[at + 1].endsWith('logs/cloud/${GateReuse.FILE}'), run.flags.join(' '));
		final only: Int = run.flags.indexOf('--only');
		Assert.isTrue(only >= 0 && run.flags.contains('--reuse-impact'), run.flags.join(' '));
		Assert.equals(run.flags[only + 1], run.flags[run.flags.indexOf('--reuse-impact') + 1], 'the classes the battery would run');
		Assert.isFalse(run.baseLeft, 'the tree the patch was applied in');
		Assert.stringContains('gated elsewhere as', run.output);
		Assert.equals('slice\n\nSlice: S1', run.message);
		Assert.equals('mac <mac@example.com>', run.author, 'the commit is this machine\'s, whoever committed it there');
	}

	/** A session may take a model's name out of the message after the gate, and the patch then holds another commit of the same tree. */
	@:pin('guard')
	public function testACommitAmendedAfterItsGateLandsOnTheSameTree(): Void {
		final run: Landing = land({ record: gate -> gate.tip = gate.base });
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.landed);
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-SWEEP-LEFT-THERE')
	public function testTheSnapshotIsReadFromTheReturnedDirectory(): Void {
		final run: Landing = plain();
		Assert.equals('${run.dir}/cloud/${GateReuse.SWEEP}', run.offered?.sweep);
		final without: Landing = land({ record: record -> record.sweep = null });
		Assert.equals(0, without.status, without.output);
		Assert.isNull(without.offered?.sweep, 'a gate that ran no corpus case left none');
		final lost: Landing = land({ unswept: true });
		Assert.equals(0, lost.status, lost.output);
		Assert.isNull(lost.offered?.sweep, 'a snapshot the session did not return is not named');
	}

	public function testARowTheOtherGateWaivedIsSaid(): Void {
		Assert.stringContains('waived there: lint', land({ record: record -> record.allow = ['lint'] }).output);
		Assert.isFalse(plain().output.contains('waived there'));
	}

	public function testAFullBatteryIsOfferedTheRecordButRunsItsOwnSuite(): Void {
		final run: Landing = land({ full: true });
		Assert.equals(0, run.status, run.output);
		Assert.stringContains('offered the cloud\'s gate record', run.output);
		Assert.isTrue(run.flags.contains('--reuse'), run.flags.join(' '));
		Assert.isFalse(run.flags.contains('--reuse-impact') || run.flags.contains('--only'), run.flags.join(' '));
	}

	public function testALandOfASliceGatedHereHandsTheBatteryEveryWaiverAndNoRecordOfAnother(): Void {
		final run: Landing = land({
			branch: true,
			local: true,
			full: true,
			allow: ['scrub']
		});
		Assert.equals(0, run.status, run.output);
		Assert.equals('scrub', run.flags[run.flags.indexOf('--allow') + 1], 'which the battery itself refuses');
		Assert.equals('1', run.flags[run.flags.indexOf('-n') + 1], 'a full battery under a lease runs the suite in one process');
		Assert.isFalse(run.flags.contains('--reuse') || run.flags.contains('--reuse-impact'), run.flags.join(' '));
		Assert.isFalse(run.output.contains('offered'), run.output);
		Assert.equals('', run.calls, 'and runs no private row of its own');
	}

	public function testABranchThatIsHereNeedsNoPatch(): Void {
		final run: Landing = land({ branch: true });
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.landed);
		final nothing: Landing = land({ nothing: true });
		Assert.equals(1, nothing.status);
		Assert.stringContains('no branch `$BRANCH` here and no patch at', nothing.output);
	}

	public function testAPatchThatMakesNoCommitOrNoBranchIsRefusedBeforeAnyBuild(): Void {
		final broken: Landing = land({ patch: 'no patch at all\n' });
		Assert.equals(1, broken.status);
		Assert.stringContains('the patch does not apply', broken.output);
		final taken: Landing = land({ taken: true });
		Assert.equals(1, taken.status);
		Assert.stringContains(BRANCH, taken.output);
		Assert.isFalse(taken.output.contains('gated elsewhere'), 'the step stops at the branch it could not make');
		Assert.equals(0, broken.builds + taken.builds);
		Assert.isFalse(broken.branch || taken.branch || broken.baseLeft);
	}

	/** The command line's `--cloud` reaches the landing: its first step makes the branch, and the scratch tree then does not build. */
	@:pin('control')
	@:killer('M-LAND-CLOUD-UNWIRED')
	public function testTheCommandLineLandsOnTheRecordItNames(): Void {
		TempDir.with(scratch -> {
			final dir: String = FileSystem.fullPath(scratch.path);
			for (path in ['repo/bin', 'cloud', 'logs']) FileSystem.createDirectory('$dir/$path');
			scaffold(dir, {});
			final repo: String = '$dir/repo';
			Assert.equals(1, Land.main([
				BRANCH,
				'--cloud',
				'$dir/cloud',
				'--no-battery',
				'--repo',
				repo,
				'--logs',
				'$dir/logs'
			]));
			Assert.isTrue(hasBranch(repo));
			Assert.isFalse(FileSystem.exists('$repo/b.txt'));
		});
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-TREE-BLIND')
	public function testAChangeOtherThanTheGatedTreeIsRefusedAndLeavesNoBranch(): Void {
		final run: Landing = land({ record: record -> record.tree = 'deadbeefdeadbeef' });
		Assert.equals(1, run.status);
		Assert.stringContains('the gate judged deadbeefd', run.output);
		Assert.stringContains('gate the slice again', run.output);
		Assert.isFalse(run.output.contains(LandCloud.NODE_PIN), 'the node is the same, so its pin is not to blame');
		Assert.equals(0, run.builds);
		Assert.isFalse(run.branch || run.landed);
		final moved: Landing = land({ moved: [TOOK => 'c\n'], record: record -> record.tree = 'deadbeefdeadbeef' });
		Assert.equals(1, moved.status, 'nor over a main that moved');
		Assert.stringContains('the gate judged deadbeefd', moved.output);
		Assert.isFalse(moved.branch || moved.landed);
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-DECLARED-LANDS')
	public function testARecordThatCannotStandIsRefusedWhateverItsBranchHolds(): Void {
		final record: GateRecord = gated('t1', 'b1', 't0');
		Assert.isNull(whyNot(record, false));
		Assert.stringContains('cannot run the rows', whyNot(record, true) ?? '', 'a machine with nothing private');
		record.passed = false;
		Assert.stringContains('failed', whyNot(record, false) ?? '');
		record.passed = true;
		record.base = null;
		Assert.stringContains('older gate', whyNot(record, false) ?? '');
		record.base = 'b1';
		record.tip = null;
		Assert.stringContains('older gate', whyNot(record, false) ?? '');
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-PRIVATE-ROWS-SKIPPED')
	public function testTheScrubRunsOverTheCandidateBeforeTheBatteryAndARedOneLeavesMain(): Void {
		final clean: Landing = plain();
		Assert.stringContains('logs/candidate scrub-guard\n', clean.calls);
		Assert.stringContains('logs/candidate scrub-guard --range ', clean.calls);
		Assert.stringContains('HEAD clean', clean.output);
		final red: Landing = land({ scrub: 'red' });
		Assert.equals(1, red.status);
		Assert.isFalse(red.landed);
		Assert.same([], red.flags, 'no battery ran');
		Assert.stringContains('scrub-excerpt.txt', red.output);
		Assert.stringContains('scrub-guard: a name', red.excerpt ?? '');
		final bare: Landing = land({ scrub: 'bare' });
		Assert.equals(1, bare.status, 'a machine with no token list judged nothing');
		Assert.isFalse(bare.landed);
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-BASELINE-NEVER')
	public function testASliceOfRuleCodeIsComparedWithABaselineTakenAtTheBase(): Void {
		final quiet: Landing = land({ infra: ['/infra/one'] });
		Assert.stringContains('no rule code touched', quiet.output);
		Assert.isFalse(quiet.calls.contains('--baseline'), quiet.calls);
		final none: Landing = land({ added: 'src/anyparse/check/X.txt' });
		Assert.equals(1, none.status);
		Assert.isFalse(none.landed);
		Assert.stringContains('pass --warm-infra', none.output);
		final run: Landing = land({ added: 'src/anyparse/check/X.txt', infra: ['/infra/one'] });
		Assert.stringContains(
			'repo slice-gate logs/cloud/base --baseline --logs logs/cloud --infra-tree=/infra/one without the slice', run.calls
		);
		Assert.equals(1, run.status, 'the stand-in recorded no infra tree, so the row compared nothing');
		Assert.isFalse(run.landed || run.baseLeft);
		Assert.isFalse(run.output.contains('no baseline of the infra trees'), run.output);
		final red: Landing = land({ added: 'src/anyparse/check/X.txt', infra: ['/infra/one'], baselineRed: true });
		Assert.equals(1, red.status);
		Assert.stringContains('no baseline of the infra trees: no such tree', red.output);
		Assert.stringContains('no such tree', red.baseline ?? '');
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-WAIVER-TO-BATTERY')
	public function testAWaiverOfAPrivateRowIsTakenHereAndNeverHandedToTheBattery(): Void {
		final run: Landing = land({ scrub: 'red', allow: ['scrub', 'infra4', 'lint'] });
		Assert.equals(0, run.status, run.output);
		Assert.stringContains('allowed: ', run.output);
		Assert.equals('lint', run.flags[run.flags.indexOf('--allow') + 1]);
		Assert.isFalse(run.flags.contains('scrub') || run.flags.contains('infra4'), run.flags.join(' '));
	}

	@:pin('control')
	@:killer('M-LAND-LOCAL-IMPACT-REUSED')
	public function testAQuickLandOfASliceGatedHereRunsItsOwnImpactSuite(): Void {
		final run: Landing = land({ branch: true, local: true });
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.flags.contains('--only'), run.flags.join(' '));
		Assert.isFalse(run.flags.contains('--reuse-impact'), run.flags.join(' '));
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-STALE-BRANCH-REGATES')
	public function testABranchOfAnEarlierRoundIsNamedAndKept(): Void {
		final run: Landing = land({ stale: true });
		Assert.equals(1, run.status);
		Assert.stringContains('git branch -D $BRANCH', run.output);
		Assert.isFalse(run.output.contains('gate the slice again'), 'another gate would be refused the same way');
		Assert.equals(0, run.builds);
		Assert.isTrue(run.branch, 'what is on it is not this land\'s to drop');
		final node: Landing = land({ branch: true, record: record -> record.node = 'v0.0.1' });
		Assert.stringContains('gate the slice again', node.output, 'a branch of the gated tree is not the reason');
		final both: Landing = land({ stale: true, record: record -> record.node = 'v0.0.1' });
		Assert.stringContains('git branch -D $BRANCH', both.output, 'the refusal is over the tree, so its remedy comes first');
		Assert.isFalse(both.output.contains(LandCloud.NODE_PIN), both.output);
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-OLD-BASE-LINT-WHY')
	public function testABaseLintThatFailedInAnEarlierLandIsMeasuredAgain(): Void {
		final run: Landing = land({ added: 'src/anyparse/check/X.txt', infra: ['/infra/one'], unlinted: true });
		Assert.equals(1, run.status, 'the scratch base has no engine to lint with');
		Assert.stringContains('no base lint to compare with', run.output);
		Assert.isFalse(run.output.contains(EARLIER), run.output);
	}

	/** A gate under another node costs a whole cloud session, so the refusal says which version to pin and where. */
	@:pin('control')
	@:killer('M-LAND-CLOUD-NODE-PIN-UNNAMED')
	public function testARecordOfAnotherNodeIsRefusedWithBothVersionsAndThePinToChange(): Void {
		final here: String = GateReuse.nodeVersion();
		final run: Landing = land({ record: record -> record.node = 'v0.0.1' });
		Assert.equals(1, run.status);
		Assert.stringContains('another node: v0.0.1, this machine has $here', run.output);
		Assert.stringContains('set NODE_VERSION in tools/cloud/setup.sh to $here,', run.output);
		Assert.equals(0, run.builds);
		Assert.isFalse(run.branch || run.landed);
	}

	/** Main took another file since the gate: the slice lands beside it, and no row of the record stands for the two together. */
	@:pin('control')
	@:killer('M-LAND-CLOUD-PATCH-ON-HEAD')
	@:killer('M-GATE-REUSE-ANY-MOVE-TOLERATED')
	public function testAMainThatTookAnotherFileSinceTheGateTakesTheSliceAndTheBatteryRunsEveryRow(): Void {
		final still: Landing = plain();
		Assert.same(['suite', 'corpus', 'kit probes'], still.taken, 'a main that did not move takes what the gate passed');
		Assert.isFalse(still.output.contains('main moved on to'), still.output);
		final run: Landing = land({ moved: [TOOK => 'c\n'] });
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.landed && run.file == 'b\n');
		Assert.isTrue(run.flags.contains('--reuse'), 'the record is offered, as a local one is');
		Assert.same([], run.taken);
		Assert.stringContains('main moved on to', run.output);
		Assert.stringContains('logs/candidate scrub-guard\n', run.calls);
	}

	public function testAMainThatChangedAnotherLineOfTheSlicesFileIsMergedAndJudgedHere(): Void {
		final run: Landing = land({ added: SHARED, text: shared([1 => 'slice']), moved: [SHARED => shared([7 => 'main'])] });
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.landed);
		Assert.equals(shared([1 => 'slice', 7 => 'main']), run.file);
		Assert.same([], run.taken);
	}

	/** The choices of a conflict are lines that land the slice on its record again, with the trees its private row lints. */
	@:pin('control')
	@:killer('M-LAND-CLOUD-CONFLICT-UNBRIEFED')
	@:killer('M-LAND-CLOUD-BRIEF-WITHOUT-RECORD')
	@:killer('M-LAND-CLOUD-UNFIT-TO-WORKER')
	public function testAConflictWithAMovedMainLeavesABriefWhoseLinesKeepTheRecord(): Void {
		final run: Landing = conflicted({ infra: ['/infra/one', '/infra/two trees'] });
		Assert.equals(1, run.status);
		Assert.stringContains('git could not merge $SHARED — 1 place(s) to choose, brief ', run.output);
		Assert.stringContains('main untouched', run.output);
		Assert.isFalse(run.landed);
		Assert.isTrue(run.branch, 'the second land takes the branch of the first');
		Assert.equals(shared([4 => 'main']), run.file);
		Assert.equals(0, run.builds);
		final brief: String = run.brief ?? '';
		final again: String =
			'node bin/dev.js land $BRANCH --cloud \'${run.dir}/cloud\' --warm-infra \'/infra/one\' --warm-infra \'/infra/two trees\'';
		for (choice in ['ours', 'theirs', 'both']) Assert.stringContains('- $choice: `$again --resolve \'$SHARED#C.f=$choice\'`\n', brief);
		// a shell reads the line back into what this landing was given, a directory with a space in its name included
		final script: String = 'printf "%s\\n" $again --resolve \'$SHARED#C.f=ours\'';
		final words: Array<String> = cmd('sh -c $script').run().check().lines();
		final read: LandArgs = new LandArgs(words.slice(words.indexOf('land') + 1));
		Assert.equals(BRANCH, read.branch);
		Assert.equals('${run.dir}/cloud', read.cloud?.dir);
		Assert.same(['/infra/one', '/infra/two trees'], read.cloud?.infra);
		Assert.same(['$SHARED#C.f=ours'], read.resolve);
		Assert.stringContains('- none fits: a fix round of S1 ', brief);
		Assert.stringContains('gate it again', brief);
	}

	/** It goes to a public branch, and a round in the cloud can land nothing. */
	@:pin('control')
	@:killer('M-MERGE-BRIEF-ROUND-NAMES-THIS-MACHINE')
	public function testTheBriefForARoundInTheCloudHoldsThePlacesWithoutTheChoices(): Void {
		final run: Landing = conflicted({ infra: ['/infra/one'] });
		final round: String = run.round ?? '';
		Assert.stringContains('### `C.f` — ', round);
		for (part in ['--cloud', '--warm-infra', '--resolve', 'none fits', run.dir]) Assert.isFalse(round.contains(part), '$part: $round');
		Assert.isNull(conflicted({ branch: true, local: true, infra: ['/infra/one'] }).round, 'a slice gated here has its worker here');
	}

	public function testABriefOfASliceGatedHereNamesNoRecordAndGoesBackToItsWorker(): Void {
		final run: Landing = conflicted({
			branch: true,
			local: true,
			infra: ['/infra/one'],
			moved: [MergeBrief.QUEUE => '- [ ] S1 what the slice is for\n']
		});
		Assert.equals(1, run.status);
		final brief: String = run.brief ?? '';
		Assert.stringContains('- theirs: `node bin/dev.js land $BRANCH --resolve \'$SHARED#C.f=theirs\'`\n', brief);
		Assert.stringContains('- none fits: back to the worker of S1 — rebase `$BRANCH` onto HEAD with this brief\n', brief);
		Assert.stringContains('\n> - [ ] S1 what the slice is for\n', brief, 'the repository\'s queue is quoted when the land names none');
	}

	/** No gate has seen the resolved tree, so this machine's own rows and every row of the battery run over it. */
	@:pin('control')
	@:killer('M-LAND-CLOUD-CHOICES-DROPPED')
	public function testAConflictSettledByAChoiceLandsAndIsJudgedHere(): Void {
		final run: Landing = conflicted({ infra: ['/infra/one'], resolve: ['$SHARED#C.f=theirs'] });
		Assert.equals(1, run.first);
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.landed);
		Assert.equals('$SHARED\tC.f\ttheirs\n', run.file, 'the driver was handed the choice');
		Assert.equals(1, run.builds);
		Assert.stringContains('logs/candidate scrub-guard\n', run.calls);
		Assert.stringContains('no rule code touched', run.output);
		Assert.isTrue(run.flags.contains('--reuse'), run.flags.join(' '));
		Assert.same([], run.taken);
	}

	/** The infra row reads the resolved tree: rule code both sides changed is compared with a baseline taken at main's head. */
	@:pin('control')
	@:killer('M-LAND-CLOUD-PRIVATE-ROWS-SKIPPED')
	public function testRuleCodeSettledByAChoiceIsComparedOverTheInfraTrees(): Void {
		final path: String = 'src/anyparse/check/X.txt';
		final run: Landing = land({
			added: path,
			moved: [path => 'main\n'],
			driver: true,
			infra: ['/infra/one'],
			resolve: ['$path#C.f=both']
		});
		Assert.equals(1, run.first);
		Assert.stringContains('logs/candidate scrub-guard\n', run.calls);
		Assert.stringContains('repo slice-gate logs/cloud/base --baseline --logs logs/cloud --infra-tree=/infra/one', run.calls);
		Assert.equals(1, run.status, 'the stand-in recorded no infra tree, so the row compared nothing');
		Assert.isFalse(run.landed);
	}

	/** A file no driver merges has no place to choose, so main stays as it was and the slice goes back to be gated again. */
	@:pin('control')
	@:killer('M-LAND-CLOUD-PLACELESS-UNADVISED')
	public function testAConflictWithNoPlaceNamedAsksForARebaseAndAnotherGate(): Void {
		final text: String = shared([4 => 'slice']);
		final moved: Map<String, String> = [SHARED => shared([4 => 'main'])];
		final run: Landing = land({ added: SHARED, text: text, moved: moved });
		Assert.equals(1, run.status);
		Assert.stringContains('git could not merge $SHARED — rebase the slice on main and gate it again', run.output);
		Assert.isNull(run.brief);
		Assert.isFalse(run.landed);
		Assert.equals(shared([4 => 'main']), run.file);
		Assert.equals(0, run.builds);
		final here: Landing = land({
			added: SHARED,
			text: text,
			moved: moved,
			branch: true,
			local: true
		});
		Assert.stringContains('git could not merge $SHARED', here.output);
		Assert.isFalse(here.output.contains('gate it again'), 'a slice gated here has a worker to go back to');
	}

	@:pin('control')
	@:killer('M-GATE-REUSE-TOLERATED-REFUSED')
	public function testAMainThatTookOnlyPathsNoTestReadsKeepsTheWholeRecord(): Void {
		final run: Landing = land({ moved: ['docs/journal/x.md' => 'x\n'] });
		Assert.equals(0, run.status, run.output);
		Assert.isTrue(run.landed);
		Assert.same(['suite', 'corpus', 'kit probes'], run.taken);
		final both: Landing = land({ moved: ['docs/journal/x.md' => 'x\n', TOOK => 'c\n'] });
		Assert.equals(0, both.status, both.output);
		Assert.same([], both.taken, 'a tolerated path beside another changes nothing');
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-BASE-BLIND')
	public function testABaseMainDoesNotHoldIsRefusedBeforeAnythingIsMade(): Void {
		final rewound: Landing = land({ rewound: true });
		final unknown: Landing = land({ record: record -> record.base = 'deadbeefdeadbeefdeadbeefdeadbeefdeadbeef' });
		for (run in [rewound, unknown]) {
			Assert.equals(1, run.status);
			Assert.stringContains('does not hold — gate the slice again on it', run.output);
			Assert.equals(0, run.builds);
			Assert.isFalse(run.branch || run.landed);
		}
	}

	/** The gated tree committed over what main took since reads as the revert of it, which no gate judged. */
	@:pin('control')
	@:killer('M-LAND-CLOUD-PARENT-BLIND')
	public function testABranchOfTheGatedTreeOverAnotherParentIsRefusedAndKept(): Void {
		final run: Landing = land({ moved: [TOOK => 'c\n'], uprooted: true });
		Assert.equals(1, run.status);
		Assert.stringContains('the gate ran on base', run.output);
		Assert.stringContains('git branch -D $BRANCH', run.output);
		Assert.equals(0, run.builds);
		Assert.isTrue(run.branch);
		Assert.isFalse(run.landed);
		final both: Landing = land({ moved: [TOOK => 'c\n'], uprooted: true, record: record -> record.node = 'v0.0.1' });
		Assert.stringContains('the gate ran on base', both.output, 'the reason is the one the remedy is for');
		Assert.stringContains('git branch -D $BRANCH', both.output);
		Assert.isFalse(both.output.contains('another node'), both.output);
	}

	/**
	 * The base of the infra comparison is the commit the candidate grew from:
	 * over the gate's own, main's rule changes since would be the slice's.
	 */
	@:pin('control')
	@:killer('M-LAND-CLOUD-BASELINE-ON-GATE-BASE')
	public function testTheInfraBaselineOfAMovedMainIsTakenAtItsHeadAndNotAtTheGatesBase(): Void {
		final run: Landing = land({ added: 'src/anyparse/check/X.txt', infra: ['/infra/one'], moved: [TOOK => 'c\n'] });
		Assert.stringContains('--infra-tree=/infra/one without the slice over $TOOK', run.calls);
		Assert.isFalse(run.baseLeft);
	}

	/**
	 * Main took the slice's very rule file and another since the commit the landing stands on: against main's head the
	 * candidate moves no rule code, and a baseline taken there would hold both files.
	 */
	@:pin('control')
	@:killer('M-LAND-CLOUD-GATE-ASKS-MAIN', 'M-LAND-CLOUD-BASELINE-ASKS-MAIN', 'M-LAND-CLOUD-MOVED-ASKS-MAIN', 'M-LAND-CLOUD-OWN-STAND')
	public function testTheRowsRunHereCompareWithTheCommitTheLandingStandsOn(): Void {
		final rule: String = 'src/anyparse/check/X.txt';
		final run: Landing = land({
			added: rule,
			infra: ['/infra/one'],
			moved: [rule => 'b\n', TOOK => 'c\n'],
			onto: 'HEAD~1'
		});
		Assert.stringContains('--infra-tree=/infra/one without the slice', run.calls);
		Assert.isFalse(run.calls.contains('over $TOOK'), run.calls);
		Assert.isFalse(run.output.contains('main moved on to'), run.output);
	}

	/** The gate's base is off main, and the commit the landing stands on still holds it. */
	@:pin('control')
	@:killer('M-LAND-CLOUD-ADMIT-ASKS-MAIN')
	public function testARecordIsAdmittedByTheCommitTheLandingStandsOn(): Void {
		Assert.equals(0, land({ rewound: true }).builds);
		final run: Landing = land({ rewound: true, onto: 'HEAD@{1}' });
		Assert.isFalse(run.output.contains('does not hold'), run.output);
		Assert.equals(1, run.builds, run.output);
		Assert.isFalse(run.landed);
	}

	/** A landing starts every process under time(1) to read its cpu, unless it is told not to. */
	@:pin('control')
	@:killer('M-CPU-METER-UNASKED')
	public function testALandingReadsTheCpuOfItsProcessesUnlessToldNotTo(): Void {
		Assert.isTrue(land({ metered: true }).metered);
		Assert.isFalse(plain().metered);
	}

	/** The landing of the slice as it comes, one run for every test that only reads what it left. */
	private function plain(): Landing {
		final held: Landing = _plain ?? land({});
		_plain = held;
		return held;
	}

	/** A `dev land --cloud` of a one-file slice another machine gated on main's head, as `shape` departs from it. */
	@:access(devkit.CpuMeter)
	private function land(shape: Setup): Landing {
		return TempDir.with(scratch -> {
			final dir: String = FileSystem.fullPath(scratch.path);
			final repo: String = '$dir/repo';
			final cloud: String = '$dir/cloud';
			final logs: String = '$dir/logs';
			for (path in ['$repo/bin', cloud, logs]) FileSystem.createDirectory(path);
			scaffold(dir, shape);
			final flags: Array<String> = [];
			final taken: Array<String> = [];
			final printed: Array<String> = [];
			var builds: Int = 0;
			var metered: Bool = false;
			final go: Array<String> -> Int = resolve -> Land.land({
				repo: repo,
				branch: BRANCH,
				onto: shape.onto,
				logs: logs,
				message: null,
				resolve: resolve,
				battery: {
					allowBlast: false,
					snapshot: false,
					allow: shape.allow ?? [],
					full: shape.full == true,
					leased: shape.full == true ? 3 : null,
					cache: '$dir/cache',
					every: Land.FULL_EVERY
				},
				cloud: shape.local == true ? null : { dir: cloud, infra: shape.infra ?? [], allow: shape.allow ?? [] },
				impact: (tree, before) -> Selected(['unit.a.ATest']),
				unmetered: shape.metered != true,
				compile: (tree, log, _) -> {
					builds++;
					metered = CpuMeter._active != null;
					return Passed;
				},
				format: idle(),
				exec: (words, tree, log) -> {
					if (words.contains('--repo')) {
						FileSystem.createDirectory('$dir/cache');
						File.saveContent('$dir/cache/${dev.Battery.keyOf(repo, shape.onto ?? 'HEAD')}-suite.txt', '1 2\n');
					} else {
						for (word in words) flags.push(word);
						for (row in GateReuse.offer(new BatteryAsk(new Args(words)), tree, line -> {}).rows) taken.push(row);
					}
					return Passed;
				},
				merged: Land.mergedPaths,
				print: line -> printed.push(line)
			});
			final once: Int = go([]);
			final settled: Null<Array<String>> = shape.resolve;
			final status: Int = settled == null ? once : go(settled);
			{
				status: status,
				output: printed.join('\n'),
				flags: flags,
				calls: FileSystem.exists('$dir/calls') ? File.getContent('$dir/calls').replace('$dir/', '') : '',
				offered: GateReuse.read('$logs/cloud/${GateReuse.FILE}'),
				builds: builds,
				taken: taken,
				landed: cmd('git -C $repo log -1 --format=%s').run().out.trim() == 'slice',
				file: textOf('$repo/${shape.added ?? 'b.txt'}'),
				brief: textOf('$logs/merge-brief.md'),
				round: textOf('$logs/${MergeBrief.ROUND}'),
				first: settled == null ? null : once,
				branch: hasBranch(repo),
				baseline: textOf('$logs/cloud/baseline.log'),
				excerpt: textOf('$logs/cloud/scrub-excerpt.txt'),
				baseLeft: FileSystem.exists('$logs/cloud/base'),
				author: cmd('git -C $repo log -1 --format=%an%x20<%ae>').run().out.trim(),
				message: cmd('git -C $repo log -1 --format=%B').run().out.trim(),
				dir: dir,
				metered: metered
			};
		});
	}

	/** `main` with a stand-in `bin/dev.js`, and what the other machine returned for the slice it gated there. */
	private function scaffold(dir: String, shape: Setup): Void {
		final repo: String = '$dir/repo';
		final slice: Slice = sliceOf(shape.added ?? 'b.txt', shape.text ?? 'b\n', shape.driver == true);
		js.Syntax.code('require("fs").cpSync({0}, {1}, { recursive: true })', slice.repo, repo);
		final record: GateRecord = gated(slice.tree, slice.base, slice.tip);
		if (shape.record != null) shape.record(record);
		GateReuse.write('$dir/cloud/${GateReuse.FILE}', record);
		if (shape.unswept != true) File.saveContent('$dir/cloud/${GateReuse.SWEEP}', '{}');
		if (shape.branch == true)
			git(repo, ['branch', '-q', BRANCH, slice.tip])
		else if (shape.nothing != true)
			File.saveContent('$dir/cloud/${LandCloud.PATCH}', shape.patch ?? slice.patch);
		// an earlier round's commit over the same base: its parent is right and its tree is not
		if (shape.stale == true) branchOf(repo, GateReuse.treeOf(repo));
		if (shape.rewound == true) git(repo, ['commit', '-q', '--amend', '-m', 'base made anew']);
		final moved: Null<Map<String, String>> = shape.moved;
		if (moved != null) {
			for (path => text in moved) {
				FileSystem.createDirectory(Path.directory('$repo/$path'));
				File.saveContent('$repo/$path', text);
			}
			git(repo, ['add', '.']);
			git(repo, ['commit', '-q', '-m', 'main moved']);
		}
		if (shape.uprooted == true) branchOf(repo, record.tree);
		if (shape.taken == true) git(repo, ['branch', '-q', 'cloud']);
		if (shape.scrub != null) File.saveContent('$dir/scrub-${shape.scrub}', '');
		if (shape.baselineRed == true) File.saveContent('$dir/baseline-red', '');
		if (shape.unlinted != true) return;
		File.saveContent('$dir/baseline-named', '');
		FileSystem.createDirectory('$dir/logs/cloud');
		File.saveContent('$dir/logs/cloud/${BaseLint.UNREAD}', EARLIER);
	}

	/**
	 * The slice that writes `text` to `added`, over a `main` with a stand-in `bin/dev.js` and, when `driven`, `DRIVER` for that
	 * file: made once, every landing copies it.
	 */
	private function sliceOf(added: String, text: String, driven: Bool): Slice {
		final key: String = '$added\n$driven\n$text';
		final held: Null<Slice> = _slices[key];
		if (held != null) return held;
		final kit: TempDir = _kit ?? TempDir.create();
		_kit = kit;
		final made: Slice = sliceIn(kit.file('slice-${_slices.count()}'), added, text, driven);
		_slices[key] = made;
		return made;
	}

	/** The landing of `shape` when its slice and main changed one line of `SHARED` since the gate and a driver names the place. */
	private function conflicted(shape: Setup): Landing {
		shape.added = SHARED;
		shape.text = shared([4 => 'slice']);
		final moved: Map<String, String> = shape.moved ?? [];
		moved[SHARED] = shared([4 => 'main']);
		shape.moved = moved;
		shape.driver = true;
		return land(shape);
	}

	/** The slice of `sliceOf` made in the directory `repo`. */
	private static function sliceIn(repo: String, added: String, text: String, driven: Bool): Slice {
		FileSystem.createDirectory('$repo/bin');
		git(repo, ['init', '-q', '-b', 'main']);
		git(repo, ['config', 'user.name', 'mac']);
		git(repo, ['config', 'user.email', 'mac@example.com']);
		git(repo, ['config', 'commit.gpgsign', 'false']);
		File.saveContent('$repo/bin/dev.js', standIn(added));
		// what the infra row reads an engine's identity from
		FileSystem.createDirectory('$repo/src');
		for (path in ['src/a.txt', 'bin/apq-js-common.hxml', 'bin/apq-js.hxml']) File.saveContent('$repo/$path', '\n');
		File.saveContent('$repo/$SHARED', shared([]));
		if (driven) {
			File.saveContent('$repo/.gitattributes', '$added merge=anyparse\n');
			File.saveContent('$repo/bin/apq.js', DRIVER);
		}
		git(repo, ['add', '.']);
		git(repo, ['commit', '-q', '-m', 'base']);
		final base: String = revision(repo, 'HEAD');
		git(repo, ['checkout', '-q', '-b', BRANCH]);
		FileSystem.createDirectory(Path.directory('$repo/$added'));
		File.saveContent('$repo/$added', text);
		git(repo, ['add', '.']);
		git(repo, ['commit', '-q', '-m', 'slice', '--author', 'cloud <cloud@example.com>']);
		final slice: Slice = {
			repo: repo,
			base: base,
			tip: revision(repo, 'HEAD'),
			tree: GateReuse.treeOf(repo),
			patch: cmd('git -C $repo format-patch -1 --stdout --binary').run().check().out
		};
		git(repo, ['checkout', '-q', 'main']);
		git(repo, ['branch', '-q', '-D', BRANCH]);
		return slice;
	}

	/**
	 * This machine's `dev.js`: notes each call in `<dir>/calls`, a `slice-gate --baseline` with whether its tree holds the slice's
	 * file `added` and `TOOK`, and answers `scrub-guard` as the scenario's marker file says. `<dir>` is the directory
	 * above the running script that holds `repo`, so every copy of a slice answers for its own landing.
	 */
	private static function standIn(added: String): String {
		return 'const fs = require("fs"), a = process.argv.slice(2);
let dir = __dirname;
while (dir !== "/" && !fs.existsSync(dir + "/repo")) dir = require("path").dirname(dir);
const guard = marker => a[0] === "scrub-guard" && fs.existsSync(dir + "/scrub-" + marker);
let line = process.cwd() + " " + a.join(" ");
if (a[0] === "slice-gate") {
  if (fs.existsSync(dir + "/baseline-red")) { process.stderr.write("no such tree\\n"); process.exit(1); }
  line = dir + "/repo " + a.join(" ") + (fs.existsSync(a[1] + "/$added") ? " with the slice" : " without the slice")
    + (fs.existsSync(a[1] + "/$TOOK") ? " over $TOOK" : "");
  const infra = fs.existsSync(dir + "/baseline-named") ? [{ tree: "/infra/one", snapshot: "none" }] : [];
  const base = require("child_process").execFileSync("git", ["-C", a[1], "rev-parse", "HEAD"]).toString().trim();
  fs.writeFileSync(a[a.indexOf("--logs") + 1] + "/baseline.json", JSON.stringify({ base, lists: {}, infra, frozen: [] }));
}
fs.appendFileSync(dir + "/calls", line + "\\n");
if (guard("bare")) process.stderr.write("scrub-guard: no token list, nothing checked\\n");
if (guard("red")) { process.stderr.write("scrub-guard: a name\\n"); process.exit(1); }
';
	}

	/** A passed record of a gate that judged `tree`, the commit `tip`, against `base`, under this machine's inputs. */
	private static function gated(tree: String, base: String, tip: String): GateRecord {
		return {
			tree: tree,
			base: base,
			tip: tip,
			passed: true,
			toolchain: dev.BaseEngine.toolchain(),
			node: GateReuse.nodeVersion(),
			fork: GateReuse.forkState(),
			allow: [],
			rows: ['suite', 'corpus', 'kits'],
			tests: 5,
			assertions: 6,
			impact: 1,
			sweep: '/elsewhere/${GateReuse.SWEEP}',
			timings: null,
			vouched: ['unit.a.ATest']
		};
	}

	/** A writer that finds every file canonical already. */
	private static function idle(): FormatTools {
		return { rewrite: (tree, files) -> Passed, changes: (tree, base, files) -> '', settled: (tree, files) -> Passed };
	}

	private static function hasBranch(repo: String): Bool {
		return cmd('git -C $repo rev-parse -q --verify ${'refs/heads/$BRANCH'}').run().ok;
	}

	private static function textOf(file: String): Null<String> {
		return FileSystem.exists(file) ? File.getContent(file) : null;
	}

	private static function revision(repo: String, rev: String): String {
		return cmd('git -C $repo rev-parse $rev').run().check().out.trim();
	}

	private static function git(repo: String, words: Array<String>): Void {
		cmd('git -C $repo $words').run().check();
	}

	/** The lines of `SHARED`, those `changed` names by index in its words. */
	private static function shared(changed: Map<Int, String>): String {
		return [ for (i in 0...9) (changed[i] ?? 'line $i') + '\n' ].join('');
	}

	/** Why the record `gate` admits no landing onto a main that holds its base, or null when it admits one. */
	private static function whyNot(gate: GateRecord, declared: Bool): Null<String> {
		return switch LandCloud.rootOf(gate, 'b2', declared, base -> true) {
			case NotGot(why): why;
			case Got(_): null;
		};
	}

	/** The slice's branch made of one commit of `tree` over main's head. */
	private static function branchOf(repo: String, tree: String): Void {
		git(repo, [
			'branch',
			'-q',
			BRANCH,
			cmd('git -C $repo commit-tree $tree -p HEAD -m slice').run().check().out.trim()
		]);
	}

}
