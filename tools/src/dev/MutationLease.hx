package dev;

import devkit.Branches;
import devkit.Command;
import devkit.Lease;
import haxe.io.Path;

/**
 * The one answer to "what does each heavy command of a generated-mutants run lease of the pool". A lease never grows, so a run
 * on one lease keeps the share it got while its siblings ran, to its end; and that share is sized by a kill slot's memory,
 * which holds fewer processes than the suites of a reach recording need. A run whose caller holds no lease (`Own`)
 * therefore leases each build, each reach shard and each kill slot by itself, by what that one process holds: a shard or a
 * slot more starts as soon as the pool has its threads. Inside a held lease, or without a pool, every command runs as it is.
 */
@:nullSafety(Strict) final class MutationLease {

	/** The MiB a compile of the composed tree holds at its peak: larger than a plain build, since every switched method is there twice. */
	public static inline final BUILD_MIB: Int = 6 * 1024;

	/** The shards dealt for each one that runs at once, when a shard starts as the pool frees its threads. */
	private static inline final PIECES: Int = 2;

	private final _mode: LeaseMode;

	/** What the pool shows a lease under, before the name of the phase. */
	private final _label: String;

	public function new(mode: LeaseMode, repo: String) {
		_mode = mode;
		_label = 'mutation-auto ${Path.withoutDirectory(Path.removeTrailingSlashes(repo))}';
	}

	/** `command`, one compile, under a lease of the threads that hold it, asked ahead of the run's shards and slots, which wait for it. */
	public function build(command: Command): Command {
		return Lease.take(_mode, command, {
			min: 1,
			max: 1,
			priority: Lease.ahead(),
			memory: BUILD_MIB
		}, '$_label build');
	}

	/** `command`, one shard of the reach recording, under a lease of the threads that hold a suite process. */
	public function shard(command: Command): Command {
		return Lease.take(_mode, command, one(GateMemory.SUITE_PROCESS_MIB), '$_label reach');
	}

	/**
	 * `command`, one kill slot, under a lease of the threads that hold it. The slots take their tracks from one list, so a slot
	 * that waits for its lease holds no track back.
	 */
	public function slot(command: Command): Command {
		return Lease.take(_mode, command, one(MutationCheck.JOB_MEMORY_MIB), '$_label runs');
	}

	/**
	 * How many shards the reach recording is dealt over: as many as run at once, or `PIECES` times that when each waits for a lease
	 * of its own, so a thread a sibling frees late still finds a shard to start.
	 */
	public function shards(): Int {
		return switch _mode {
			case Own(_, _): reaching() * PIECES;
			case Held(_), Unpooled: reaching();
		};
	}

	/** The kill slots of the run as a `--jobs` value: those the whole pool holds at once; null leaves them to `MutationCheck.jobsFor`. */
	public function jobs(): Null<String> {
		return switch _mode {
			case Own(_, budget): '${atOnce(budget, MutationCheck.JOB_MEMORY_MIB, MutationCheck.SLOT_KNEE)}';
			case Held(_), Unpooled: null;
		};
	}

	/** The processes a step that takes no lease (the render) runs at once, on a machine of `cores` cores. */
	public function unleased(cores: Int): Int {
		return switch _mode {
			case Own(_, _): 1;
			case Held(threads): threads;
			case Unpooled: cores;
		};
	}

	/** How many shards of the reach recording run at once: those the whole pool holds, else the threads of the caller's lease. */
	public function reaching(): Int {
		return switch _mode {
			case Own(_, budget): atOnce(budget, GateMemory.SUITE_PROCESS_MIB, Lease.FAN_OUT_KNEE);
			case Held(threads): Shard.shardCount(null, threads);
			case Unpooled: Shard.shardCount(null, null);
		};
	}

	/**
	 * The thread-seconds of a step that fanned out to `processes` over `seconds`: what its processes `ran`, in seconds, where each
	 * took a lease of its own, for one that waits for its lease holds nothing; else every process for the whole step.
	 */
	public function held(seconds: Float, processes: Int, ran: Float): Float {
		return switch _mode {
			case Own(_, _): ran;
			case Held(_), Unpooled: seconds * processes;
		};
	}

	/** The lease of a run in `repo` by this process's environment. */
	public static function ofEnvironment(repo: String): MutationLease {
		return new MutationLease(Lease.ofEnvironment(), repo);
	}

	/**
	 * Whether a run whose part of a pool of `budget` threads is `share` leases by phase: that part holds fewer kill slots than the
	 * shards a reach recording fans out to. A part that holds them all gains nothing from a second wait in the queue.
	 */
	public static function byPhase(share: Int, budget: Int): Bool {
		return Branches.heavyWithin(share, budget, MutationCheck.JOB_MEMORY_MIB, null, '').max < Lease.FAN_OUT_KNEE;
	}

	/** The ask of one process that holds `memory` MiB. */
	private static function one(memory: Int): Ask {
		return { min: 1, max: 1, processMemory: memory };
	}

	/** How many processes of `memory` MiB a pool of `budget` threads holds at once, at most `knee`. */
	private static function atOnce(budget: Int, memory: Int, knee: Int): Int {
		return Std.int(Math.min(knee, Branches.heavyWithin(budget, budget, memory, null, '').max));
	}

}
