package dev;

import anyparse.grammar.json.JsonFormat;
import devkit.Cmd.cmd;
import devkit.ExecLedger;
import devkit.Result;
import devkit.Summary.Step;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;

/** What a battery run is, compared with a `GateRecord`. */
typedef GateFacts = {

	var tree: String;
	var toolchain: String;
	var node: String;
	var fork: String;

	/** Whether the battery's suite skips verifying the shard plan, as the gate's does. */
	var quick: Bool;

	/** Whether the battery runs the whole jvm probe, of which the gate ran the compile alone. */
	var jvmFull: Bool;

	/** The classes the battery's suite runs when the gate's impact suite may stand for them (`--reuse-impact`); absent otherwise. */
	@:optional
	var only: Null<Array<String>>;

	/** The tree of the offered record when `tree` differs from it in `TolerantPaths` alone; absent otherwise. */
	@:optional
	var tolerated: Null<String>;

}

/** A record a battery was offered and the battery rows it stands for. */
typedef GateOffer = { var gate: Null<GateRecord>; var rows: Array<String>; }

/**
 * The one answer to "which battery rows a slice gate already passed for the exact tree a land is about to verify": the gate
 * leaves a `GateRecord` in its own logs, a land finds it beside the worktree that holds its branch, and the battery takes a
 * row over only when the land's merge has the record's very tree, or one that differs from it in `TolerantPaths` alone, the
 * record passed and every input the row read is the same. The rule is one for a gate of this machine and of another.
 */
@:nullSafety(Strict) final class GateReuse {

	/** The record's file inside the gate's logs. */
	public static final FILE: String = 'gate-record.json';

	/** The reading that holds how many classes an impact-selected suite ran; absent when the suite ran every class. */
	public static final IMPACT: String = 'impact';

	/** The corpus snapshot the gate's suite left, copied beside the record. */
	public static final SWEEP: String = 'gate-sweep.json';

	/** The gate's logs beside its worktree, the only place a record is ever read from. */
	public static final LOGS_SUFFIX: String = '-logs/slice-gate';

	private static inline final CORPUS_ROW: String = 'corpus';

	/**
	 * Each gate row a battery row may take over, as the pair `[gate row, battery row]`. A row missing
	 * here — fmt, oracle, lint, blast — measures more than its gate namesake, so it always runs.
	 */
	private static final COVERS: Array<Array<String>> = [
		['suite', 'suite'],
		[CORPUS_ROW, CORPUS_ROW],
		['jvm', 'jvm probe'],
		['kits', 'kit probes'],
		['typer probes', 'typer probes']
	];

	/**
	 * Whether a check's verdict holds for the tree it `started` on: a commit or amend in the worktree while the rows ran leaves the
	 * tree clean, yet no row measured the tree it `ended` on, so the record must not say it passed.
	 */
	public static inline function heldTree(passed: Bool, started: String, ended: String): Bool {
		return passed && started == ended;
	}

	/** The record of the gate of the worktree that holds `branch` in `repo`'s worktree list, or null when there is none. */
	public static function locate(repo: String, branch: String): Null<String> {
		final listing: Result = cmd('git -C $repo worktree list --porcelain').run();
		if (!listing.ok) return null;
		var tree: Null<String> = null;
		for (line in listing.lines()) {
			if (line.startsWith('worktree ')) tree = line.substr('worktree '.length);
			final holder: Null<String> = tree;
			if (holder == null || line != 'branch refs/heads/$branch') continue;
			final file: String = Path.join([logsOf(holder), FILE]);
			return FileSystem.exists(file) ? file : null;
		}
		return null;
	}

	/** The gate's logs of the worktree `tree`, as `dev slice-gate` defaults them. */
	public static function logsOf(tree: String): String {
		return '${Path.removeTrailingSlashes(tree)}$LOGS_SUFFIX';
	}

	/** The record in `file`, or null when it is missing or not a record. */
	public static function read(file: String): Null<GateRecord> {
		if (!FileSystem.exists(file)) return null;
		return try GateRecordParser.parse(File.getContent(file)) catch (_: Exception) null;
	}

	public static function write(file: String, record: GateRecord): Void {
		File.saveContent(file, GateRecordWriter.write(record, JsonFormat.instance.defaultWriteOptions));
	}

	/** The names of the steps that passed; a skipped row measured nothing, so it covers nothing. */
	public static function passedRows(steps: Array<Step>): Array<String> {
		return [ for (step in steps) if (step.outcome.match(Passed)) step.name ];
	}

	/** The tree id of `rev` in `repo`. */
	public static function treeOf(repo: String, rev: String = 'HEAD'): String {
		return cmd('git -C $repo rev-parse $rev^{tree}').text().trim();
	}

	/** The node the suite and the kits are spawned under, as `node --version` names it. */
	public static function nodeVersion(): String {
		final version: Result = cmd('node --version').check();
		return (version.out + version.err).trim();
	}

	/** The corpus fork's state as both the gate and the battery read it, empty when the fork is unset. */
	public static function forkState(): String {
		final fork: String = Sys.getEnv(GateTree.FORK_VAR) ?? '';
		return if (fork == '')
			''
		else if (FileSystem.exists(fork))
			GateTree.treeState(fork)
		else
			'$fork missing';
	}

	/** What a battery run over `rev` of `repo` is: its tree, its inputs and its options. */
	public static function factsOf(repo: String, quick: Bool, jvmFull: Bool, ?only: Array<String>, rev: String = 'HEAD'): GateFacts {
		return {
			tree: treeOf(repo, rev),
			toolchain: BaseEngine.toolchain(),
			node: nodeVersion(),
			fork: forkState(),
			quick: quick,
			jvmFull: jvmFull,
			only: only
		};
	}

	/** Why no row of `record` stands for a battery of `facts`, or null when its rows may. */
	public static function refusal(record: GateRecord, facts: GateFacts): Null<String> {
		final judged: String = GateTree.short(record.tree);
		return if (!record.passed)
			'the gate of $judged failed'
		else if (record.tree != facts.tree && record.tree != facts.tolerated)
			'the gate judged $judged, the land verifies ${GateTree.short(facts.tree)}'
		else if (record.toolchain != facts.toolchain)
			'the gate of $judged built with another compiler'
		else if (record.node != facts.node)
			'the gate of $judged ran under another node: ${record.node ?? 'none recorded'}, this machine has ${facts.node}'
		else if (record.fork != facts.fork)
			'the corpus fork moved since the gate of $judged'
		else
			null;
	}

	/**
	 * The battery rows `record` stands for. A row the gate waived is never taken: it passed
	 * only by its waiver, which the land must show and judge itself; the gate's suite
	 * never verifies the shard plan, so a full battery runs its own; its jvm row is the probe's compile, so a battery that
	 * runs the whole probe takes none; a suite the gate ran on the classes its change reaches
	 * is no whole suite, so the land runs its own unless `impactStands`; the corpus row reads the suite's snapshot, so it is
	 * taken over only with the suite.
	 */
	public static function rows(record: GateRecord, facts: GateFacts): Array<String> {
		if (refusal(record, facts) != null) return [];
		final taken: Array<String> = [];
		for (pair in COVERS) {
			final gateRow: String = pair[0];
			final batteryRow: String = pair[1];
			if (!record.rows.contains(gateRow)) continue;
			if (record.allow.contains(gateRow)) continue;
			if (gateRow == 'suite' && (!facts.quick || (record.impact != null && !impactStands(record, facts)))) continue;
			if (gateRow == 'jvm' && facts.jvmFull) continue;
			if (gateRow == CORPUS_ROW && (record.sweep == null || !taken.contains('suite'))) continue;
			taken.push(batteryRow);
		}
		return taken;
	}

	/** The line a battery prints about the record it was offered. */
	public static function report(record: Null<GateRecord>, facts: GateFacts, taken: Array<String>): String {
		if (record == null) return 'battery: the gate record could not be read — every row runs';
		final refused: Null<String> = refusal(record, facts);
		final beside: String = facts.tolerated == null ? '' : ', the land differs from it only in paths no test reads';
		return if (refused != null)
			'battery: gate record not reused — $refused'
		else if (taken.length == 0)
			'battery: the gate record covers no row this battery runs'
		else
			'battery: reused gate ${GateTree.short(record.tree)} for ${taken.join(', ')}$beside';
	}

	/**
	 * Drops the record, the snapshot and the vouched classes an earlier check of `gate` left, so only the check now running
	 * leaves them.
	 */
	public static function retire(gate: GateTree): Void {
		for (name in [FILE, SWEEP, SuiteReuse.CLASSES]) if (FileSystem.exists(gate.log(name))) FileSystem.deleteFile(gate.log(name));
	}

	/**
	 * Leaves the verdict of `gate`'s check over `started`, the tree its build compiled, in its logs, where a land of that tree
	 * finds it, and hands it to `SuiteReuse.keep`, where a later check of the same worktree finds the classes it vouched for.
	 */
	public static function keep(gate: GateTree, readings: Map<String, Int>, started: String): Void {
		final sweep: String = gate.log(SWEEP);
		final ended: String = treeOf(gate.tree);
		final record: GateRecord = {
			tree: started,
			base: gate.base,
			tip: cmd('git -C ${gate.tree} rev-parse HEAD').text().trim(),
			passed: heldTree(gate.summary.passed(), started, ended),
			toolchain: BaseEngine.toolchain(),
			node: nodeVersion(),
			fork: forkState(),
			allow: gate.options.allow,
			rows: passedRows(gate.summary.steps()),
			tests: readings['tests'] ?? 0,
			assertions: readings['assertions'] ?? 0,
			impact: readings[IMPACT],
			vouched: SuiteReuse.classesIn(gate.log(SuiteReuse.CLASSES)),
			sweep: FileSystem.exists(sweep) ? sweep : null,
			timings: timingsOf(gate.summary.ledgerSteps(), Date.now().getTime())
		};
		write(gate.log(FILE), record);
		SuiteReuse.keep(gate.tree, gate.options.logs, record, started == ended);
	}

	/**
	 * The record `ask` offers and the battery rows it stands for over `repo`, said on `print`; with no file offered, nothing and
	 * no line. The record is kept only when it stands for a row.
	 */
	public static function offer(ask: BatteryAsk, repo: String, print: String -> Void): GateOffer {
		final file: Null<String> = ask.reuse;
		if (file == null) return { gate: null, rows: [] };
		final gate: Null<GateRecord> = read(file);
		final listed: Null<String> = ask.reuseImpact;
		final facts: GateFacts = factsOf(repo, ask.quick, ask.jvmFull, listed == null ? null : SuiteReuse.classesIn(listed));
		if (gate != null && TolerantPaths.onlyBetween(repo, gate.tree, facts.tree)) facts.tolerated = gate.tree;
		final taken: Array<String> = gate == null ? [] : rows(gate, facts);
		print(report(gate, facts, taken));
		return { gate: taken.length == 0 ? null : gate, rows: taken };
	}

	/** The gate's `steps` as the `ExecLedger` lines of its `gate` phase, recorded at `at`. */
	public static function timingsOf(steps: Array<Step>, at: Float): Array<String> {
		return ExecLedger.ofSteps('gate', steps, at, SliceGate.GATE_BRANCHES).map(ExecLedger.encode);
	}

	/**
	 * Whether the impact suite of `record` holds the pass of every class the battery's suite would run: the battery names them,
	 * the gate vouched for each, and a corpus class among them left the snapshot and the row the battery's corpus row stands on.
	 */
	public static function impactStands(record: GateRecord, facts: GateFacts): Bool {
		final only: Null<Array<String>> = facts.only;
		final vouched: Null<Array<String>> = record.vouched;
		if (only == null || vouched == null) return false;
		final held: Array<String> = vouched;
		final corpusHeld: Bool = record.sweep != null && record.rows.contains(CORPUS_ROW) && !record.allow.contains(CORPUS_ROW);
		return only.foreach(name -> held.contains(name) && (name != ShardPlan.CORPUS_CLASS || corpusHeld));
	}

}
