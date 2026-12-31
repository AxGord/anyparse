package devkit;

import anyparse.core.PoolLease;
import haxe.io.Path;
import sys.FileSystem;

/** Where the threads of a run's heavy processes come from. */
enum LeaseMode {

	/** No pool: every process runs as it would without one. */
	Unpooled;

	/** The run holds a lease of `threads` from its caller: its processes share them, and none asks the pool again. */
	Held(threads: Int);

	/** The run holds none: each heavy process takes its own lease of the pool's `budget` threads through `wfRun`. */
	Own(wfRun: String, budget: Int);

}

/** The threads one lease asks for: exactly `max`, or flexibly from `min` up to `max`. */
typedef Ask = {

	var min: Int;
	var max: Int;

	/**
	 * The pool priority the lease queues at, or null for the caller's own (`WF_PRIORITY`). A priority given here is no longer
	 * re-ranked with the caller's level.
	 */
	@:optional
	var priority: Int;

	/**
	 * The seconds the command is expected to take on each size of the range, from the caller's own recorded runs, or none when
	 * it has no reading by size. Only a curve covering every size from `min` to `max` reaches the pool.
	 */
	@:optional
	var estSeconds: Map<Int, Int>;

	/**
	 * The cpus each process of the command runs on, one when it names none. A command that opts in leases that many threads
	 * per process and still sees its process count in `WF_THREADS`.
	 */
	@:optional
	var cores: Int;

	/**
	 * The MiB each process of the command holds at its peak: on a machine whose memory is bounded (`MachineMemory`) a process
	 * leases the threads whose part of it holds that much, as one of several `cores` does.
	 */
	@:optional
	var processMemory: Int;

	/**
	 * The MiB the whole command holds at its peak, however many threads it has: on a machine whose memory is bounded it leases
	 * at least the threads whose part of it holds that much, and is told all of them.
	 */
	@:optional
	var memory: Int;

}

/**
 * Where the threads of a run's heavy processes come from, and the command that takes them. Under `Own` each heavy process
 * takes a lease of its own from the machine-wide pool through `wf-run` and gives it back the moment it ends, so a long
 * light tail never keeps a heavy phase's threads. A run that already holds a lease never asks the pool again: a waiter
 * queued ahead of it for the threads it holds would wait for ever (hold and wait).
 */
@:nullSafety(Strict) final class Lease {

	/** The fewest threads a flexible lease (a run's heaviest branch) takes. */
	public static inline final HEAVY_MIN: Int = 2;

	/**
	 * The most processes a whole-tree run fans out to: past this knee another process buys no wall time
	 * (`docs/design-principles.md` § 2), so a flexible lease asks no more and holds no thread it would not use.
	 */
	public static inline final FAN_OUT_KNEE: Int = 4;

	/** How long a flexible lease waits for its whole share before it takes what fits, in seconds. */
	public static inline final WAIT_FULL_SECONDS: Int = 30;

	/** The cpus one node engine process is leased: its collector and compiler threads leave a whole lint at about one cpu. */
	public static inline final NODE_CORES: Int = 1;

	/**
	 * What a question to the pool's command may take before the run goes on without its answer.
	 */
	private static inline final STATUS_TIMEOUT_MS: Int = 30 * 1000;

	/**
	 * The environment variable a workflow exec names the root of the workflow plugin in.
	 */
	private static final ROOT_VAR: String = 'WF_PLUGIN_ROOT';

	/** The pool's command under the workflow plugin's root, which a workflow exec names in `WF_PLUGIN_ROOT`. */
	private static final WF_RUN: String = 'scripts/wf-run';

	/** The budget on the first line of `wf-run --status`. */
	private static final BUDGET_LINE: EReg = ~/^pool .*: budget (\d+),/m;

	/** A priority as the pool reads it: an integer, nothing around it. */
	private static final INTEGER: EReg = ~/^-?\d+$/;

	/** The mode of this process's environment: its caller's lease (`WF_THREADS`), else the pool a workflow exec reaches. */
	public static function ofEnvironment(): LeaseMode {
		return modeOf(PoolLease.threads(), Sys.getEnv(ROOT_VAR), budgetThrough);
	}

	/** The mode a process takes for a lease of its own though its caller holds one: the pool, else `Unpooled`. */
	public static function pooled(): LeaseMode {
		return modeOf(null, Sys.getEnv(ROOT_VAR), budgetThrough);
	}

	/**
	 * The mode for a `held` lease of the caller and the workflow plugin's `root`: `Held` under a lease, `Own` when the root's
	 * `wf-run` is there and `probe` reads the pool's budget through it, else `Unpooled`.
	 */
	public static function modeOf(held: Null<Int>, root: Null<String>, probe: String -> Null<Int>): LeaseMode {
		if (held != null) return Held(held);
		final wfRun: Null<String> = commandUnder(root);
		if (wfRun == null) return Unpooled;
		final budget: Null<Int> = probe(wfRun);
		return budget == null || budget < 1 ? Unpooled : Own(wfRun, budget);
	}

	/** The budget the pool's `status` text names, or null when it names none. */
	public static function budgetOf(status: String): Null<Int> {
		return BUDGET_LINE.match(status) ? Std.parseInt(BUDGET_LINE.matched(1)) : null;
	}

	/**
	 * `command` under a lease of its own of `ask` threads, labelled `label` in the pool, when `mode` is `Own` and there is an
	 * `ask`; else `command` as it is. A pool `wf-run` cannot use runs the command unleased on the fewest threads it asked
	 * (`--fail-open`): the pool never fails a run. `WF_THREADS` of the command is what the lease granted, and its `timeout`
	 * counts from the grant (`Command.leasedUnder`). An ask whose processes each run on more than one cpu (`Ask.cores`) leases
	 * the cpus and hands the command the processes (`perProcess`).
	 */
	public static function take(mode: LeaseMode, command: Command, ask: Null<Ask>, label: String): Command {
		return switch [mode, ask] {
			case [Own(wfRun, budget), ask] if (ask != null):
				final cores: Int = perProcessThreads(ask, budget);
				final threads: Ask = leasedAsk(ask, budget);
				final flexible: Bool = threads.min < threads.max;
				final prefix: Array<String> = [
					wfRun,
					'--fail-open',
					'--threads',
					flexible ? '${threads.min}-${threads.max}' : '${threads.max}'
				];
				if (flexible) prefix.push('--wait-full=$WAIT_FULL_SECONDS');
				final estimate: Null<String> = estimateOf(threads);
				if (estimate != null) prefix.push('--est-by-threads=$estimate');
				if (threads.priority != null) prefix.push('--priority=${threads.priority}');
				final run: Command = cores > 1 ? command.under(['sh', '-c', perProcess(cores), 'sh']) : command;
				run.leasedUnder(prefix.concat(['--label', label, '--']));
			case _: command;
		};
	}

	/**
	 * The pool priority one step ahead of the caller's own (`WF_PRIORITY`, 0 when it names none): a lease asked at it queues
	 * before every lease the caller's run asks at its own priority, whenever either arrived.
	 */
	public static function ahead(): Int {
		final own: String = Sys.getEnv('WF_PRIORITY') ?? '';
		return (INTEGER.match(own) ? Std.parseInt(own) ?? 0 : 0) + 1;
	}

	/**
	 * The `--est-by-threads` value of a flexible `ask`: its seconds for every size from `min` to `max`, as `K:SEC` pairs, or null
	 * when it names none, is fixed, or misses a size (the pool then waits for the whole share, as without an estimate).
	 */
	public static function estimateOf(ask: Ask): Null<String> {
		final seconds: Null<Map<Int, Int>> = ask.estSeconds;
		if (seconds == null || ask.min >= ask.max) return null;
		final pairs: Array<String> = [];
		for (size in ask.min ... ask.max + 1) {
			final known: Null<Int> = seconds[size];
			if (known == null || known < 1) return null;
			pairs.push('$size:$known');
		}
		return pairs.join(',');
	}

	/** The cpus one of `ask`'s processes runs on, at least one. */
	public static function coresOf(ask: Ask): Int {
		return Std.int(Math.max(1, ask.cores ?? 1));
	}

	/**
	 * The threads of `ask` when each of its processes runs on `cores` cpus: each size times `cores`, at most `budget`. Its curve
	 * is by process count, so the scaled ask names none.
	 */
	public static function scaled(ask: Ask, cores: Int, budget: Int): Ask {
		final max: Int = Std.int(Math.min(ask.max * cores, budget));
		return { min: Std.int(Math.min(ask.min * cores, max)), max: max, priority: ask.priority };
	}

	/**
	 * The `sh` script that hands a command leased by the cpu the processes its grant runs: `WF_THREADS` divided by `cores`, at
	 * least one, left unset when the grant names none.
	 */
	public static function perProcess(cores: Int): String {
		return 'if [ -n "$${WF_THREADS:-}" ]; then WF_THREADS=$$(( WF_THREADS / $cores )); '
			+ '[ "$$WF_THREADS" -ge 1 ] || WF_THREADS=1; export WF_THREADS; fi; exec "$$@"';
	}

	/**
	 * The most threads `ask` holds under `mode`: its size, or for an ask whose processes each run on several cpus (`Ask.cores`) the
	 * cpus it leases, up to the pool's budget; null when `mode` takes no lease of its own for it.
	 */
	public static function threadsOf(mode: LeaseMode, ask: Ask): Null<Int> {
		return switch mode {
			case Own(_, budget): leasedAsk(ask, budget).max;
			case _: null;
		};
	}

	/**
	 * The threads each process of `ask` holds: the cpus it runs on, or
	 * those whose part of the machine's memory holds it when that is more.
	 */
	public static function perProcessThreads(ask: Ask, budget: Int): Int {
		return Std.int(Math.max(coresOf(ask), MachineMemory.threads(ask.processMemory, budget)));
	}

	/**
	 * What `ask` asks a pool of `budget` threads for: its range `scaled` by what each process holds (`perProcessThreads`), and never less
	 * than the threads whose part of the machine's memory holds the whole command (`Ask.memory`); a range raised so names no curve.
	 */
	public static function leasedAsk(ask: Ask, budget: Int): Ask {
		final each: Int = perProcessThreads(ask, budget);
		final threads: Ask = each > 1 ? scaled(ask, each, budget) : ask;
		final held: Int = MachineMemory.threads(ask.memory, budget);
		return held <= threads.min ? threads : { min: held, max: Std.int(Math.max(threads.max, held)), priority: threads.priority };
	}

	/**
	 * Lower the pool lease this process runs under to `threads`, so the pool grants the rest to its waiters now; a lease never grows
	 * back. False when nothing was given back: there is no pool command, or it refuses (no lease, fewer threads held, a pool that
	 * knows no shrink).
	 */
	public static function shrink(threads: Int): Bool {
		final wfRun: Null<String> = commandUnder(Sys.getEnv(ROOT_VAR));
		return wfRun != null && Command.of([wfRun, '--shrink', '$threads']).timeout(STATUS_TIMEOUT_MS).run().ok;
	}

	/**
	 * Lower the lease this process alone runs under to what `processes` of `memory` MiB each hold, counted as the ask that took
	 * the lease counted them (`perProcessThreads`). False when nothing was given back (`shrink`).
	 */
	public static function keep(processes: Int, memory: Int): Bool {
		return switch pooled() {
			case Own(_, budget): shrink(processes * perProcessThreads({ min: 1, max: 1, processMemory: memory }, budget));
			case Held(_), Unpooled: false;
		};
	}

	/** The pool's budget as `wf-run --status` names it, or null when the status does not come. */
	private static function budgetThrough(wfRun: String): Null<Int> {
		final status: Result = Command.of([wfRun, '--status']).timeout(STATUS_TIMEOUT_MS).run();
		return status.ok ? budgetOf(status.out) : null;
	}

	/** The pool's command under the workflow plugin's `root`, or null when there is no root or it holds none. */
	private static function commandUnder(root: Null<String>): Null<String> {
		if (root == null || root == '') return null;
		final wfRun: String = Path.join([root, WF_RUN]);
		return FileSystem.exists(wfRun) ? wfRun : null;
	}

}
