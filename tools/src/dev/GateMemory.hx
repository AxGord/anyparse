package dev;

import dev.GateTree.GateOptions;
import devkit.Branches;
import devkit.Command;
import devkit.Lease;
import devkit.LeaseHistory;

/**
 * The one answer to "how much memory does each branch of a slice gate hold": what a branch leases its threads by where the
 * machine's memory is bounded (`devkit.MachineMemory`), so the branches the pool lets run at once fit it together.
 */
@:nullSafety(Strict) final class GateMemory {

	/**
	 * The MiB one process of a suite run holds at its peak, the compiles its tests start included: a shard of a
	 * plain suite, of the base suite or of a reach recording. Never below a measured peak: the pool admits by it.
	 */
	public static inline final SUITE_PROCESS_MIB: Int = 6 * 1024;

	/**
	 * The MiB the branch running `rows` holds at its peak: a heavy branch's per process, a light one's as a whole; null for one
	 * that fits the part of any thread.
	 */
	public static function of(rows: Array<String>): Null<Int> {
		return switch rows[0] {
			case 'suite', BaseSuite.ROW: SUITE_PROCESS_MIB;
			case SliceGate.AUTO_ROW: MutationCheck.JOB_MEMORY_MIB;
			case 'lint': GateLint.rowMemory();
			case BaseLint.ROW: LintHeap.MEMORY_MIB;
			case _: null;
		};
	}

	/**
	 * `command` of each of the gate's `branches` under the lease `mode` gives it (`Branches.leased`): the threads `demand` names, and
	 * on a machine whose memory is bounded those that hold the branch's memory; a heavy branch at most its knee (`SliceGate.kneeOf`).
	 */
	public static function leased(
		mode: LeaseMode, branches: Array<Array<String>>, demand: Array<String> -> Null<Int>, command: Array<String> -> Command,
		label: String, ?history: LeaseHistory
	): Array<String> -> Command {
		return Branches.leased(mode, branches, demand, command, label, history, { memory: of, knee: SliceGate.kneeOf });
	}

	/**
	 * Whether the branch of `branches` running `rows` starts without a lease in a gate of `mode`, its heavy commands taking their
	 * own: infra4's (`GateLint.leasesItsOwn`), and the generated mutants'
	 * where its part of the pool is too small (`MutationLease.byPhase`).
	 */
	public static function leasesItself(
		mode: LeaseMode, branches: Array<Array<String>>, demand: Array<String> -> Null<Int>, rows: Array<String>
	): Bool {
		return GateLint.leasesItsOwn(rows) || (rows[0] == SliceGate.AUTO_ROW && switch mode {
			case Own(_, budget): MutationLease.byPhase(Branches.heavyShare(budget, branches, demand, SliceGate.kneeOf(rows)), budget);
			case Held(_), Unpooled: false;
		});
	}

	/**
	 * What a suite run of a gate asked `options` calls with the shards that still run (`ShardJob.left`), so the threads of an ended
	 * one go back to the pool; null under a lease the gate's process does not hold alone.
	 */
	public static function shardsLeft(options: GateOptions): Null<Int -> Void> {
		return options.ownLease == true ? running -> if (Lease.keep(running, SUITE_PROCESS_MIB)) options.threads = running : null;
	}

}
