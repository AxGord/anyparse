package dev;

import anyparse.core.PoolLease;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JsonFormat;
import dev.ArmRegistry.ArmRegistryError;
import dev.BaseBranch.BaseGot;
import dev.GateArms.ArmPlan;
import dev.GateTree.GateOptions;
import dev.Shard.ShardRun;
import dev.Shard.Tally;
import dev.SuiteImpact.DeclaredTypes;
import dev.SuiteImpact.ImpactSource;
import dev.SuiteImpact.SuiteScope;
import dev.SuiteReuse.SuiteSplit;
import dev.XconfigFmt.XconfigStand;
import devkit.Args;
import devkit.Branches;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.CpuMeter;
import devkit.Excerpt;
import devkit.Lease;
import devkit.LeaseHistory;
import devkit.Pool;
import devkit.Result;
import devkit.Summary;
import devkit.TempDir;
import haxe.Timer;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;

/** What the threads of a slice gate's branches depend on (`SliceGate.demandOf`). */
typedef GateDemand = {

	/** Whether the run is a `--baseline` one. */
	final recording: Bool;

	/** The infra trees the run was given. */
	final infra: Int;

	/** Whether the slice touched a `.hx` file, which the lint row lints at the base and now. */
	final touchedHx: Bool;

	final jvmMoved: Bool;

	/** Whether the engine or a probe kit moved, so the kits row runs (`KitsRow.reached`). */
	final kitsMoved: Bool;

	/** Whether the engine, a probe project or the harness moved, so the typer probes row runs (`TyperProbesRow.reached`). */
	final typerMoved: Bool;

	/** The infra trees of the baseline when rule code moved, or null when INFRA gate 4 does not run. */
	final ruleInfra: Null<Int>;

}

/**
 * `dev slice-gate <worktree>` — every gate a worker's slice must pass, as ONE command whose report is one row per gate
 * and a verdict, a failed row quoting its first error (docs/testing.md § "The slice gate"). `--baseline`, run once on the
 * untouched worktree, records what the gates later compare with: the base commit, the registry counts, the whole-tree
 * lint, the infra trees' lint and the frozen trees' snapshots (`FrozenSnapshot`); the base suite's counts and corpus snapshot are read
 * by a branch of the first whole-suite gate that compares with them (`BaseSuite`). The rows run as
 * branches at once (`devkit.Branches`, each branch a `--rows` process of this tool): a run its caller gave a pool lease
 * splits that lease among them, and a run without one, inside a workflow, lets the build and each branch take a lease of
 * their own (`devkit.Lease`). Everything it writes goes to `<worktree>-logs/slice-gate/`, never into the worktree.
 */
@:nullSafety(Strict) final class SliceGate {

	public static inline final USAGE: String = 'usage: dev slice-gate <worktree> [--baseline [--frozen <dir>]... [--infra-tree <dir>]...] '
		+ '[--arm <NAME>]... [--allow-arm <NAME>]... [--no-arms] [--allow <gate>]... [--logs <dir>] | <worktree> --mutants [--logs <dir>]';

	/** The most threads the arms phase takes. */
	public static inline final ARMS_THREADS: Int = 3;

	/**
	 * The threads the lint row holds for its pair of lints (the touched files now and at the base).
	 */
	public static inline final LINT_THREADS: Int = 3;

	/** The threads the base lint branch holds: one serial lint of the whole base tree. */
	public static inline final BASE_LINT_THREADS: Int = 1;

	/** The row the arms phase runs. */
	public static inline final ARMS_ROW: String = 'arms';

	/** The blocking verdict on generated mutants, run beside the suite. */
	public static inline final AUTO_ROW: String = 'mutation-auto';

	/** The environment variable that names the script the branches run instead of this tool's own: a test's stand-in. */
	public static final SELF_VAR: String = 'SLICE_GATE_SELF';

	/** The file of the logs that keeps the table a run printed (not `table.txt`, which the workflows redirect the gate's stdout into). */
	public static final TABLE_FILE: String = 'printed-table.txt';

	/**
	 * The branches of a gate run, all at once, each running its rows in order: `corpus` reads the sweep `suite` wrote; the
	 * short rows share one branch, so they hold one thread between them. `arms` is not among them: it is the phase
	 * that runs before them (`ARMS_BRANCHES`). A whole-suite gate whose base suite is not yet read adds the `base` branch beside them
	 * (`BaseSuite.plan`): the suite row and the corpus row wait for it where they need the base; a gate whose `infra4` row will
	 * compare with a base lint not yet kept adds the `base-lint` branch (`BaseLint.plan`), and that row waits for it.
	 */
	public static final GATE_BRANCHES: Array<Array<String>> = [
		['suite', 'corpus'],
		['mutation-auto'],
		['lists', 'fmt', 'scrub', 'artifacts', 'claude-md', 'reach', 'workflows'],
		['lint'],
		['jvm'],
		['infra4'],
		['kits'],
		['typer probes']
	];

	/**
	 * The phase before every other branch starts: the arms row alone, on a lease of its own. The kill run is a compile
	 * server and a suite process per job, so it asks for a range from one thread up to `ARMS_THREADS`: it
	 * takes what the pool has free when it starts, its `--jobs` follow the lease granted (never the top
	 * of the range), and the threads go back the moment it ends, instead of keeping a gate's lease for it.
	 */
	public static final ARMS_BRANCHES: Array<Array<String>> = [[ARMS_ROW]];

	/** The registries `bin/test.js` lists, each counted in the lists row. */
	private static final LISTINGS: Array<String> = ['classes', 'pins', 'arms', 'claims', 'dead', 'bases'];

	/** The rows of `GATE_BRANCHES` in table order; `arms` runs before them, `decisions`, `frozen` and `porcelain` follow. */
	private static final GATE_ROWS: Array<String> = [
		'suite',
		'lists',
		'corpus',
		'mutation-auto',
		'fmt',
		'lint',
		'jvm',
		'infra4',
		'scrub',
		'artifacts',
		'claude-md',
		'reach',
		'workflows',
		'kits',
		'typer probes'
	];

	/** The branches of a `--baseline` run; `frozen` follows them. The base tree's lint is no reading of it (`BaseLint`). */
	private static final BASELINE_BRANCHES: Array<Array<String>> = [['lists'], ['infra4']];

	private static final BASELINE_ROWS: Array<String> = ['lists', 'infra4'];

	/** What a branch reads: the suite's counts for the gate record, every registry's for `--baseline`. */
	private final _readings: Map<String, Int> = [];

	private final _started: Float = Timer.stamp();
	private final _gate: GateTree;
	private final _lint: GateLint;

	/** Where the build's and the branches' threads come from. */
	private final _mode: LeaseMode;

	/** The classes this gate's suite ran on, or null when it ran every class or has not run. */
	private var _selected: Null<Array<String>> = null;

	private function new(options: GateOptions, mode: LeaseMode) {
		_gate = new GateTree(options);
		_lint = new GateLint(_gate, true, mode);
		_mode = mode;
	}

	/** The `--baseline` run: build, then record every reading the gate compares with. */
	private function recordBaseline(): Int {
		final title: String = 'slice-gate --baseline ${_gate.tree} @ ${GateTree.short(_gate.base)}';
		final self: String = keepSelf();
		_gate.retireBaseline();
		final key: Null<String> = BaselineCache.keyOfRun(
			_gate.base, _gate.options.infra, _gate.options.allow, _gate.git(['status', '--porcelain']).trim() == '', BaseEngine.toolchain()
		);
		if (!build()) return finish(title);
		final digests: Array<FrozenTree> = _gate.options.frozen.map(live -> FrozenSnapshot.record(FrozenSnapshot.defaultCache(), live));
		final reused: Null<Baseline> = key == null ? null : BaselineCache.restore(BaselineCache.defaultCache(), key, _gate.logs, digests);
		// each snapshot's directory is what a slice reads as its downstream tree, so a reused baseline names it as a fresh one does
		function recordFrozen(): Void {
			gate('frozen', () -> {
				if (digests.length == 0) return Skipped('no --frozen');
				_gate.summary.detail(digests.map(d -> '${d.dir} ${GateTree.short(d.digest)}').join(', '));
				return Passed;
			});
		}
		if (reused != null) {
			final kept: Baseline = reused;
			recordFrozen();
			gate('baseline', () -> {
				File.saveContent(_gate.log(GateTree.BASELINE_FILE), BaselineWriter.write(kept, JsonFormat.instance.defaultWriteOptions));
				_gate.summary.detail('reused the baseline recorded for ${GateTree.short(_gate.base)}, ${GateTree.short(key ?? '')}');
				return Passed;
			});
			return finish(title);
		}
		fanOut(self, BASELINE_BRANCHES, BASELINE_ROWS);
		recordFrozen();
		gate('baseline', () -> {
			final unfit: Array<String> = _gate.summary.unfit();
			if (unfit.length > 0)
				return Failed(GateTree.clip('not recorded: ${unfit.join(', ')} did not pass, so no gate may compare with this run'));
			final lists: JValue = BaselineLists.of(LISTINGS, name -> _readings['list-$name'] ?? 0);
			final record: Baseline = {
				base: _gate.base,

				lists: lists,
				infra: _gate.infraSnapshots(),
				frozen: digests
			};
			File.saveContent(_gate.log(GateTree.BASELINE_FILE), BaselineWriter.write(record, JsonFormat.instance.defaultWriteOptions));
			final entry: Null<String> = key;
			if (entry != null) BaselineCache.store(BaselineCache.defaultCache(), entry, record);
			return Passed;
		});
		return finish(title);
	}

	/** The gate run: every gate against the baseline, one row each. */
	private function check(): Int {
		final head: String = GateTree.short(_gate.git(['rev-parse', 'HEAD']));
		final started: String = GateReuse.treeOf(_gate.tree);
		final title: String =
			'slice-gate ${_gate.tree} @ $head base ${GateTree.short(_gate.base)}: ${_gate.touched.length} file(s) touched';
		final self: String = keepSelf();
		GateReuse.retire(_gate);
		final refusal: Null<String> = registryRefusal();
		if (refusal != null) {
			final why: String = GateTree.clip(refusal);
			_gate.summary.time(ARMS_ROW, () -> Failed(why));
			return finish(title);
		}
		if (!build()) return finish(title);
		final plan: Null<ArmPlan> = armsPlan();
		if (armsPhase(self, plan)) {
			for (name in GATE_ROWS) gate(name, () -> NotRun('not run: arms red'));
		} else {
			final bases: Array<Array<String>> = [];
			if (BaseSuite.plan(_gate, wholeSuite())) bases.push([BaseSuite.ROW]);
			if (BaseLint.plan(_gate)) bases.push([BaseLint.ROW]);
			fanOut(self, GATE_BRANCHES.concat(bases), GATE_ROWS);
			switch plan {
				case Settled(outcome):
					gate(ARMS_ROW, () -> outcome);
				case _:
			}
		}
		gate('decisions', decisionsOutcome);
		gate('frozen', frozenOutcome);
		gate('porcelain', () -> {
			final dirty: Array<String> = _gate.git(['status', '--porcelain']).split('\n').filter(l -> l != '');
			_gate.summary.excerpt(dirty);
			return dirty.length == 0 ? Passed : Failed('${dirty.length} entr(ies), first `${dirty[0]}`');
		});
		GateReuse.keep(_gate, _readings, started);
		return finish(title);
	}

	/**
	 * A `--rows` process: run `rows` in order and leave their steps and readings for the gate that started it. Each row names
	 * itself in the branch's progress file as it starts, and the report is left after every row, so a branch cut for silence
	 * costs only the row it stood in.
	 */
	private function runBranch(rows: Array<String>, pooled: Bool): Int {
		final granted: Null<Int> = _gate.options.threads;
		_gate.options.ownLease = pooled && granted != null;
		for (name in rows) {
			if (name != AUTO_ROW) File.saveContent(branchProgress(rows), name);
			_gate.options.sign = new BranchSign(branchProgress(rows), name);
			final held: Null<Int> = _gate.options.threads;
			gate(name, rowStep(name));
			if (held != null) for (step in _gate.summary.steps()) if (step.name == name) step.threads = held;
			Branches.leave(branchReport(rows), _gate.options.run, _gate.summary, _readings);
		}
		if (pooled && demand(rows) == null) {
			final history: LeaseHistory = LeaseHistory.under(Land.cacheDir(Sys.getEnv));
			Branches.record(history, 'slice-gate ${Path.withoutDirectory(_gate.tree)}', rows, granted, _gate.summary);
		}
		return 0;
	}

	/** The step of the row `name` in this run's mode. */
	private function rowStep(name: String): () -> Outcome {
		final recording: Bool = _gate.options.baseline;
		return switch name {
			case 'suite': suiteOutcome;
			case 'corpus': corpusOutcome;
			case 'base': () -> BaseSuite.branch(_gate, _mode);
			case BaseLint.ROW: BaseLint.branch.bind(_gate);
			case 'lists': recording ? listsRead : listsOutcome;
			case 'lint': _lint.lintOutcome;
			case 'infra4': recording ? _lint.infraBaseline : _lint.infraOutcome;
			case 'fmt': fmtOutcome;
			case 'jvm': jvmOutcome;
			case 'arms': GateArms.outcome.bind(_gate);
			case AUTO_ROW: GateArms.autoOutcome.bind(_gate);
			case 'scrub': ScrubRow.outcome.bind(_gate);
			case 'artifacts': artifactsOutcome;
			case 'claude-md': () -> ClaudeMdRow.outcome(_gate.tree, _gate.base, _gate.touched, _gate.summary);
			case 'reach': () -> ReachRow.outcome(_gate);
			case 'workflows':
				() ->
					WorkflowsRow.reached(_gate.touched)
						? WorkflowsRow.outcome(_gate.tree, Sys.getEnv('WF_PLUGIN_ROOT'), _gate.summary)
						: Skipped('no workflow file changed');
			case 'kits':
				() ->
					KitsRow.reached(_gate.touched)
						? KitsRow.outcome(
							_gate.tree, Probe.GATE_THREADS, _gate.summary,
							lines -> File.saveContent(_gate.log('kits.log'), lines.join('\n') + '\n')
						)
						: Skipped('neither the engine nor a kit changed');
			case 'typer probes':
				() ->
					TyperProbesRow.reached(_gate.touched)
						? TyperProbesRow.outcome(_gate.tree, text -> File.saveContent(_gate.log('typer-probes.log'), '$text\n'))
						: Skipped('neither the engine nor a probe changed');
			case _: () -> NotRun('no row named $name');
		};
	}

	/**
	 * This tool's own script (`SELF_VAR` names another), copied into the logs before the build replaces it: the branches
	 * run the code the gate runs, not the code the slice just built.
	 */
	private function keepSelf(): String {
		final dir: String = _gate.log('rows');
		FileSystem.createDirectory(dir);
		final self: String = Path.join([dir, 'dev.js']);
		File.copy(Sys.getEnv(SELF_VAR) ?? FileSystem.fullPath(js.Node.__filename), self);
		return self;
	}

	/**
	 * Run `branches` at once as `--rows` processes of `self`, their rows in `order`: under a held lease the heavy rows take
	 * what the lease leaves beside the others' `demand` (`Branches.perHeavy`); without one each branch takes its own lease of the
	 * pool, the heavy rows asking up to `Branches.heavyShare`, and one that `GateMemory.leasesItself` starts unleased.
	 */
	private function fanOut(self: String, branches: Array<Array<String>>, order: Array<String>): Void {
		final threads: Null<Int> = switch _mode {
			case Held(held): Branches.perHeavy(held, branches, demand);
			case _: null;
		};
		final alone: Array<String> -> Bool = rows -> GateMemory.leasesItself(_mode, branches, demand, rows);
		final command: Array<String> -> Command = branchCommand(self, threads, alone);
		final leased: Array<String> -> Command = GateMemory.leased(
			_mode, branches, demand, command, 'slice-gate ${Path.withoutDirectory(_gate.tree)}',
			LeaseHistory.under(Land.cacheDir(Sys.getEnv))
		);
		final started: Array<String> -> Command = rows -> alone(rows) ? command(rows) : leased(rows);
		for (name => value in Branches.run(_gate.options.run, branches, order, started, branchReport, _gate.summary))
			_readings[name] = value;
	}

	/**
	 * The arms row, run right after the build and before the fan-out: a branch of its own that takes `armsThreads` of the
	 * caller's lease, or under no lease a pool lease of its own for the phase alone (`armsCommand`). A plan the gate settles
	 * without a run (`--no-arms`, no arm selected) takes no lease and leaves the row to `check`. Answers whether the row ended
	 * red: then the gate is red whatever the other rows say, and `check` starts none of them.
	 */
	private function armsPhase(self: String, plan: Null<ArmPlan>): Bool {
		final tracks: Int = switch plan {
			case Settled(_): return false;
			case Runs(picked, _): GateArms.threadsOf(_gate, picked.fast, GateArms.planLease(_mode, _gate.tree));
			case null: ARMS_THREADS;
		};
		final command: Array<String> -> Command = branchCommand(self, armsThreads(_mode, tracks), _ -> false);
		final label: String = 'slice-gate ${Path.withoutDirectory(_gate.tree)} arms';
		final leased: Array<String> -> Command = rows -> armsCommand(_mode, command(rows), label, tracks);
		for (name => value in Branches.run(_gate.options.run, ARMS_BRANCHES, [ARMS_ROW], leased, branchReport, _gate.summary))
			_readings[name] = value;
		return _gate.summary.unfit().contains(ARMS_ROW);
	}

	/**
	 * The `--rows` process of a branch running `rows`, over the logs' copy `self` of this script, handed `threads`; `alone` says
	 * whether it starts without a lease of its own (`GateMemory.leasesItself`).
	 */
	private function branchCommand(self: String, threads: Null<Int>, alone: Array<String> -> Bool): Array<String> -> Command {
		return rows ->
			Branches.metered(
				BranchWatch.watchBranch(
					Command.of(['node', self, 'slice-gate'].concat(branchArgs(_gate.options, rows, threads)))
						.at(_gate.tree)
						.env('APQ_BIN', _gate.apq()),
					rows, branchProgress(rows), alone(rows)
				),
				branchReport(rows)
			);
	}

	/** The file the branch running `rows` rewrites with the name of each row it starts: a branch that stops rewriting it is stalled. */
	private function branchProgress(rows: Array<String>): String {
		return _gate.branchProgress(rows[0]);
	}

	/** Where the branch running `rows` leaves its report. */
	private function branchReport(rows: Array<String>): String {
		return _gate.branchReport(rows[0]);
	}

	/** The threads the branch running `rows` holds in this run (`demandOf`). */
	private function demand(rows: Array<String>): Null<Int> {
		final baseline: Null<Baseline> = _gate.baseline;
		return demandOf({
			recording: _gate.options.baseline,
			infra: _gate.options.infra.length,
			touchedHx: _gate.touched.exists(f -> f.endsWith('.hx')),
			jvmMoved: _gate.jvmMoved(),
			kitsMoved: KitsRow.reached(_gate.touched),
			typerMoved: TyperProbesRow.reached(_gate.touched),
			ruleInfra: _gate.ruleCodeMoved() && baseline != null ? baseline.infra.length : null
		}, rows);
	}

	/** The build every gate needs: both binaries and the developer CLI, at once. A failure ends the run. */
	private function build(): Bool {
		final outcome: Outcome = _gate.summary.time('build', () -> {
			return switch Binaries.compileWith(_gate.tree, _gate.log('build.log'), [], _mode, _gate.summary.holding) {
				case Failed(why):
					_gate.summary.excerpt(GateExcerpt.compile(File.getContent(_gate.log('build.log'))));
					Failed(GateTree.clip(why));
				case other: other;
			};
		});
		return outcome.match(Passed);
	}

	/** Run the step `name` as `Summary.time` does; a failure of a gate named by `--allow` passes, saying so. */
	private function gate(name: String, step: () -> Outcome): Void {
		_gate.summary.time(name, () -> name == AUTO_ROW ? step() : Battery.waive(name, _gate.options.allow, step(), _gate.summary.detail));
	}

	/** Print the title, the table and the verdict with the run's wall time; answers the exit status. */
	private function finish(title: String): Int {
		Sys.println(title);
		final table: String = _gate.summary.table();
		Sys.println(table);
		File.saveContent(_gate.log(TABLE_FILE), '$table\n');
		final excerpts: String = _gate.summary.excerpts();
		if (excerpts != '') Sys.println(excerpts);
		final passed: Bool = _gate.summary.passed();
		final wall: String = '${Math.round(Timer.stamp() - _started)}s${_gate.summary.waitedSuffix()}';
		Sys.println(passed ? 'slice-gate: PASS in $wall' : 'slice-gate: FAIL in $wall — logs ${_gate.logs}');
		return passed ? 0 : 1;
	}

	/**
	 * The suite row: `dev shard` over the heavy rows' threads (its own default outside a lease), green and counted. A check runs
	 * only the classes its change reaches (`SuiteImpact`), or every class when no text dependency bounds the change, and says
	 * which; only a whole run is set beside the base's counts (`BaseSuite`).
	 */
	private function suiteOutcome(): Outcome {
		GateTree.clearSnapshotIn(_gate.tree);
		final sources: Array<ImpactSource> = SuiteImpact.sourcesOf(_gate.tree);
		final entries: Map<String, String> = SuiteImpact.entriesOf(_gate.tree);
		final declared: DeclaredTypes = SuiteImpact.declaredTypes(sources);
		final scopeOf: Array<String> -> SuiteScope = touched -> SuiteImpact.scope(sources, entries, touched, declared);
		final scope: SuiteScope = scopeOf(SuiteImpact.touchedSince(_gate.tree, _gate.base));
		final only: Null<Array<String>> = switch scope {
			case Selected(classes), Trimmed(_, classes, _): classes;
			case WholeSuite(_): null;
		};
		final mode: String = switch scope {
			case WholeSuite(why): 'whole suite — $why';
			case Selected(classes): 'impact — ${classes.length} class(es) the change reaches';
			case Trimmed(why, _, left): 'whole suite — ${SuiteImpact.trimmedReading(why, left)}';
		};
		File.saveContent(_gate.log('suite-scope.txt'), [mode].concat(only ?? []).join('\n') + '\n');
		_selected = only;
		if (only != null) _readings[GateReuse.IMPACT] = only.length;
		if (only != null && only.length == 0) return Skipped('impact — no test class depends on the change');
		final split: SuiteSplit = SuiteReuse.ofGate(_gate, only, scopeOf);
		final kept: String = SuiteReuse.note(split);
		if (SuiteReuse.keptEvery(split)) {
			SuiteReuse.ran(_gate.options.logs, only);
			_gate.summary.detail('$mode$kept');
			return Passed;
		}
		final lines: Array<String> = [];
		var totals: Null<Tally> = null;
		final shards: Int = Shard.shardCount(null, _gate.options.threads);
		final ran: ShardRun = Shard.run({
			repo: _gate.tree,
			testJs: Path.join([_gate.tree, 'bin/test.js']),
			shards: shards,
			verify: false,
			expect: null,
			planOnly: false,
			keep: false,
			timings: null,
			fixtureCache: Shard.fixtureCacheOfEnv(),
			print: line -> lines.push(line),
			warn: line -> lines.push(line),
			counted: sum -> totals = sum,
			sign: _gate.options.sign,
			left: GateMemory.shardsLeft(_gate.options),
			only: split.run
		});
		final log: String = _gate.log('suite.log');
		File.saveContent(log, lines.join('\n') + '\n');
		final killed: Null<String> = ran.killed;
		if (killed != null) return NotRun(GateTree.clip('the suite did not finish: $killed — $log'));
		final sum: Null<Tally> = totals;
		if (sum == null || sum.tests == 0) {
			_gate.summary.excerpt(GateExcerpt.suite(lines));
			return Failed(GateTree.clip('no suite totals: ${ran.signalled ?? lines[0] ?? ''} — $log'));
		}
		// a check reads them too: its gate record hands them to a land of the same tree
		_readings['tests'] = sum.tests;
		_readings['assertions'] = sum.assertions;
		final delta: BaseGot<String> = BaseSuite.delta(_gate, _mode, sum, ran.status, only);
		final counts: String = switch delta {
			case Got(note): note;
			case NotGot(_): '';
		};
		_gate.summary.detail(GateTree.clip(
			'${sum.tests} tests / ${sum.assertions} assertions / ${sum.failures}F / ${sum.errors}E$counts, $shards shard(s); $mode$kept'
		));
		if (ran.status == 0) {
			SuiteReuse.ran(_gate.options.logs, only);
			return switch delta {
				case Got(_): Passed;
				case NotGot(why): NotRun(GateTree.clip('green, no base to compare with: $why'));
			};
		}
		_gate.summary.excerpt(GateExcerpt.suite(lines));
		final verdict: String = ran.verdict ?? 'dev shard exited ${ran.status}';
		final locus: Null<String> = ran.locus;
		return Failed(GateTree.clip(locus == null ? verdict : '$verdict — $locus'));
	}

	/** The lists row of `--baseline`: every registry's count, kept for the baseline. */
	private function listsRead(): Outcome {
		final listed: Map<String, Array<String>> = listings();
		for (name in LISTINGS) _readings['list-$name'] = listed[name]?.length ?? 0;
		_gate.summary.detail(LISTINGS.map(name -> '$name ${listed[name]?.length ?? 0}').join(' '));
		return Passed;
	}

	/** The lists row: every registry's count beside the baseline's, and no dead fixture. */
	private function listsOutcome(): Outcome {
		final listed: Map<String, Array<String>> = listings();
		final readings: Array<String> = [ for (name in LISTINGS) {
			final was: Null<Int> = _gate.baseline == null ? null : BaselineLists.count(_gate.baseline.lists, name);
			final now: Int = listed[name]?.length ?? 0;
			was == null || was == now ? '$name $now' : '$name $now (${GateTree.signed(now - was)})';
		} ];
		_gate.summary.detail(readings.join(' '));
		final dead: Array<String> = listed['dead'] ?? [];
		if (dead.length == 0) return Passed;
		_gate.summary.excerpt(dead);
		return Failed('a fixture-named method no runner reaches: `node bin/test.js --list-dead`');
	}

	/** The corpus row: the sweep the suite just wrote against the baseline's snapshot, no fixture moved. */
	private function corpusOutcome(): Outcome {
		final baseline: Null<Baseline> = _gate.baseline;
		if (baseline == null) return NotRun(GateTree.NO_BASELINE);
		if (!GateTree.forkSet()) return NotRun('no corpus: ANYPARSE_HXFORMAT_FORK unset');
		final shortfall: Null<Outcome> = GateTree.corpusShortfall(GateTree.forkProblem(), _gate.snapshotProblem(), _selected);
		if (shortfall != null) return shortfall;
		final sweep: Null<String> = switch BaseSuite.read(_gate, _mode) {
			case Read(base): base.sweep;
			case Unread(why): return NotRun(GateTree.clip('no corpus snapshot of the base: $why'));
		};
		if (sweep == null) return NotRun('no corpus: the base suite ran no corpus case');
		_gate.inTree(cmd('node bin/apq.js sweep --lang haxe --save ${_gate.log(GateReuse.SWEEP)}'));
		final diff: Result = _gate.inTree(cmd('node bin/apq.js sweep --lang haxe --diff $sweep'));
		if (!diff.ok) {
			_gate.summary.excerpt(Excerpt.errors(diff.out + diff.err));
			return Failed(GateTree.quote(diff));
		}
		final line: String = diff.lines().find(l -> l.startsWith('--- sweep --diff')) ?? '';
		_gate.summary.detail(diff.lines()[0] ?? '');
		if (line.indexOf(': 0 fixtures changed') >= 0) return Passed;
		_gate.summary.excerpt(diff.lines().filter(l -> l != line));
		return Failed(GateTree.clip(line));
	}

	/**
	 * The project-config half of the fmt row: no file the writer would rewrite, none needing a second pass, over `GateTree.fmtScope`.
	 */
	private function projectFmtOutcome(): Outcome {
		final scope: Array<String> = GateTree.fmtScope(_gate.touched);
		if (scope.length == 0) return Skipped('no engine or formatter config change, no touched .hx');
		final fmt: Result = _gate.hxq(_gate.tree, ['fmt', '--list', '--one-pass'].concat(scope)).run();
		final line: String = '${fmt.out}\n${fmt.err}'.split('\n').find(l -> l.indexOf('would be rewritten') >= 0) ?? '';
		_gate.summary.detail(line.replace('apq fmt --list: ', ''));
		final listed: Outcome = if (fmt.ok && line.indexOf(': 0 of ') >= 0) {
			Passed;
		} else {
			_gate.summary.excerpt(Excerpt.linesOf('${fmt.out}\n${fmt.err}').filter(l -> l != line));
			Failed(line == '' ? GateTree.quote(fmt) : GateTree.clip(line));
		};
		return ForkFmt.owedBy(_gate.touched)
			? fmtCombined(listed, ForkFmt.outcome(args -> _gate.hxq(_gate.tree, args), _gate.summary))
			: listed;
	}

	/**
	 * The jvm row, for a slice that touched `src/`: the compile of the static-target probe; a full battery runs the rest (`JvmProbeRow`).
	 */
	private function jvmOutcome(): Outcome {
		return JvmProbeRow.gated(_gate.jvmMoved(), _gate.tree, _gate.inTree, _gate.summary, _gate.log('jvm.log'));
	}

	/** The artifacts row: no touched file is build output or over 1 MB, unless `--allow` names its path. */
	private function artifactsOutcome(): Outcome {
		final found: Array<String> = ArtifactRow.offendersAtBase(_gate.tree, _gate.base, _gate.touched, _gate.options.allow);
		_gate.summary.detail('${_gate.touched.length} touched file(s) checked');
		if (found.length == 0) return Passed;
		_gate.summary.excerpt(found);
		return Failed(GateTree.clip('${found.length} artifact(s), first ${found[0]}'));
	}

	/**
	 * The decisions row: every line the slice added to `docs/decisions.md` has the shape `dev decision` writes — one line,
	 * one sentence, ending `→ <ID>`; the first that does not is quoted.
	 */
	private function decisionsOutcome(): Outcome {
		final ledger: String = Decision.LEDGER;
		if (!_gate.touched.contains(ledger)) return Skipped('$ledger untouched');
		final shown: Result = cmd('git -C ${_gate.tree} show ${_gate.base}:$ledger').run();
		final added: Array<String> = Decision.addedLines(shown.ok ? shown.out : '', File.getContent(Path.join([_gate.tree, ledger])));
		for (line in added) {
			final why: Null<String> = Decision.entryProblem(line);
			if (why == null) continue;
			_gate.summary.excerpt([why, line]);
			return Failed(GateTree.clip('$why: $line'));
		}
		_gate.summary.detail('${added.length} new line(s)');
		return Passed;
	}

	/** The frozen row: every snapshot recorded by `--frozen` is still what it was at the baseline; the live tree is never read. */
	private function frozenOutcome(): Outcome {
		final baseline: Null<Baseline> = _gate.baseline;
		if (baseline == null) return NotRun(GateTree.NO_BASELINE);
		if (baseline.frozen.length == 0) return Skipped('none recorded at --baseline');
		final moved: Array<String> = [ for (f in baseline.frozen) if (FrozenSnapshot.digest(f.dir) != f.digest) FrozenSnapshot.change(f) ];
		_gate.summary.detail(baseline.frozen.map(f -> '${Path.withoutDirectory(f.dir)} ${GateTree.short(f.digest)} unchanged').join(', '));
		return moved.length == 0 ? Passed : Failed(moved.join('; '));
	}

	/** The lines of every registry `bin/test.js` lists, all listed at once. */
	private function listings(): Map<String, Array<String>> {
		final runs: Array<Result> = Pool.of(LISTINGS.length)
			.map(LISTINGS, name -> cmd('node bin/test.js --list-$name').at(_gate.tree).env('APQ_BIN', _gate.apq()));
		return [ for (i => name in LISTINGS) name => runs[i].check().lines() ];
	}

	/**
	 * Why the arm registry cannot be read (`ArmRegistryError`: a misplaced arm, a broken document), null when it can or when
	 * `--no-arms` leaves it unread: a registry that does not read ends the gate before the build, unwaivable, so no row
	 * shows it only as branches that never ran.
	 */
	private function registryRefusal(): Null<String> {
		if (_gate.options.noArms) return null;
		return try {
			ArmRegistry.verify(Path.join([_gate.tree, ArmRegistry.DIRECTORY]));
			null;
		} catch (exception: ArmRegistryError) {
			'arm registry unreadable: ${exception.message}';
		};
	}

	/**
	 * The plan of the arms row, null when it cannot be made: that is left to the branch, whose row then says why, so a bad
	 * plan never ends the gate after every other row has run.
	 */
	private function armsPlan(): Null<ArmPlan> {
		var plan: Null<ArmPlan> = null;
		_gate.summary.timeUnlisted(GateArms.PLAN_ROW, () -> {
			_gate.summary.holding(GateArms.planThreads(_mode));
			plan = GateArms.plan(_gate, GateArms.KILL_FLOOR, GateArms.planLease(_mode, _gate.tree));
			return Passed;
		});
		return plan;
	}

	/**
	 * The fmt row: the project-config half, the cross-config half and the moved-files half. A slice that moves a file the vendored
	 * second config needs two rewrites for fails here, not in the battery after the merge.
	 */
	private function fmtOutcome(): Outcome {
		return fmtCombined(
			fmtCombined(projectFmtOutcome(), crossConfigFmtOutcome()),
			MovedFiles.outcome(_gate.tree, _gate.base, _gate.touched, _gate.logs, _gate.summary)
		);
	}

	/**
	 * The cross-config half of the fmt row: the `.hx` files the slice touched, formatted one-pass under the vendored second
	 * config, against the part of `XconfigFmt.XCONFIG_ONE_PASS` they hold.
	 */
	private function crossConfigFmtOutcome(): Outcome {
		final stand: XconfigStand = TempDir.with(
			scratch -> XconfigFmt.gateStand(args -> _gate.hxq(_gate.tree, args), _gate.tree, _gate.touched, scratch.file('xconfig'))
		);
		return switch stand {
			case Skipped: Skipped('no touched .hx');
			case Holds: Passed;
			case Breaks(failure):
				_gate.summary.excerpt(failure.detail);
				Failed(GateTree.clip(failure.line));
		};
	}

	/** Whether the suite row runs every class: no text dependency bounds the slice's change (`SuiteImpact`). */
	private function wholeSuite(): Bool {
		return switch SuiteImpact.ofTree(_gate.tree, _gate.base) {
			case WholeSuite(_): true;
			case Selected(_), Trimmed(_, _, _): false;
		};
	}

	/** The command line of the branch running `rows`: this run's options, the rows, and the heavy rows' threads. */
	public static function branchArgs(options: GateOptions, rows: Array<String>, threads: Null<Int>): Array<String> {
		final args: Array<String> = [
			options.tree,
			'--logs',
			options.logs,
			'--rows',
			rows.join(','),
			'--run',
			options.run
		];
		if (options.baseline) args.push('--baseline');
		for (dir in options.infra) args.push('--infra-tree=$dir');
		for (arm in options.arms) args.push('--arm=$arm');
		for (name in options.allow) args.push('--allow=$name');
		for (arm in options.allowArms) args.push('--allow-arm=$arm');
		if (options.noArms) args.push('--no-arms');
		if (options.mutantsFirst == true) args.push(MutantsFirst.FLAG);
		if (threads != null) args.push('--threads=$threads');
		return args;
	}

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		final baseline: Bool = args.flag('--baseline');
		final noArms: Bool = args.flag('--no-arms');
		final mutantsFirst: Bool = args.flag(MutantsFirst.FLAG);
		final frozen: Array<String> = args.options('--frozen');
		final infra: Array<String> = args.options('--infra-tree');
		final arms: Array<String> = args.options('--arm');
		final allow: Array<String> = args.options('--allow');
		final allowArms: Array<String> = args.options('--allow-arm');
		final logsOption: Null<String> = args.option('--logs');
		final rows: Null<String> = args.option('--rows');
		final threadsOption: Null<String> = args.option('--threads');
		final threads: Null<Int> = Std.parseInt(threadsOption ?? '') ?? (rows == null ? null : PoolLease.threads());
		final run: String = args.option('--run') ?? Branches.newRunId();
		final tree: String = FileSystem.fullPath(args.positionals(['<worktree>'])[0]);
		if (!FileSystem.exists(Path.join([tree, 'tools/dev.hxml']))) throw new UsageError('$tree is not an anyparse tree');
		if (!baseline && frozen.length + infra.length > 0)
			throw new UsageError('--frozen and --infra-tree are recorded by --baseline; the gate reads them from there');
		final logs: String = logsOption ?? Path.join(['${Path.removeTrailingSlashes(tree)}-logs', 'slice-gate']);
		FileSystem.createDirectory(logs);
		final gate: SliceGate = new SliceGate({
			tree: tree,
			logs: FileSystem.fullPath(logs),
			baseline: baseline,
			frozen: frozen.map(FileSystem.fullPath),
			infra: infra.map(FileSystem.fullPath),
			arms: arms,
			allow: allow,
			allowArms: allowArms,
			noArms: noArms,
			mutantsFirst: mutantsFirst,
			threads: threads != null && threads > 0 ? threads : null,
			run: run
		}, leaseModeOf(rows));
		if (rows != null) return gate.runBranch(rows.split(','), threadsOption == null);
		if (baseline) return gate.recordBaseline();
		CpuMeter.begin(Path.join([logs, 'cpu']));
		final code: Int = mutantsFirst
			? MutantsFirst.run(gate._gate, () -> {
				final self: String = gate.keepSelf();
				if (gate.build()) gate.fanOut(self, [[AUTO_ROW]], [AUTO_ROW]);
			})
			: gate.check();
		CpuMeter.end();
		return code;
	}

	/**
	 * The threads the branch running `rows` holds under `facts`: null for the heavy one (the suite), which takes
	 * what the others leave under a held lease and asks up to `Branches.heavyShare` on its own; one for the short rows; the
	 * lint row's `LINT_THREADS` for its two lints (the touched files at the base and now); the base tree's lint, serial,
	 * one; the jvm probe; the typer probes; a lint per tree INFRA gate 4 reads beside
	 * the base tree's, which a `--baseline` run lints in its own row —
	 * each 0 when its rows will skip.
	 */
	public static function demandOf(facts: GateDemand, rows: Array<String>): Null<Int> {
		return switch rows[0] {
			case 'suite', BaseSuite.ROW, AUTO_ROW: null;
			case BaseLint.ROW: BASE_LINT_THREADS;
			case 'lists': facts.recording ? 0 : 1;
			case 'lint': facts.touchedHx ? LINT_THREADS : 0;
			case 'jvm': facts.jvmMoved ? 1 : 0;
			case 'kits': facts.recording || !facts.kitsMoved ? 0 : Probe.GATE_THREADS;
			case 'typer probes': facts.recording || !facts.typerMoved ? 0 : 1;
			case 'infra4': facts.recording ? facts.infra : 1 + (facts.ruleInfra ?? -1);
			case _: 0;
		};
	}

	/**
	 * The lease mode of a run: a `--rows` branch (`rows` given) runs inside the lease its gate took for it, or none, and never
	 * asks the pool itself, but one that `GateLint.leasesItsOwn` reads its environment as the gate does: inside the gate's held
	 * lease it stays there, and a gate that holds none started it unleased, so its heavy commands ask the pool.
	 */
	public static function leaseModeOf(rows: Null<String>): LeaseMode {
		return rows == null || GateLint.leasesItsOwn(rows.split(',')) ? Lease.ofEnvironment() : Unpooled;
	}

	/**
	 * The threads the arms branch takes of a lease its caller `mode` holds: what that
	 * lease has, up to the ask for a kill run of `tracks` tracks (`GateArms.armsAsk`); null
	 * when the caller holds none (the branch's own lease says it).
	 */
	public static function armsThreads(mode: LeaseMode, tracks: Int): Null<Int> {
		return switch mode {
			case Held(held): Std.int(Math.min(held, GateArms.armsAsk(tracks)));
			case _: null;
		};
	}

	/**
	 * `command` of the arms branch as `mode` runs it: under `Own` a lease of its own from one thread up to
	 * the ask for `tracks` tracks (`GateArms.armsAsk`; exactly one thread, with no wait, for one track),
	 * labelled `label`, which goes back to the pool as the arms end; under `Held` and `Unpooled` as it is.
	 */
	public static function armsCommand(mode: LeaseMode, command: Command, label: String, tracks: Int): Command {
		return Lease.take(mode, command, { min: 1, max: GateArms.armsAsk(tracks), processMemory: MutationCheck.JOB_MEMORY_MIB }, label);
	}

	/**
	 * The fmt row from its two halves: the cross-config half only adds to the project half (it skipped is no news; the project half
	 * skipped leaves the cross half's word), and a row
	 * failing both ways says both.
	 */
	public static function fmtCombined(project: Outcome, cross: Outcome): Outcome {
		return switch [project, cross] {
			case [Skipped(_), Skipped(_)]: project;
			case [Skipped(_), _]: cross;
			case [Passed, Skipped(_)]: Passed;
			case [Passed, _]: cross;
			case [Failed(first), Failed(second)]: Failed('$first; $second');
			case _: project;
		};
	}

	/**
	 * The most threads the heavy branch running `rows` asks for: a mutation slot runs suites and a shard parses, so their knees differ.
	 */
	public static function kneeOf(rows: Array<String>): Int {
		return rows[0] == AUTO_ROW ? MutationCheck.SLOT_KNEE : Lease.FAN_OUT_KNEE;
	}

}
