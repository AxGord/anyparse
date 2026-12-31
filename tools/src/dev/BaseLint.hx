package dev;

import dev.BaseBranch.BaseGot;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.MachineMemory;
import devkit.Result;
import devkit.Summary.Outcome;
import haxe.Exception;
import haxe.crypto.Sha1;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * The one answer to "what did the base engine find linting the whole base tree, for INFRA gate 4 to compare the new engine
 * with": `lint --all --format json` with the oracle over `GateTree.TREE_SCOPE`, by the engine the base commit builds
 * (`BaseEngine`), in a detached checkout of the base, kept in the gate's logs and in a cache every worktree on this machine
 * shares, under the base, the compiler and the node alone. A gate whose `infra4` row will compare starts it as a branch of its own beside
 * its rows (`plan`, `branch`) and the row waits for it; a `--baseline` run lints no base, and a land leaves the next base's
 * entry, from its own whole lint (`offer`) or its warm run (`BaselineWarm`), so a rule-code slice pays for it at most once per
 * base.
 */
@:nullSafety(Strict) final class BaseLint {

	/** The announcement of the base lint branch (`BaseBranch.pendingFile`). */
	public static inline final PENDING: String = 'lint-base.pending';

	/** Why the base lint branch left no report. */
	public static inline final UNREAD: String = 'lint-base.unread';

	/** The gate row of the branch; it is no line of the gate's table. */
	public static inline final ROW: String = 'base-lint';

	/** The environment variable that names the cache of reports shared by every worktree instead of the default. */
	public static inline final CACHE_VAR: String = 'SLICE_BASE_LINT_CACHE';

	/** The report in the gate's logs; `STAMP` beside it says which base and compiler it stands for. */
	public static final FILE: String = 'lint-base.json';

	public static final STAMP: String = 'lint-base.stamp';

	/** The announce-and-wait protocol of the branch, its markers and its shared cache. */
	private static final BRANCH: BaseBranch = new BaseBranch(ROW, PENDING, UNREAD, CACHE_VAR, 'anyparse-slice-base-lint');

	/** The mark, beside an entry's report, of a lint a battery judged green: an entry without it is a reading and no verdict. */
	private static final GREEN: String = 'lint-base.green';

	/** The cache the reports are kept in, one entry per stamp, for every gate on this machine. */
	public static inline function defaultCache(): String {
		return BRANCH.cache();
	}

	/** Forget in the logs of `gate` why an earlier run found no report, and its announcement; a run whose logs outlive it starts here. */
	public static inline function reset(gate: GateTree): Void {
		BRANCH.reset(gate);
	}

	/** Where the lint verdict of `sha` came from when the run after its land lints nothing: said by the land and by that run's log. */
	public static inline function sourceOf(sha: String): String {
		return 'the lint verdict of $sha is its battery\'s, whole and green on this commit, and is not read again';
	}

	/** Whether `gate`'s `infra4` row will compare with the base lint: rule code moved, and the baseline names an infra tree. */
	public static function needed(gate: GateTree): Bool {
		final baseline: Null<Baseline> = gate.baseline;
		return gate.ruleCodeMoved() && baseline != null && baseline.infra.length > 0;
	}

	/**
	 * Whether the gate needs the base lint branch, and when it does the branch is announced: a gate whose `infra4` row will not
	 * compare, or whose base lint is kept (in its logs or in the shared cache), starts none.
	 */
	public static function plan(gate: GateTree): Bool {
		reset(gate);
		if (!needed(gate) || kept(gate, stampOf(gate.base, BaseBranch.runtime())) != null) return false;
		BRANCH.announce(gate);
		return true;
	}

	/** The branch's row: lint the base unless its report is kept, leave why when it cannot, then lift the announcement. */
	public static function branch(gate: GateTree): Outcome {
		final stamp: String = stampOf(gate.base, BaseBranch.runtime());
		return BRANCH.settle(gate, () -> kept(gate, stamp) != null ? null : measured(gate, stamp));
	}

	/** The report of the base lint in the gate's logs, waited for while the branch runs; linted here only when no branch was started. */
	public static function read(gate: GateTree): BaseGot<String> {
		final stamp: String = stampOf(gate.base, BaseBranch.runtime());
		return BRANCH.read(
			gate, kept.bind(gate, stamp), measured.bind(gate, stamp), 'the base lint branch left no report — ${gate.log(FILE)}'
		);
	}

	/** What a report is valid for: the base commit and the programs it was read with (`BaseBranch.runtime`), hashed to one line. */
	public static function stampOf(base: String, runtime: String): String {
		return Sha1.encode(['lint', base.trim(), runtime].join('\n'));
	}

	/**
	 * The lint of the whole tree `dir` by `engine` with the oracle, its standard error in `errLog`: through the launcher of `dir`, so
	 * the base is linted the way its own launcher lints Haxe.
	 */
	public static function command(dir: String, engine: String, errLog: String): Command {
		final argv: Array<String> = LauncherEnv.haxeCall(dir, GateLint.lintArgs(GateTree.TREE_SCOPE, true));
		return LintHeap.spawn(GateTree.logged(argv, errLog).at(dir).env(GateTree.ENGINE_VAR, engine));
	}

	/**
	 * Keep the report `run` printed as `report` (its stamp beside it) and as the entry `stamp` of `cache`: null, else why there is
	 * no report.
	 */
	public static function keep(run: Result, stamp: String, report: String, cache: String): Null<String> {
		if (run.failure != '' || !GateLint.complete(run.out)) {
			if (LintHeap.diedOnHeapIn(Path.withExtension(report, 'err')))
				return GateTree.clip('the base lint was killed by the node heap limit: ${GateTree.quote(run)}');
			if (run.killed) return GateTree.clip('the base lint was ${MachineMemory.killed(run.signal)}');
			final what: String = run.out.trim() == '' ? 'no report' : 'an incomplete report';
			return GateTree.clip('the base lint printed $what: ${GateTree.quote(run)}');
		}
		File.saveContent(report, run.out);
		File.saveContent(Path.join([Path.directory(report), STAMP]), stamp);
		BaseEngine.keep(cache, stamp, staging -> File.copy(report, Path.join([staging, FILE])));
		return null;
	}

	/**
	 * The entry `stamp` of `cache` copied into `logs` as the report with
	 * its stamp; false when there is none. A hit marks the entry as used.
	 */
	public static function restore(cache: String, stamp: String, logs: String): Bool {
		final entry: String = Path.join([cache, stamp]);
		final kept: String = Path.join([entry, FILE]);
		if (!whole(kept)) return false;
		return try {
			File.copy(kept, Path.join([logs, FILE]));
			File.saveContent(Path.join([logs, STAMP]), stamp);
			BaseEngine.touch(entry);
			true;
		} catch (_: Exception) {
			false;
		};
	}

	/**
	 * Keep the whole lint `run` a land made of the checkout `tree`, by the engine built there over `GateTree.TREE_SCOPE`, as the
	 * report of the commit `tree` stands at, in the cache under `root`: the next gate based on that commit lints no base. `judged` says
	 * a battery found nothing else against the lint, so one that also ended well is marked as the lint verdict of the commit
	 * (`greenOf`). Null, else why it is not kept.
	 */
	public static function offer(tree: String, run: Result, root: String, judged: Bool = false): Null<String> {
		return run.failure != '' || !GateLint.complete(run.out)
			? 'the lint printed no whole report'
			: BRANCH.offer(tree, root, commit -> stampOf(commit, BaseBranch.runtime()), (staging, _) -> {
				File.saveContent(Path.join([staging, FILE]), run.out);
				if (judged && run.ok) File.saveContent(Path.join([staging, GREEN]), '');
			});
	}

	/**
	 * The report of the whole lint a battery passed on the full commit `commit`, by the programs of this machine, in the cache under
	 * `root`; null when there is none: the lint was scoped or red, it read another commit, or the entry was measured by a gate or a
	 * warm run, which judge nothing.
	 */
	public static function greenOf(commit: String, root: String): Null<String> {
		final entry: String = Path.join([BRANCH.cache(root), stampOf(commit, BaseBranch.runtime())]);
		final report: String = Path.join([entry, FILE]);
		return FileSystem.exists(Path.join([entry, GREEN])) && whole(report) ? report : null;
	}

	/**
	 * `greenOf` the commit the checkout `tree` stands at; null too for a tree git cannot name the commit of, since no entry is kept
	 * under an empty name.
	 */
	public static function greenAt(tree: String, root: String): Null<String> {
		return greenOf(cmd('git -C $tree rev-parse HEAD').run().out.trim(), root);
	}

	/** The report kept for `stamp` in the gate's logs, or else in the shared cache (copied into the logs), or null. */
	private static function kept(gate: GateTree, stamp: String): Null<String> {
		final report: String = gate.log(FILE);
		final mark: String = gate.log(STAMP);
		final own: Bool = whole(report) && FileSystem.exists(mark) && File.getContent(mark) == stamp;
		return own || restore(defaultCache(), stamp, gate.logs) ? report : null;
	}

	/** The base linted by its own engine in a checkout of the base, kept in the gate's logs and in the shared cache: null, else why not. */
	private static function measured(gate: GateTree, stamp: String): Null<String> {
		final refused: Null<String> = LintHeap.refusal();
		if (refused != null) return refused;
		final report: String = gate.log(FILE);
		final outcome: Outcome = GateTree.withCheckout(gate.tree, gate.base, checkout -> {
			final engine: String = BaseEngine.forCommit(gate.tree, gate.base, BaseEngine.defaultCache());
			final errLog: String = Path.withExtension(report, 'err');
			final why: Null<String> = keep(command(checkout, engine, errLog).run(), stamp, report, defaultCache());
			return why == null ? Passed : Failed('$why — stderr in $errLog');
		});
		return switch outcome {
			case Passed: null;
			case Failed(why), NotRun(why), Skipped(why): why;
		};
	}

	/**
	 * Whether the file `report` exists and holds a whole lint report: an entry kept cut short counts as none and is measured again.
	 */
	private static function whole(report: String): Bool {
		return FileSystem.exists(report) && GateLint.complete(File.getContent(report));
	}

}
