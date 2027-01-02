package unit.dev;

import anyparse.grammar.json.JsonFormat;
import dev.BaseSignal;
import dev.Battery;
import dev.BatteryPlan;
import dev.BatteryPlanWriter;
import dev.GateTree;
import dev.LintHeap;
import devkit.BranchReportJson;
import devkit.BranchReportJsonParser;
import devkit.Cmd.cmd;
import devkit.StepRecord;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/**
 * The land a stand-in battery runs for: the classes of its impact suite (every one when absent), its base's snapshot and the signal
 * that one arrives by, the files its lint is scoped to, the client tree and whether the branch runs under a lease of its own.
 */
typedef StandInLand = {
	final ?only: Array<String>;
	final ?base: String;
	final ?arrival: BaseSignal;
	final ?ownLease: Bool;
	final ?lintScope: Array<String>;
	final ?client: String;
}

/** The stand-in trees the lint-heap tests run the whole-tree lint sites on: a tree whose engine is a shell stub. */
@:nullSafety(Strict) final class LintStandIn {

	/**
	 * The stand-in's first line: it drops the Haxe default a dev tool names
	 * after the command, so a script reads `$1 $2…` as the call's own words.
	 */
	public static final HAXE_DEFAULT_DROPPED: String =
		'cmd="$$1"; shift; if [ "$$1" = --lang-default ]; then shift 2; fi; set -- "$$cmd" "$$@"\n';

	/** A stand-in heap probe: run as a script it reports a heap limit of 1000 MiB. */
	public static final PROBE_1000: String = 'process.stdout.write("1048576000\\n");\n';

	private static inline final BYTES_PER_MIB: Int = 1024 * 1024;

	/**
	 * `tree`, created with `stub` as its `bin/apq` launcher.
	 */
	public static function engine(tree: String, stub: String): String {
		FileSystem.createDirectory(Path.join([tree, 'bin']));
		File.saveContent(Path.join([tree, 'bin/apq']), stub);
		return tree;
	}

	/** Run the battery's lint row on `tree`, its work and cache directories under `dir`: the branch's exit status. */
	public static function batteryLint(dir: TempDir, tree: String): Int {
		return runBattery(dir, tree, 'lint', {});
	}

	/** Run the battery's row `row` on `tree` for `land`, its work and cache directories under `dir`: what the row left. */
	public static function battery(dir: TempDir, tree: String, row: String, ?land: StandInLand): StepRecord {
		return branch(dir, tree, [row], land ?? {}).steps[0];
	}

	/** A slice gate's tree: a git repository with one commit, its logs beside it, and `stub` as its engine. */
	public static function gate(dir: TempDir, stub: String): GateTree {
		final tree: String = engine(dir.file('tree'), stub);
		final logs: String = dir.file('logs');
		FileSystem.createDirectory(logs);
		FileSystem.createDirectory(Path.join([tree, 'src']));
		File.saveContent(Path.join([tree, 'src/Main.hx']), 'class Main {}\n');
		File.saveContent(Path.join([tree, 'bin/apq-js.hxml']), '');
		File.saveContent(Path.join([tree, 'bin/apq-js-common.hxml']), '');
		final git: Array<String> = ['-c', 'user.name=t', '-c', 'user.email=t@t'];
		cmd('git init -q -b main').at(tree).check();
		cmd('git add -A').at(tree).check();
		cmd('git $git commit -q -m base').at(tree).check();
		return new GateTree({
			tree: tree,
			logs: logs,
			baseline: false,
			frozen: [],
			infra: [],
			arms: [],
			allow: [],
			allowArms: [],
			noArms: false,
			threads: null,
			run: 'r'
		});
	}

	/** The lines of a stub that leave, on `--all`, a peak of `peakMiB` MiB where the heap probe of a real engine would. */
	public static function heapStub(peakMiB: Int): String {
		return 'case "$$*" in *--all*) mkdir -p "$$ANYPARSE_LINT_HEAP_OUT"; '
			+ 'echo ${peakMiB * BYTES_PER_MIB} > "$$ANYPARSE_LINT_HEAP_OUT/1";; esac\n';
	}

	/** `engine` with a probe beside it, so the heap its lints leave is judged against a budget of 1000 MiB. */
	public static function heapEngine(tree: String, stub: String): Void {
		FileSystem.createDirectory(Path.join([engine(tree, stub), 'tools']));
		File.saveContent(Path.join([tree, LintHeap.PROBE]), PROBE_1000);
	}

	/** Run the battery's branch `rows` on `tree` for `land`, its work and cache directories under `dir`: the report it left. */
	public static function branch(dir: TempDir, tree: String, rows: Array<String>, land: StandInLand): BranchReportJson {
		Assert.equals(0, runBattery(dir, tree, rows.join(','), land));
		return BranchReportJsonParser.parse(File.getContent(dir.file('work/branch-${rows[0]}.json')));
	}

	private static function runBattery(dir: TempDir, tree: String, row: String, land: StandInLand): Int {
		final work: String = dir.file('work');
		FileSystem.createDirectory(work);
		FileSystem.createDirectory(dir.file('cache'));
		final plan: BatteryPlan = {
			repo: tree,
			work: work,
			cache: dir.file('cache'),
			head: 'h1',
			base: land.base,
			arrival: land.arrival,
			baseSuite: null,
			only: land.only,
			shards: 1,
			quick: true,
			snapshot: false,
			allowBlast: false,
			allow: [],
			client: land.client,
			jvmOff: true,
			jvmFull: false,
			lintScope: land.lintScope,
			run: 'r',
			ownLease: land.ownLease ?? false
		};
		File.saveContent(Path.join([work, 'plan.json']), BatteryPlanWriter.write(plan, JsonFormat.instance.compactWriteOptions));
		return Battery.main(['--rows', row, '--plan', Path.join([work, 'plan.json'])]);
	}

}
