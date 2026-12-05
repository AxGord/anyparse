package unit.dev;

import dev.LessonsFile.Lesson;
import dev.LintHeap;
import dev.LintHeapLedger;
import dev.PostLand;
import devkit.Branches;
import devkit.Command;
import devkit.Lease.LeaseMode;
import devkit.Summary.Outcome;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;

/**
 * The lint's heap as a budget: the budget is the heap limit node reports at run time, a post-land peak above the warn
 * share files a queue line naming its land and its delta, and a peak over the budget makes the post-land and the battery
 * red. Every reading here is a fake record or a stand-in engine that leaves one.
 */
@:nullSafety(Strict) final class LintHeapBudgetTest extends Test {

	private static inline final BUDGET: Float = 4000;

	/** A stand-in engine: on `--all` it leaves a peak of 2000 MiB where the probe would, and prints an empty report. */
	private static final STUB: String = 'case "$$*" in *--all*) mkdir -p "$$ANYPARSE_LINT_HEAP_OUT"; '
		+ 'echo 2097152000 > "$$ANYPARSE_LINT_HEAP_OUT/1"; printf \'[]\';; *) printf \'[]\';; esac\n';

	/** A stand-in probe: run as a script it reports a heap limit of 1000 MiB. */
	private static final PROBE_1000: String = 'process.stdout.write("1048576000\\n");\n';

	/** The budget is what the probe reports of the node that runs it, read now: a limit of 1000 MiB is a budget of 1000. */
	@:pin('control')
	@:killer('M-LINT-HEAP-BUDGET-CONSTANT')
	public function testTheBudgetIsTheHeapLimitTheProbeReportsAtRunTime(): Void {
		TempDir.with(dir -> {
			final probe: String = dir.file('probe.cjs');
			File.saveContent(probe, PROBE_1000);
			Assert.equals(1000.0, LintHeap.budget(probe));
		});
	}

	/** A node process run under `measured` leaves the live peak of its full collections for `peakIn` to read. */
	@:pin('control')
	@:killer('M-LINT-HEAP-UNMEASURED')
	public function testAMeasuredNodeProcessLeavesItsPeak(): Void {
		final repo: String = Sys.getCwd();
		Assert.isTrue(FileSystem.exists(Path.join([repo, LintHeap.PROBE])), 'no probe under $repo');
		TempDir.with(dir -> {
			final out: String = dir.file('heap');
			LintHeap.measured(Command.of(['node', '--expose-gc', '-e', 'global.gc()']), repo, out).run();
			final peak: Null<Float> = LintHeap.peakIn(out);
			Assert.isTrue(peak != null && peak > 0, 'the measured process left no peak: $peak');
			Assert.isFalse(FileSystem.exists(out), 'the readings were not removed');
		});
	}

	/** A post-land peak above the warn share files one queue line, naming its land and its delta against the record before it. */
	@:pin('control')
	@:killer('M-LINT-HEAP-WARN-UNFILED')
	public function testAPeakAboveTheWarnShareFilesALineNamingTheLandAndItsDelta(): Void {
		TempDir.with(dir -> {
			final ledger: LintHeapLedger = new LintHeapLedger(dir.file('lint-heap.tsv'));
			ledger.record(recordOf('aaaa1111', 2000, false));
			final filed: Array<Lesson> = [];
			final red: Null<String> = ledger.judge(recordOf('bbbb2222cccc', 3000, false), lesson -> {
				filed.push(lesson);
				return null;
			}, note -> {});
			Assert.isNull(red);
			Assert.equals(1, filed.length);
			Assert.equals('LINT-HEAP-WARN-BBBB2222', filed[0].id);
			Assert.isTrue(filed[0].text.indexOf('bbbb2222cccc') >= 0, 'the line does not name the land: ${filed[0].text}');
			Assert.isTrue(filed[0].text.indexOf('+1000 MiB') >= 0, 'the line does not name the delta: ${filed[0].text}');
			Assert.isTrue(ledger.records()[1].filed, 'the record does not say it filed');
		});
	}

	/** A peak within the warn share files nothing and is recorded unfiled. */
	@:pin('control')
	@:killer('M-LINT-HEAP-WARN-SHARE-DROPPED')
	public function testAPeakWithinTheWarnShareFilesNothing(): Void {
		TempDir.with(dir -> {
			final ledger: LintHeapLedger = new LintHeapLedger(dir.file('lint-heap.tsv'));
			final filed: Array<Lesson> = [];
			Assert.isNull(ledger.judge(recordOf('aaaa1111', 2000, false), lesson -> {
				filed.push(lesson);
				return null;
			}, note -> {}));
			Assert.equals(0, filed.length);
			Assert.equals(1, ledger.records().length);
		});
	}

	/** A peak that stays above the warn share files again only once it climbs a step above the last line it filed. */
	@:pin('control')
	@:killer('M-LINT-HEAP-STEP-DROPPED')
	public function testAPeakHeldAboveTheWarnShareFilesOncePerStep(): Void {
		final earlier: Array<HeapRecord> = [recordOf('aaaa1111', 3000, true)];
		Assert.isFalse(LintHeapLedger.dueToFile(earlier, recordOf('bbbb2222', 3050, false)));
		Assert.isTrue(LintHeapLedger.dueToFile(earlier, recordOf('bbbb2222', 3300, false)));
		Assert.isTrue(LintHeapLedger.dueToFile([recordOf('aaaa1111', 2000, false)], recordOf('bbbb2222', 3050, false)));
		final unfiledSince: Array<HeapRecord> = [recordOf('aaaa1111', 3000, true), recordOf('bbbb2222', 3100, false)];
		Assert.isFalse(LintHeapLedger.dueToFile(unfiledSince, recordOf('cccc3333', 3150, false)));
		Assert.isTrue(LintHeapLedger.dueToFile(unfiledSince, recordOf('cccc3333', 3300, false)));
	}

	/** The whole lint of a post-land that peaks over the budget makes the land red, and the ledger keeps the reading. */
	@:pin('control')
	@:killer('M-LINT-HEAP-POSTLAND-RED')
	public function testAPeakOverTheBudgetMakesThePostLandRed(): Void {
		TempDir.with(dir -> {
			final tree: String = standIn(dir.file('tree'));
			final cache: String = dir.file('cache');
			FileSystem.createDirectory(cache);
			final outcome: Outcome = PostLand.wholeLint(tree, 'abc', cache, tree);
			switch outcome {
				case Failed(why):
					Assert.isTrue(why.indexOf('over the budget') >= 0, 'the red is not the heap: $why');
				case _:
					Assert.fail('a whole lint over the budget is not red: $outcome');
			}
			final kept: Array<HeapRecord> = LintHeapLedger.under(cache).records();
			Assert.equals(1, kept.length);
			Assert.equals(2000.0, kept[0].peakMiB);
			Assert.equals(1000.0, kept[0].budgetMiB);
		});
	}

	/** The battery's lint row that peaks over the budget is red, and the ledger keeps the reading. */
	@:pin('control')
	@:killer('M-LINT-HEAP-BATTERY-RED')
	public function testAPeakOverTheBudgetMakesTheBatteryLintRowRed(): Void {
		TempDir.with(dir -> {
			Assert.equals(0, LintStandIn.batteryLint(dir, standIn(dir.file('tree'))), 'a branch run answers 0, its rows say red');
			final row: Outcome = Branches.decode(File.getContent(Path.join([dir.file('work'), 'branch-lint.json']))).steps[0].outcome;
			switch row {
				case Failed(why):
					Assert.isTrue(why.indexOf('over the budget') >= 0, 'the red is not the heap: $why');
				case _:
					Assert.fail('a battery lint over the budget is not red: $row');
			}
			final kept: Array<HeapRecord> = LintHeapLedger.under(dir.file('cache')).records();
			Assert.equals(1, kept.length);
			Assert.equals(LintHeapLedger.BATTERY, kept[0].source);
		});
	}

	/** `dev lint-heap status` prints the most recent records, one row each, under a header. */
	@:pin('control')
	@:killer('M-LINT-HEAP-STATUS-EMPTY')
	public function testTheStatusTableListsTheRecentRecords(): Void {
		TempDir.with(dir -> {
			final file: String = dir.file('lint-heap.tsv');
			final ledger: LintHeapLedger = new LintHeapLedger(file);
			for (sha in ['aaaa1111', 'bbbb2222', 'cccc3333']) ledger.record(recordOf(sha, 2000, false));
			final printed: Array<String> = [];
			Assert.equals(0, LintHeapLedger.run(['status', '--last', '2', '--file', file], printed.push));
			final table: Array<String> = printed.join('\n').split('\n');
			Assert.equals(3, table.length);
			Assert.isTrue(table[0].indexOf('peak MiB') >= 0, 'no header: ${table[0]}');
			Assert.isTrue(table[1].indexOf('bbbb2222') >= 0 && table[2].indexOf('cccc3333') >= 0, 'not the recent rows: $table');
		});
	}

	/** A whole lint that reported but left no heap reading is not judged and not red, and says so instead of passing in silence. */
	@:pin('control')
	@:killer('M-LINT-HEAP-NO-READING-SILENT')
	public function testAWholeLintWithoutAReadingSaysItIsNotJudged(): Void {
		TempDir.with(dir -> {
			final tree: String = standIn(dir.file('tree'), 'printf \'[]\'\n');
			final cache: String = dir.file('cache');
			FileSystem.createDirectory(cache);
			final notes: Array<String> = [];
			Assert.isTrue(PostLand.wholeLint(tree, 'abc', cache, tree, Unpooled, notes.push) == Passed);
			Assert.isTrue(notes.exists(line -> line.indexOf('left no heap reading, not judged') >= 0), 'no line says so: $notes');
			Assert.equals(0, LintHeapLedger.under(cache).records().length);
		});
	}

	/** A post-land record at `sha` that peaked at `peak` MiB of a 4000 MiB budget. */
	private static function recordOf(sha: String, peak: Float, filed: Bool): HeapRecord {
		return {
			at: 0,
			source: LintHeapLedger.POST_LAND,
			sha: sha,
			peakMiB: peak,
			budgetMiB: BUDGET,
			wallMs: 1,
			filed: filed
		};
	}

	/** A tree whose engine is `stub` (by default one that leaves a 2000 MiB peak) and whose probe reports a 1000 MiB limit. */
	private static function standIn(tree: String, ?stub: String): String {
		FileSystem.createDirectory(Path.join([LintStandIn.engine(tree, stub ?? STUB), 'tools']));
		File.saveContent(Path.join([tree, LintHeap.PROBE]), PROBE_1000);
		return tree;
	}

}
