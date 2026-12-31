package devkit;

/**
 * The one answer to "how much memory may the processes a tool runs at once hold on this machine": a bound where the kernel kills a
 * process when memory runs out, none where the system compresses and swaps instead. A process that needs more than one
 * thread's part of the bound takes the threads whose parts hold it (`threads`), so a pool that admits by threads admits by
 * memory too.
 */
@:nullSafety(Strict) final class MachineMemory {

	/** What the bound leaves for the system, the session that started the tool and the tool's own processes, in MiB. */
	public static inline final RESERVE_MIB: Int = 2 * 1024;

	/** The environment variable that declares the machine's memory in MiB instead of what the system reports; 0 declares no bound. */
	public static final VAR: String = 'ANYPARSE_MEMORY_MIB';

	private static inline final BYTES_PER_MIB: Float = 1024 * 1024;

	/** The MiB this machine's processes may hold at once, or null when nothing bounds them. */
	public static function bound(): Null<Int> {
		return boundOf(Sys.getEnv(VAR), Sys.systemName(), total());
	}

	/**
	 * The bound of a machine of `total` MiB running `system`, whose memory `declared` replaces when it is a number: a declared
	 * size bounds any system, a reported one only Linux, whose kernel kills when memory runs out.
	 */
	public static function boundOf(declared: Null<String>, system: String, total: Int): Null<Int> {
		final named: Null<Int> = Std.parseInt(declared ?? '');
		final memory: Int = named ?? (system == 'Linux' ? total : 0);
		return memory <= 0 ? null : Std.int(Math.max(1, memory - RESERVE_MIB));
	}

	/** Whether processes that hold `mib` MiB together fit this machine. */
	public static function holds(mib: Int): Bool {
		final most: Null<Int> = bound();
		return most == null || mib <= most;
	}

	/** The fewest of a pool's `budget` threads whose part of this machine's memory holds `mib` MiB; one when nothing bounds it. */
	public static function threads(mib: Null<Int>, budget: Int): Int {
		return threadsOf(mib, budget, bound());
	}

	/** `threads` on a machine bound to `most` MiB: at least one, and at most `budget` however much is asked. */
	public static function threadsOf(mib: Null<Int>, budget: Int, most: Null<Int>): Int {
		return mib == null || most == null ? 1 : Std.int(Math.max(1, Math.min(budget, Math.ceil(mib * budget / most))));
	}

	/** Why a process that holds `mib` MiB cannot run on this machine, for a row; null when it can. */
	public static function refusal(mib: Int): Null<String> {
		return holds(mib) ? null : 'needs $mib MiB of memory, and this machine has ${bound()} MiB to give';
	}

	/**
	 * What a row says of a process `signal` ended (`Result.killed`; null when the run cannot name it). Memory is named only for the
	 * signal the kernel ends a process with, and only where it does so (`bound`): elsewhere someone else sent it.
	 */
	public static function killed(signal: Null<String>): String {
		final memory: String = signal == Result.KILL && bound() != null ? ', probably out of memory (this machine has ${total()} MiB)' : '';
		return 'killed by ${signal ?? 'a signal'}$memory';
	}

	/** The memory the system reports, in MiB. */
	private static function total(): Int {
		return Std.int(js.node.Os.totalmem() / BYTES_PER_MIB);
	}

}
