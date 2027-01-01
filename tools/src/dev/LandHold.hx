package dev;

import dev.LandLock.LandLockBusy;
import devkit.Args.UsageError;
import devkit.Summary;
import haxe.Exception;

/**
 * Runs `work` under the land lock, telling `say` of a wait (`LandLock.hold`). Throws before `work` starts when the lock is not
 * granted, `LandLockBusy` when its wait ran out.
 */
typedef LockTaker = (say: String -> Void, work: () -> Void) -> Void;

/**
 * The one answer to "how does `dev land` itself take the land lock around its steps, and where does the wait show": each
 * `during` takes the lock for one run of steps and records the wait as the step `lock` ahead of them, a row of the table and of
 * the exec ledger. A landing with no taker runs its steps under the lock its caller holds.
 */
@:nullSafety(Strict) final class LandHold {

	/**
	 * Has the landing take the lock in its own process, waiting at most the seconds it is given. Without it the caller holds the
	 * lock: a process that took a lock its own caller holds would wait for itself.
	 */
	public static final OPTION: String = '--lock-wait';

	/** The step, and the ledger row, whose wall is the wait for the land lock. */
	public static final STEP: String = 'lock';

	/** What a landing may hold the lock for, in seconds: longer than its battery may run. */
	private static inline final HELD_SECONDS: Int = 4 * 60 * 60;

	/** Whether the lock was not free within the wait, so the work it was asked for never ran. */
	public var busy(default, null): Bool = false;

	private final _taker: Null<LockTaker>;
	private final _summary: Summary;
	private final _print: String -> Void;

	public function new(taker: Null<LockTaker>, summary: Summary, print: String -> Void) {
		_taker = taker;
		_summary = summary;
		_print = print;
	}

	/** `work` under the lock. A lock that is not granted is a step that did not run, and `work` does not run either. */
	public function during(work: () -> Void): Void {
		final taker: Null<LockTaker> = _taker;
		if (taker == null) {
			work();
			return;
		}
		final asked: Float = Date.now().getTime();
		var granted: Bool = false;
		try {
			taker(_print, () -> {
				granted = true;
				_summary.add(STEP, Passed, Date.now().getTime() - asked);
				work();
			});
		} catch (exception: Exception) {
			if (granted) throw exception;
			busy = exception is LandLockBusy;
			_summary.add(STEP, NotRun(exception.message), Date.now().getTime() - asked);
		}
	}

	/** The pool's land lock through this process's `wf-run`, held as `label` and waited for at most `wait` seconds. */
	public static function ofPool(label: String, wait: Int): LockTaker {
		final wfRun: String = LandLock.installed()
			?? throw new UsageError('no wf-run found to take the land lock through — without $OPTION the caller holds it');
		return (say, work) -> LandLock.hold(wfRun, wait, label, say, work, HELD_SECONDS);
	}

}
