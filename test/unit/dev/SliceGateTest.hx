package unit.dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JsonFormat;
import anyparse.grammar.json.JsonText;
import dev.BaseLint;
import dev.BaseSuite;
import dev.BaselineWriter;
import dev.BranchWatch;
import dev.FrozenSnapshot;
import dev.FrozenTree;
import dev.GateArms;
import dev.Probe;
import dev.SliceGate;
import devkit.Branches;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Lease.LeaseMode;
import devkit.LeaseHistory;
import devkit.Summary.Outcome;
import devkit.Summary.Step;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;
using Lambda;

/** What a `check()` over a scratch tree left: the rows each branch process was handed, and the leases asked of the pool. */
private typedef GateRan = {

	final branches: String;
	final leases: String;
	final status: Int;

	/** Each branch's log, by the first row it ran: what its process printed and why it was cut. */
	final rowLogs: Map<String, String>;

	/** The names the gate's logs directory holds afterwards, and the text of its `baseline.json` (empty when it has none). */
	final logsHad: Array<String>;

	final baselineText: String;

	/** The table the gate printed, for the message of a failed assertion. */
	final table: String;

}

/** What the corpus row of a scratch tree meets (`SliceGateTest.corpusWhy`). */
private typedef CorpusFacts = { var fork: Bool; var snapshot: Bool; }

/** `dev.SliceGate`: where a gate's and a branch's threads come from, and what its branches hold between them. */
@:nullSafety(Strict) final class SliceGateTest extends Test {

	/** A `wf-run` that answers its status with a budget of eight and runs any other command as it is. */
	private static inline final FAKE_WF_RUN: String = '#!/bin/sh\nif [ "$$1" = "--status" ]; then\n'
		+ 'echo "pool /p: budget 8, held 0, load 0.0 (external 0.0, threshold 2)"; exit 0\nfi\nexec "$$@"\n';

	/** A `wf-run` that logs every lease it is asked for in `leases.log` beside itself and runs the command after `--`. */
	private static inline final LOGGING_WF_RUN: String = '#!/bin/sh\nif [ "$$1" = "--status" ]; then\n'
		+ 'echo "pool /p: budget 8, held 0, load 0.0 (external 0.0, threshold 2)"; exit 0\nfi\n'
		+ 'echo "$$*" >> "$$(dirname "$$0")/leases.log"\nwhile [ "$$1" != "--" ]; do shift; done\nshift\nexec "$$@"\n';

	/** `BASE_REGISTRY` with a second arm, which a slice that adds it has to run the kill run for. */
	private static inline final GROWN_REGISTRY: String = '{"arms": [{"name": "M-SAME", "type": "a.Untouched", "method": "f", "force": "1"},'
		+ '{"name": "M-NEW", "type": "a.Other", "method": "f", "force": "1"}]}';

	/**
	 * A `bin/apq` that answers every graph call with an empty graph.
	 */
	private static inline final GRAPH_HXQ: String = 'echo \'{"nodes": [], "edges": []}\'\n';

	/**
	 * A `bin/apq` whose graph of two versions holds one changed member, and every other call an empty graph.
	 */
	private static inline final SEEDING_HXQ: String = 'case "$$*" in\n*"graph "*"--diff"*) echo \'{"nodes": [{"id": "m", "level": "member", "name": "a.Other.f", '
		+ '"label": "f", "external": false, "focus": false, "change": "changed"}], "edges": []}\';;\n'
		+ '*) echo \'{"nodes": [], "edges": []}\';;\nesac\n';

	/** The arms registry of the scratch tree below: one arm, on a type no slice touches. */
	private static final BASE_REGISTRY: String = '{"arms": [{"name": "M-SAME", "type": "a.Untouched", "method": "f", "force": "1"}]}';

	/** A registry whose one arm belongs to a package other than the document's (`a.json`). */
	private static final MISPLACED_REGISTRY: String = '{"arms": [{"name": "M-BAD", "type": "b.Other", "method": "f", "force": "1"}]}';

	/** The environment variable that names the corpus the suite's harness reads. */
	private static final FORK_VAR: String = 'ANYPARSE_HXFORMAT_FORK';

	/**
	 * A stand-in for the script the branches run: it logs the rows it was handed in `<logs>/branches.log` and leaves the
	 * report of a branch that passed every row.
	 */
	private static final FAKE_SELF: String = "const fs=require('fs');const a=process.argv.slice(2);const at=n=>a[a.indexOf(n)+1];"
		+ "const rows=at('--rows').split(','),logs=at('--logs');fs.appendFileSync(logs+'/branches.log',rows.join(',')+'\\n');"
		+ "fs.mkdirSync(logs+'/rows',{recursive:true});fs.writeFileSync(logs+'/rows/'+rows[0]+'.json',JSON.stringify({run:at('--run'),"
		+ "steps:rows.map(n=>({name:n,outcome:'passed',why:'',ms:0,note:'',excerpt:[]})),readings:[]}));";

	/** `FAKE_SELF` with its `corpus` row ending failed. */
	private static final FAILING_CORPUS_SELF: String = FAKE_SELF.replace("outcome:'passed'", "outcome:n==='corpus'?'failed':'passed'");

	/** `FAKE_SELF` with its `arms` row ending failed. */
	private static final FAILING_ARMS_SELF: String = FAKE_SELF.replace("outcome:'passed'", "outcome:n==='arms'?'failed':'passed'");

	/** A stand-in branch that starts its first row and then stops moving for good, as a wedged row does. */
	private static final STALLED_SELF: String = "const fs=require('fs');const a=process.argv.slice(2);const at=n=>a[a.indexOf(n)+1];"
		+ "const rows=at('--rows').split(','),logs=at('--logs');fs.mkdirSync(logs+'/rows',{recursive:true});"
		+ "fs.writeFileSync(logs+'/rows/'+rows[0]+'.json.progress',rows[0]);setInterval(()=>{},1000);";

	private static final FAILING_LISTS_SELF: String = FAKE_SELF.replace("outcome:'passed'", "outcome:n==='lists'?'failed':'passed'");
	private static final CACHE_VAR: String = 'ANYPARSE_BLAST_CACHE';

	/** The programs `standIns` made for the class. */
	private static var _standIns: Null<TempDir> = null;

	/** What `plainGate` ran for the class. */
	private static var _plain: Null<GateRan> = null;

	/** What `grownGate` ran for the class. */
	private static var _grown: Null<GateRan> = null;

	/** Where the scratch gates' lease history goes: no gate under test may write the real one. */
	private var _cache: Null<TempDir>;

	private var _cacheWas: Null<String>;

	/**
	 * A `--rows` branch runs inside the lease its gate took for it and never asks the pool itself, even inside a workflow
	 * whose pool it could reach: a branch queued for threads its gate already holds waits behind its own gate.
	 */
	@:pin('control')
	@:killer('M-GATE-BRANCH-OWN-LEASE')
	public function testABranchStaysUnpooledInsideAWorkflow(): Void {
		TempDir.with(dir -> {
			final root: String = dir.file('plugin');
			FileSystem.createDirectory(Path.join([root, 'scripts']));
			final wfRun: String = Path.join([root, 'scripts/wf-run']);
			sys.io.File.saveContent(wfRun, FAKE_WF_RUN);
			js.Syntax.code("require('fs').chmodSync({0}, 0o755)", wfRun);
			final saved: Map<String, String> = [ for (v in ['WF_PLUGIN_ROOT', 'WF_THREADS']) v => Sys.getEnv(v) ?? '' ];
			var branch: LeaseMode = Unpooled;
			var gate: LeaseMode = Unpooled;
			CliFixture.always(() -> for (v => value in saved) Sys.putEnv(v, value), () -> {
				Sys.putEnv('WF_PLUGIN_ROOT', root);
				Sys.putEnv('WF_THREADS', '');
				branch = SliceGate.leaseModeOf('suite,corpus,arms');
				gate = SliceGate.leaseModeOf(null);
			});
			Assert.isTrue(branch.match(Unpooled), 'the branch: $branch');
			Assert.isTrue(gate.match(Own(_, 8)), 'the gate: $gate');
		});
	}

	/**
	 * What every branch of a gate run but the heavy one holds is one thread for the short
	 * rows, the kits row's when the engine or a kit moved, one for the typer probes
	 * when the engine, a probe or the harness moved, three for the lint row when a
	 * `.hx` file moved, one for the jvm probe when it runs, and the base tree's lint plus one per infra tree when rule code
	 * moved (the base lint branch itself holds one).
	 */
	@:pin('control')
	@:killer('M-GATE-DEMAND-LISTS-NONE')
	@:killer('M-GATE-AUTO-LIGHT')
	public function testTheLightBranchesOfAGateHoldWhatItsRowsRun(): Void {
		for (touchedHx in [false, true]) for (jvmMoved in [false, true])
			for (kitsMoved in [false, true]) for (typerMoved in [false, true]) for (ruleInfra in [null, 0, 3]) {
				final facts: GateDemand = {
					recording: false,
					infra: 0,
					touchedHx: touchedHx,
					jvmMoved: jvmMoved,
					kitsMoved: kitsMoved,
					typerMoved: typerMoved,
					ruleInfra: ruleInfra
				};
				final expected: Int = 1 + (kitsMoved ? Probe.GATE_THREADS : 0) + (typerMoved ? 1 : 0) + (
					touchedHx ? SliceGate.LINT_THREADS : 0
				) + (jvmMoved ? 1 : 0) + (ruleInfra == null ? 0 : 1 + ruleInfra);
				Assert.equals(expected, Branches.light(SliceGate.GATE_BRANCHES, rows -> SliceGate.demandOf(facts, rows)), '$facts');
				Assert.isNull(SliceGate.demandOf(facts, [SliceGate.AUTO_ROW]), '$facts');
			}
		Assert.isNull(SliceGate.demandOf({
			recording: false,
			infra: 0,
			touchedHx: true,
			jvmMoved: true,
			kitsMoved: true,
			typerMoved: true,
			ruleInfra: 3
		}, ['suite']));
		Assert.isNull(
			SliceGate.demandOf({
				recording: false,
				infra: 0,
				touchedHx: false,
				jvmMoved: false,
				kitsMoved: false,
				typerMoved: false,
				ruleInfra: null
			}, ['base']),
			'the base branch is a heavy one beside the suite'
		);
	}

	/**
	 * The arms row is a phase of its own before the other branches, and takes a lease of one thread up to `ARMS_THREADS`
	 * that goes back to the pool as it ends: a gate that held its whole lease for the arms starved every other build.
	 * Under a held lease it takes what that lease has, up to the same bound; without a pool, nothing.
	 */
	@:pin('guard')
	public function testTheArmsRowIsAPhaseOnALeaseOfItsOwn(): Void {
		Assert.isFalse(SliceGate.GATE_BRANCHES.exists(rows -> rows.contains('arms')), 'no branch of the main fan-out runs the arms');
		Assert.same([['arms']], SliceGate.ARMS_BRANCHES);
		final command: Command = Command.of(['node', 'arms']);
		final tracks: Int = SliceGate.ARMS_THREADS + 13;
		final own: Array<String> = SliceGate.armsCommand(Own('/p/scripts/wf-run', 10), command, 'gate arms', tracks).argv;
		Assert.contains('1-${SliceGate.ARMS_THREADS}', own);
		Assert.isFalse(own.contains('10'), 'the pool budget is not what it asks for: $own');
		Assert.same(['node', 'arms'], SliceGate.armsCommand(Held(4), command, 'gate arms', tracks).argv);
		Assert.same(['node', 'arms'], SliceGate.armsCommand(Unpooled, command, 'gate arms', tracks).argv);
		Assert.equals(SliceGate.ARMS_THREADS, SliceGate.armsThreads(Held(SliceGate.ARMS_THREADS + 3), tracks));
		Assert.equals(SliceGate.ARMS_THREADS, SliceGate.armsThreads(Held(SliceGate.ARMS_THREADS), tracks));
		Assert.equals(1, SliceGate.armsThreads(Held(1), tracks));
		Assert.isNull(SliceGate.armsThreads(Own('/p/scripts/wf-run', 10), tracks));
		Assert.isNull(SliceGate.armsThreads(Unpooled, tracks));
	}

	/** A branch is the process that reads a waiver, so a waiver its gate did not hand over would never apply. */
	@:pin('control')
	@:killer('M-GATE-BRANCH-DROPS-WAIVER')
	public function testABranchIsHandedTheGatesArmWaivers(): Void {
		final args: Array<String> = SliceGate.branchArgs({
			tree: '/t',
			logs: '/l',
			baseline: false,
			frozen: [],
			infra: [],
			arms: [],
			allow: [],
			allowArms: ['M-A', 'M-B'],
			noArms: false,
			threads: null,
			run: 'r'
		}, ['arms'], null);
		Assert.same([
			'/t',
			'--logs',
			'/l',
			'--rows',
			'arms',
			'--run',
			'r',
			'--allow-arm=M-A',
			'--allow-arm=M-B'
		], args, 'a branch is handed nothing its gate was not asked for');
	}

	/**
	 * The fmt row is the project half and the cross-config half: a skipped cross half adds nothing, a failing one fails an otherwise
	 * green row, and a row failing both says both.
	 */
	@:pin('control')
	@:killer('M-GATE-FMT-CROSS-HALF-IGNORED')
	public function testTheFmtRowFailsOnEitherHalfAndNamesBoth(): Void {
		Assert.isTrue(SliceGate.fmtCombined(Passed, Skipped('no touched .hx')).match(Passed));
		Assert.isTrue(SliceGate.fmtCombined(Passed, Passed).match(Passed));
		Assert.isTrue(SliceGate.fmtCombined(Skipped('none'), Failed('xconfig +1')).match(Failed('xconfig +1')));
		Assert.isTrue(SliceGate.fmtCombined(Skipped('none'), Skipped('no touched .hx')).match(Skipped('none')));
		Assert.isTrue(SliceGate.fmtCombined(Passed, Failed('xconfig +1')).match(Failed('xconfig +1')));
		Assert.isTrue(SliceGate.fmtCombined(Failed('3 would be rewritten'), Passed).match(Failed('3 would be rewritten')));
		Assert.isTrue(SliceGate.fmtCombined(Failed('a'), Failed('b')).match(Failed('a; b')));
	}

	/**
	 * `check()` runs the arms phase: a slice that adds an arm gets the arms branch, on a lease of its own beside the leases of
	 * the other rows.
	 */
	@:pin('control')
	@:killer('M-GATE-CHECK-DROPS-ARMS-PHASE')
	public function testCheckRunsTheArmsPhase(): Void {
		final ran: GateRan = grownGate();
		Assert.isTrue(ran.branches.contains('arms'), 'branches: ${ran.branches}\n${ran.table}');
		Assert.isTrue(ran.leases.contains(' arms -- '), 'leases: ${ran.leases}');
	}

	/**
	 * An arms row that ended red leaves every row of the fan-out not run, naming the arms, and starts none of their branches:
	 * the gate is red whatever they say, and the cheap gates still run.
	 */
	@:pin('control')
	@:killer('M-GATE-RED-ARMS-STARTS-FAN-OUT')
	public function testARedArmsRowStartsNoOtherRow(): Void {
		final ran: GateRan = gateRun(GROWN_REGISTRY, [], GRAPH_HXQ, FAILING_ARMS_SELF);
		Assert.equals(1, ran.status, ran.table);
		Assert.equals('arms', ran.branches.trim(), 'only the arms branch ran: ${ran.branches}');
		Assert.isTrue(~/(^|\n)arms +FAILED/.match(ran.table), ran.table);
		for (row in ['suite', 'lists', 'corpus', 'fmt', 'lint', 'jvm', 'infra4', 'scrub'])
			Assert.isTrue(new EReg('(^|\\n)$row +not run +[0-9.]+s +not run: arms red', '').match(ran.table), '$row\n${ran.table}');
		Assert.isTrue(~/(^|\n)porcelain /.match(ran.table), 'the cheap gates still run: ${ran.table}');
	}

	/**
	 * A plan the gate settles itself (`--no-arms`, a mistyped `--arm`) keeps its own row beside a red fan-out, so a typo on a red
	 * gate is named instead of read as not run.
	 */
	@:pin('guard')
	public function testASettledArmsPlanKeepsItsRowBesideARedRow(): Void {
		final skipped: GateRan = gateRun(GROWN_REGISTRY, ['--no-arms'], GRAPH_HXQ, FAILING_CORPUS_SELF);
		Assert.equals(1, skipped.status, skipped.table);
		Assert.isTrue(~/(^|\n)arms +skipped +[0-9.]+s +--no-arms/.match(skipped.table), skipped.table);
		final typo: GateRan = gateRun(GROWN_REGISTRY, ['--arm', 'M-NOPE'], GRAPH_HXQ, FAILING_CORPUS_SELF);
		Assert.equals(1, typo.status, typo.table);
		Assert.isTrue(~/(^|\n)arms +FAILED/.match(typo.table), typo.table);
		Assert.stringContains('--arm M-NOPE names no arm', typo.table);
	}

	/** A selection that is empty settles the arms row in the gate's own process, so no lease is asked for it. */
	@:pin('control')
	@:killer('M-GATE-ARMS-LEASE-BEFORE-PLAN')
	public function testAnEmptyArmsSelectionTakesNoLease(): Void {
		final ran: GateRan = plainGate();
		Assert.isTrue(ran.branches.contains('suite'), 'the other rows still run: ${ran.branches}');
		Assert.isFalse(ran.branches.contains('arms'), 'branches: ${ran.branches}\n${ran.table}');
		Assert.isFalse(ran.leases.contains(' arms -- '), 'leases: ${ran.leases}');
	}

	/** `--allow artifacts` lets the whole row through, saying the file it would have failed on was allowed. */
	@:pin('control')
	@:killer('M-GATE-ALLOW-IGNORED')
	public function testAllowingTheArtifactsRowLetsAnOffendingFileThrough(): Void {
		TempDir.with(dir -> {
			final tree: String = scratchTree(dir, BASE_REGISTRY, GRAPH_HXQ);
			File.saveContent(Path.join([tree, 'bin/apq.js']), 'built');
			for (allowed in [false, true]) {
				final logs: String = dir.file(allowed ? 'logs-allowed' : 'logs-plain');
				FileSystem.createDirectory(Path.join([logs, 'rows']));
				final args: Array<String> = [tree, '--rows', 'artifacts', '--logs', logs, '--run', 'r'].concat(
					allowed ? ['--allow', 'artifacts'] : []
				);
				Assert.equals(0, SliceGate.main(args));
				final step: Null<Step> = Branches.reportOf(Path.join([logs, 'rows/artifacts.json']), 'r')?.steps[0];
				Assert.notNull(step);
				if (step == null) continue;
				Assert.isTrue(allowed == step.outcome.match(Passed), '$allowed: ${step.outcome}');
				if (allowed) Assert.isTrue(step.note.contains('allowed: 1 artifact(s)'), step.note);
			}
		});
	}

	/** A settled plan that failed (a mistyped `--arm`) fails the gate and starts no arms branch. */
	@:pin('control')
	@:killer('M-GATE-SETTLED-ARMS-ROW-DROPPED')
	public function testASettledArmsFailureFailsTheGateWithoutABranch(): Void {
		final ran: GateRan = gateRun(BASE_REGISTRY, ['--arm', 'M-NOPE']);
		Assert.equals(1, ran.status);
		Assert.isFalse(ran.branches.contains('arms'), 'branches: ${ran.branches}\n${ran.table}');
		Assert.isFalse(ran.leases.contains(' arms -- '), 'leases: ${ran.leases}');
	}

	/** A registry that does not read (a misplaced arm) fails the gate at once, the row naming the document and the arm. */
	@:pin('control')
	@:killer('M-GATE-REGISTRY-REFUSAL-DROPPED')
	public function testAnUnreadableArmRegistryFailsTheGateBeforeAnyBranch(): Void {
		final ran: GateRan = gateRun(MISPLACED_REGISTRY);
		Assert.equals(1, ran.status, ran.table);
		Assert.equals('', ran.branches, ran.table);
		Assert.stringContains('a.json: arm M-BAD', ran.table);
		Assert.isTrue(~/(^|\n)arms +FAILED/.match(ran.table), ran.table);
		Assert.isFalse(~/(^|\n)build /.match(ran.table), 'the refusal comes before the build: ${ran.table}');
	}

	/** `--allow arms` does not waive a registry that does not read: the gate ran no other row, so it cannot pass. */
	@:pin('control')
	@:killer('M-GATE-REGISTRY-REFUSAL-WAIVABLE')
	public function testAnUnreadableArmRegistryIsNotWaivedByAllowArms(): Void {
		final ran: GateRan = gateRun(MISPLACED_REGISTRY, ['--allow', 'arms']);
		Assert.equals(1, ran.status, ran.table);
		Assert.stringContains('a.json: arm M-BAD', ran.table);
	}

	/** A document that does not parse is named in the row. */
	@:pin('guard')
	public function testABrokenArmDocumentIsNamedInTheRefusal(): Void {
		final ran: GateRan = gateRun('{"arms": [{"name": }]}');
		Assert.equals(1, ran.status, ran.table);
		Assert.stringContains('a.json: ', ran.table);
	}

	/** `--no-arms` leaves the registry unread: the other rows still run. */
	@:pin('control')
	@:killer('M-GATE-REGISTRY-REFUSAL-READS-NOARMS')
	public function testNoArmsLeavesAnUnreadableRegistryUnread(): Void {
		final ran: GateRan = gateRun(MISPLACED_REGISTRY, ['--no-arms']);
		Assert.isTrue(ran.branches.contains('suite'), ran.table);
	}

	/** A plan that cannot be made (the graph call fails) is left to the branch, which reports the row; the gate does not throw. */
	@:pin('control')
	@:killer('M-GATE-ARMS-PLAN-THROWS-IN-GATE')
	public function testAPlanThatThrowsIsLeftToTheBranch(): Void {
		final ran: GateRan = gateRun(GROWN_REGISTRY, [], 'exit 1\n');
		Assert.isTrue(ran.branches.contains('arms'), 'branches: ${ran.branches}\n${ran.table}');
	}

	/**
	 * Every branch is watched for silence: one that starts a row and then stops moving is cut at its row's limit, and the gate
	 * names the row it stood in. The limit is the longest of the rows the branch runs, and a row left unnamed has the default.
	 */
	@:pin('guard')
	public function testABranchThatStopsMovingIsCutAndNamesItsRow(): Void {
		// silence is the subject, so each of the two gates waits its window out in real time
		final armsOnly: GateRan = gateRun(GROWN_REGISTRY, [], GRAPH_HXQ, STALLED_SELF, 1000);
		final all: GateRan = gateRun(BASE_REGISTRY, [], GRAPH_HXQ, STALLED_SELF, 1000);
		for (first in ['suite', 'lists', 'lint', 'jvm', 'infra4', 'kits', 'arms']) {
			final log: String = (first == 'arms' ? armsOnly : all).rowLogs[first] ?? '';
			Assert.stringContains('made no progress for 1 s', log, first);
			Assert.stringContains('last started: $first', log, first);
		}
		final minute: Int = 60 * 1000;
		Assert.equals(60 * minute, BranchWatch.idleOf(['suite', 'corpus']));
		Assert.equals(45 * minute, BranchWatch.idleOf(['corpus']));
		Assert.equals(10 * minute, BranchWatch.idleOf(['lists', 'fmt', 'scrub', 'artifacts']));
		Assert.equals(45 * minute, BranchWatch.idleOf(['arms']));
		Assert.equals(120 * minute, BranchWatch.idleOf(['infra4']));
		Assert.equals(5 * minute, BranchWatch.idleOf(['lists']));
		Assert.equals(20 * minute, BranchWatch.idleOf(['no-such-row']));
	}

	/**
	 * The real branch names each row in its progress file as the row starts and leaves its report after every row: while the
	 * second row runs, the first row's result is already on disk and the progress file names the second, so a branch cut in
	 * the second row loses nothing of the first.
	 */
	@:pin('guard')
	public function testARealBranchMovesItsProgressFileAndReportsAfterEveryRow(): Void {
		TempDir.with(dir -> {
			final tree: String = scratchTree(dir, BASE_REGISTRY, GRAPH_HXQ);
			final logs: String = dir.file('logs');
			FileSystem.createDirectory(Path.join([logs, 'rows']));
			final report: String = Path.join([logs, 'rows/artifacts.json']);
			final progress: String = '$report.progress';
			final marker: String = dir.file('marker');
			final probe: Array<String> = [
				"const fs = require('fs');",
				'fs.writeFileSync(${JsonText.quote(marker)}, fs.existsSync(${JsonText.quote(report)}) + "|"',
				'	+ fs.readFileSync(${JsonText.quote(progress)}, "utf8"));'
			];
			File.saveContent(Path.join([tree, 'bin/apq.js']), 'built');
			File.saveContent(Path.join([tree, 'bin/test.js']), probe.join('\n'));
			Assert.equals(0, SliceGate.main([tree, '--rows', 'artifacts,lists', '--logs', logs, '--run', 'r']));
			Assert.equals('true|lists', File.getContent(marker), 'while the second row ran');
			Assert.equals('lists', File.getContent(progress));
			final left: Null<BranchReport> = Branches.reportOf(report, 'r');
			Assert.same(['artifacts', 'lists'], left == null ? [] : left.steps.map(step -> step.name));
		});
	}

	/**
	 * A `--baseline` run in which a row failed records nothing and retires the baseline an earlier run left, with the base
	 * suite reading kept beside it: the gate then has none to compare with, instead of the older one.
	 */
	@:pin('control')
	@:killer('M-GATE-BASELINE-RECORDED-AFTER-FAILURE')
	@:killer('M-GATE-BASELINE-NOT-RETIRED')
	public function testABaselineThatFailedARowIsNotRecordedAndRetiresTheOlderOne(): Void {
		final ran: GateRan = gateRun(BASE_REGISTRY, ['--baseline'], GRAPH_HXQ, FAILING_LISTS_SELF);
		Assert.equals(1, ran.status);
		Assert.isFalse(ran.logsHad.contains('baseline.json'), 'logs: ${ran.logsHad}');
		Assert.isFalse(ran.logsHad.contains('sweep-base.json'), 'logs: ${ran.logsHad}');
		Assert.isFalse(ran.logsHad.contains(BaseSuite.FILE), 'logs: ${ran.logsHad}');
	}

	/**
	 * A `--baseline` run in which every row passed records its readings, and runs neither the suite, nor the corpus, nor a lint
	 * of the base tree: a gate reads those from the base when it needs them.
	 */
	@:pin('control')
	@:killer('M-GATE-BASELINE-LINTS-BASE')
	public function testABaselineThatPassedEveryRowIsRecorded(): Void {
		final ran: GateRan = gateRun(BASE_REGISTRY, ['--baseline']);
		Assert.equals(0, ran.status);
		Assert.stringContains('"lists"', ran.baselineText);
		Assert.isFalse(ran.baselineText.contains('"tests"'), ran.baselineText);
		Assert.isFalse(ran.baselineText.contains('"sweep"'), ran.baselineText);
		Assert.isFalse(ran.baselineText.contains('"lint"'), ran.baselineText);
		Assert.isFalse(ran.branches.contains('suite'), ran.branches);
		Assert.isFalse(ran.branches.contains('corpus'), ran.branches);
		Assert.isFalse(ran.branches.split('\n').contains('lint'), ran.branches);
	}

	/**
	 * The corpus row will not compare a snapshot the suite did not write: a fork that names no directory (the harness skips it
	 * quietly) and a tree with no snapshot are refused with their cause, and a base suite that cannot be read is named, not
	 * compared with.
	 */
	@:pin('control')
	@:killer('M-GATE-CORPUS-FORK-NOT-CHECKED')
	@:killer('M-GATE-CORPUS-SNAPSHOT-NOT-CHECKED')
	@:killer('M-GATE-CORPUS-BASE-UNREAD')
	public function testTheCorpusRowRefusesASnapshotTheSuiteDidNotWrite(): Void {
		Assert.stringContains('no directory', corpusWhy({ fork: false, snapshot: true }));
		Assert.stringContains('the suite left no corpus snapshot', corpusWhy({ fork: true, snapshot: false }));
		Assert.stringContains('no corpus snapshot of the base', corpusWhy({ fork: true, snapshot: true }));
	}

	/** The suite row removes the snapshot an earlier run left, so the corpus row can only read the one the suite wrote. */
	@:pin('control')
	@:killer('M-GATE-STALE-SNAPSHOT-KEPT')
	public function testTheSuiteRowRemovesTheSnapshotAnEarlierRunLeft(): Void {
		TempDir.with(dir -> {
			final tree: String = scratchTree(dir, BASE_REGISTRY, GRAPH_HXQ);
			FileSystem.createDirectory('$tree-logs/rows');
			final stale: String = Path.join([tree, 'bin/.last-sweep.json']);
			File.saveContent(stale, '{}');
			Assert.equals(0, SliceGate.main([tree, '--rows', 'suite', '--logs', '$tree-logs', '--run', 'r']));
			Assert.isFalse(FileSystem.exists(stale));
			Assert.equals('{}', File.getContent(Path.join([tree, 'bin/.prev-sweep.json'])), 'it is rotated, as the corpus class would');
		});
	}

	/**
	 * The arms lease asks for no more threads than the kill run has tracks, since a run holds no more slots than that: one track
	 * asks for exactly one thread and so waits no whole-share window, a few tracks ask for a range up to their count, and a
	 * selection past the top asks for the top. A held lease is bounded by the same ask.
	 */
	@:pin('control')
	@:killer('M-GATE-ARMS-ASK-UNBOUNDED')
	public function testTheArmsLeaseAsksNoMoreThreadsThanTheKillRunHasTracks(): Void {
		final command: Command = Command.of(['node', 'arms']);
		final own: LeaseMode = Own('/p/scripts/wf-run', 10);
		final one: Array<String> = SliceGate.armsCommand(own, command, 'gate arms', 1).argv;
		Assert.equals('1', one[one.indexOf('--threads') + 1], 'one track asks for one thread: $one');
		Assert.isFalse(one.exists(arg -> arg.startsWith('--wait-full')), 'a fixed ask waits for no whole share: $one');
		final three: Array<String> = SliceGate.armsCommand(own, command, 'gate arms', 3).argv;
		Assert.equals('1-3', three[three.indexOf('--threads') + 1]);
		Assert.isTrue(three.exists(arg -> arg.startsWith('--wait-full')), 'a range waits for its whole share first: $three');
		final many: Array<String> = SliceGate.armsCommand(own, command, 'gate arms', 19).argv;
		Assert.equals('1-${SliceGate.ARMS_THREADS}', many[many.indexOf('--threads') + 1]);
		Assert.equals(1, SliceGate.armsThreads(Held(4), 1));
		Assert.equals(3, SliceGate.armsThreads(Held(4), 3));
		Assert.equals(2, SliceGate.armsThreads(Held(2), 3));
		Assert.equals(1, SliceGate.armsThreads(Held(4), 0), 'no track still asks for the one thread the branch runs on');
	}

	/**
	 * The arms lease is asked for the kill run the plan selected, not for the top of the range: a selection of one arm asks for
	 * exactly one thread and waits for no whole share.
	 */
	@:pin('control')
	@:killer('M-GATE-ARMS-ASK-IGNORES-PLAN')
	public function testTheArmsLeaseIsAskedForTheTracksThePlanSelected(): Void {
		final ran: GateRan = grownGate();
		final asked: Array<String> = ran.leases.split('\n').filter(line -> line.contains(' arms -- '));
		Assert.equals(1, asked.length, 'leases: ${ran.leases}');
		final line: String = asked.join('\n');
		Assert.isTrue(line.contains('--threads 1 '), line);
		Assert.isFalse(line.contains('--wait-full'), line);
	}

	/**
	 * A whole-suite gate whose base suite is unread starts the base branch with the others, at the gate's start and on a lease of
	 * its own, not as a step of the suite branch behind its suite; the branch is no line of the gate's table.
	 */
	@:pin('guard')
	public function testAWholeGateStartsTheBaseBranchBesideItsSuite(): Void {
		final ran: GateRan = gateRun(BASE_REGISTRY, [], GRAPH_HXQ, null, null, 'haxelib.json');
		Assert.equals(0, ran.status, ran.table);
		Assert.isTrue(ran.branches.split('\n').contains('base'), 'branches: ${ran.branches}');
		Assert.isTrue(ran.branches.split('\n').contains('suite,corpus'), 'branches: ${ran.branches}');
		Assert.isTrue(ran.leases.contains(' base -- '), 'leases: ${ran.leases}');
		Assert.isFalse(~/(^|\n)base /.match(ran.table), ran.table);
		final impact: GateRan = plainGate();
		Assert.isFalse(impact.branches.split('\n').contains('base'), 'an impact gate reads no base suite: ${impact.branches}');
	}

	/**
	 * A gate that moved rule code, over a baseline naming an infra tree, starts the base lint branch with the others, at the
	 * gate's start, so its infra4 row waits for the base engine's report instead of linting the base behind its own lints; the
	 * branch is no line of the gate's table, and a gate that moved no rule code starts none.
	 */
	@:pin('control')
	@:killer('M-GATE-BASE-LINT-NOT-STARTED')
	public function testARuleCodeGateStartsTheBaseLintBranchBesideItsRows(): Void {
		final ran: GateRan = gateRun(BASE_REGISTRY, [], GRAPH_HXQ, null, null, 'src/anyparse/check/Rule.hx', true);
		Assert.equals(0, ran.status, ran.table);
		Assert.isTrue(ran.branches.split('\n').contains(BaseLint.ROW), 'branches: ${ran.branches}');
		Assert.isTrue(ran.branches.split('\n').contains('infra4'), 'branches: ${ran.branches}');
		Assert.isFalse(ran.table.contains(BaseLint.ROW), ran.table);
		final plain: GateRan = gateRun(BASE_REGISTRY, [], GRAPH_HXQ, null, null, 'notes.txt', true);
		Assert.isFalse(plain.branches.split('\n').contains(BaseLint.ROW), 'no rule code moved: ${plain.branches}');
	}

	/**
	 * Two scratch trees made at once share no commit: the baseline cache is keyed by the base, and one SHA would be one entry. The
	 * base trees are compared, which differ whatever the clock says.
	 */
	@:pin('control')
	@:killer('M-SLICE-GATE-TREE-SHARES-BASE')
	public function testTwoTreesMadeInOneSecondShareNoCommit(): Void {
		TempDir.with(first -> TempDir.with(second -> {
			final bases: Array<String> = [ for (dir in [first, second]) {
				final tree: String = scratchTree(dir, BASE_REGISTRY, GRAPH_HXQ);
				cmd('git rev-parse HEAD~1^{tree}').at(tree).check().out.trim();
			} ];
			Assert.notEquals(bases[0], bases[1], 'the base trees are one');
		}));
	}

	/**
	 * The typer probes row holds one thread when the engine, a probe or the harness
	 * moved and none otherwise, and the gate runs it in a branch of its own.
	 */
	@:pin('control')
	@:killer('M-GATE-DEMAND-TYPER-NONE')
	public function testTheTyperProbesRowHoldsAThreadOnlyWhenItRuns(): Void {
		final facts: Bool -> GateDemand = moved -> {
			recording: false,
			infra: 0,
			touchedHx: false,
			jvmMoved: false,
			kitsMoved: false,
			typerMoved: moved,
			ruleInfra: null
		};
		Assert.equals(1, SliceGate.demandOf(facts(true), ['typer probes']));
		Assert.equals(0, SliceGate.demandOf(facts(false), ['typer probes']));
		Assert.equals(
			Branches.light(SliceGate.GATE_BRANCHES, rows -> SliceGate.demandOf(facts(false), rows)) + 1,
			Branches.light(SliceGate.GATE_BRANCHES, rows -> SliceGate.demandOf(facts(true), rows))
		);
	}

	/** An arms row that ended green is followed by every row of the fan-out, and it stands first in the table. */
	@:pin('control')
	@:killer('M-GATE-ARMS-PHASE-ALWAYS-RED')
	@:killer('M-GATE-AUTO-OUTSIDE-FANOUT')
	public function testAGreenArmsRowIsFollowedByEveryOtherRow(): Void {
		final ran: GateRan = grownGate();
		Assert.equals(0, ran.status, ran.table);
		Assert.isTrue(ran.branches.contains('suite'), 'branches: ${ran.branches}');
		Assert.contains('mutation-auto', ran.branches.split('\n'), 'generated mutants run in their own branch');
		Assert.isTrue(ran.branches.startsWith('arms'), 'the arms branch ran first: ${ran.branches}');
		Assert.isTrue(ran.table.indexOf('\narms ') < ran.table.indexOf('\nsuite '), ran.table);
		Assert.isFalse(ran.table.contains('not run: arms red'), ran.table);
	}

	/** An arms branch inside a held gate lease receives only the share needed for its selected tracks. */
	@:pin('control')
	@:killer('M-GATE-BRANCH-DROPS-THREADS')
	public function testTheArmsBranchReceivesItsShareOfAHeldLease(): Void {
		final script: String = '${FAKE_SELF}console.log(a.find(arg => arg.startsWith("--threads=")));';
		final ran: GateRan = gateRun(GROWN_REGISTRY, null, GRAPH_HXQ, script, null, 'notes.txt', false, null, 1, 8);
		Assert.equals(0, ran.status, ran.table);
		Assert.equals('--threads=1', (ran.rowLogs['arms'] ?? '').trim());
	}

	public function setup(): Void {
		_cacheWas = Sys.getEnv(CACHE_VAR);
		final cache: TempDir = TempDir.create();
		_cache = cache;
		Sys.putEnv(CACHE_VAR, cache.path);
	}

	public function teardown(): Void {
		final was: Null<String> = _cacheWas;
		if (was == null)
			js.Syntax.code('delete process.env[{0}]', CACHE_VAR);
		else
			Sys.putEnv(CACHE_VAR, was);
		_cache?.dispose();
	}

	/**
	 * A `--rows` branch the pool leased threads (no `--threads` of its caller) leaves its time in the lease history, under the
	 * key its gate's lease label makes of its rows and on the threads the pool granted; a branch handed `--threads` by a gate
	 * that holds its own lease leaves nothing.
	 */
	@:pin('control')
	@:killer('M-GATE-RECORD-DROPPED')
	@:killer('M-GATE-RECORD-HELD')
	public function testAPooledHeavyBranchRecordsItsTimeAndAHeldOneDoesNot(): Void {
		TempDir.with(dir -> {
			final tree: String = scratchTree(dir, BASE_REGISTRY, GRAPH_HXQ);
			FileSystem.createDirectory('$tree-logs/rows');
			final history: String = Path.join([_cache?.path ?? '', LeaseHistory.FILE]);
			final saved: String = Sys.getEnv('WF_THREADS') ?? '';
			CliFixture.always(() -> Sys.putEnv('WF_THREADS', saved), () -> {
				Sys.putEnv('WF_THREADS', '3');
				Assert.equals(0, SliceGate.main([tree, '--rows', 'suite', '--logs', '$tree-logs', '--run', 'r', '--threads', '2']));
				Assert.isFalse(FileSystem.exists(history), 'a branch given its threads by a held lease');
				Assert.equals(0, SliceGate.main([tree, '--rows', 'suite', '--logs', '$tree-logs', '--run', 'r']));
			});
			final key: String = Branches.timingKey('slice-gate ${Path.withoutDirectory(tree)}', ['suite']);
			final lines: Array<String> = File.getContent(history).split('\n').filter(line -> line != '');
			Assert.equals(1, lines.length);
			Assert.isTrue(lines[0].startsWith('$key\t3\t'), lines[0]);
		});
	}

	/** A branch runs under time(1) inside its lease prefix, so the cpu it reports is the held window's; only macOS meters. */
	@:pin('control')
	@:killer('M-GATE-BRANCH-UNMETERED')
	public function testABranchRunsUnderTimeInsideItsLease(): Void {
		final ran: GateRan = plainGate();
		final line: String = ran.leases.split('\n').find(lease -> lease.contains(' suite,corpus -- ')) ?? '';
		final timed: Int = line.indexOf(' sh /usr/bin/time -l -o ');
		if (Sys.systemName() == 'Mac') {
			Assert.isTrue(line.indexOf(' -- sh -c ') < timed && timed < line.indexOf(' node '), 'leases: ${ran.leases}');
			Assert.isTrue(line.contains('rows/suite.json.time node '), line);
		} else {
			Assert.equals(-1, timed, line);
		}
	}

	/** Every row of a branch carries the threads the branch held: its lease's, or the share its caller handed it. */
	@:pin('control')
	@:killer('M-GATE-ROW-THREADS-FIRST')
	public function testEveryRowOfABranchCarriesTheThreadsItHeld(): Void {
		TempDir.with(dir -> {
			final tree: String = scratchTree(dir, BASE_REGISTRY, GRAPH_HXQ);
			final logs: String = dir.file('logs');
			FileSystem.createDirectory(Path.join([logs, 'rows']));
			File.saveContent(Path.join([tree, 'bin/apq.js']), 'built');
			File.saveContent(Path.join([tree, 'bin/test.js']), '');
			function threadsOf(): String
				return (Branches.reportOf(Path.join([logs, 'rows/artifacts.json']), 'r')?.steps ?? []).map(step -> '${step.threads}')
					.join(',');
			final saved: String = Sys.getEnv('WF_THREADS') ?? '';
			CliFixture.always(() -> Sys.putEnv('WF_THREADS', saved), () -> {
				Sys.putEnv('WF_THREADS', '3');
				final branch: Array<String> = [tree, '--rows', 'artifacts,lists', '--logs', logs, '--run', 'r'];
				Assert.equals(0, SliceGate.main(branch));
				Assert.equals('3,3', threadsOf(), 'the lease the branch ran under');
				Assert.equals(0, SliceGate.main(branch.concat(['--threads', '2'])));
				Assert.equals('2,2', threadsOf(), 'the share its caller handed it');
			});
		});
	}

	/**
	 * Every command of the arms plan the gate runs before any row (the changed report, the pin listing, both graph calls, the macro
	 * listing of the arms phase) takes a one-thread lease of its own, ahead of the run's others and labelled as the plan's.
	 */
	@:pin('control')
	@:killer('M-GATE-PLAN-REPORT-UNLEASED')
	@:killer('M-GATE-PLAN-PINS-UNLEASED')
	@:killer('M-GATE-PLAN-GRAPH-UNLEASED')
	@:killer('M-GATE-PLAN-META-UNLEASED')
	public function testEveryCommandOfTheArmsPlanTakesAOneThreadLease(): Void {
		final ran: GateRan = gateRun(GROWN_REGISTRY, [], SEEDING_HXQ, null, null, 'src/a/Other.hx');
		final planned: Array<String> = ran.leases.split('\n').filter(line -> line.contains(' arms plan -- '));
		for (command in [
			'changed',
			'test.js --list-pins',
			'graph --lang-default haxe --diff',
			'--focus a.Other.f',
			'meta --lang-default haxe @:build'
		]) Assert.equals(1, planned.count(line -> line.contains(command)), '$command in: ${ran.leases}');
		Assert.isTrue(planned.foreach(line -> line.contains('--threads 1 ') && line.contains('--priority=')), planned.join('\n'));
	}

	/**
	 * The frozen row guards the slice, not the downstream tree's owner: an edit of the live downstream tree after the baseline
	 * is not a write by the slice, so the row stays green.
	 */
	@:pin('control')
	@:killer('M-FROZEN-SNAPSHOT-IS-LIVE')
	public function testAnEditOfTheLiveDownstreamTreeAfterTheBaselineDoesNotFailTheFrozenRow(): Void {
		TempDir.with(dir -> {
			final live: String = LiveGitTree.make(dir);
			final recorded: Array<FrozenTree> = [FrozenSnapshot.record(dir.file('snapshots'), live)];
			File.saveContent(Path.join([live, 'a.hx']), 'class A { var edited: Int; }\n');

			final row: String = frozenRow(gateRun(BASE_REGISTRY, [], GRAPH_HXQ, null, null, 'notes.txt', false, recorded));
			Assert.isFalse(row.contains('FAILED'), row);
			Assert.isTrue(row.contains('passed'), row);
		});
	}

	/** A write by the slice into the snapshot the baseline recorded fails the frozen row, naming the snapshot. */
	@:pin('control')
	@:killer('M-FROZEN-SNAPSHOT-DIGEST-BLIND')
	public function testAWriteIntoTheRecordedSnapshotFailsTheFrozenRow(): Void {
		TempDir.with(dir -> {
			final recorded: Array<FrozenTree> = [FrozenSnapshot.record(dir.file('snapshots'), LiveGitTree.make(dir))];
			File.saveContent(Path.join([recorded[0].dir, 'a.hx']), 'class A { var written: Int; }\n');

			final row: String = frozenRow(gateRun(BASE_REGISTRY, [], GRAPH_HXQ, null, null, 'notes.txt', false, recorded));
			Assert.isTrue(row.contains('FAILED') && row.contains('frozen snapshot ${recorded[0].dir} changed'), row);
		});
	}

	/**
	 * A `--baseline` run that reuses a kept baseline still names the snapshot directory of each `--frozen` tree in a `frozen` row:
	 * that directory is what a slice reads as its downstream tree.
	 */
	@:pin('control')
	@:killer('M-GATE-REUSED-BASELINE-HIDES-FROZEN')
	public function testAReusedBaselineNamesTheFrozenSnapshotDirectory(): Void {
		TempDir.with(dir -> {
			final snapshots: String = dir.file('snapshots');
			final was: Null<String> = Sys.getEnv(FrozenSnapshot.CACHE_VAR);
			CliFixture.always(() -> {
				if (was == null)
					js.Syntax.code('delete process.env[{0}]', FrozenSnapshot.CACHE_VAR);
				else
					Sys.putEnv(FrozenSnapshot.CACHE_VAR, was);
			}, () -> {
				Sys.putEnv(FrozenSnapshot.CACHE_VAR, snapshots);
				final ran: GateRan = gateRun(
					BASE_REGISTRY, ['--baseline', '--frozen', LiveGitTree.make(dir)], GRAPH_HXQ, null, null, 'notes.txt', false, null, 2
				);
				Assert.equals(0, ran.status, ran.table);
				Assert.stringContains('reused the baseline', ran.table);
				Assert.stringContains(snapshots, frozenRow(ran));
			});
		});
	}

	/**
	 * A recorded snapshot left with fewer files than its commit holds (a
	 * deleter outside the slice, such as an OS temp purge) fails the frozen
	 * row as incomplete, not as a write by the slice.
	 */
	@:pin('control')
	@:killer('M-FROZEN-ROW-INCOMPLETE-READ-AS-CHANGED')
	public function testASnapshotThatLostItsFilesFailsTheFrozenRowAsIncomplete(): Void {
		TempDir.with(dir -> {
			final recorded: Array<FrozenTree> = [FrozenSnapshot.record(dir.file('snapshots'), LiveGitTree.make(dir))];
			FileSystem.deleteFile(Path.join([recorded[0].dir, 'a.hx']));

			final row: String = frozenRow(gateRun(BASE_REGISTRY, [], GRAPH_HXQ, null, null, 'notes.txt', false, recorded));
			Assert.isTrue(
				row.contains('FAILED') && row.contains('frozen snapshot ${recorded[0].dir} is incomplete: 0 of 1 files left'), row
			);
		});
	}

	/** The generated run keeps its range verdict and diagnostics, including when a hand-arm waiver is present. */
	@:pin('control')
	@:killer('M-GATE-AUTO-ALLOW-EXIT')
	@:killer('M-GATE-AUTO-ALLOW-ROW')
	@:killer('M-GATE-AUTO-OMIT-NOTE')
	@:killer('M-GATE-AUTO-RESET-UNPOOLED')
	@:killer('M-GATE-AUTO-OMIT-RESUMED', 'M-GATE-AUTO-OMIT-STORE', 'M-GATE-AUTO-OMIT-VERDICT-PROGRESS')
	@:killer('M-GATE-AUTO-STARTUP-IS-PROGRESS', 'M-GATE-AUTO-RECHECKS-IN-THE-GATE')
	public function testTheAutoRowUsesTheBranchShareAndBlocksOnTheGeneratedVerdict(): Void {
		TempDir.with(dir -> {
			final tree: String = scratchTree(dir, BASE_REGISTRY, GRAPH_HXQ);
			final logs: String = '$tree-logs';
			final script: String = Path.join([tree, 'bin/dev.js']);
			final report: String = Path.join([logs, 'rows/mutation-auto.json']);
			final log: String = Path.join([logs, 'mutation-auto.log']);
			final base: String = cmd('git rev-parse HEAD^').at(tree).check().out.trim();
			FileSystem.createDirectory(Path.directory(report));
			final branch: Array<String> = [tree, '--logs', logs, '--run', 'r', '--rows', 'mutation-auto'];
			final argv: Array<String> = branch.concat([
				'--threads',
				'2',
				'--no-arms',
				'--allow',
				'mutation-auto',
				'--allow-arm',
				'M-OWN'
			]);
			for (status in [1, 0, 2]) {
				final verdict: String = status == 0 ? 'ACCEPTED' : 'SURVIVED';
				final resumed: Int = status == 0 ? 2 : 1;
				File.saveContent(
					script,
					"console.log(process.argv.slice(2).join(' ') + ' held=' + process.env.WF_THREADS);\n"
					+ 'console.log(\'member a.Other.f: 2 mutant(s)\');\nconsole.log("  $verdict negate line 3  a.Other#f@Lt:0");\n'
					+ 'console.log(\'  HUNG boundary line 4  a.Other#f@Lt:1\');\n'
					+ 'const summary = { total: "total: 2 mutant(s)", wall: "wall 3s (runs 3s), thread-seconds 6", equivalent: '
					+ '"equivalent, dropped unrun: negate 0/1" };\nrequire("fs").writeFileSync(process.env.APQ_MUTATION_RESUME_RESULT, '
					+ 'JSON.stringify({ resumed: $resumed, summary: summary }));\nconsole.log(\'total: 99 mutant(s), wall 9s\');\n'
					+ 'console.log(\'resumed: 99 verdict(s)\');\nconsole.log("store=" + process.env.APQ_MUTATION_VERDICT_STORE);\n'
					+ 'console.log("progress=" + process.env.APQ_AUTO_VERDICT_PROGRESS);\nprocess.exit($status);\n'
				);
				Assert.equals(0, SliceGate.main(argv), 'the branch returns its row in the report');
				final step: Null<Step> = Branches.reportOf(report, 'r')?.steps[0];
				final outcome: Outcome = step?.outcome ?? NotRun('missing branch verdict');
				Assert.isTrue(status == 0 ? outcome.match(Passed) : outcome.match(Failed(_)), '$outcome on exit $status');
				Assert.same([
					'total: 2 mutant(s)',
					'wall 3s (runs 3s), thread-seconds 6',
					'equivalent, dropped unrun: negate 0/1',
					'resumed: $resumed verdict(s)'
				], step?.excerpt);
				Assert.equals('total: 2 mutant(s) — wall 3s (runs 3s), thread-seconds 6 — resumed: $resumed verdict(s)', step?.note);
				final transcript: String = File.getContent(log);
				final kept: String = '--record ${FileSystem.fullPath(logs)}/mutants-run.json';
				Assert.isTrue(transcript.contains('mutation-arm --auto $base..HEAD --jobs 2 $kept held=2'), transcript);
				Assert.isTrue(transcript.contains('member a.Other.f'), transcript);
				Assert.isTrue(transcript.contains('$verdict negate line 3  a.Other#f@Lt:0'), transcript);
				Assert.isTrue(transcript.contains('HUNG'), transcript);

				Assert.stringContains('resumed: 99 verdict(s)', transcript);
				Assert.stringContains('store=${FileSystem.fullPath(logs)}/mutation-auto-verdicts', transcript);
				Assert.stringContains('progress=${FileSystem.fullPath(report)}.progress', transcript);
				Assert.isFalse(FileSystem.exists('$report.progress'), 'starting the row does not publish a verdict');
			}
			final plan: String = 'auto-mutants of base..tip: 0 mutant(s), 0 member(s) unmapped';
			File.saveContent(
				script,
				'require("fs").writeFileSync(process.env.APQ_MUTATION_RESUME_RESULT, JSON.stringify({ resumed: 0, summary: { plan: "$plan'
				+ '" } }));\nconsole.log("held=[" + process.env.WF_THREADS + "]" + process.argv.slice(2).join(" "));\n'
			);
			final saved: String = Sys.getEnv('WF_THREADS') ?? '';
			CliFixture.always(() -> Sys.putEnv('WF_THREADS', saved), () -> {
				Sys.putEnv('WF_THREADS', '');
				Assert.equals(0, SliceGate.main(branch));
			});
			final empty: Null<Step> = Branches.reportOf(report, 'r')?.steps[0];
			Assert.isTrue(empty?.outcome.match(Passed) == true);
			Assert.equals('$plan — resumed: 0 verdict(s)', empty?.note);
			Assert.same(['resumed: 0 verdict(s)'], empty?.excerpt);
			final gated: String = File.getContent(log);
			Assert.isTrue(gated.contains('held=[]'), gated);
			Assert.equals(0, SliceGate.main(branch.concat(['--mutants'])));
			Assert.equals(gated, File.getContent(log), 'the run ahead of the gate leaves the log of the gate\'s row alone');
			final first: String = File.getContent(Path.join([logs, 'mutants-first.log']));
			Assert.stringContains('mutants-run.json --recheck', first);
			Assert.isFalse(gated.contains('--recheck'), 'the gate\'s own row always runs whole');
		});
	}

	@:pin('control')
	@:killer('M-GATE-AUTO-PIN-HAND-ARM')
	public function testAMixedControlPinStillSelectsItsHandArm(): Void {
		final listing: Array<String> = ['unit.ScoreTest#testScore :: control :: auto:pkg.Score.value,M-SCORE,,M-SCORE'];
		Assert.same(['M-SCORE'], GateArms.killersOf(listing, [{ module: 'unit.ScoreTest', members: ['testScore'] }]));
		Assert.same(['unit.ScoreTest.testScore'], dev.MutationArm.autoPins(listing.join('\n'))['auto:pkg.Score.value']);
	}

	/**
	 * A green whole suite whose base left no reading is no pass: its row carries the reason the base left. The tests the suite
	 * started stand in the branch's progress file, so its length is no silence.
	 */
	@:pin('control')
	@:killer('M-GATE-SUITE-UNREAD-BASE-PASSES', 'M-GATE-BRANCH-HAS-NO-SIGN', 'M-GATE-SUITE-SHOWS-NO-SIGN')
	public function testAGreenSuiteWithoutABaseReadingIsNoPass(): Void {
		final why: String = 'the branch base made no progress for 2400 s';
		suiteRow('apq.json', why, (steps, logs) -> {
			Assert.same([NotRun('green, no base to compare with: $why')], steps.map(step -> step.outcome));
			Assert.equals('suite: unit.Fake.testA', File.getContent('$logs/rows/suite.json.progress'));
		});
	}

	/** A suite of the classes a change reaches has no counts to compare: it passes whatever became of the base. */
	@:pin('control')
	@:killer('M-GATE-IMPACT-SUITE-ASKS-BASE')
	public function testAnImpactSuitePassesWithoutABaseReading(): Void {
		suiteRow('notes.txt', 'the base suite did not build', (steps, logs) -> {
			Assert.stringContains('impact', File.getContent('$logs/suite-scope.txt'));
			Assert.same([Passed], steps.map(step -> step.outcome));
		});
	}

	public function teardownClass(): Void {
		_standIns?.dispose();
		_standIns = null;
		_plain = null;
		_grown = null;
	}

	/** A red suite fails its row with the reasons of the run and the first failure of a red shard, when one named any. */
	@:pin('control')
	@:killer('auto:dev.SliceGate.suiteOutcome')
	public function testARedSuiteRowNamesItsReasonAndItsFirstFailure(): Void {
		final whyOf: String -> String = runner -> {
			var said: String = '';
			suiteBranch(
				'apq.json', ['--rows', 'suite', '--threads', '1'],
				(tree, _) -> File.saveContent(Path.join([tree, 'bin/test.js']), runner),
				(steps, _) -> said = steps.map(step -> switch step.outcome {
					case Failed(why): why;
					case other: 'ended as $other';
				}).join('\n')
			);
			return said;
		};
		final named: String = whyOf(BaseSuiteTest.RED_RUNNER);
		Assert.isTrue(named.startsWith('suite-shard: FAILED — shard 0 is red (1 failures / 0 errors) — shard 0 '), named);
		Assert.stringContains('testRed', named);
		Assert.equals(
			'suite-shard: FAILED — shard 0 exited 1 with no failing test in its report — it did not finish',
			whyOf('${BatteryTest.GREEN_RUNNER}process.exitCode=a.length?0:1;')
		);
	}

	/**
	 * A branch started with `options`, its rows among them and `suite` the first,
	 * over a tree that changed `touched` and two test classes, its suite green:
	 * `prepare` is handed the tree and the logs before the row runs, `check` the steps the branch reported and its logs.
	 */
	public static function suiteBranch(
		touched: String, options: Array<String>, prepare: (tree: String, logs: String) -> Void,
		check: (steps: Array<Step>, logs: String) -> Void
	): Void {
		TempDir.with(dir -> CliFixture.withEnvironment([FORK_VAR => null], () -> {
			final tree: String = scratchTree(dir, BASE_REGISTRY, GRAPH_HXQ, touched);
			final logs: String = '$tree-logs';
			FileSystem.createDirectory('$logs/rows');
			for (name in ['unit/cli/ApqDxTier5CliTest', 'unit/grammar/haxe/HxFormatterCorpusTest']) {
				final file: String = Path.join([tree, 'test', '$name.hx']);
				FileSystem.createDirectory(Path.directory(file));
				File.saveContent(file, 'package ${Path.directory(name).replace('/', '.')};\n\nclass ${Path.withoutDirectory(name)} {}\n');
			}
			File.saveContent(
				Path.join([tree, 'bin/test.js']),
				'const p=process.env.APQ_TEST_PROGRESS;if(p)require("fs").writeFileSync(p,"unit.Fake.testA");${BatteryTest.GREEN_RUNNER}'
			);
			prepare(tree, logs);
			Assert.equals(0, SliceGate.main([tree, '--logs', logs, '--run', 'r'].concat(options)));
			check(Branches.reportOf('$logs/rows/suite.json', 'r')?.steps ?? [], logs);
		}));
	}

	/**
	 * A scratch tree whose base commit holds the arm registry `BASE_REGISTRY` and whose slice commit holds `registry`, with the
	 * stand-ins the gate's tools need; it answers the baseline record the gate reads.
	 */
	private static function scratchTree(
		dir: TempDir, registry: String, hxq: String, touched: String = 'notes.txt', infra: Bool = false, ?frozen: Array<FrozenTree>
	): String {
		final tree: String = dir.file('tree');
		final registryFile: String = Path.join([tree, 'test/testkit/arms/a.json']);
		FileSystem.createDirectory(Path.join([tree, 'tools']));
		FileSystem.createDirectory(Path.join([tree, 'bin']));
		FileSystem.createDirectory(Path.join([tree, 'test/testkit/arms']));
		File.saveContent(Path.join([tree, 'tools/dev.hxml']), '');
		File.saveContent(Path.join([tree, 'bin/test.js']), '');
		File.saveContent(Path.join([tree, 'bin/apq-js-common.hxml']), '');
		File.saveContent(Path.join([tree, 'bin/apq-js.hxml']), '');
		FileSystem.createDirectory(Path.join([tree, 'src']));
		// the tree's own path makes its base commit unique: the baseline cache is keyed by the base,
		// and two trees made in one second would share one entry
		File.saveContent(Path.join([tree, 'src/keep']), tree);
		File.saveContent(Path.join([tree, 'bin/apq']), hxq);

		File.saveContent(registryFile, BASE_REGISTRY);
		final git: Array<String> = ['-c', 'user.name=t', '-c', 'user.email=t@t'];
		cmd('git init -q -b main').at(tree).check();
		cmd('git add -A').at(tree).check();
		cmd('git $git commit -q -m base').at(tree).check();
		final base: String = cmd('git rev-parse HEAD').at(tree).check().out.trim();
		File.saveContent(registryFile, registry);
		FileSystem.createDirectory(Path.directory(Path.join([tree, touched])));
		File.saveContent(Path.join([tree, touched]), 'slice');
		cmd('git add -A').at(tree).check();
		cmd('git $git commit -q -m slice').at(tree).check();
		FileSystem.createDirectory('$tree-logs');
		File.saveContent(
			'$tree-logs/baseline.json', BaselineWriter.write({
				base: base,

				lists: JObject([]),
				infra: infra ? [{ tree: dir.file('infra'), snapshot: dir.file('infra.json') }] : [],
				frozen: frozen ?? []
			}, JsonFormat.instance.compactWriteOptions)
		);
		File.saveContent('$tree-logs/sweep-base.json', '{}');
		File.saveContent('$tree-logs/${BaseSuite.FILE}', 'a reading of an earlier base');

		return tree;
	}

	/** A whole `check()` over a scratch tree whose slice leaves `registry`, the compiler, the branches' script and the pool faked. */
	private static function gateRun(
		registry: String, ?extra: Array<String>, hxq: String = GRAPH_HXQ, ?self: String, ?idleMs: Int, touched: String = 'notes.txt',
		infra: Bool = false, ?frozen: Array<FrozenTree>, runs: Int = 1, ?heldThreads: Int
	): GateRan {
		var ran: GateRan = {
			branches: '',
			leases: '',
			status: -1,
			rowLogs: [],
			logsHad: [],
			baselineText: '',

			table: ''
		};
		TempDir.with(dir -> {
			final tree: String = scratchTree(dir, registry, hxq, touched, infra, frozen);

			final root: String = dir.file('plugin');
			final fakeBin: String = standIns();
			FileSystem.createDirectory(Path.join([root, 'scripts']));
			js.node.Fs.symlinkSync(Path.join([fakeBin, 'wf-run']), Path.join([root, 'scripts/wf-run']));
			File.saveContent(dir.file('self.js'), self ?? FAKE_SELF);
			var status: Int = -1;
			final saved: Map<String, String> = [
				for (v in [
					'WF_PLUGIN_ROOT',
					'WF_THREADS',
					'PATH',
					SliceGate.SELF_VAR,
					BranchWatch.IDLE_VAR,
					FORK_VAR
				]) v => Sys.getEnv(v) ?? ''
			];
			CliFixture.always(() -> for (v => value in saved) Sys.putEnv(v, value), () -> {
				Sys.putEnv('WF_PLUGIN_ROOT', root);
				Sys.putEnv('WF_THREADS', heldThreads == null ? '' : '$heldThreads');
				Sys.putEnv(FORK_VAR, '');
				Sys.putEnv('PATH', '$fakeBin:${saved['PATH']}');
				Sys.putEnv(SliceGate.SELF_VAR, dir.file('self.js'));
				Sys.putEnv(BranchWatch.IDLE_VAR, idleMs == null ? '' : '$idleMs');
				for (_ in 0...runs) status = SliceGate.main([tree, '--logs', '$tree-logs'].concat(extra ?? []));
			});
			final read: String -> String = file -> FileSystem.exists(file) ? File.getContent(file) : '';
			final rowsDir: String = '$tree-logs/rows';
			final rowLogs: Map<String, String> = FileSystem.exists(rowsDir) ? [
				for (f in FileSystem.readDirectory(rowsDir))
					if (f.endsWith('.json.log')) f.substr(0, f.length - '.json.log'.length) => read(Path.join([rowsDir, f]))
			] : [];
			ran = {
				branches: read('$tree-logs/branches.log'),
				leases: read(Path.join([root, 'scripts/leases.log'])),
				status: status,
				rowLogs: rowLogs,
				logsHad: FileSystem.exists('$tree-logs') ? FileSystem.readDirectory('$tree-logs') : [],
				baselineText: read('$tree-logs/baseline.json'),
				table: read('$tree-logs/${SliceGate.TABLE_FILE}')
			};
		});
		return ran;
	}

	/**
	 * The why of the corpus row of a scratch tree run alone: `fork` whether the corpus directory the environment names exists
	 * and `snapshot` whether the tree holds a snapshot. The tree's base holds no test build, so a base suite read fails fast.
	 */
	private static function corpusWhy(facts: CorpusFacts): String {
		var why: String = '';
		TempDir.with(dir -> {
			final tree: String = scratchTree(dir, BASE_REGISTRY, GRAPH_HXQ);
			final logs: String = '$tree-logs';
			FileSystem.createDirectory(Path.join([logs, 'rows']));
			File.saveContent(Path.join([tree, 'bin/apq.js']), 'built');
			if (facts.snapshot) File.saveContent(Path.join([tree, 'bin/.last-sweep.json']), '{}');
			final fork: String = dir.file('fork');
			if (facts.fork) FileSystem.createDirectory(fork);
			final saved: String = Sys.getEnv(FORK_VAR) ?? '';
			CliFixture.always(() -> Sys.putEnv(FORK_VAR, saved), () -> {
				Sys.putEnv(FORK_VAR, fork);
				Assert.equals(0, SliceGate.main([tree, '--rows', 'corpus', '--logs', logs, '--run', 'r']));
			});
			why = switch Branches.reportOf(Path.join([logs, 'rows/corpus.json']), 'r')?.steps[0]?.outcome {
				case Failed(reason), NotRun(reason): reason;
				case _: '';
			};
		});
		return why;
	}

	/** The line of `ran`'s table that holds the frozen row. */
	private static function frozenRow(ran: GateRan): String {
		return ran.table.split('\n').filter(line -> line.startsWith('frozen '))[0] ?? 'no frozen row in ${ran.table}';
	}

	/**
	 * The suite row of a branch over a tree that changed `touched` and two test classes, its suite green and its base unread for `why`:
	 * `check` is handed the steps the branch reported and its logs.
	 */
	private static function suiteRow(touched: String, why: String, check: (steps: Array<Step>, logs: String) -> Void): Void {
		suiteBranch(
			touched, ['--rows', 'suite', '--threads', '1'], (_, logs) -> File.saveContent(Path.join([logs, BaseSuite.UNREAD]), why), check
		);
	}

	/** The whole gate of a slice that adds no arm, run once for the tests that only read what it left. */
	private static function plainGate(): GateRan {
		return _plain ??= gateRun(BASE_REGISTRY);
	}

	/** The whole gate of a slice that adds one arm, run once for the tests that only read what it left. */
	private static function grownGate(): GateRan {
		return _grown ??= gateRun(GROWN_REGISTRY);
	}

	/**
	 * The directory of the compiler and the pool command every gate of this class runs. They are made once because macOS
	 * assesses a new executable file on its first run, which costs more than the run; a gate links the pool command into a
	 * directory of its own, where it logs its leases.
	 */
	private static function standIns(): String {
		final had: Null<TempDir> = _standIns;
		if (had != null) return had.path;
		final made: TempDir = TempDir.create();
		_standIns = made;
		for (name => script in ['haxe' => '#!/bin/sh\nexit 0\n', 'wf-run' => LOGGING_WF_RUN]) {
			File.saveContent(made.file(name), script);
			js.node.Fs.chmodSync(made.file(name), '755');
		}
		return made.path;
	}

}
