package dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;
import anyparse.grammar.json.JsonFormat;
import anyparse.query.ModulePathTokens;
import anyparse.util.Compare;
import dev.BaseBranch.BaseGot;
import devkit.Command;
import devkit.Excerpt;
import devkit.Lease;
import devkit.MachineMemory;
import devkit.Pool;
import devkit.Result;
import devkit.Summary;
import haxe.Exception;
import haxe.crypto.Sha1;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;

/**
 * A tree INFRA gate 4 lints: how its row names it, what to lint and whether
 * with the oracle, its cache entry and the snapshot it is compared with.
 */
typedef InfraLint = {
	var name: String;
	var tree: String;
	var scope: Array<String>;
	var key: Null<String>;
	var oracle: Bool;
	var snapshot: String;
}

/** What `hxq lint-diff` found moved, and its first added row. */
typedef LintMove = {

	var added: Int;
	var removed: Int;
	var first: String;

	/** Every row of the report for a finding that appeared (`+ …`) or went (`- …`), in print order. */
	var rows: Array<String>;

}

/**
 * The lint rows of a slice gate — `lint` (the touched files against the base) and `infra4` (INFRA gate 4) — and of its
 * `--baseline` (each infra tree by the base engine), every lint of one row at once. A base-side lint is cached in the logs by
 * tree, scope and what the engine is built from, so a later run of the gate on an engine built from the same sources reuses it.
 */
@:nullSafety(Strict) final class GateLint {

	/**
	 * How long one lint of the gate may run (from its lease grant, when it has one) before it is killed: above the process driver's
	 * default for a job that names no limit, which an honest lint of the whole tree reaches on a loaded host, and that default
	 * would otherwise kill a batch of lints whose reports are finished or about to be. The branch limits (`BranchWatch`) cover it.
	 */
	public static inline final LINT_TIMEOUT_MS: Int = 60 * 60 * 1000;

	/** The threads one lint of the infra4 row is leased: a process per tree, as `SliceGate.demandOf` counts the row. */
	private static inline final INFRA_LINT_THREADS: Int = 1;

	/** The MiB the two lints of the lint row hold when they run at once. */
	private static inline final PAIR_MEMORY_MIB: Int = 2 * LintHeap.MEMORY_MIB;

	/** The report of the lint row's touched files in the tree, and of the same files at the base, in the logs. */
	private static final TOUCHED_REPORT: String = 'lint-touched.json';

	private static final REJECTED: String = 'compiler oracle REJECTED ';
	private static final REJECTED_END: String = ' — build does not typecheck';
	private static final TOUCHED_BASE_REPORT: String = 'lint-touched-base.json';

	/** The engine's build flags, which with `src` make it what it is: the shared file and the leaf that adds the codegen flag. */
	private static final ENGINE_FLAGS: Array<String> = ['bin/apq-js-common.hxml', 'bin/apq-js.hxml'];

	private final _gate: GateTree;

	/** What the engine is built from (`engineSources`), or null when no lint is cached. */
	private final _engine: Null<String>;

	/** Whether the lint row's lints run with the compiler oracle: the gate's do, `dev lint-new --no-oracle` is the cheap approximation. */
	private final _oracle: Bool;

	/** Where the infra4 row's lints take their threads: under `Own` each takes a lease of its own (`infraLint`). */
	private final _mode: LeaseMode;

	public function new(gate: GateTree, oracle: Bool = true, ?mode: LeaseMode) {
		_gate = gate;
		_engine = engineSources(gate);
		_oracle = oracle;
		_mode = mode ?? Unpooled;
	}

	/** The infra4 row of `--baseline`: the base engine's lint of every infra tree, all at once. */
	public function infraBaseline(): Outcome {
		final snapshots: Array<InfraSnapshot> = _gate.infraSnapshots();
		if (snapshots.length == 0) return Skipped('no --infra-tree');
		final runs: Array<Result> = Pool.of(snapshots.length)
			.map(snapshots, s -> infraLint(lintCommand(s.tree, ['.'], false, s.snapshot), Path.withoutDirectory(s.tree)));
		for (i => snapshot in snapshots) switch saveLint(runs[i], snapshot.tree, snapshot.snapshot) {
			case Passed:
			case other:
				return other;
		}
		return Passed;
	}

	/**
	 * The lint row: the touched `.hx` files and every module an `import.hx` above one of them governs (`lintedFiles`), linted with the
	 * oracle, against the same files linted the same way in a checkout of the base — one engine, one scope, so the only difference
	 * left is the slice's own code. A moved file is compared with the path it had at the base; the two lints run at once.
	 */
	public function lintOutcome(): Outcome {
		final touched: Array<String> = _gate.touched.filter(f -> f.endsWith('.hx'));
		if (touched.length == 0) return Skipped('no .hx touched');
		final files: Array<String> = lintedFiles(_gate.tree, touched, _gate.baseOf);
		final atBase: Array<String> = _gate.git(['ls-tree', '-r', '--name-only', _gate.base]).split('\n');
		final pathsNow: Map<String, String> = [ for (f in files) if (atBase.contains(_gate.baseOf(f))) _gate.baseOf(f) => f ];
		final scope: Array<String> = [ for (path in pathsNow.keys()) path ];
		scope.sort(Compare.compareString);
		final key: Null<String> = cacheKey('base ${_gate.base}${_oracle ? '' : ' no-oracle'}', scope);
		final cached: Null<String> = scope.length == 0 ? '[]' : cachedWithRejections(key);
		final linted: Outcome = cached == null
			? GateTree.withCheckout(_gate.tree, _gate.base, checkout -> lintPair(files, checkout, scope, key, null))
			: lintPair(files, null, scope, key, cached);
		if (!linted.match(Passed)) return linted;
		final old: String = _gate.log(TOUCHED_BASE_REPORT);
		File.saveContent(old, rebased(File.getContent(old), pathsNow));
		final moved: LintMove = lintDiff(old, _gate.log(TOUCHED_REPORT), 'lint-touched.txt');
		final notes: Array<String> = ['${moved.added} new on ${files.length} file(s)'];
		final renamed: Int = [ for (base => now in pathsNow) if (base != now) now ].length;
		if (renamed > 0) notes.push('$renamed moved');
		if (cached != null && scope.length > 0) notes.push('base lint reused');
		_gate.summary.detail(notes.join(', '));
		if (moved.added == 0) return Passed;
		_gate.summary.excerpt(moved.rows.filter(row -> row.startsWith('+ ')));
		return Failed(GateTree.clip('${moved.added} new: ${moved.first} — ${_gate.log('lint-touched.txt')}'));
	}

	/**
	 * The INFRA gate 4 row, for a slice that touched rule code: the base tree and every infra tree linted by this engine,
	 * all at once, against the base engine's lint of the same trees: the base tree's from `BaseLint` (waited for while its branch
	 * runs), each infra tree's from the baseline. A finding that moved fails the row until it is explained and waived with
	 * `--allow infra4`.
	 */
	public function infraOutcome(): Outcome {
		if (!_gate.ruleCodeMoved()) return Skipped('no rule code touched');
		final recorded: Null<Baseline> = _gate.baseline;
		if (recorded == null) return NotRun(GateTree.NO_BASELINE);
		final baseline: Baseline = recorded;
		if (baseline.infra.length == 0)
			return PrivateDeclaration.unlessDeclared(
				'rule code moved, but the baseline recorded no --infra-tree — set ${PrivateDeclaration.VAR}=none on a checkout with none'
			);
		final baseLint: String = switch BaseLint.read(_gate) {
			case Got(report): report;
			case NotGot(why): return NotRun(GateTree.clip('no base lint to compare with: $why'));
		};
		final scope: Null<Array<String>> = RuleScope.ofTree(_gate.tree, _gate.base, _gate.touched);
		return settle(scope == null ? null : compareScoped.bind(baseline, baseLint, scope), compareScoped.bind(baseline, baseLint, null));
	}

	/** The cache entry of the lint of `scope` in the tree `tree` names by this engine; null when the engine has none. */
	private inline function cacheKey(tree: String, scope: Array<String>, ?rules: Array<String>): Null<String> {
		return keyOf(_engine, tree, scope, rules);
	}

	/** Cache `report` under `key` (nothing without a key), staged beside its file so a reader never sees half of it. */
	private inline function storeLint(key: Null<String>, report: String): Void {
		store(key, 'json', report);
	}

	/**
	 * The comparison of INFRA gate 4 over the findings of the rules `scope` names (every rule when null): the base tree is
	 * linted by the new engine in a checkout of the base unless the cache holds that lint.
	 */
	private function compareScoped(baseline: Baseline, baseLint: String, scope: Null<Array<String>>): Outcome {
		final baseKey: Null<String> = cacheKey('base ${_gate.base}', GateTree.TREE_SCOPE, scope);
		return cachedLint(baseKey) == null
			? GateTree.withCheckout(_gate.tree, _gate.base, checkout -> compareInfra(checkout, baseKey, baseline, baseLint, scope))
			: compareInfra(null, baseKey, baseline, baseLint, scope);
	}

	/**
	 * Lint `files` in the tree and, when `checkout` is given, `scope` in it, at once; without a checkout the base report is
	 * `cached`. Both reports land in the logs, a fresh base one also in the cache under `key`.
	 */
	private function lintPair(
		files: Array<String>, checkout: Null<String>, scope: Array<String>, key: Null<String>, cached: Null<String>
	): Outcome {
		final refused: Null<String> = LintHeap.refusal();
		if (refused != null) return NotRun(refused);
		final commands: Array<Command> = [lintCommand(_gate.tree, files, _oracle, _gate.log(TOUCHED_REPORT), null, true)];
		if (checkout != null) commands.push(lintCommand(checkout, scope, _oracle, _gate.log(TOUCHED_BASE_REPORT), null, true));
		final runs: Array<Result> = Pool.of(pairFits() ? commands.length : 1).run(commands);
		final now: Outcome = saveLint(runs[0], _gate.tree, _gate.log(TOUCHED_REPORT));
		if (!now.match(Passed)) return now;
		final tipLog: String = errLogOf(_gate.log(TOUCHED_REPORT));
		final tipRejected: Array<String> = rejectedBy(tipLog, _gate.tree);
		final old: String = _gate.log(TOUCHED_BASE_REPORT);
		if (checkout == null) {
			File.saveContent(old, cached ?? '[]');
			return rejection(tipRejected, cachedRejected(key) ?? [], tipLog);
		}
		final before: Outcome = saveLint(runs[1], checkout, old);
		if (!before.match(Passed)) return before;
		final baseRejected: Array<String> = rejectedBy(errLogOf(old), checkout);
		storeRejected(key, baseRejected);
		storeLint(key, File.getContent(old));
		return rejection(tipRejected, baseRejected, tipLog);
	}

	/**
	 * Lint the base `checkout` (unless the cache has it under `baseKey`) and every infra tree, and compare each with its snapshot:
	 * the base tree's is the base engine's report `baseLint`.
	 */
	private function compareInfra(
		checkout: Null<String>, baseKey: Null<String>, baseline: Baseline, baseLint: String, rules: Null<Array<String>>
	): Outcome {
		final trees: Array<InfraLint> = [{
			name: 'base tree',
			tree: checkout ?? _gate.tree,
			scope: GateTree.TREE_SCOPE,
			key: baseKey,
			oracle: true,
			snapshot: baseLint
		}].concat(baseline.infra.map(s -> {
			name: Path.withoutDirectory(s.tree),
			tree: s.tree,
			scope: ['.'],
			key: cacheKey('tree ${s.tree} ${GateTree.treeState(s.tree)} no-oracle', ['.'], rules),
			oracle: false,
			snapshot: s.snapshot
		}));
		final reports: Array<Null<String>> = trees.map(t -> cachedLint(t.key));
		final misses: Array<Int> = [ for (i => report in reports) if (report == null) i ];
		final runs: Array<Result> = misses.length == 0
			? []
			: Pool.of(misses.length).map(
				misses,
				i ->
					infraLint(
						lintCommand(trees[i].tree, trees[i].scope, trees[i].oracle, _gate.log('infra-now-$i.json'), rules), trees[i].name
					)
			);
		for (j => i in misses) {
			final now: String = _gate.log('infra-now-$i.json');
			final linted: Outcome = saveLint(runs[j], trees[i].tree, now);
			if (!linted.match(Passed)) return linted;
			final report: String = File.getContent(now);
			reports[i] = report;
			storeLint(trees[i].key, report);
		}
		final moves: Array<String> = [];
		final rows: Array<String> = [];
		for (i => t in trees) {
			final now: String = _gate.log('infra-now-$i.json');
			File.saveContent(now, reports[i] ?? '[]');
			final moved: LintMove = lintDiff(snapshotOf(t.snapshot, i, rules), now, 'infra-$i.txt');
			if (moved.added + moved.removed > 0) moves.push('${t.name} +${moved.added} -${moved.removed}');
			for (row in moved.rows) rows.push('${t.name} $row');
		}
		_gate.summary.excerpt(rows);
		final reused: Int = trees.length - misses.length;
		final bounded: String = rules == null ? '' : ', ${rules.length} rule(s)';
		_gate.summary.detail('${trees.length} tree(s)$bounded, nothing moved${reused > 0 ? ', $reused lint(s) reused' : ''}');
		return moves.length == 0 ? Passed : Failed('findings moved: ${moves.join(', ')} — ${_gate.log('infra-<k>.txt')}');
	}

	/**
	 * The report of `run`, `lintCommand`'s `lint --format json` of `tree` for `out`, written there whole; `NotRun` when it printed
	 * none, was killed, or printed one cut short — a lint's exit status cannot say so, it fails on findings and on a rejected build.
	 */
	private function saveLint(run: Result, tree: String, out: String): Outcome {
		if (run.failure != '' || !complete(run.out)) {
			final errors: String = errLogOf(out);
			_gate.summary.excerpt(Excerpt.errors(run.out + (FileSystem.exists(errors) ? File.getContent(errors) : '')));
			final why: String = if (LintHeap.diedOnHeapIn(errors))
				'lint of $tree was killed by the node heap limit'
			else if (run.killed)
				'lint of $tree was ${MachineMemory.killed(run.signal)}'
			else if (run.failure.indexOf('timed out') >= 0)
				'timeout at load ${hostLoad()}: lint of $tree outlived its limit'
			else if (run.out.trim() == '')
				'lint of $tree printed no report'
			else
				'lint of $tree printed an incomplete report';
			final said: String = run.killed ? '' : ': ${GateTree.quote(run)}';
			return NotRun('$why$said — stderr in $errors');
		}
		replace(out, run.out);
		return Passed;
	}

	/**
	 * A `lint` of `scope` in `dir` that will report to `out`, bounded by `LINT_TIMEOUT_MS`, its standard error in the file beside it
	 * (`errLogOf`): a lint whose oracle is unavailable is chatty there, more than a pipe can be trusted to carry. `oracle` is
	 * false for a tree that has no project to build; `pairedWithBase` says the report is compared with a lint of the base in a
	 * checkout, which can never find builds stored for the tree (`lintArgs`).
	 */
	private function lintCommand(
		dir: String, scope: Array<String>, oracle: Bool, out: String, ?rules: Array<String>, pairedWithBase: Bool = false
	): Command {
		return LintHeap.spawn(_gate.haxeLogged(dir, lintArgs(scope, oracle, rules, pairedWithBase), errLogOf(out)))
			.timeout(LINT_TIMEOUT_MS);
	}

	/**
	 * `command`, the infra4 row's lint of the tree `name`, under a pool lease of its own when the row's mode is `Own`: its branch
	 * runs unleased (`leasesItsOwn`), so only the lints hold threads, each from its grant to its end.
	 */
	private function infraLint(command: Command, name: String): Command {
		final ask: Ask = {
			min: INFRA_LINT_THREADS,
			max: INFRA_LINT_THREADS,
			priority: Lease.ahead(),
			memory: LintHeap.MEMORY_MIB
		};
		return Lease.take(_mode, command, ask, 'slice-gate ${Path.withoutDirectory(_gate.tree)} infra4 $name');
	}

	/** `hxq lint-diff` of two snapshots, its report kept as `name` in the logs. */
	private function lintDiff(old: String, now: String, name: String): LintMove {
		final diff: Result = _gate.hxq(_gate.tree, ['lint-diff', '--old', old, '--new', now]).run();
		File.saveContent(_gate.log(name), diff.out + diff.err);
		return moveOf(diff);
	}

	/** The report an earlier run of the gate cached under `key`, or null — a cut one an earlier gate stored is a miss. */
	private function cachedLint(key: Null<String>): Null<String> {
		if (key == null) return null;
		final file: String = _gate.log('lint-cache/$key.json');
		final report: Null<String> = FileSystem.exists(file) ? File.getContent(file) : null;
		return report != null && complete(report) ? report : null;
	}

	/** `text` as the cache file of `key` with extension `extension`, staged beside it. */
	private function store(key: Null<String>, extension: String, text: String): Void {
		if (key == null) return;
		final dir: String = _gate.log('lint-cache');
		FileSystem.createDirectory(dir);
		replace(Path.join([dir, '$key.$extension']), text);
	}

	/**
	 * The baseline's snapshot `file` of the tree numbered `i`, as the comparison over `rules` reads it: narrowed to those rules in
	 * a file of the logs, or `file` itself for the whole tree (null).
	 */
	private function snapshotOf(file: String, i: Int, rules: Null<Array<String>>): String {
		if (rules == null) return file;
		final kept: String = _gate.log('infra-base-$i.json');
		File.saveContent(kept, RuleScope.keep(File.getContent(file), rules));
		return kept;
	}

	/** The base lint cached under `key`, only when the configurations it rejected were cached with it. */
	private function cachedWithRejections(key: Null<String>): Null<String> {
		return cachedRejected(key) == null ? null : cachedLint(key);
	}

	/** The configurations the base lint under `key` rejected, or null when none were cached. */
	private function cachedRejected(key: Null<String>): Null<Array<String>> {
		if (key == null) return null;
		final file: String = _gate.log('lint-cache/$key.rejected');
		return FileSystem.exists(file) ? File.getContent(file).split('\n').filter(config -> config != '') : null;
	}

	/** Cache the configurations `rejected` beside the report under `key`, stored before it: the report is what makes the entry visible. */
	private function storeRejected(key: Null<String>, rejected: Array<String>): Void {
		store(key, 'rejected', rejected.join('\n'));
	}

	/**
	 * The verdict of the oracle half of the lint row: the configurations the tip's lint rejected that the base's lint did
	 * not. A report alone cannot show it — the lint prints its findings and then fails its exit on a rejected build.
	 */
	public static function rejection(tip: Array<String>, base: Array<String>, errLog: String): Outcome {
		final added: Array<String> = newRejections(tip, base);
		return added.length == 0
			? Passed : Failed(GateTree.clip('the oracle rejects ${added.join(', ')}, which the base accepts — $errLog'));
	}

	/**
	 * The lint report `report` with every record of a file `pathsNow` maps filed under the path it maps to: a moved file's
	 * findings at the base, under the path they are compared at, and a module path a message names read under its new name.
	 * A report with nothing to rename is answered as it is.
	 */
	public static function rebased(report: String, pathsNow: Map<String, String>): String {
		if ([ for (base => now in pathsNow) if (base != now) now ].length == 0) return report;
		final renames: Array<ModuleRename> = moduleRenames(pathsNow);
		return switch JValueParser.parse(report) {
			case JArray(records):
				JValueWriter.write(
					JArray([ for (record in records) rebasedRecord(record, pathsNow, renames) ]), JsonFormat.instance.expandedWriteOptions
				);
			case _: report;
		}
	}

	/**
	 * The arguments of a `lint --all --format json` of `scope`, with the compiler oracle unless `oracle` is false. A run without it
	 * that is `pairedWithBase` reads no stored builds either: the builds an oracle run stored belong to the tree's own compile
	 * input, so only its side of the pair would judge what the other holds, and the held base findings would read as new.
	 */
	public static function lintArgs(
		scope: Array<String>, oracle: Bool, ?rules: Array<String>, pairedWithBase: Bool = false
	): Array<String> {
		final only: Array<String> = [ for (id in rules ?? []) for (arg in ['--rule', id]) arg ];
		return ['lint']
			.concat(scope)
			.concat(['--all', '--format', 'json'])
			.concat(only)
			.concat(oracle ? [] : ['--no-oracle'].concat(pairedWithBase ? ['--no-stored-builds'] : []));
	}

	/**
	 * The verdict of INFRA gate 4: the `scoped` comparison's when it passes, else the `whole` one's — a movement among the rules
	 * of a scope is decided by every rule, since a rule linted alone (one another rule supersedes) can differ from its run in the
	 * whole set. Without a scoped comparison only `whole` runs.
	 */
	public static function settle(scoped: Null<() -> Outcome>, whole: () -> Outcome): Outcome {
		if (scoped != null) {
			final outcome: Outcome = scoped();
			if (outcome.match(Passed)) return outcome;
		}
		return whole();
	}

	/**
	 * The cache entry of a lint of `scope` in the tree `tree` by the engine built from `engine` (null: none is cached), over `rules` when
	 * given: a report of some rules is never served for the whole set, nor one set's for another's.
	 */
	public static function keyOf(engine: Null<String>, tree: String, scope: Array<String>, ?rules: Array<String>): Null<String> {
		final only: Array<String> = rules == null ? [] : ['rules'].concat(rules);
		return engine == null ? null : Sha1.encode([tree, engine].concat(scope).concat(only).join('\n'));
	}

	/**
	 * The configurations a lint's standard error `stderr` reports as rejected, in
	 * order and without repeats, each relative to the first of `roots` it lies under.
	 */
	public static function rejectedIn(stderr: String, roots: Array<String>): Array<String> {
		final named: Array<String> = [];
		for (line in stderr.split('\n')) {
			final from: Int = line.indexOf(REJECTED);
			final to: Int = line.indexOf(REJECTED_END);
			if (from < 0 || to < from) continue;
			final config: String = relativeTo(line.substring(from + REJECTED.length, to).trim(), roots);
			if (config != '' && !named.contains(config)) named.push(config);
		}
		return named;
	}

	/** The configurations in `tip` that `base` does not hold. */
	public static function newRejections(tip: Array<String>, base: Array<String>): Array<String> {
		return tip.filter(config -> !base.contains(config));
	}

	/**
	 * `config` without the leading directory in `roots`: the lint names a configuration by its absolute path, and the two
	 * lints run in different roots (the tree and a checkout of the base, spelled through a symlink or its realpath), so only the
	 * path below the root says the same configuration. A configuration outside every root stays as printed.
	 */
	public static function relativeTo(config: String, roots: Array<String>): String {
		for (root in roots) {
			final prefix: String = root.endsWith('/') ? root : '$root/';
			if (config.startsWith(prefix)) return config.substr(prefix.length);
		}
		return config;
	}

	/** The movement a `hxq lint-diff` run `diff` reports; throws when it printed no headline. */
	public static function moveOf(diff: Result): LintMove {
		final head: EReg = ~/(\d+) added \/ (\d+) removed/;
		if (!head.match(diff.out)) throw new Exception('lint-diff printed no headline: ${GateTree.quote(diff)}');
		final first: String = diff.lines().find(l -> l.startsWith('  + ')) ?? '';
		return {
			added: Std.parseInt(head.matched(1)) ?? 0,
			removed: Std.parseInt(head.matched(2)) ?? 0,
			first: first.trim(),
			rows: GateExcerpt.lintRows(diff.out, true)
		};
	}

	/**
	 * Whether the branch running `rows` takes no lease for its process and leases its heavy commands itself (`infraLint`):
	 * infra4's lints come only after a wait for the base lint and a checkout of the base, which would hold their threads idle.
	 */
	public static function leasesItsOwn(rows: Array<String>): Bool {
		return rows[0] == 'infra4';
	}

	/**
	 * Whether `report` is a whole `lint --format json` report: the parser reads one array and nothing is cut off — a lint whose
	 * output pipe lost its tail prints the start of one, which is not a report to save, cache or compare.
	 */
	public static function complete(report: String): Bool {
		return try JValueParser.parse(report).match(JArray(_)) catch (_: Exception) false;
	}

	/**
	 * The files the lint row lints, in the order of their base paths, as the base side sorts its scope (a cross-file anchored rule
	 * anchors at the earliest occurrence): the `touched` `.hx` files and every module `LintScope.governedTree` finds in `repo` for
	 * them and for the paths `baseOf` gives them (a moved file's old folder). A rule that counts a share of the modules an
	 * `import.hx` governs moves with any of them, and a change under `src/` widens too: the row has no whole tree to fall back to.
	 */
	public static function lintedFiles(repo: String, touched: Array<String>, baseOf: String -> String): Array<String> {
		final changed: Array<String> = touched.concat(touched.map(baseOf));
		final files: Array<String> = touched.concat(LintScope.governedTree(repo, changed).filter(file -> !touched.contains(file)));
		files.sort((a, b) -> Compare.compareString(baseOf(a), baseOf(b)));
		return files;
	}

	/** The MiB the lint row holds at its peak: its two lints at once where the machine holds both, else one after the other. */
	public static function rowMemory(): Int {
		return pairFits() ? PAIR_MEMORY_MIB : LintHeap.MEMORY_MIB;
	}

	/** The file the standard error of the lint reporting to `out` goes to. */
	private static inline function errLogOf(out: String): String {
		return Path.withExtension(out, 'err');
	}

	/** Whether this machine holds the two lints of the lint row at once. */
	private static inline function pairFits(): Bool {
		return MachineMemory.holds(PAIR_MEMORY_MIB);
	}

	/** `text` as the file `file`, staged beside it and renamed over it, so a reader — or a run killed mid-write — never sees half of it. */
	private static function replace(file: String, text: String): Void {
		final staged: String = '$file.${js.Node.process.pid}.tmp';
		File.saveContent(staged, text);
		FileSystem.rename(staged, file);
	}

	/**
	 * What the engine of `gate`'s tree is built from — the committed `src` tree and its build flags — or null while either
	 * has uncommitted changes. The sources, not the binary: two builds of one source differ in their bytes.
	 */
	private static function engineSources(gate: GateTree): Null<String> {
		return gate.git(['status', '--porcelain', '--', 'src'].concat(ENGINE_FLAGS)).trim() == ''
			? gate.git(['rev-parse', 'HEAD:src'].concat(ENGINE_FLAGS.map(flags -> 'HEAD:$flags')))
				.split('\n')
				.join(' ')
				.trim()
			: null;
	}

	/**
	 * The lint record `record` filed under the path `pathsNow` maps its `file` to, its `message` reading every module in
	 * `renames` under its new name, every other key kept.
	 */
	private static function rebasedRecord(record: JValue, pathsNow: Map<String, String>, renames: Array<ModuleRename>): JValue {
		return switch record {
			case JObject(entries): JObject([
				for (entry in entries)
					switch entry.key {
						case 'file': JValueTools.entry('file', rebasedFile(entry.value, pathsNow));
						case 'message': JValueTools.entry('message', rebasedMessage(entry.value, renames));
						case _: entry;
					}
			]);
			case _: record;
		}
	}

	/** The message `value` with every bounded spelling of a module in `renames` rewritten, `value` itself when it is no string. */
	private static function rebasedMessage(value: JValue, renames: Array<ModuleRename>): JValue {
		final message: Null<String> = JValueTools.string(value);
		return message == null ? value : JString(ModulePathTokens.rewrite(message, renames));
	}

	/** The module renames the file moves in `pathsNow` make: a path under a source root is its module path without `.hx`. */
	private static function moduleRenames(pathsNow: Map<String, String>): Array<ModuleRename> {
		final out: Array<ModuleRename> = [];
		for (base => now in pathsNow) {
			final oldPath: String = GateArms.moduleOf(base);
			final newPath: String = GateArms.moduleOf(now);
			if (oldPath != '' && newPath != '' && oldPath != newPath) out.push({ oldPath: oldPath, newPath: newPath });
		}
		return out;
	}

	/** The path `pathsNow` maps the file `value` names to, `value` itself when it maps none. */
	private static function rebasedFile(value: JValue, pathsNow: Map<String, String>): JValue {
		final file: Null<String> = JValueTools.string(value);
		return file == null ? value : JString(pathsNow[file] ?? file);
	}

	/**
	 * The compiler-oracle configurations named by the `compiler oracle REJECTED` lines of the lint's standard error in
	 * `file`; none when the file is missing.
	 */
	private static function rejectedBy(file: String, root: String): Array<String> {
		return FileSystem.exists(file) ? rejectedIn(File.getContent(file), [root, FileSystem.fullPath(root)]) : [];
	}

	/** The one-minute load average of this host, whole: what a lint that outlived its limit was competing with. */
	private static function hostLoad(): String {
		return '${Std.int(js.node.Os.loadavg()[0])}';
	}

}
