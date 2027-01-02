package dev;

import anyparse.core.PoolLease;
import anyparse.proc.Sleep;
import dev.LintScope.WholeReport;
import devkit.Args.UsageError;
import devkit.Lease;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** What the closing lines of a run compare with: the base's suite counts (null: none), and why a base that was awaited left none. */
typedef ClosingBase = { final suite: Null<Array<Int>>; final unread: Null<String>; }

/** The report a lint row keeps, and why there is no base to carry the rest of it from, which leaves it none. */
typedef CarriedLint = WholeReport & { absent: Null<String> };

/**
 * The one answer to "what does a battery row compare with, and has a base snapshot another run is still making arrived": the
 * files of the base's snapshot, each read by a row only once it is there. A run started before its base is complete names a signal
 * file (`BatteryPlan.arrival`), which the run making the snapshot leaves when the snapshot is whole or has failed (`leave`): a row
 * waits for it (`await`) at the point where it reads the base, never before its own work. The signal is empty for a complete
 * snapshot, else it holds the reason there is none. The snapshot's own files are no signal: they are plain copies, written one
 * after another.
 */
@:nullSafety(Strict) final class BaseSnapshot {

	/** How long after its start a run still waits for its base: a whole battery of the base, and the lease that one may queue for. */
	public static inline final WAIT_MS: Float = 90 * 60 * 1000;

	private static inline final POLL_MS: Float = 1000;

	/** The threads of the lease this process runs under, less what a wait gave back; null without one. */
	public var threads(default, null): Null<Int> = PoolLease.threads();

	private final _plan: BatteryPlan;

	public function new(plan: BatteryPlan) {
		_plan = plan;
	}

	/**
	 * Why the base left no snapshot to compare with, or null when it is complete or none is awaited. Returns at once when the signal
	 * stands or its time is over. A branch that has to wait gives its own lease back but for one thread: the base may be queued for it.
	 */
	public function await(waited: Float -> Void): Null<String> {
		final signal: Null<BaseSignal> = _plan.arrival;
		if (signal == null) return null;
		final began: Float = now();
		if (!FileSystem.exists(signal.file) && began < signal.by) {
			if (_plan.ownLease && threads != null && Lease.shrink(1)) threads = 1;
			while (!FileSystem.exists(signal.file) && now() < signal.by)
				Sleep.pause(Math.ceil(Math.max(1, Math.min(POLL_MS, signal.by - now()))));
			waited(now() - began);
		}
		if (!FileSystem.exists(signal.file)) return 'the snapshot of the base ${_plan.base} did not arrive in time: no ${signal.file}';
		final failed: String = File.getContent(signal.file).trim();
		return failed == '' ? null : 'the base ${_plan.base} has no snapshot: $failed';
	}

	/** The snapshot's file ending `suffix`, or null when there is no base or it lacks that file. */
	public function file(suffix: String): Null<String> {
		final base: Null<String> = _plan.base;
		if (base == null) return null;
		final path: String = Path.join([_plan.cache, '$base-$suffix']);
		return FileSystem.exists(path) ? path : null;
	}

	/**
	 * The files a lint re-lints, or null for the whole tree: a base that stands without a lint report has nothing to carry, one still
	 * to come does not widen the lint.
	 */
	public function lintScope(): Null<Array<String>> {
		return _plan.arrival == null && file(LintScope.snapshotName()) == null ? null : _plan.lintScope;
	}

	/**
	 * The report a lint row keeps (`LintScope.whole`) from `fresh`, its lint of `scope`, and this base's report, awaited only when there
	 * is something to carry; `listing` prints the engine's rule listing.
	 */
	public function carry(scope: Null<Array<String>>, fresh: String, listing: () -> String, waited: Float -> Void): CarriedLint {
		final unread: Null<String> = scope == null ? null : await(waited);
		final report: Null<String> = file(LintScope.snapshotName());
		if (unread != null) return { report: null, why: null, absent: unread };
		if (scope != null && report == null)
			return { report: null, why: null, absent: 'the snapshot of the base ${_plan.base} holds no lint report to carry' };
		final whole: WholeReport = LintScope.whole(
			report, scope, fresh, path -> FileSystem.exists(Path.join([_plan.repo, path])), dir -> LintScope.hxFilesBelow(_plan.repo, dir),
			listing
		);
		return { report: whole.report, why: whole.why, absent: null };
	}

	/**
	 * What the end of the run compares with: the counts of a base that arrives late are read only now, those of one that stood at the
	 * start are in the plan.
	 */
	public function closing(waited: Float -> Void): ClosingBase {
		if (_plan.arrival == null) return { suite: _plan.baseSuite, unread: null };
		final unread: Null<String> = await(waited);
		final counts: Null<String> = unread == null ? file('suite.txt') : null;
		return { suite: counts == null ? null : Battery.suiteCounts(counts), unread: unread };
	}

	/**
	 * Say at `file` that the base's snapshot is complete, or with `failed` that it will never come and why. Called after the last
	 * file of the snapshot is written; the signal appears whole, by a rename.
	 */
	public static function leave(file: String, ?failed: String): Void {
		// staged beside the target: a rename never crosses a filesystem
		final staged: String = '$file.${js.Node.process.pid}.tmp';
		final why: String = failed?.trim() ?? '';
		File.saveContent(staged, failed != null && why == '' ? 'no reason given' : why);
		FileSystem.rename(staged, file);
	}

	/**
	 * The signal `file` (`--base-signal`) of a run that starts at `now`
	 * against `base`, or null without one; a usage error with no base.
	 */
	public static function signalOf(file: Null<String>, base: Null<String>, now: Float): Null<BaseSignal> {
		if (file != null && base == null) throw new UsageError('--base-signal needs a base to wait for');
		return file == null ? null : { file: FileSystem.absolutePath(file), by: now + WAIT_MS };
	}

	private static inline function now(): Float {
		return Date.now().getTime();
	}

}
