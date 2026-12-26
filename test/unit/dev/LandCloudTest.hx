package unit.dev;

import dev.BaseLint;
import dev.GateRecord;
import dev.GateReuse;
import dev.Land;
import dev.LandCloud;
import dev.LandFormat.FormatTools;
import dev.SuiteImpact.SuiteScope;
import devkit.Cmd.cmd;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** What a `dev land --cloud` run left behind. */
private typedef Landing = {

	var status: Int;
	var output: String;

	/** The flags of the landing's battery; empty when none ran. */
	var flags: Array<String>;

	/** What this machine's `dev.js` was asked, one call a line, the scratch directory cut from it. */
	var calls: String;

	/** The record the battery was offered, or null. */
	var offered: Null<GateRecord>;

	var builds: Int;
	var landed: Bool;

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

	/** Whether main took a commit after the gate. */
	@:optional
	var moved: Bool;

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

	/** Whether the land is one of a slice gated on this machine. */
	@:optional
	var local: Bool;

	/** Whether the land asks for the full battery, which runs under a lease here. */
	@:optional
	var full: Bool;

	@:optional
	var infra: Array<String>;

	@:optional
	var allow: Array<String>;

}

/**
 * `dev land --cloud`: a commit a slice gate judged on another machine lands on that gate's record when it is the very tree over
 * the very base, and only after this machine ran the rows a checkout with nothing private skips.
 */
@:nullSafety(Strict) final class LandCloudTest extends Test {

	private static final BRANCH: String = 'cloud/S1';
	private static final PRIVATE_VAR: String = 'ANYPARSE_PRIVATE';

	/** Why an earlier land found no base lint. */
	private static final EARLIER: String = 'the machine was out of memory';

	private var _declared: String = '';

	public function setup(): Void {
		_declared = Sys.getEnv(PRIVATE_VAR) ?? '';
		Sys.putEnv(PRIVATE_VAR, '');
	}

	public function teardown(): Void {
		Sys.putEnv(PRIVATE_VAR, _declared);
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-RECORD-NOT-OFFERED')
	public function testAPatchGatedElsewhereLandsAndTheBatteryIsOfferedItsRecord(): Void {
		final run: Landing = land({});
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

	@:pin('control')
	@:killer('M-LAND-CLOUD-SWEEP-LEFT-THERE')
	public function testTheSnapshotIsReadFromTheReturnedDirectory(): Void {
		final run: Landing = land({});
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
		Assert.isFalse(land({}).output.contains('waived there'));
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
	@:killer('M-LAND-CLOUD-BASE-BLIND')
	public function testAMainThatMovedSinceTheGateIsRefusedBeforeAnythingIsMade(): Void {
		final run: Landing = land({ moved: true });
		Assert.equals(1, run.status);
		Assert.stringContains('gate the slice again on it', run.output);
		Assert.equals(0, run.builds);
		Assert.isFalse(run.branch || run.landed);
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
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-DECLARED-LANDS')
	public function testARecordThatCannotStandIsRefusedWhateverItsBranchHolds(): Void {
		final record: GateRecord = gated('t1', 'b1', 't0');
		Assert.isNull(LandCloud.refusal(record, 'b1', false));
		Assert.stringContains('cannot run the rows', LandCloud.refusal(record, 'b1', true) ?? '', 'a machine with nothing private');
		record.passed = false;
		Assert.stringContains('failed', LandCloud.refusal(record, 'b1', false) ?? '');
		record.passed = true;
		record.base = null;
		Assert.stringContains('older gate', LandCloud.refusal(record, 'b1', false) ?? '');
		record.base = 'b1';
		record.tip = null;
		Assert.stringContains('older gate', LandCloud.refusal(record, 'b1', false) ?? '');
	}

	@:pin('control')
	@:killer('M-LAND-CLOUD-PRIVATE-ROWS-SKIPPED')
	public function testTheScrubRunsOverTheCandidateBeforeTheBatteryAndARedOneLeavesMain(): Void {
		final clean: Landing = land({});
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

	/** A `dev land --cloud` of a one-file slice another machine gated on main's head, as `shape` departs from it. */
	private static function land(shape: Setup): Landing {
		return TempDir.with(scratch -> {
			final dir: String = FileSystem.fullPath(scratch.path);
			final repo: String = '$dir/repo';
			final cloud: String = '$dir/cloud';
			final logs: String = '$dir/logs';
			for (path in ['$repo/bin', cloud, logs]) FileSystem.createDirectory(path);
			scaffold(dir, shape);
			final flags: Array<String> = [];
			final printed: Array<String> = [];
			var builds: Int = 0;
			final status: Int = Land.land({
				repo: repo,
				branch: BRANCH,
				logs: logs,
				message: null,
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
				compile: (tree, log, _) -> {
					builds++;
					return Passed;
				},
				format: idle(),
				exec: (words, tree, log) -> {
					if (words.contains('--repo')) {
						FileSystem.createDirectory('$dir/cache');
						File.saveContent('$dir/cache/${dev.Battery.keyOf(repo, 'HEAD')}-suite.txt', '1 2\n');
					} else {
						for (word in words) flags.push(word);
					}
					return Passed;
				},
				merged: Land.mergedPaths,
				print: line -> printed.push(line)
			});
			{
				status: status,
				output: printed.join('\n'),
				flags: flags,
				calls: FileSystem.exists('$dir/calls') ? File.getContent('$dir/calls').replace('$dir/', '') : '',
				offered: GateReuse.read('$logs/cloud/${GateReuse.FILE}'),
				builds: builds,
				landed: FileSystem.exists('$repo/${shape.added ?? 'b.txt'}'),
				branch: hasBranch(repo),
				baseline: textOf('$logs/cloud/baseline.log'),
				excerpt: textOf('$logs/cloud/scrub-excerpt.txt'),
				baseLeft: FileSystem.exists('$logs/cloud/base'),
				author: cmd('git -C $repo log -1 --format=%an%x20<%ae>').run().out.trim(),
				message: cmd('git -C $repo log -1 --format=%B').run().out.trim(),
				dir: dir
			};
		});
	}

	/** `main` with a stand-in `bin/dev.js`, and what the other machine returned for the slice it gated there. */
	private static function scaffold(dir: String, shape: Setup): Void {
		final repo: String = '$dir/repo';
		final added: String = shape.added ?? 'b.txt';
		git(repo, ['init', '-q', '-b', 'main']);
		git(repo, ['config', 'user.name', 'mac']);
		git(repo, ['config', 'user.email', 'mac@example.com']);
		git(repo, ['config', 'commit.gpgsign', 'false']);
		File.saveContent('$repo/bin/dev.js', standIn(dir, added));
		// what the infra row reads an engine's identity from
		FileSystem.createDirectory('$repo/src');
		for (path in ['src/a.txt', 'bin/apq-js-common.hxml', 'bin/apq-js.hxml']) File.saveContent('$repo/$path', '\n');
		git(repo, ['add', '.']);
		git(repo, ['commit', '-q', '-m', 'base']);
		final base: String = revision(repo, 'HEAD');
		git(repo, ['checkout', '-q', '-b', BRANCH]);
		FileSystem.createDirectory(Path.directory('$repo/$added'));
		File.saveContent('$repo/$added', 'b\n');
		git(repo, ['add', '.']);
		git(repo, ['commit', '-q', '-m', 'slice', '--author', 'cloud <cloud@example.com>']);
		final record: GateRecord = gated(GateReuse.treeOf(repo), base, revision(repo, 'HEAD'));
		if (shape.record != null) shape.record(record);
		GateReuse.write('$dir/cloud/${GateReuse.FILE}', record);
		if (shape.unswept != true) File.saveContent('$dir/cloud/${GateReuse.SWEEP}', '{}');
		final here: Bool = shape.branch == true;
		if (!here && shape.nothing != true)
			File.saveContent(
				'$dir/cloud/${LandCloud.PATCH}', shape.patch ?? cmd('git -C $repo format-patch -1 --stdout --binary').run().check().out
			);
		git(repo, ['checkout', '-q', 'main']);
		if (!here) git(repo, ['branch', '-q', '-D', BRANCH]);
		if (shape.stale == true) git(repo, ['branch', '-q', BRANCH, 'main']);
		if (shape.moved == true) git(repo, ['commit', '-q', '--allow-empty', '-m', 'main moved']);
		if (shape.taken == true) git(repo, ['branch', '-q', 'cloud']);
		if (shape.scrub != null) File.saveContent('$dir/scrub-${shape.scrub}', '');
		if (shape.baselineRed == true) File.saveContent('$dir/baseline-red', '');
		if (shape.unlinted != true) return;
		File.saveContent('$dir/baseline-named', '');
		FileSystem.createDirectory('$dir/logs/cloud');
		File.saveContent('$dir/logs/cloud/${BaseLint.UNREAD}', EARLIER);
	}

	/**
	 * This machine's `dev.js`: notes each call in `<dir>/calls`, a `slice-gate --baseline` with whether its tree holds the slice's
	 * file `added`, and answers `scrub-guard` as the scenario's marker file says.
	 */
	private static function standIn(dir: String, added: String): String {
		return 'const fs = require("fs"), a = process.argv.slice(2), dir = "$dir";
const guard = marker => a[0] === "scrub-guard" && fs.existsSync(dir + "/scrub-" + marker);
let line = process.cwd() + " " + a.join(" ");
if (a[0] === "slice-gate") {
  if (fs.existsSync(dir + "/baseline-red")) { process.stderr.write("no such tree\\n"); process.exit(1); }
  line = dir + "/repo " + a.join(" ") + (fs.existsSync(a[1] + "/$added") ? " with the slice" : " without the slice");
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

}
