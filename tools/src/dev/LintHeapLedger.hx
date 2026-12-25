package dev;

import dev.LandProbeFold.QueueSink;
import dev.LessonsFile.Lesson;
import dev.LintHeap.HeapVerdict;
import devkit.Args;
import devkit.BoundedLog;
import devkit.Table;
import haxe.io.Path;

using Lambda;
using StringTools;

/**
 * One measured lint run: when it ended, which lint it was, the commit it linted, its peak live heap and the budget it
 * is held to (both in MiB), its wall time, and whether it filed a queue line.
 */
typedef HeapRecord = {
	final at: Float;
	final source: String;
	final sha: String;
	final peakMiB: Float;
	final budgetMiB: Float;
	final wallMs: Float;
	final filed: Bool;
}

/** One measured lint of a run: the ledger's name for it and the directory its node processes leave their readings in. */
typedef HeapProbe = { final source: String; final out: String; }

/** The run measured lints belong to: the tree whose probe reads the budget, the commit it is, and the lints' wall time. */
typedef LintRun = { final tree: String; final sha: String; final wallMs: Float; }

/**
 * The one answer to "how much heap did the lint runs take against node's default limit, and which land pushed it up":
 * each measured lint leaves one line `at TAB source TAB sha TAB peak_mib TAB budget_mib TAB wall_ms TAB filed` in a file
 * under the blast cache, which `dev lint-heap status` reads. A peak over the budget is red. A peak above the warn share
 * files a queue line when it crosses the share, and again each time it climbs a further step above the last line it
 * filed, so a heap that stays high files once per step and not once per land.
 */
@:nullSafety(Strict) final class LintHeapLedger {

	public static inline final USAGE: String = 'usage: dev lint-heap status [--last <n>] [--file <lint-heap.tsv>]';

	/** The climb above the last filed peak, as a share of the budget, that files another line: less is where the collections fell. */
	public static inline final STEP_SHARE: Float = 0.05;

	/** The file's name under the cache directory. */
	public static final FILE: String = 'lint-heap.tsv';

	/** The whole-tree lint a post-land runs: the only source whose climb files a queue line. */
	public static final POST_LAND: String = 'post-land';

	/** The battery's lint of the project, scoped to what a change reaches on an impact land. */
	public static final BATTERY: String = 'battery';

	/** The battery's lint of the client tree. */
	public static final BATTERY_CLIENT: String = 'battery-client';

	/** The most lines the file keeps; past it a record compacts the file. */
	private static inline final MAX_LINES: Int = 500;

	private static inline final FIELDS: Int = 7;
	private static inline final SHOWN: Int = 10;
	private static inline final SHORT_SHA: Int = 8;
	private static inline final PERCENT: Float = 100;
	private static inline final MS_PER_SECOND: Float = 1000;
	private static final YES: String = 'yes';
	private static final ID_PREFIX: String = 'LINT-HEAP-WARN';

	private final _log: BoundedLog;

	public function new(file: String) {
		_log = new BoundedLog(file);
	}

	/** One more record. */
	public function record(entry: HeapRecord): Void {
		_log.append(encode(entry), MAX_LINES, lines -> lines.slice(-MAX_LINES));
	}

	/** Every record the file holds, oldest first; a line that is no record is skipped. */
	public function records(): Array<HeapRecord> {
		final read: Array<HeapRecord> = [];
		for (line in _log.lines()) {
			final entry: Null<HeapRecord> = decode(line);
			if (entry != null) read.push(entry);
		}
		return read;
	}

	/**
	 * Judge `reading` against the records before it, file a queue line through `sink` when one is due, and record it: null
	 * when the peak is within the budget, else why the run is red. `note` hears what became of a line it filed.
	 */
	public function judge(reading: HeapRecord, sink: QueueSink, note: String -> Void): Null<String> {
		final earlier: Array<HeapRecord> = records().filter(entry -> entry.source == reading.source);
		var filed: Bool = false;
		if (dueToFile(earlier, reading)) {
			final lesson: Lesson = lessonOf(reading, earlier.length == 0 ? null : earlier[earlier.length - 1]);
			final refused: Null<String> = sink(lesson);
			filed = refused == null;
			note(filed ? 'lint-heap: filed ${lesson.id}' : 'lint-heap: ${lesson.id} not filed: $refused');
		}
		record({
			at: reading.at,
			source: reading.source,
			sha: reading.sha,
			peakMiB: reading.peakMiB,
			budgetMiB: reading.budgetMiB,
			wallMs: reading.wallMs,
			filed: filed
		});
		return overBudget(reading);
	}

	/**
	 * Record the reading each of `probes` left, from the lints of `run`, with a line to `note` for each: why each one over
	 * the budget makes the run red, none when all are within it or none left a reading.
	 */
	public function recorded(probes: Array<HeapProbe>, run: LintRun, note: String -> Void): Array<String> {
		final over: Array<String> = [];
		for (probe in probes) {
			final peak: Null<Float> = LintHeap.peakIn(probe.out);
			final reading: Null<HeapRecord> = peak == null ? null : readingOf(probe.source, run, peak);
			if (reading == null) continue;
			note('${probe.source} lint ${LintHeap.line(reading.peakMiB, reading.budgetMiB)}');
			record(reading);
			final why: Null<String> = overBudget(reading);
			if (why != null) over.push(why);
		}
		return over;
	}

	/**
	 * The usual wall of the lints of `source`, the median of the latest records, 0 when there is none. A wall counts the wait for
	 * the lint's lease, so a few runs queued for long must not move the answer.
	 */
	public function usualWallMs(source: String): Float {
		return SliceStats.median([ for (entry in records()) if (entry.source == source) entry.wallMs ].slice(-SHOWN));
	}

	/** The ledger under the cache directory `cache`. */
	public static inline function under(cache: String): LintHeapLedger {
		return new LintHeapLedger(Path.join([cache, FILE]));
	}

	public static inline function main(argv: Array<String>): Int {
		return run(argv, Sys.println);
	}

	/** `dev lint-heap status`: the recent records as a table, oldest first. */
	public static function run(argv: Array<String>, print: String -> Void): Int {
		final args: Args = new Args(argv);
		final last: Null<String> = args.option('--last');
		final file: String = args.option('--file') ?? Path.join([Land.cacheDir(Sys.getEnv), FILE]);
		final words: Array<String> = args.rest(['<status>']);
		if (words.length != 1 || words[0] != 'status') throw new UsageError('the one verb is status');
		final shown: Int = last == null ? SHOWN : Std.parseInt(last) ?? SHOWN;
		print(render(new LintHeapLedger(file).records().slice(-shown)));
		return 0;
	}

	/** Why `reading` makes its run red, its peak being over the budget; null when it is not. */
	public static function overBudget(reading: HeapRecord): Null<String> {
		return LintHeap.verdictOf(reading.peakMiB, reading.budgetMiB) == Over
			? 'the ${reading.source} lint of ${reading.sha} ${LintHeap.line(reading.peakMiB, reading.budgetMiB)}, over the budget' : null;
	}

	/**
	 * Whether `reading`, after the records `earlier` of its source, files a queue line: it is above the warn share, and no
	 * line was filed since the source was last within it, or the peak climbed a step above the last one filed.
	 */
	public static function dueToFile(earlier: Array<HeapRecord>, reading: HeapRecord): Bool {
		if (LintHeap.verdictOf(reading.peakMiB, reading.budgetMiB) == Within) return false;
		var index: Int = earlier.length;
		while (--index >= 0) {
			final entry: HeapRecord = earlier[index];
			if (LintHeap.verdictOf(entry.peakMiB, entry.budgetMiB) == Within) return true;
			if (entry.filed) return reading.peakMiB >= entry.peakMiB + reading.budgetMiB * STEP_SHARE;
		}
		return true;
	}

	/** The queue line `reading` files, naming its land and its delta against `previous`, the record before it. */
	public static function lessonOf(reading: HeapRecord, previous: Null<HeapRecord>): Lesson {
		final delta: String = previous == null
			? 'there is no earlier record'
			: 'the record before it, at ${short(previous.sha)}, peaked at ${mib(previous.peakMiB)} MiB: '
				+ '${signed(reading.peakMiB - previous.peakMiB)} MiB';
		return {
			slice: short(reading.sha),
			id: '$ID_PREFIX-${short(reading.sha).toUpperCase()}',
			kind: LessonsFile.REPRODUCED,
			touches: [],
			repro: 'node bin/dev.js lint-heap status',
			text: 'The ${reading.source} lint of the land ${reading.sha} ${LintHeap.line(reading.peakMiB, reading.budgetMiB)}'
				+ ', above the warn line of ${Math.round(LintHeap.WARN_SHARE * PERCENT)}%; $delta. Bring the peak back under the warn '
				+ 'line: past the budget every land is red (docs/testing.md § "The lint\'s heap is a budget").'
		};
	}

	/** `records` as a table, one row each. */
	public static function render(records: Array<HeapRecord>): String {
		return records.length == 0 ? 'lint-heap: no records' : Table.render(
			['when', 'source', 'sha', 'peak MiB', 'budget MiB', 'share', 'wall s', 'filed'],
			[
				for (entry in records)
					[
						DateTools.format(Date.fromTime(entry.at), '%Y-%m-%d %H:%M'),
						entry.source,
						short(entry.sha),
						mib(entry.peakMiB),
						mib(entry.budgetMiB),
						'${Math.round(entry.peakMiB / entry.budgetMiB * PERCENT)}%',
						'${Math.round(entry.wallMs / MS_PER_SECOND)}',
						entry.filed ? YES : ''
					]
			]
		);
	}

	/** `entry` as one line. */
	public static function encode(entry: HeapRecord): String {
		return [
			'${Math.round(entry.at)}',
			clean(entry.source),
			clean(entry.sha),
			mib(entry.peakMiB),
			mib(entry.budgetMiB),
			'${Math.round(entry.wallMs)}',
			entry.filed ? YES : ''
		].join('\t');
	}

	/** The record `line` holds, or null when it is none. */
	public static function decode(line: String): Null<HeapRecord> {
		final fields: Array<String> = line.split('\t');
		if (fields.length != FIELDS) return null;
		final numbers: Array<Float> = [fields[0], fields[3], fields[4], fields[5]].map(Std.parseFloat);
		return numbers.exists(Math.isNaN) ? null : {
			at: numbers[0],
			source: fields[1],
			sha: fields[2],
			peakMiB: numbers[1],
			budgetMiB: numbers[2],
			wallMs: numbers[3],
			filed: fields[6] == YES
		};
	}

	/**
	 * The record of a lint of `run` named `source` that peaked at `peak` MiB, against the budget the probe of the run's tree
	 * reads now; null when node reports no heap limit.
	 */
	public static function readingOf(source: String, run: LintRun, peak: Float): Null<HeapRecord> {
		final budget: Null<Float> = LintHeap.budget(Path.join([run.tree, LintHeap.PROBE]));
		return budget == null ? null : {
			at: Date.now().getTime(),
			source: source,
			sha: run.sha,
			peakMiB: peak,
			budgetMiB: budget,
			wallMs: run.wallMs,
			filed: false
		};
	}

	private static inline function short(sha: String): String {
		return sha.substr(0, SHORT_SHA);
	}

	private static inline function mib(value: Float): String {
		return '${Math.round(value)}';
	}

	private static inline function clean(text: String): String {
		return text.replace('\t', ' ').replace('\n', ' ');
	}

	private static function signed(value: Float): String {
		return value >= 0 ? '+${mib(value)}' : mib(value);
	}

}
