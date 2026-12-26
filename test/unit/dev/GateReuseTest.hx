package unit.dev;

import dev.BatteryAsk;
import dev.GateRecord;
import dev.GateReuse;
import dev.GateTree;
import dev.ShardPlan;
import dev.SuiteReuse;
import devkit.Args;
import devkit.Cmd.cmd;
import devkit.Summary.Outcome;
import devkit.Summary.Step;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * `GateReuse`: a land takes a gate's rows over only for the very tree the gate judged, or one that differs from it in paths no
 * test reads, only rows the gate passed, never from a failed gate, and only from the gate's logs beside the worktree that
 * holds the branch.
 */
@:nullSafety(Strict) final class GateReuseTest extends Test {

	private static final BRANCH: String = 'batch/hxqb-S1';

	@:pin('control')
	@:killer('M-GATE-REUSE-NOTHING-TAKEN')
	public function testALandOfTheGatedTreeTakesOverEveryRowTheGateStandsFor(): Void {
		final trees: Array<String> = landed(false);
		Assert.equals(trees[0], trees[1], 'a slice cherry-picked onto the main it was gated on is the tree the gate judged');
		final taken: Array<String> = GateReuse.rows(passing(trees[0]), facts(trees[1]));
		Assert.same(['suite', 'corpus', 'jvm probe', 'kit probes', 'typer probes'], taken);
		Assert.equals(
			'battery: reused gate ${trees[0].substr(0, 9)} for suite, corpus, jvm probe, kit probes, typer probes',
			GateReuse.report(passing(trees[0]), facts(trees[1]), taken)
		);
	}

	@:pin('control')
	@:killer('M-GATE-REUSE-TREE-BLIND')
	public function testOneCommitMainMovedByRunsTheWholeBattery(): Void {
		final trees: Array<String> = landed(true);
		Assert.notEquals(trees[0], trees[1]);
		Assert.same([], GateReuse.rows(passing(trees[0]), facts(trees[1])));
		Assert.stringContains('the gate judged', GateReuse.report(passing(trees[0]), facts(trees[1]), []));
	}

	@:pin('control')
	@:killer('M-GATE-REUSE-SKIPPED-COVERS')
	public function testARowTheGateSkippedIsLeftToTheBattery(): Void {
		final passed: Array<String> = GateReuse.passedRows([
			step('suite', Passed),
			step('corpus', Passed),
			step('jvm', Skipped('neither src/ nor the probe changed')),
			step('kits', Passed),
			step('typer probes', Skipped('neither the engine nor a probe changed')),
			step('lint', NotRun('no baseline'))
		]);
		Assert.same(['suite', 'corpus', 'kits'], passed);
		final record: GateRecord = passing('t1');
		record.rows = passed;
		Assert.same(['suite', 'corpus', 'kit probes'], GateReuse.rows(record, facts('t1')));
	}

	@:pin('control')
	@:killer('M-GATE-REUSE-FAIL-TRUSTED')
	public function testAFailedGateNeverStandsForARow(): Void {
		final record: GateRecord = passing('t1');
		record.passed = false;
		Assert.same([], GateReuse.rows(record, facts('t1')));
		Assert.stringContains('failed', GateReuse.report(record, facts('t1'), []));
	}

	public function testAnotherCompilerOrAMovedForkStandsForNothing(): Void {
		final compiler: GateRecord = passing('t1');
		compiler.toolchain = 'Haxe 9';
		Assert.same([], GateReuse.rows(compiler, facts('t1')));
		final fork: GateRecord = passing('t1');
		fork.fork = 'moved';
		Assert.same([], GateReuse.rows(fork, facts('t1')));
	}

	public function testARowTheGateWaivedIsNeverTaken(): Void {
		final record: GateRecord = passing('t1');
		record.allow = ['suite'];
		Assert.same(
			['jvm probe', 'kit probes', 'typer probes'], GateReuse.rows(record, facts('t1')), 'nor the corpus, which reads the waived suite'
		);
		record.allow = ['corpus'];
		Assert.same(['suite', 'jvm probe', 'kit probes', 'typer probes'], GateReuse.rows(record, facts('t1')));
	}

	/** The gate's jvm row is the probe's compile alone, so a battery that runs the whole probe never takes it. */
	@:pin('control')
	@:killer('M-GATE-REUSE-COMPILE-STANDS-FOR-PROBE')
	public function testABatteryThatRunsTheWholeJvmProbeTakesNoCompileForIt(): Void {
		final whole: GateFacts = facts('t1');
		whole.jvmFull = true;
		Assert.same(['suite', 'corpus', 'kit probes', 'typer probes'], GateReuse.rows(passing('t1'), whole));
	}

	public function testAFullBatteryRunsItsOwnSuiteAndTheCorpusOverIt(): Void {
		final full: GateFacts = facts('t1');
		full.quick = false;
		full.jvmFull = true;
		Assert.same(['kit probes', 'typer probes'], GateReuse.rows(passing('t1'), full));
		final noSweep: GateRecord = passing('t1');
		noSweep.sweep = null;
		Assert.same(['suite', 'jvm probe', 'kit probes', 'typer probes'], GateReuse.rows(noSweep, facts('t1')));
	}

	@:pin('control')
	@:killer('M-GATE-REUSE-IMPACT-SUITE-TAKEN')
	public function testASuiteTheGateRanOnTheClassesItsChangeReachesLeavesTheLandItsOwnSuiteAndCorpus(): Void {
		final impact: GateRecord = passing('t1');
		impact.impact = 37;
		Assert.same(['jvm probe', 'kit probes', 'typer probes'], GateReuse.rows(impact, facts('t1')));
		TempDir.with(dir -> {
			final file: String = dir.file(GateReuse.FILE);
			GateReuse.write(file, impact);
			Assert.equals(37, GateReuse.read(file)?.impact);
		});
	}

	@:pin('control')
	@:killer('M-GATE-REUSE-LOCATE-ANY')
	public function testARecordIsReadOnlyFromTheGateLogsOfTheWorktreeHoldingTheBranch(): Void {
		TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			FileSystem.createDirectory(repo);
			git(repo, ['init', '-q', '-b', 'main']);
			File.saveContent('$repo/a.txt', 'a\n');
			git(repo, ['add', '.']);
			git(repo, ['commit', '-q', '-m', 'base']);
			git(repo, ['branch', BRANCH]);
			final tree: String = dir.file('wt');
			git(repo, ['worktree', 'add', '-q', tree, BRANCH]);
			Assert.isNull(GateReuse.locate(repo, BRANCH), 'no gate ran');
			FileSystem.createDirectory('$tree/slice-gate');
			File.saveContent('$tree/slice-gate/${GateReuse.FILE}', '{}');
			Assert.isNull(GateReuse.locate(repo, BRANCH), 'a record the branch carries is never read');
			FileSystem.createDirectory('$tree-logs/slice-gate');
			File.saveContent('$tree-logs/slice-gate/${GateReuse.FILE}', '{}');
			final found: Null<String> = GateReuse.locate(repo, BRANCH);
			Assert.isTrue(found != null && found.endsWith('wt-logs/slice-gate/${GateReuse.FILE}'), 'found $found');
			Assert.isNull(GateReuse.locate(repo, 'batch/hxqb-S2'), 'another branch has no gate');
			Assert.isNull(GateReuse.read('$tree-logs/slice-gate/${GateReuse.FILE}'), 'a file that is no record is none');
		});
	}

	public function testARecordReadsBackAsWritten(): Void {
		TempDir.with(dir -> {
			final file: String = dir.file(GateReuse.FILE);
			GateReuse.write(file, passing('t1'));
			final back: Null<GateRecord> = GateReuse.read(file);
			Assert.notNull(back);
			if (back != null) Assert.same(passing('t1'), back);
		});
	}

	@:pin('control')
	@:killer('M-GATE-REUSE-MOVED-TREE-PASSES')
	public function testACheckWhoseTreeMovedWhileItRanRecordsNoPass(): Void {
		Assert.isTrue(GateReuse.heldTree(true, 't1', 't1'));
		Assert.isFalse(GateReuse.heldTree(true, 't1', 't2'), 'a commit or amend in the worktree while the rows ran');
		Assert.isFalse(GateReuse.heldTree(false, 't1', 't1'));
	}

	@:pin('control')
	@:killer('M-GATE-REUSE-NODE-BLIND')
	public function testARecordStandsForALandOnlyUnderTheNodeItRanUnder(): Void {
		Assert.same(
			['suite', 'corpus', 'jvm probe', 'kit probes', 'typer probes'], GateReuse.rows(passing('t1'), facts('t1')), 'the same node'
		);
		final upgraded: GateFacts = facts('t1');
		upgraded.node = 'v22.0.0';
		Assert.same([], GateReuse.rows(passing('t1'), upgraded), 'another node runs the battery');

		final older: GateRecord = passing('t1');
		older.node = null;
		Assert.same([], GateReuse.rows(older, facts('t1')), 'a record without the node is an older one');
	}

	@:pin('control')
	@:killer('M-GATE-REUSE-NODE-BLIND')
	public function testARecordFileWithoutTheNodeKeyStandsForNoRow(): Void {
		TempDir.with(dir -> {
			final file: String = dir.file(GateReuse.FILE);
			GateReuse.write(file, passing('t1'));
			File.saveContent(file, ~/"node"\s*:\s*"[^"]*"\s*,?/.replace(File.getContent(file), ''));
			Assert.isFalse(File.getContent(file).contains('"node"'), 'the file is the record an older gate left');
			final back: Null<GateRecord> = GateReuse.read(file);
			Assert.notNull(back, 'the older record file still reads');
			if (back != null) Assert.same([], GateReuse.rows(back, facts('t1')), 'an older record file never stands for a row');
		});
	}

	/** A battery offered the record of its very tree takes the gate's compile over when quick, and never when it runs the whole probe. */
	@:pin('control')
	@:killer('M-GATE-REUSE-COMPILE-STANDS-FOR-PROBE')
	public function testAnOfferedRecordStandsForTheCompileInAQuickBatteryOnly(): Void {
		TempDir.with(dir -> {
			final repo: String = committed(dir.file('repo'));
			final here: GateFacts = GateReuse.factsOf(repo, true, false);
			final file: String = dir.file(GateReuse.FILE);
			GateReuse.write(file, passingHere(here));
			final said: Array<String> = [];
			final quick: GateOffer = GateReuse.offer(new BatteryAsk(new Args(['--quick', '--reuse', file])), repo, said.push);
			Assert.isTrue(quick.rows.contains('jvm probe'), said.join('\n'));
			Assert.equals(here.tree, quick.gate?.tree);
			Assert.stringContains('jvm probe', said[0]);
			final whole: GateOffer = GateReuse.offer(new BatteryAsk(new Args(['--quick', '--jvm', '--reuse', file])), repo, said.push);
			Assert.isFalse(whole.rows.contains('jvm probe'), 'a battery that runs the whole probe');
			Assert.isTrue(whole.rows.contains('kit probes'));
			Assert.isNull(GateReuse.offer(new BatteryAsk(new Args(['--quick'])), repo, said.push).gate, 'nothing offered');
			Assert.equals(2, said.length, 'and nothing said');
		});
	}

	/** The impact suite of a gate on another machine stands for a land that runs no class the gate did not vouch for. */
	@:pin('control')
	@:killer('M-GATE-REUSE-IMPACT-UNVOUCHED')
	public function testAnImpactSuiteStandsForTheClassesItVouchedForAndNoOther(): Void {
		final impact: GateRecord = passing('t1');
		impact.impact = 2;
		impact.vouched = ['a.A', ShardPlan.CORPUS_CLASS];
		final land: GateFacts = facts('t1');
		land.only = ['a.A', ShardPlan.CORPUS_CLASS];
		Assert.same(['suite', 'corpus', 'jvm probe', 'kit probes', 'typer probes'], GateReuse.rows(impact, land));
		land.only = ['a.A', 'a.B'];
		Assert.isFalse(GateReuse.impactStands(impact, land), 'a class the gate did not vouch for');
		land.only = ['a.A', ShardPlan.CORPUS_CLASS];
		impact.sweep = null;
		Assert.isFalse(GateReuse.impactStands(impact, land), 'the corpus class without the snapshot the corpus row reads');
		impact.sweep = passing('t1').sweep;
		impact.allow = ['corpus'];
		Assert.isFalse(GateReuse.impactStands(impact, land), 'nor with a corpus row that passed by a waiver');
		impact.allow = [];
		impact.rows = ['suite'];
		Assert.isFalse(GateReuse.impactStands(impact, land), 'nor with one that did not pass');
		land.only = ['a.A'];
		Assert.isTrue(GateReuse.impactStands(impact, land));
		impact.vouched = null;
		Assert.isFalse(GateReuse.impactStands(impact, land), 'a record that names no class');
	}

	/** A battery takes an impact suite over only when it is asked to: a land of a slice gated on this machine is not. */
	@:pin('control')
	@:killer('M-GATE-REUSE-IMPACT-UNASKED')
	public function testAnImpactSuiteIsTakenOverOnlyWhenTheBatteryIsAskedTo(): Void {
		TempDir.with(dir -> {
			final repo: String = committed(dir.file('repo'));
			final record: GateRecord = passingHere(GateReuse.factsOf(repo, true, false));
			record.impact = 1;
			record.vouched = ['a.A'];
			final file: String = dir.file(GateReuse.FILE);
			GateReuse.write(file, record);
			final list: String = dir.file('only.txt');
			File.saveContent(list, 'a.A\n');
			final offer: Array<String> -> Array<String> = words ->
				GateReuse.offer(new BatteryAsk(new Args(['--quick', '--reuse', file].concat(words))), repo, line -> {}).rows;
			Assert.isTrue(offer(['--reuse-impact', list]).contains('suite'));
			Assert.isFalse(offer([]).contains('suite'));
		});
	}

	@:pin('control')
	@:killer('M-GATE-REUSE-RECORD-UNNAMED')
	public function testACheckLeavesTheBaseTheTipAndTheClassesItVouchedForInItsRecord(): Void {
		TempDir.with(dir -> {
			final repo: String = committed(dir.file('repo'));
			final base: String = cmd('git -C $repo rev-parse HEAD').text().trim();
			git(repo, ['commit', '-q', '--allow-empty', '-m', 'slice']);
			final logs: String = dir.file('logs');
			FileSystem.createDirectory(logs);
			final gate: GateTree = new GateTree({
				tree: repo,
				logs: logs,
				baseline: false,
				base: base,
				frozen: [],
				infra: [],
				arms: [],
				allow: [],
				allowArms: [],
				noArms: false,
				threads: null,
				run: 'r'
			});
			gate.summary.add('suite', Passed);
			SuiteReuse.ran(logs, ['a.A']);
			File.saveContent(gate.log(GateReuse.SWEEP), '{}');
			GateReuse.keep(gate, [GateReuse.IMPACT => 1], GateReuse.treeOf(repo));
			final left: Null<GateRecord> = GateReuse.read(gate.log(GateReuse.FILE));
			Assert.equals(base, left?.base);
			Assert.equals(cmd('git -C $repo rev-parse HEAD').text().trim(), left?.tip);
			Assert.same(['a.A'], left?.vouched);
			Assert.equals(true, left?.passed);
			Assert.equals(gate.log(GateReuse.SWEEP), left?.sweep);
		});
	}

	@:pin('control')
	@:killer('M-GATE-REUSE-NODE-UNNAMED')
	public function testARefusalOverTheNodeNamesBothVersions(): Void {
		final record: GateRecord = passing('t1');
		record.node = 'v22.24.0';
		final here: GateFacts = facts('t1');
		here.node = 'v22.16.0';
		Assert.stringContains('another node: v22.24.0, this machine has v22.16.0', GateReuse.refusal(record, here) ?? '');
		record.node = null;
		Assert.stringContains('another node: none recorded, this machine has v22.16.0', GateReuse.refusal(record, here) ?? '');
	}

	/** A land of a slice gated here reads the record by the same rule: main's journal commit keeps it, any other path drops it. */
	@:pin('control')
	@:killer('M-GATE-REUSE-TOLERATED-REFUSED')
	@:killer('M-GATE-REUSE-ANY-MOVE-TOLERATED')
	public function testAnOfferedRecordStandsOverAMainThatTookOnlyPathsNoTestReads(): Void {
		TempDir.with(dir -> {
			final repo: String = committed(dir.file('repo'));
			final record: GateRecord = passingHere(GateReuse.factsOf(repo, true, false));
			final file: String = dir.file(GateReuse.FILE);
			GateReuse.write(file, record);
			final said: Array<String> = [];
			final rowsAfter: String -> Array<String> = path -> {
				FileSystem.createDirectory(Path.directory('$repo/$path'));
				File.saveContent('$repo/$path', 'x\n');
				git(repo, ['add', '.']);
				git(repo, ['commit', '-q', '-m', 'main moved']);
				return GateReuse.offer(new BatteryAsk(new Args(['--quick', '--reuse', file])), repo, said.push).rows;
			};
			Assert.same(['suite', 'corpus', 'jvm probe', 'kit probes', 'typer probes'], rowsAfter('docs/decisions.md'));
			Assert.stringContains('the land differs from it only in paths no test reads', said[0]);
			Assert.same([], rowsAfter('src/A.txt'));
			Assert.stringContains('the gate judged', said[1]);
		});
	}

	/** The tree a gate judged on the slice's tip, then the tree a land of it onto `main` commits, `main` moved one commit or not. */
	private static function landed(moved: Bool): Array<String> {
		return TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			FileSystem.createDirectory(repo);
			git(repo, ['init', '-q', '-b', 'main']);
			File.saveContent('$repo/a.txt', 'a\n');
			git(repo, ['add', '.']);
			git(repo, ['commit', '-q', '-m', 'base']);
			git(repo, ['checkout', '-q', '-b', BRANCH]);
			File.saveContent('$repo/b.txt', 'b\n');
			git(repo, ['add', '.']);
			git(repo, ['commit', '-q', '-m', 'slice']);
			final gated: String = GateReuse.treeOf(repo);
			git(repo, ['checkout', '-q', 'main']);
			if (moved) {
				File.saveContent('$repo/c.txt', 'c\n');
				git(repo, ['add', '.']);
				git(repo, ['commit', '-q', '-m', 'main moved']);
			}
			git(repo, ['cherry-pick', BRANCH]);
			return [gated, GateReuse.treeOf(repo)];
		});
	}

	private static function passing(tree: String): GateRecord {
		return {
			tree: tree,
			base: 'b1',
			tip: 'c1',
			passed: true,
			toolchain: 'Haxe 4',
			node: 'v20.1.0',
			fork: '',
			allow: [],
			rows: ['suite', 'lists', 'corpus', 'fmt', 'lint', 'jvm', 'kits', 'typer probes'],
			tests: 5,
			assertions: 6,
			sweep: '/logs/${GateReuse.SWEEP}',
			impact: null,
			timings: null,
			vouched: null
		};
	}

	private static function facts(tree: String): GateFacts {
		return {
			tree: tree,
			toolchain: 'Haxe 4',
			node: 'v20.1.0',
			fork: '',
			quick: true,
			jvmFull: false
		};
	}

	private static function step(name: String, outcome: Outcome): Step {
		return {
			name: name,
			outcome: outcome,
			ms: 0,
			note: '',
			excerpt: []
		};
	}

	private static function git(repo: String, words: Array<String>): Void {
		cmd('git -c user.name=gate -c user.email=gate@example.com -c commit.gpgsign=false -C $repo $words').run().check();
	}

	/** A repository at `repo` whose `main` holds one empty commit. */
	private static function committed(repo: String): String {
		FileSystem.createDirectory(repo);
		git(repo, ['init', '-q', '-b', 'main']);
		git(repo, ['commit', '-q', '--allow-empty', '-m', 'base']);
		return repo;
	}

	/** A passed record of a gate that ran on the very tree and inputs `here`. */
	private static function passingHere(here: GateFacts): GateRecord {
		final record: GateRecord = passing(here.tree);
		record.toolchain = here.toolchain;
		record.node = here.node;
		record.fork = here.fork;
		return record;
	}

}
