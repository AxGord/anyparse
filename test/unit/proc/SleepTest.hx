package unit.proc;

import anyparse.proc.Sleep;

/** `Sleep.pause`: the calling thread waits the whole span, and parks while it does. */
@:nullSafety(Strict) final class SleepTest extends Test {

	/** Milliseconds paused: long enough to read off a clock, short enough to cost nothing. */
	private static inline final SPAN_MS: Int = 150;

	/** Microseconds in a millisecond. */
	private static inline final MICROS_PER_MS: Int = 1000;

	/** Pauses a parked thread has to show one undisturbed reading in. */
	private static inline final PAUSES: Int = 5;

	/** CPU milliseconds no spinning pause stays under, even one a loaded machine keeps off its core for most of the span. */
	private static inline final PARKED_CPU_MS: Int = 3;

	/** The call returns only after the span has passed. */
	@:pin('control')
	@:killer('M-SLEEP-RETURNS-AT-ONCE')
	public function testPauseBlocksForTheSpan(): Void {
		final began: Float = Date.now().getTime();
		Sleep.pause(SPAN_MS);
		Assert.isTrue(Date.now().getTime() - began >= SPAN_MS, 'the thread waited the whole span');
	}

	/**
	 * The wait parks the thread: some pause costs next to no CPU time, where a clock-polling wait computes in every one.
	 * The reading is the whole process's, so one pause proves nothing: the engine's helper threads (garbage collection, compilation)
	 * go on working through it.
	 */
	@:pin('control')
	@:killer('M-SLEEP-SPINS')
	public function testPauseParksTheThread(): Void {
		#if nodejs
		var least: Float = Math.POSITIVE_INFINITY;
		for (_ in 0...PAUSES) if (least >= PARKED_CPU_MS) {
			final before: Float = cpuMicros();
			Sleep.pause(SPAN_MS);
			least = Math.min(least, (cpuMicros() - before) / MICROS_PER_MS);
		}
		Assert.isTrue(least < PARKED_CPU_MS, 'the least CPU time of $PAUSES pauses is next to none: $least ms');
		#else
		Assert.pass('no parked wait to measure on this target');
		#end
	}

	#if nodejs
	/** User plus system CPU time this process has spent, in microseconds. */
	private static function cpuMicros(): Float {
		return js.Syntax.code('(function () { const u = process.cpuUsage(); return u.user + u.system; })()');
	}
	#end

}
