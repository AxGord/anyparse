package dev;

import anyparse.core.PoolLease;
import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JsonFormat;
import dev.BaseSnapshot.CarriedLint;
import dev.BaseSnapshot.ClosingBase;
import dev.ForkFmt.ForkVerdict;
import dev.GateReuse.GateOffer;
import dev.JvmProbeRow.ProbeRun;
import dev.JvmProbeRow.RedFiling;
import dev.Shard.ShardRun;
import dev.Shard.Tally;
import dev.ShardPlan;
import dev.SquashCensus.SquashVerdict;
import dev.XconfigFmt.XconfigFailure;
import dev.XconfigFmt.XconfigRun;
import devkit.Args;
import devkit.Branches;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.CpuMeter;
import devkit.ExecLedger;
import devkit.Lease;
import devkit.LeaseHistory;
import devkit.Pool;
import devkit.Result;
import devkit.Summary;
import devkit.TmpLifecycle;
import haxe.Exception;
import haxe.Timer;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;

/**
 * One lint the blast step compares with its base snapshot: the snapshot's label, the tree its paths are under and the name of
 * the base's file after `<commit>-`.
 */
typedef BlastArm = { var label: String; var root: String; var snapshot: String; }

/** One `lint-diff` the blast step ran: the snapshot's label and the exit status, null when it gave none. */
typedef BlastRun = { var label: String; var status: Null<Int>; }

/**
 * `dev battery` — the end-of-slice proof as ONE command with one verdict (docs/testing.md § "The per-slice battery"): the
 * three binaries and a typecheck of the corpus drill, then four branches at once, each a `--rows` process of this tool
 * (`devkit.Branches`) whose transcript is replayed in a fixed order once all have joined. A step that could not run fails
 * the verdict on its own; `--snapshot` caches this HEAD, green or red, as the next run's "before" arm.
 */
@:nullSafety(Strict) final class Battery {

	public static inline final USAGE: String = 'usage: dev battery [-n <N>] [--quick] [--snapshot] [--allow <row>]... [--base <key> | --no-base] [--base-signal <file>] [--cache <dir>] [--allow-blast] [--keep] '
		+ '[--client <tree> | --no-client] [--jvm | --no-jvm] [--queue <queue.yaml>] [--reuse <gate-record.json> [--reuse-impact <class-list-file>]] [--only <class-list-file>] [--repo <tree>]';

	/** The characters of HEAD a snapshot is keyed by. */
	public static inline final KEY_LENGTH: Int = 8;

	/** A wall reading in seconds becomes one in milliseconds. */
	private static inline final MS_PER_SECOND: Float = 1000;

	/**
	 * The threads the oracle branch holds without a client tree: the compiler builds of its rows fan out over them, and past this
	 * count the longest single configuration sets the wall.
	 */
	private static inline final ORACLE_THREADS: Int = 3;

	/** The readings a branch leaves: the suite's counts, the corpus sweep's, and whether the client tree was linted. */
	private static final TESTS: String = 'tests';

	private static final ASSERTIONS: String = 'assertions';

	/** The reading of a suite row that ran only the classes the change reaches: how many, and what they counted. */
	private static final IMPACT: String = 'impact-classes';

	private static final IMPACT_TESTS: String = 'impact-tests';
	private static final IMPACT_ASSERTIONS: String = 'impact-assertions';
	private static final SWEEP_PASS: String = 'sweep-pass';
	private static final SWEEP_FAIL: String = 'sweep-fail';
	private static final SWEEP_SKIP: String = 'sweep-skip';
	private static final CLIENT_LINTED: String = 'lint-client';
	private static final LINTED: String = 'lint-anyparse';

	/** The prefix `devkit.TmpLifecycle` claims the run's work directory under. */
	private static final WORK_PREFIX: String = 'apq-battery';

	/** The build file only a typecheck reaches: the corpus drill's driver, a root-level module no binary's `-main` types. */
	private static final RECON_HXML: String = 'recon.hxml';

	/** Where, in the work directory, the usage files of the processes the battery starts are kept while it runs. */
	private static final CPU_DIR: String = 'cpu';

	private static final CORPUS_ROW: String = 'corpus';
	private static final SUITE_ROW: String = 'suite';

	private final _summary: Summary = new Summary();
	private final _readings: Map<String, Int> = [];
	private final _plan: BatteryPlan;

	/** Where the build's and the branches' threads come from; a branch's own process takes none. */
	private final _mode: LeaseMode;

	/** The base's snapshot, which each row that compares with it reads through this and may have to wait for. */
	private final _base: BaseSnapshot;

	/** Whether this branch's suite step ended green: the corpus step reads a sweep only a green suite wrote. */
	private var _suiteGreen: Bool = false;

	private function new(plan: BatteryPlan, mode: LeaseMode) {
		_plan = plan;
		_base = new BaseSnapshot(plan);
		_mode = mode;
	}

	/** `hxq <args>` in the tree, on the engine the build just made. */
	private inline function hxq(args: Array<String>): Command {
		return GateTree.shim(_plan.repo, _plan.repo, args);
	}

	private inline function workFile(name: String): String {
		return Path.join([_plan.work, name]);
	}

	/** The run over the claimed work directory: build, the four branches, their transcripts, the table; answers the exit status. */
	private function drive(): Int {
		final started: Float = Timer.stamp();
		CpuMeter.begin(workFile(CPU_DIR));
		final base: Null<String> = _plan.base;
		Sys.println(startLine(_plan.repo, _plan.head, base, _plan.cache, _plan.arrival));
		// the branches run the code this run started with, not the `dev.js` the build is about to replace
		final self: String = workFile('dev.js');
		File.copy(FileSystem.fullPath(js.Node.__filename), self);
		final built: Outcome = _summary.time('build (parallel)', () -> {
			return Binaries.compileWith(
				_plan.repo, workFile('build.log'), [RECON_HXML],
				_mode, held -> _summary.holding(BatteryBranch.branchHeld(_plan.ownLease, held))
			);
		});
		if (!built.match(Passed)) {
			Sys.println(File.getContent(workFile('build.log')));
			Sys.println('battery: stopping — nothing below can be trusted against a failed build');
			return finish(started, null);
		}
		File.saveContent(workFile('plan.json'), BatteryPlanWriter.write(_plan, JsonFormat.instance.compactWriteOptions));
		Sys.println(
			'battery: running suite→corpus ∥ fmt ∥ typer→jvm→kits ∥ oracle→lint concurrently — output replays in a fixed order once they '
			+ 'join'
		);
		final parallel: Float = Timer.stamp();
		final command: Array<String> -> Command = rows ->
			BatteryBranch.command(_plan, self, workFile('plan.json'), rows, branchReport(rows));
		final all: Array<Array<String>> = branches();
		final order: Array<String> = rowNames();
		final leased: Array<String> -> Command = Branches.leased(
			_mode, all, rows -> branchThreads(rows, _plan.quick, _plan.client != null), command, 'battery ${_plan.head}',
			LeaseHistory.under(_plan.cache)
		);
		for (name => value in Branches.run(_plan.run, all, order, leased, branchReport, _summary)) _readings[name] = value;
		final span: Float = Timer.stamp() - parallel;
		for (rows in all) {
			final log: String = '${branchReport(rows)}.log';
			if (FileSystem.exists(log)) Sys.print(File.getContent(log));
		}
		return finish(started, span);
	}

	/** A `--rows` process: run `rows` in order and leave their steps and readings for the run that started it. */
	private function runBranch(rows: Array<String>): Int {
		// a row that waits for the base gives threads back for the rows after it, never for itself
		final held: Array<Null<Int>> = [];
		for (name in rows) {
			Sys.println('\n=== $name ===');
			final run: () -> Outcome = step(name);
			held.push(_base.threads);
			_summary.time(name, () -> waive(name, _plan.allow, run(), _summary.detail));
		}
		for (i => name in rows) BatteryBranch.carryThreads(_summary.steps(), [name], BatteryBranch.branchHeld(_plan.ownLease, held[i]));
		Branches.leave(branchReport(rows), _plan.run, _summary, _readings);
		if (_plan.ownLease && branchThreads(rows, _plan.quick, _plan.client != null) == null)
			Branches.record(LeaseHistory.under(_plan.cache), 'battery ${_plan.head}', rows, PoolLease.threads(), _summary);
		return 0;
	}

	/** The step named `name`. */
	private function step(name: String): () -> Outcome {
		final gate: Null<GateRecord> = _plan.gate;
		// the corpus row still judges the gate's snapshot against this run's base; every other row the gate stands for is its reading
		if (gate == null || name == CORPUS_ROW || !(_plan.reused ?? []).contains(name)) return switch name {
			case SUITE_ROW: suite;
			case CORPUS_ROW: corpus;
			case 'fmt': fmt;
			case 'fmt xconfig': fmtXconfig;
			case 'fmt squash': fmtSquash;
			case 'typer probes': () -> TyperProbesRow.outcome(_plan.repo, Sys.println);
			case 'jvm probe': jvmProbe;
			case 'oracle': oracle;
			case 'lint': lint;
			case 'blast': blast;
			case 'workflows': () -> WorkflowsRow.outcome(_plan.repo, Sys.getEnv('WF_PLUGIN_ROOT'), _summary);
			case 'kit probes': () -> {
				var failed: Array<String> = [];
				final outcome: Outcome = KitsRow.outcome(
					_plan.repo, BatteryBranch.kitThreads(branches(), _plan.quick, _plan.client != null), _summary,
					lines -> Sys.println(lines.join('\n')), rows -> failed = rows
				);
				return RedOnBase.after(outcome, () -> RedOnBase.kits(RedOnBase.requestFor(_plan, 'kits', _mode), failed));
			};
			case _: () -> NotRun('no step named $name');
		};
		return reusedRow.bind(name, gate);
	}

	/**
	 * The totals, the table and the verdict; the snapshot when asked, whatever the verdict. Answers the exit status. A run stopped by its
	 * build (`span` null) has no branches to total or to overlap.
	 */
	private function finish(started: Float, span: Null<Float>): Int {
		Sys.println('');
		final closing: ClosingBase = span == null ? { suite: null, unread: null } : _base.closing(_summary.phase);
		if (span != null) {
			for (line in totalsLines(_readings, _plan.base, closing.suite)) Sys.println(line);
			if (closing.unread != null) Sys.println('battery: nothing compared — ${closing.unread}');
			Sys.println('');
		}
		Sys.println(_summary.table());
		// the battery's own rows leave its process only through a ledger: the land's file when it handed one, which it cuts its step by
		final file: Null<String> = _plan.ledger;
		final ledger: ExecLedger = file == null ? ExecLedger.under(_plan.cache) : new ExecLedger(file);
		// a row that waited for its base carries a wait without starting a branch, so the ledger is told the branches
		final real: Null<Array<Array<String>>> = _plan.arrival == null ? null : branches();
		for (row in ExecLedger.ofBattery(_summary.steps(), _plan.gate?.timings ?? [], Date.now().getTime(), real)) ledger.record(row);
		ledger.record(ExecLedger.spanRow(
			_summary.steps(), (Timer.stamp() - started) * MS_PER_SECOND, Date.now().getTime(),
			BatteryBranch.spanHeld(_plan.ownLease, PoolLease.threads())
		));
		CpuMeter.end();
		final wall: String = seconds(Timer.stamp() - started);
		Sys.println('');
		if (span == null) {
			Sys.println('total (wall) $wall');
		} else {
			Sys.println('concurrent span ${seconds(span)}, total (wall) $wall');
			Sys.println(
				'the branches\' rows OVERLAP — they ran concurrently and sum to more than the elapsed time. Battery timings measure the '
				+ 'battery, never the code; a benchmark arm runs alone and sequentially (docs/testing.md).'
			);
		}
		// a snapshot is a reading, not a verdict: a red tip is the next landing's base all the same
		final refused: Null<String> = _plan.snapshot && span != null ? snapshot(closing.unread) : null;
		if (refused != null) Sys.println('battery: no snapshot — $refused');
		final suffix: String = _summary.waitedSuffix();
		if (!_summary.passed() || refused != null) {
			Sys.println('--- battery: FAIL$suffix ---');
			return 1;
		}
		Sys.println('--- battery: PASS$suffix ---');
		return 0;
	}

	/**
	 * This HEAD as the next run's "before" arm: the lint snapshots, the corpus sweep and the suite's counts, keyed by the
	 * commit. `unread` is why the base left no snapshot, if it left none. Answers why it could not be written, or null.
	 */
	private function snapshot(unread: Null<String>): Null<String> {
		final refused: Null<String> = keepSnapshot(
			_plan.cache, _plan.head, _plan.work, _readings, file -> hxq(sweepRead().concat(['--save', file])).run(), _plan.base, unread
		);
		// the table goes with the snapshot so a land on this commit can tell a row red here from one its branch turned red
		if (refused == null) {
			LandRedOwner.keepRows(_plan.cache, _plan.head, _summary.table());
			Sys.println('battery: snapshot written for ${_plan.head} in ${_plan.cache}');
		}
		return refused;
	}

	/**
	 * The suite, sharded through `dev shard` (the monolith cross-check unless `--quick`), its counts kept, and offered as the base suite
	 * of the next gate on this commit when every class ran green here: an impact run and a row the gate stands for are not.
	 */
	private function suite(): Outcome {
		GateTree.clearSnapshotIn(_plan.repo);
		final only: Null<Array<String>> = _plan.only;
		if (only != null) return impactSuite(only);
		var totals: Null<Tally> = null;
		var failing: Array<String> = [];
		var whole: Bool = false;
		final corpus: Null<String> = BaseSuite.corpusState();
		final ran: ShardRun = Shard.run({
			repo: _plan.repo,
			testJs: Path.join([_plan.repo, 'bin/test.js']),
			shards: BatteryBranch.suiteShards(_plan.ownLease, _plan.quick, PoolLease.threads(), _plan.shards),
			verify: !_plan.quick,
			expect: null,
			planOnly: false,
			keep: false,
			timings: null,
			fixtureCache: Shard.fixtureCacheOfEnv(),
			print: Sys.println,
			warn: Sys.println,
			counted: sum -> totals = sum,
			failing: names -> failing = names,
			wholeRed: named -> whole = named
		});
		final sum: Null<Tally> = totals;
		if (sum != null) {
			_readings[TESTS] = sum.tests;
			_readings[ASSERTIONS] = sum.assertions;
			_summary.detail('${sum.tests} tests / ${sum.assertions} assertions');
		}
		_suiteGreen = ran.status == 0;
		if (_suiteGreen && sum != null) {
			final why: Null<String> = BaseSuite.offer(_plan.repo, corpus, sum.tests, sum.assertions, _plan.cache);
			Sys.println('battery: ${BaseBranch.offered(BaseSuite.ROW, why)}');
		}
		if (!_suiteGreen) Sys.print(LandRedOwner.suiteFilesLine(failing, whole));
		final killed: Null<String> = ran.killed;
		return killed != null
			? NotRun('the suite did not finish: $killed')
			: RedOnBase.after(
				_suiteGreen ? Passed : BatteryBranch.notGreen('the suite', ran),
				() -> RedOnBase.suite(RedOnBase.requestFor(_plan, SUITE_ROW, _mode), failing)
			);
	}

	/**
	 * The corpus sweep the suite just wrote, against the base's snapshot rather than the previous run — that
	 * one is the same tree once a run is repeated, and blind to a regression two runs old.
	 */
	private function corpus(): Outcome {
		if (!_suiteGreen) return NotRun('the suite was red — the sweep snapshot it writes proves nothing');
		final only: Null<Array<String>> = _plan.only;
		if (only != null && !only.contains(ShardPlan.CORPUS_CLASS))
			return Skipped('the impact suite ran no corpus case — the whole suite after the land runs it');
		final unread: Null<String> = _base.await(_summary.waited);
		final base: Null<String> = unread == null ? _base.file('sweep.json') : null;
		final sweep: Result = hxq(sweepRead().concat(base == null ? [] : ['--prev', base])).run();
		final text: String = sweep.out + sweep.err;
		Sys.print(text);
		if (!sweep.ok) return Failed('could not read the corpus sweep snapshot — did the corpus layer run?');
		final counts: Array<Int> = sweepCounts(text);
		_readings[SWEEP_PASS] = counts[0];
		_readings[SWEEP_FAIL] = counts[1];
		_readings[SWEEP_SKIP] = counts[2];
		if (unread != null) return NotRun(unread);
		_summary.detail('${counts[0]} pass / ${counts[1]} fail / ${counts[2]} skip-parse, against ${_plan.base ?? 'no base'}');
		return corpusRegressed(text) ? Failed('the corpus regressed against ${_plan.base} — see the Δ line above') : Passed;
	}

	/**
	 * No file under `src`, `test` and `tools` the writer would rewrite or
	 * settles only on a second rewrite, and on the fork's tree — which is
	 * not canonical, so every round trip is exercised — no rewrite that changes more than whitespace.
	 */
	private function fmt(): Outcome {
		final why: Array<String> = [];
		final list: Result = hxq(['fmt', '--list', '--one-pass'].concat(GateTree.TREE_SCOPE)).run();
		// a stderr line is printed, never a verdict: the gate is a drifted file, and that is on stdout
		Sys.print(list.err);
		if (!list.ok || list.out != '') {
			Sys.print(list.out);
			why.push('${LandFmtRace.LISTED} (or exited ${list.status} — a non-zero exit with an EMPTY list is the one-pass gate)');
		}
		final fork: ForkVerdict = ForkFmt.verify(hxq, Sys.getEnv(GateTree.FORK_VAR));
		for (line in fork.shown) Sys.println(line);
		for (reason in fork.why) why.push(reason);
		if (fork.why.length == 0) Sys.print(LandRedOwner.listedFilesLine(list.out));
		return why.length == 0 ? Passed : Failed(why.join('; '));
	}

	/**
	 * This tree formatted under the vendored second config, through a scratch root of symlinks (config discovery walks up
	 * lexically), so an interrupted run cannot leave the repo holding a foreign config. Its gate is the one-pass SET, not
	 * the drift, which a foreign config legitimately brings.
	 */
	private function fmtXconfig(): Outcome {
		final run: XconfigRun = XconfigFmt.xconfigRun(hxq, _plan.repo, workFile('xconfig'), null);
		for (line in run.shown) Sys.println(line);
		final failure: Null<XconfigFailure> = XconfigFmt.xconfigVerdict(run, XconfigFmt.XCONFIG_ONE_PASS, []);
		if (failure == null) return Passed;
		for (line in failure.detail) Sys.println(line);
		return Failed(failure.line);
	}

	/**
	 * The static-target probe (`JvmProbeRow`): its compile when the core moved since the base, the whole probe in a full battery.
	 */
	private function jvmProbe(): Outcome {
		final spawn: ProbeRun = command -> command.run();
		final skip: Null<String> = JvmProbeRow.skip(_plan.repo, _plan.base, _plan.jvmFull, _plan.jvmOff, spawn);
		if (skip != null) return Skipped(skip);
		final run: ProbeRun = JvmProbeRow.keeping(spawn, Sys.print);
		if (!_plan.jvmFull) return JvmProbeRow.compiled(_plan.repo, run, _summary.detail);
		final queue: Null<String> = _plan.queue;
		final filing: Null<RedFiling> = queue == null
			? null : { queue: queue, sink: LandProbeFold.filing(LessonsFile.queueCli(), queue), head: _plan.head };
		return JvmProbeRow.full(_plan.repo, run, filing, _summary.detail);
	}

	/**
	 * The compiler's verdict on the tree and its typed facts, stored from one compile under a fingerprint of the compile input
	 * so the lint step reuses both instead of compiling again. Not a gate: the lint step fails on the same verdict, with the
	 * compiler's error. Where memory is bounded its compiles are bounded as a lint's are.
	 */
	private function oracle(): Outcome {
		final run: Result = LintHeap.spawn(hxq(['oracle', '--facts', 'src'])).run();
		File.saveContent(workFile('oracle.log'), run.out + run.err);
		return Passed;
	}

	/**
	 * The lint of the files `LintScope` names for this landing (the whole of `GateTree.TREE_SCOPE` when the scope is null), with the
	 * base's findings carried for every other file, and of the client tree, at once. A whole one is offered as the base lint of the next
	 * gate on this commit, and a green one as the commit's lint verdict, which `dev post-land` then does not read again; a carried
	 * report never is. A scoped lint whose base left no report to carry did not run, whatever it found itself.
	 */
	private function lint(): Outcome {
		final client: Null<String> = _plan.client;
		final scope: Null<Array<String>> = _base.lintScope();
		final args: Null<Array<String>> = LintScope.lintArgs(scope);
		final ownHeap: String = workFile('lint-heap');
		final clientHeap: String = workFile('lint-heap-client');
		final jobs: Array<Command> = args == null ? [] : [LintHeap.measured(LintHeap.spawn(hxq(args)), _plan.repo, ownHeap)];
		final own: Int = jobs.length;
		if (client != null)
			jobs.push(LintHeap.measured(
				LintHeap.spawn(hxq(['lint', '--format', 'json', '--all', Path.join([client, 'src'])])), _plan.repo, clientHeap
			));
		final began: Float = Sys.time();
		final runs: Array<Result> = jobs.length == 0 ? [] : Pool.of(jobs.length).run(jobs);
		final wallMs: Float = (Sys.time() - began) * MS_PER_SECOND;
		final why: Array<String> = LintHeapLedger.under(_plan.cache).recorded([
			{ source: LintHeapLedger.BATTERY, out: ownHeap },
			{ source: LintHeapLedger.BATTERY_CLIENT, out: clientHeap }
		], { tree: _plan.repo, sha: _plan.head, wallMs: wallMs }, _summary.detail);
		final report: Null<Result> = own == 0 ? null : runs[0];
		final text: String = report?.out ?? '[]';
		final carriedReport: CarriedLint = _base.carry(scope, text, () -> hxq(LintScope.RULE_LISTING).run().out, _summary.waited);
		final whole: Null<String> = carriedReport.report;
		if (scope != null) _summary.detail('lint scoped to ${scope.length} file(s), the rest is ${_plan.base ?? 'the base'}\'s');
		if (carriedReport.why != null) why.push(carriedReport.why);
		File.saveContent(workFile('lint-anyparse.json'), whole ?? text);
		if (whole != null && isJson(whole)) _readings[LINTED] = 1;
		if (report != null) {
			if (scope == null) {
				final kept: Null<String> = BaseLint.offer(_plan.repo, report, _plan.cache, why.length == 0);
				Sys.println('battery: ${BaseBranch.offered(BaseLint.ROW, kept)}');
			}
			if (!report.ok) {
				Sys.print(report.err);
				why.push('lint of ${GateTree.TREE_SCOPE.join('+')} ${LintHeap.endOf(report)}');
			}
		}
		// the client's lint is the job after the project's own, so there is none without a client
		final clientRun: Null<Result> = runs[own];
		if (clientRun != null) {
			File.saveContent(workFile('lint-client.json'), clientRun.out);
			if (isJson(clientRun.out)) _readings[CLIENT_LINTED] = 1;
			if (!clientRun.ok) {
				Sys.print(clientRun.err);
				why.push('lint of $client/src ${LintHeap.endOf(clientRun)}');
			}
		}
		final absent: Null<String> = carriedReport.absent;
		if (absent != null) return NotRun(why.concat([absent]).join('; '));
		return why.length == 0 ? Passed : Failed(why.join('; '));
	}

	/**
	 * Each lint against the base's snapshot through `lint-diff`, whose exit 1 is movement (waived by `--allow-blast`, the
	 * flag for a slice that adds code) and 2 a comparison that could not run, which no flag waives.
	 */
	private function blast(): Outcome {
		final unread: Null<String> = _base.await(_summary.waited);
		if (unread != null) return NotRun(unread);
		final runs: Array<BlastRun> = [];
		final arms: Array<BlastArm> = [{ label: 'anyparse', root: _plan.repo, snapshot: LintScope.snapshotName() }];
		final client: Null<String> = _plan.client;
		if (client != null) {
			final root: String = client;
			arms.push({ label: 'client', root: root, snapshot: LintScope.CLIENT_SNAPSHOT });
		}
		for (arm in arms) {
			final old: Null<String> = _base.file(arm.snapshot);
			if (old == null) {
				Sys.println('blast ${arm.label}: no cached baseline at ${_plan.base ?? ''} — nothing to compare');
				continue;
			}
			final diff: Result = hxq([
				'lint-diff',
				'--old',
				old,
				'--new',
				workFile('lint-${arm.label}.json'),
				'--root',
				arm.root,
				'--label',
				arm.label
			]).run();
			Sys.print(diff.out + diff.err);
			runs.push({ label: arm.label, status: diff.status });
		}
		return blastOutcome(runs, _plan.allowBlast, _plan.base);
	}

	/** Where the branch running `rows` leaves its report. */
	private function branchReport(rows: Array<String>): String {
		return workFile('branch-${rows[0].replace(' ', '-')}.json');
	}

	/** A row the gate of the same tree already passed: the suite's counts are the gate's, so the snapshot keeps them. */
	private function reusedRow(name: String, gate: GateRecord): Outcome {
		final judged: String = 'reused gate ${GateTree.short(gate.tree)}';
		if (name != SUITE_ROW) return Skipped(judged);
		takeCounts(_readings, gate, _plan.only);
		_suiteGreen = true;
		return Skipped('$judged: ${gate.tests} tests / ${gate.assertions} assertions');
	}

	/** The `sweep` words that read this run's corpus snapshot: the gate's copy when the gate stands for the corpus row. */
	private function sweepRead(): Array<String> {
		final recorded: Null<String> = _plan.gate?.sweep;
		return recorded != null && (_plan.reused ?? []).contains(CORPUS_ROW) ? ['sweep', '--file', recorded] : ['sweep'];
	}

	/**
	 * The suite row of a land that ran only the classes its change reaches: no monolith cross-check, and no totals of the whole
	 * suite, which only the whole run beside it can give.
	 */
	private function impactSuite(only: Array<String>): Outcome {
		_readings[IMPACT] = only.length;
		_suiteGreen = true;
		if (only.length == 0) return Skipped('impact — no test class depends on the change');
		var totals: Null<Tally> = null;
		var failing: Array<String> = [];
		var whole: Bool = false;
		final ran: ShardRun = Shard.run({
			repo: _plan.repo,
			testJs: Path.join([_plan.repo, 'bin/test.js']),
			shards: BatteryBranch.suiteShards(_plan.ownLease, true, PoolLease.threads(), _plan.shards),
			verify: false,
			expect: null,
			planOnly: false,
			keep: false,
			timings: null,
			fixtureCache: Shard.fixtureCacheOfEnv(),
			print: Sys.println,
			warn: Sys.println,
			counted: sum -> totals = sum,
			failing: names -> failing = names,
			wholeRed: named -> whole = named,
			only: only
		});
		final killed: Null<String> = ran.killed;
		if (killed != null) {
			_suiteGreen = false;
			return NotRun('the impact suite did not finish: $killed');
		}
		final sum: Null<Tally> = totals;
		if (sum == null || sum.tests == 0) {
			_suiteGreen = false;
			return Failed('impact — ${ran.signalled ?? 'the ${only.length} selected class(es) counted no tests'}');
		}
		_readings[IMPACT_TESTS] = sum.tests;
		_readings[IMPACT_ASSERTIONS] = sum.assertions;
		_summary.detail('impact — ${only.length} class(es), ${sum.tests} tests / ${sum.assertions} assertions');
		_suiteGreen = ran.status == 0;
		if (!_suiteGreen) Sys.print(LandRedOwner.suiteFilesLine(failing, whole));
		return RedOnBase.after(
			_suiteGreen ? Passed : BatteryBranch.notGreen('the impact suite', ran),
			() -> RedOnBase.suite(RedOnBase.requestFor(_plan, SUITE_ROW, _mode), failing)
		);
	}

	/**
	 * The squash row: formatting the squashed tree must give the formatted tree, but for the files `SquashCensus` files; a file
	 * joining them fails the row, and the corpus fork's `src` is judged the same way when the fork is named.
	 */
	private function fmtSquash(): Outcome {
		final root: String = workFile('squash');
		final verdict: SquashVerdict = SquashCensus.standing(hxq, _plan.repo, Sys.getEnv(GateTree.FORK_VAR), root);
		for (line in verdict.detail) Sys.println(line);
		if (verdict.files.length > 0) Sys.println(LandRedOwner.filesLine(verdict.files));
		final failure: Null<String> = verdict.failure;
		return failure == null ? Passed : Failed(failure);
	}

	/** The threads every branch but the suite's holds while the battery runs — what a held lease's suite leaves them. */
	public static inline function lightThreads(client: Bool): Int {
		return Branches.light(branches(), rows -> branchThreads(rows, true, client));
	}

	/** The snapshot of HEAD's first parent in `repo`, or null at a root commit. */
	public static inline function defaultBase(repo: String): Null<String> {
		return keyOf(repo, 'HEAD^');
	}

	/**
	 * The branches, all at once, each running its steps in order: a step reads what the one before it wrote. The kit probes read
	 * nothing of the oracle's branch, so they run beside it rather than after its lint, the longest row of a battery that runs no
	 * whole suite. The workflows step loads the candidate tree's workflow files, so a merge that made a file neither side had is judged
	 * before main moves.
	 */
	public static function branches(): Array<Array<String>> {
		return [
			[SUITE_ROW, CORPUS_ROW],
			['fmt', 'fmt xconfig', 'fmt squash'],
			['typer probes', 'jvm probe', 'kit probes', 'workflows'],
			['oracle', 'lint', 'blast']
		];
	}

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		final rows: Null<String> = args.option('--rows');
		final planFile: Null<String> = args.option('--plan');
		if (rows != null) {
			args.done();
			if (planFile == null) throw new UsageError('--rows needs --plan');
			final plan: BatteryPlan = BatteryPlanParser.parse(File.getContent(planFile));
			return new Battery(plan, Unpooled).runBranch(rows.split(','));
		}
		final shards: Int = shardCount(args.option('-n') ?? args.option('--shards') ?? '${Shard.DEFAULT_SHARDS}');
		final baseOption: Null<String> = args.option('--base');
		final noBase: Bool = args.flag('--no-base');
		final signalFile: Null<String> = args.option('--base-signal');
		final cacheOption: Null<String> = args.option('--cache');
		final clientOption: Null<String> = args.option('--client');
		final snapshot: Bool = args.flag('--snapshot');
		final noClient: Bool = args.flag('--no-client');
		final allowBlast: Bool = args.flag('--allow-blast');
		final allow: Array<String> = args.options('--allow');
		final keep: Bool = args.flag('--keep');
		final ask: BatteryAsk = new BatteryAsk(args);
		final onlyFile: Null<String> = args.option('--only');
		final ledger: Null<String> = BatteryBranch.ledgerOf(args);
		final repo: String = Repo.resolve(args.option('--repo'));
		args.done();
		for (name in allow) if (!rowNames().contains(name))
			throw new UsageError('--allow names no battery row: \'$name\' (rows: ${rowNames().join(', ')})');

		if ((Sys.getEnv('ANYPARSE_HXFORMAT_FORK') ?? '') == '') {
			// the corpus layer skips in silence without it, and "corpus clean" must never read like "corpus not run"
			Sys.stderr().writeString('dev battery: ANYPARSE_HXFORMAT_FORK is unset — the corpus layer would skip silently\n');
			return 2;
		}
		final cacheDir: String = cacheOption ?? Land.cacheDir(Sys.getEnv);
		// created before it is resolved: a full path is a real path, and a directory that does not exist has none
		FileSystem.createDirectory(cacheDir);
		final cache: String = FileSystem.fullPath(cacheDir);
		final base: Null<String> = baseOf(baseOption, noBase, repo);
		final arrival: Null<BaseSignal> = BaseSnapshot.signalOf(signalFile, base, Date.now().getTime());
		final dirs: TmpLifecycle = TmpLifecycle.fromEnv();
		final work: String = dirs.claimAfterSweep(WORK_PREFIX, repo);
		final mode: LeaseMode = Lease.ofEnvironment();
		final offer: GateOffer = GateReuse.offer(ask, repo, Sys.println);
		final plan: BatteryPlan = {
			repo: repo,
			work: work,
			cache: cache,
			head: cmd('git -C $repo rev-parse --short=$KEY_LENGTH HEAD').text().trim(),
			base: base,
			arrival: arrival,
			baseSuite: base == null ? null : suiteCounts(Path.join([cache, '$base-suite.txt'])),
			only: onlyFile == null ? null : File.getContent(onlyFile).split('\n').filter(line -> line != ''),
			shards: shards,
			quick: ask.quick,
			snapshot: snapshot,
			allowBlast: allowBlast,
			allow: allow,
			client: clientTree(clientOption, noClient),
			jvmOff: ask.jvmOff,
			jvmFull: ask.jvmFull,
			queue: ask.queue,
			lintScope: LintScope.ofImpact(repo, base, onlyFile != null),
			run: Branches.newRunId(),
			ownLease: mode.match(Own(_, _)),
			gate: offer.gate,
			reused: offer.rows,
			ledger: ledger
		};
		final status: Int = try {
			new Battery(plan, mode).drive();
		} catch (exception: Exception) {
			Sys.stderr().writeString('dev battery: logs kept in $work\n');
			throw exception;
		};
		release(dirs, work, repo, status == 0 && !keep, keep);
		return status;
	}

	/** Every row the battery reports, by the name `--allow` takes. */
	public static function rowNames(): Array<String> {
		return [ for (rows in branches()) for (row in rows) row ];
	}

	/**
	 * The snapshot key of `rev` in `repo`, or null when it names no commit. Whatever else the cache holds — a run of another
	 * tree, a worker's gate — is never a baseline: a snapshot compares the tree it was taken of.
	 */
	public static function keyOf(repo: String, rev: String): Null<String> {
		final run: Result = cmd('git -C $repo rev-parse --verify --quiet --short=$KEY_LENGTH $rev^{commit}').run();
		return run.ok ? run.out.trim() : null;
	}

	/**
	 * The baseline of a run: `named` (`--base`), none at all (`--no-base`, for the run that makes a snapshot and compares
	 * nothing), else the snapshot of HEAD's first parent, the commit a landing merged onto.
	 */
	public static function baseOf(named: Null<String>, none: Bool, repo: String): Null<String> {
		if (none && named != null) throw new UsageError('pass --base or --no-base, not both');
		return none ? null : named ?? defaultBase(repo);
	}

	/** The two counts of a snapshot's suite line at `file` (tests, assertions), or null when there is none. */
	public static function suiteCounts(file: String): Null<Array<Int>> {
		if (!FileSystem.exists(file)) return null;
		final words: Array<String> = ~/\s+/g.split(File.getContent(file).trim());
		final tests: Null<Int> = Std.parseInt(words[0] ?? '');
		final assertions: Null<Int> = Std.parseInt(words[1] ?? '');
		return tests == null || assertions == null ? null : [tests, assertions];
	}

	/** The pass, fail and skip-parse counts of a sweep's summary line in `text`; zeros when it has none. */
	public static function sweepCounts(text: String): Array<Int> {
		final counts: Array<Int> = [0, 0, 0];
		final names: Array<String> = ['pass', 'fail', 'skip-parse'];
		for (line in text.split('\n')) if (line.indexOf('pass /') >= 0) {
			final words: Array<String> = ~/\s+/g.split(line.trim());
			for (i in 0...words.length - 1) {
				final slot: Int = names.indexOf(words[i + 1]);
				if (slot >= 0) counts[slot] = Std.parseInt(words[i]) ?? 0;
			}
		}
		return counts;
	}

	/** Whether the sweep in `text` reports more failures than its base: `sweep` signs the delta, `+N` for a regression. */
	public static function corpusRegressed(text: String): Bool {
		return ~/Δfail \+[1-9]/.match(text);
	}

	/**
	 * The blast step's verdict from the `lint-diff` exit status of each compared snapshot (`runs`), against `base`: none compared
	 * is a skip; 1 is movement, which `allowBlast` waives; any other status is a comparison that could not run, which nothing waives.
	 */
	public static function blastOutcome(runs: Array<BlastRun>, allowBlast: Bool, base: Null<String>): Outcome {
		if (runs.length == 0) return Skipped('no cached baseline at ${base ?? '<none>'} — run --snapshot to make one');
		final why: Array<String> = [];
		var changed: Bool = false;
		for (run in runs) switch run.status {
			case 0:
			case 1:
				changed = true;
			case status:
				why.push('lint-diff could not compare the ${run.label} snapshots (exit $status) — the blast gate did not run');
		}
		if (changed && !allowBlast) why.push('the blast radius changed — explain each line above, then re-run with --allow-blast');
		return why.length == 0 ? Passed : Failed(why.join('; '));
	}

	/**
	 * The suite and corpus lines that close a run, from the branches' `readings`: the suite beside the base's counts when
	 * there is a base `baseSuite`, the corpus as `not run` when no sweep was read.
	 */
	public static function totalsLines(readings: Map<String, Int>, base: Null<String>, baseSuite: Null<Array<Int>>): Array<String> {
		final tests: Int = readings[TESTS] ?? 0;
		final assertions: Int = readings[ASSERTIONS] ?? 0;
		final suite: String = 'suite  $tests tests / $assertions assertions';
		final lines: Array<String> = [];
		if (readings.exists(IMPACT)) {
			lines.push(
				'suite  impact — ${readings[IMPACT]} class(es), ${readings[IMPACT_TESTS] ?? 0} tests / ${readings[IMPACT_ASSERTIONS] ?? 0} '
				+ 'assertions (the whole suite runs after the land)'
			);
		} else if (baseSuite == null || baseSuite[0] <= 0) {
			lines.push(suite);
		} else {
			final delta: String = '${GateTree.signed(tests - baseSuite[0])} / ${GateTree.signed(assertions - baseSuite[1])}';
			lines.push('$suite (base $base: ${baseSuite[0]} / ${baseSuite[1]}, delta $delta)');
		}
		lines.push(
			readings.exists(SWEEP_PASS)
				? 'corpus ${readings[SWEEP_PASS]} pass / ${readings[SWEEP_FAIL]} fail / ${readings[SWEEP_SKIP]} skip-parse'
				: 'corpus not run'
		);
		return lines;
	}

	/**
	 * The snapshot of the commit `head` in `cache`, from what this run read: a file is written only when its row produced its
	 * reading, whatever the verdict was; a row that read nothing leaves the commit's earlier file in place, since a weaker
	 * reading never replaces a kept one. The suite's counts file goes last — it is what says a snapshot exists.
	 * `saveSweep` writes the corpus sweep to the file it is given. An impact run takes the rest from the snapshot `carried`, so it
	 * leaves none when that one never came (`unread`). Answers why it could not be written, or null.
	 */
	public static function keepSnapshot(
		cache: String, head: String, work: String, readings: Map<String, Int>, saveSweep: String -> Result, ?carried: String,
		?unread: String
	): Null<String> {
		final key: String = Path.join([cache, head]);
		final lint: String = Path.join([work, 'lint-anyparse.json']);
		if (readings.exists(LINTED) && FileSystem.exists(lint)) File.copy(lint, '$key-${LintScope.snapshotName()}');
		final client: String = Path.join([work, 'lint-client.json']);
		if (readings.exists(CLIENT_LINTED) && FileSystem.exists(client)) File.copy(client, '$key-${LintScope.CLIENT_SNAPSHOT}');
		if (readings.exists(SWEEP_PASS)) {
			final save: Result = saveSweep('$key-sweep.json');
			if (!save.ok) return 'the corpus sweep could not be saved: ${save.firstError()}';
		}
		if (readings.exists(TESTS)) File.saveContent('$key-suite.txt', '${readings[TESTS] ?? 0} ${readings[ASSERTIONS] ?? 0}\n');
		if (!readings.exists(IMPACT) || carried == null) return null;
		if (unread != null) return 'nothing to carry from the base $carried: $unread';
		carryOver(Path.join([cache, carried]), key, readings.exists(SWEEP_PASS));
		return null;
	}

	/**
	 * The line that opens a run: the snapshot it compares against, where
	 * it is still to come from (`arrival`), or why it compares nothing.
	 */
	public static function startLine(repo: String, head: String, base: Null<String>, cache: String, ?arrival: BaseSignal): String {
		final opening: String = 'battery: repo $repo at $head, ';
		return if (base == null)
			'${opening}no cached baseline (first run — use --snapshot)'
		else if (arrival != null)
			'${opening}comparing against $base once ${arrival.file} says its snapshot is complete'
		else if (FileSystem.exists(Path.join([cache, '$base-suite.txt'])))
			'${opening}comparing against $base'
		else
			'${opening}base $base has no snapshot — nothing compared';
	}

	/**
	 * The threads the branch running `rows` holds: null for the quick suite's, which takes what the others leave under a held lease
	 * and asks up to `Branches.heavyShare` on its own, and one for a full
	 * run's, whose one shard is the monolith run (`BatteryBranch.suiteShards`); one for each other but the oracle branch, which
	 * holds `ORACLE_THREADS`, and one more when the run has a `client` tree, whose lint runs beside the project's; the probes
	 * branch runs its kit probes on its one (`BatteryBranch.kitThreads`).
	 */
	public static function branchThreads(rows: Array<String>, quick: Bool, client: Bool): Null<Int> {
		return switch rows[0] {
			case SUITE_ROW: quick ? null : 1;
			case 'oracle': client ? ORACLE_THREADS + 1 : ORACLE_THREADS;
			case _: 1;
		};
	}

	/**
	 * What an impact run could not measure, taken from the snapshot it compared with: the sweep (no corpus case ran, so the
	 * corpus is the base's) and provisionally the suite counts, which the whole suite after the land rewrites. `whole` carries the
	 * lint snapshots too, for a commit whose tree no test tells from the one the snapshot was taken of. A snapshot with no suite
	 * line does not exist for the next land, which would then measure its base in full.
	 */
	public static function carryOver(from: String, to: String, swept: Bool, whole: Bool = false): Void {
		if (whole) for (
			suffix in [
				'-${LintScope.snapshotName()}',
				'-${LintScope.CLIENT_SNAPSHOT}',
				LandRedOwner.ROWS_SUFFIX
			]
		) if (FileSystem.exists('$from$suffix')) File.copy('$from$suffix', '$to$suffix');
		if (!swept && FileSystem.exists('$from-sweep.json')) File.copy('$from-sweep.json', '$to-sweep.json');
		if (FileSystem.exists('$from-suite.txt')) File.copy('$from-suite.txt', '$to-suite.txt');
	}

	/**
	 * The client tree a run lints beside the project, as a full path: the one `given` names, else `ANYPARSE_CLIENT_TREE`'s, when it
	 * has a `src` to lint; null under `none` (`--no-client`) or without one.
	 */
	public static function clientTree(given: Null<String>, none: Bool): Null<String> {
		final named: Null<String> = none ? null : given ?? Sys.getEnv('ANYPARSE_CLIENT_TREE');
		return named != null && named != '' && FileSystem.isDirectory(Path.join([named, 'src'])) ? FileSystem.fullPath(named) : null;
	}

	/**
	 * The suite counts of `gate` as this run's `readings`: the whole suite's, or those of the classes `only` of an impact run,
	 * which a snapshot must never keep as the whole suite's.
	 */
	public static function takeCounts(readings: Map<String, Int>, gate: GateRecord, only: Null<Array<String>>): Void {
		final whole: Bool = gate.impact == null;
		readings[whole ? TESTS : IMPACT_TESTS] = gate.tests;
		readings[whole ? ASSERTIONS : IMPACT_ASSERTIONS] = gate.assertions;
		if (!whole) readings[IMPACT] = only?.length ?? 0;
	}

	/**
	 * `outcome` of the gate or battery row `name`, passed when it failed and `allow` names the row, which is then said on `note`; a
	 * row that did not run is never waived.
	 */
	public static function waive(name: String, allow: Array<String>, outcome: Outcome, note: String -> Void): Outcome {
		return switch outcome {
			case Failed(why) if (allow.contains(name)):
				note('allowed: $why');
				Passed;
			case other: other;
		};
	}

	/** The shard count `text` names; anything but a positive integer is a usage error. */
	private static function shardCount(text: String): Int {
		final shards: Null<Int> = Std.parseInt(text);
		if (shards == null || '$shards' != text || shards < 1) throw new UsageError('-n expects a positive integer, got \'$text\'');
		return shards;
	}

	/**
	 * The work directory `work` removed when `discard`, else kept with its path printed. Only an explicit `keep` outlives the
	 * startup sweep; a red run's directory ages out like a crashed one's.
	 */
	private static function release(dirs: TmpLifecycle, work: String, repo: String, discard: Bool, keep: Bool): Void {
		if (discard) {
			final refused: Null<String> = dirs.discard(work, repo);
			if (refused != null) Sys.stderr().writeString('dev battery: $refused\n');
			return;
		}
		if (keep) dirs.markKeep(work);
		Sys.stderr().writeString('dev battery: logs kept in $work\n');
	}

	/** `elapsed` seconds to a tenth, with an `s`. */
	private static function seconds(elapsed: Float): String {
		return '${Math.round(elapsed * Summary.TENTHS_PER_SECOND) / Summary.TENTHS_PER_SECOND}s';
	}

	/** Whether `text` is a parseable JSON document: the lint prints one only when it ran to its end. */
	private static function isJson(text: String): Bool {
		try {
			JValueParser.parse(text);
			return true;
		} catch (_: Exception) {
			return false;
		}
	}

}
