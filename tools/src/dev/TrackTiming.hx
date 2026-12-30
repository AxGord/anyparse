package dev;

import anyparse.grammar.json.JsonFormat;
import devkit.CpuMeter;
import haxe.Exception;
import haxe.io.Path;
import sys.io.File;

using anyparse.util.Arrays;
using Lambda;

/** What one track cost its slot, in milliseconds. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef TrackCost = {

	/** How the track's build was made, one of `TrackTiming.BUILD_KINDS`. */
	final kind: String;

	/** The reset of the slot's worktree and the track's patch. */
	final reset: Int;

	final build: Int;

	/** The suite runs, and the one that answered; absent for a build-only track. */
	final ?run: Int;

	final ?phase: String;

	/** The cpu of every process the track started and that has ended, its children's included; absent where no meter read it. */
	final ?cpu: Int;

}

@:build(anyparse.macro.Build.buildParser(dev.TrackTiming.TrackCost))
@:nullSafety(Strict) private class TrackCostParser {}

@:build(anyparse.macro.Build.buildWriter(dev.TrackTiming.TrackCost, anyparse.format.WriteOptions))
@:nullSafety(Strict) private class TrackCostWriter {}

/**
 * The one answer to "what did a mutation track cost its slot, and what do a run's tracks add up to": the record a slot leaves
 * in the workroot for each track it ran, and the line `dev mutation-check` prints over them. The cpu of a track against the time
 * its slot held it is what the slot computed; the rest of that time it waited.
 */
@:nullSafety(Strict) final class TrackTiming {

	/** The phase of a track its killer-first run answered. */
	public static final KILLERS: String = 'killers';

	/** The kind of a track a build of its pinned classes alone answered. */
	public static final NARROW: String = 'narrow';

	/** The kind of a build the slot's standing compiler server made. */
	public static final WARM: String = 'warm';

	/** The kind of a build a restarted compiler server made, after a warm one failed. */
	public static final RESTARTED: String = 'restarted';

	/** The kind of a build a plain compiler process made. */
	public static final COLD: String = 'cold';

	/** The kind of a track the run's composed build served. */
	public static final SCHEMA: String = 'schema';

	/** The kinds a slot's compiler server builds, in the order a slot tries them. */
	public static final SERVER_KINDS: Array<String> = [WARM, RESTARTED];

	private static inline final MS_PER_SECOND: Int = 1000;
	private static inline final PERCENT: Int = 100;

	/** The order a timing line names the build kinds in (`MutationSlot`). */
	private static final BUILD_KINDS: Array<String> = [NARROW, WARM, RESTARTED, COLD, SCHEMA];

	/** Leave `cost` as the record of track `name`. */
	public static function save(workroot: String, name: String, cost: TrackCost): Void {
		File.saveContent(fileOf(workroot, name), TrackCostWriter.write(cost, JsonFormat.instance.defaultWriteOptions));
	}

	/** The record of track `name`; null for a track that ended before it was timed, or whose slot died while writing it. */
	public static function read(workroot: String, name: String): Null<TrackCost> {
		return try TrackCostParser.parse(File.getContent(fileOf(workroot, name))) catch (_: Exception) null;
	}

	/**
	 * The milliseconds of cpu a track built as `kind` used since `from`; null when no meter read them, and for a build a compiler
	 * server made: the server outlives the track, so its cpu is in no process the meter sees end.
	 */
	public static function cpuOf(kind: String, from: Null<CpuStamp>): Null<Int> {
		final used: Null<Float> = SERVER_KINDS.contains(kind) ? null : CpuMeter.since(from);
		return used == null ? null : ms(used);
	}

	/** `seconds` as the whole milliseconds a record holds. */
	public static function ms(seconds: Float): Int {
		return Math.round(seconds * MS_PER_SECOND);
	}

	/** The line of a run whose `slots` were up for `wall` milliseconds and left `costs`; null when no track was timed. */
	public static function line(costs: Array<TrackCost>, slots: Int, wall: Int): Null<String> {
		if (costs.length == 0) return null;
		final present: Array<String> = costs.map(cost -> cost.kind).distinct();
		final kinds: Array<String> = BUILD_KINDS.filter(k -> present.contains(k)).concat(present.filter(k -> !BUILD_KINDS.contains(k)));
		final builds: String = kinds.map(kind -> {
			final own: Array<TrackCost> = costs.filter(cost -> cost.kind == kind);
			' $kind builds ${own.length} (mean ${mean(own, cost -> cost.build)}s),';
		}).join('');
		final runs: Array<TrackCost> = costs.filter(cost -> cost.run != null);
		final killers: Int = costs.count(cost -> cost.phase == KILLERS);
		final killerNote: String = killers > 0 ? ', $killers answered killer-first' : '';
		final busy: Int = share(total(costs, heldOf), slots * wall);
		final metered: Array<TrackCost> = costs.filter(cost -> cost.cpu != null);
		final cpuNote: String = metered.length == 0
			? '' : ', cpu ${share(total(metered, cost -> cost.cpu ?? 0), total(metered, heldOf))}% of a core a track';
		return 'timing:$builds suite runs ${runs.length} (mean ${mean(runs, cost -> cost.run ?? 0)}s)$killerNote, '
			+ 'resets (mean ${mean(costs, cost -> cost.reset)}s), slots busy $busy%$cpuNote';
	}

	/** The seconds the tracks of `costs` held their slots together. */
	public static function ran(costs: Array<TrackCost>): Float {
		return total(costs, heldOf) / MS_PER_SECOND;
	}

	private static function fileOf(workroot: String, name: String): String {
		return Path.join([workroot, '$name.timing']);
	}

	/** The milliseconds a track held its slot. */
	private static function heldOf(cost: TrackCost): Int {
		return cost.reset + cost.build + (cost.run ?? 0);
	}

	private static function total(costs: Array<TrackCost>, of: TrackCost -> Int): Float {
		return costs.fold((cost, sum: Float) -> sum + of(cost), 0.0);
	}

	/** The mean of `of` over `costs`, in whole seconds. */
	private static function mean(costs: Array<TrackCost>, of: TrackCost -> Int): Int {
		return costs.length == 0 ? 0 : Math.round(total(costs, of) / costs.length / MS_PER_SECOND);
	}

	private static function share(part: Float, whole: Float): Int {
		return whole <= 0 ? 0 : Math.round(part / whole * PERCENT);
	}

}
