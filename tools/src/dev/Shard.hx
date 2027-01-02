package dev;

import anyparse.core.PoolLease;
import anyparse.proc.ProcessSpawn;
import anyparse.query.cli.CliIo;
import dev.ShardPlan;
import dev.TestTranscript;
import devkit.Args;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.FixtureCache;
import devkit.Lease;
import devkit.MachineMemory;
import devkit.Pool;
import devkit.Result;
import devkit.TmpLifecycle;
import haxe.Exception;
import haxe.Timer;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;

/** What a run found wrong so far: every reason in the order found, whether it is red, whether a shard did not finish. */
private final class Verdict {

	public final reasons: Array<String> = [];

	/** The tests the red shards name as not passing, `Class.method`. */
	public final failing: Array<String> = [];

	/** The first failure a red shard names, after the shard. */
	public var locus: Null<String> = null;

	public var red: Bool = false;
	public var partial: Bool = false;

	/** Whether `failing` names the whole of the red: false once any reason no failing test carries is recorded. */
	public var whole: Bool = true;

	/** The first process of the run a signal from outside ended, and which; null when none did. */
	private var _killed: Null<String> = null;

	/** The first process that crashed or died on the node heap limit, and the signal: an end the tree answers for; null when none did. */
	private var _crashed: Null<String> = null;

	/** Whether the run is red for something its processes answered, beside any that was killed. */
	private var _answered: Bool = false;

	public function new() {}

	/** Whether a signal ended any process of the run. */
	public inline function cut(): Bool {
		return (_crashed ?? _killed) != null;
	}

	/** Record `reason`, which makes the run red on something `failing` does not name. */
	public function fail(reason: String): Void {
		whole = false;
		named(reason);
	}

	/** Record `reason`, which makes the run red on tests `failing` names. */
	public function named(reason: String): Void {
		_answered = true;
		add(reason);
	}

	/** Record that a signal ended `process`, whose run is `result`: the run is red, and what that process did not run is not known. */
	public function kill(process: String, result: Result): Void {
		final reason: String = '$process was ${MachineMemory.killed(result.signal)}';
		if (PhaseEnd.cutShort(result))
			_killed ??= reason
		else
			_crashed ??= reason;
		whole = false;
		partial = true;
		add(reason);
	}

	/** A process a signal ended, one that crashed first, and which signal, when the run is red for such ends alone; null otherwise. */
	public function signalled(): Null<String> {
		return _answered ? null : _crashed ?? _killed;
	}

	/** Why the run is no answer about the tree: what `signalled` names, when every such end came from outside. */
	public function unanswered(): Null<String> {
		return _crashed == null ? signalled() : null;
	}

	private function add(reason: String): Void {
		red = true;
		reasons.push(reason);
	}

}

/** One `dev shard` run, as `Shard.run` takes it. */
typedef ShardJob = {

	var repo: String;
	var testJs: String;
	var shards: Int;
	var verify: Bool;
	var expect: Null<SuiteCounts>;
	var planOnly: Bool;
	var keep: Bool;
	var timings: Null<String>;

	/** The fixture-cache store the shards' probe compiles replay from, or null to compile everything for real. */
	var fixtureCache: Null<String>;

	/** Where a measurement or the verdict line goes (stdout). */
	var print: String -> Void;

	/** Where a refusal, a reason or an advisory goes (stderr). */
	var warn: String -> Void;

	/** Handed the run's totals once every shard has ended — a sum of what ran when a shard did not finish. */
	var ?counted: Tally -> Void;

	/** Handed every test a red shard names as not passing (`Class.method`) once every shard has ended. */
	var ?failing: Array<String> -> Void;

	/**
	 * Handed, once every shard has ended, whether the tests handed to `failing` are the whole of the red: false when a shard did
	 * not finish or was not summarised, or the run is red for any other reason no failing test carries.
	 */
	final ?wholeRed: Bool -> Void;

	/** How long a shard may be silent before it is cut; `Shard.IDLE_MS` when absent. */
	var ?idleMs: Int;

	/** What the run shows its own watch by: every test a shard starts is passed on to it. */
	var ?sign: BranchSign;

	/**
	 * The registered classes to run, or every one when absent. A subset skips the cross-checks that compare a run with the
	 * whole suite and never refreshes the class weights the next whole run deals by.
	 */
	var ?only: Array<String>;

	/** Variables every shard runs with over this process's environment, or none when absent. */
	final ?env: Map<String, String>;

	/** What each shard's command runs under, a lease of its own when the caller holds none; as it is when absent. */
	var ?lease: Command -> Command;

	/**
	 * The one shard of the plan this run starts, the others being runs on other machines, or every shard when absent. Such a
	 * run reads no class weights of its tree: the machines agree on the plan only because each computes it from the commit alone.
	 */
	final ?part: Int;

	/**
	 * Told how many shards still run, each time one ended while others run: the processes the caller's lease still has work for.
	 * A shard that ended without its report is not seen ending, so the count is never too low.
	 */
	final ?left: Int -> Void;

}

/** How one `dev shard` run ended. */
typedef ShardRun = {

	/** The exit status: 0 for a green run or a printed plan. */
	final status: Int;

	/** The verdict line the run printed last; null when it ended before it had one. */
	final verdict: Null<String>;

	/** The first failure a red shard names, after the shard; null when none does. */
	final locus: Null<String>;

	/** Which process of the run a signal ended, a crash included, when the run is red for nothing else; null otherwise. */
	final signalled: Null<String>;

	/**
	 * What `signalled` names, when the signal came from outside: such a run is a fault of the machine and no answer about the
	 * tree. Null otherwise, also for a process that crashed or died on the node heap limit.
	 */
	final killed: Null<String>;

}

/** A shard plan as the run uses it: each shard's `APQ_TEST` value and its tokens, the class total, the producer check. */
typedef ShardSplit = {
	var filters: Array<String>;
	var lists: Array<Array<String>>;
	var classes: Int;
	var producerNote: String;
}

/** A class the runner registers and how many tests it has there, 0 when the runner does not say. */
private typedef ListedClass = { final cls: String; final tests: Int; }

/** A suite's test and assertion totals. */
typedef SuiteCounts = { var tests: Int; var assertions: Int; }

/** The four counts of one transcript. */
typedef Tally = {
	var tests: Int;
	var assertions: Int;
	var failures: Int;
	var errors: Int;
}

/** One transcript summarised: its counts, how they agree with the run's exit status, and its first failure. */
typedef Summarised = {

	var counts: Tally;
	var rc: Int;
	var locus: Null<String>;

	/** Every test the transcript names as not passing, `Class.method`. */
	var failing: Array<String>;

}

/**
 * `dev shard` — the whole utest suite as N parallel `APQ_TEST` shards, each registered class run exactly once. The split
 * and its gates are `ShardPlan`'s, over the class list the runner itself prints (`--list-classes`); this tool spawns the
 * shards, reconciles each transcript with its shard's exit status, and ends on ONE verdict line,
 * `suite-shard: PASS — …` or `suite-shard: FAILED — <reasons>`. Rationale and flags: `docs/testing.md` § "Parallel
 * shards: one suite, N processes".
 */
@:nullSafety(Strict) final class Shard {

	public static inline final USAGE: String = 'usage: dev shard [-n <N> [--part <i>]] [--idle <seconds>] [--verify | --expect <tests>/<assertions>] [--plan-only] [--bin <test.js>] [--keep] '
		+ '[--timings <tsv>] [--repo <tree>]';

	/** The shard count when `-n` names none. */
	public static inline final DEFAULT_SHARDS: Int = Lease.FAN_OUT_KNEE;

	/**
	 * The per-class timings of the tree's own last green run: what the next
	 * plan balances on when the fixture-cache store holds none (`weightFiles`).
	 */
	public static inline final WEIGHTS: String = 'bin/.suite-timings.tsv';

	/**
	 * The last bound of a shard that starts tests for ever: `IDLE_MS` cuts one that stands, so this is far above a whole
	 * suite on one shard of the slowest machine, and no honest run meets it. The process driver bounds its own wait by it.
	 */
	private static inline final SHARD_TIMEOUT_MS: Int = 8 * 60 * 60 * 1000;

	/**
	 * How long a shard may run with no sign of life — no output and no new test started — before it is killed and its
	 * transcript says which test stood last. Far above the longest single test, far below `SHARD_TIMEOUT_MS`.
	 */
	private static inline final IDLE_MS: Int = 15 * 60 * 1000;

	private static inline final MS_PER_SECOND: Int = 1000;
	private static inline final MS_PER_TENTH: Int = 100;

	/** The widths of a shard line's class, test and assertion columns. */
	private static inline final CLASS_WIDTH: Int = 4;

	private static inline final TEST_WIDTH: Int = 5;
	private static inline final ASSERTION_WIDTH: Int = 6;
	private static inline final MILLIS_WIDTH: Int = 3;

	/** How many failing tests of a red shard its report line names. */
	private static inline final FAILING_SHOWN: Int = 5;

	/** The prefix `devkit.TmpLifecycle` claims this tool's work directory under, and sweeps it by. */
	private static final WORK_PREFIX: String = 'apq-suite-shard';

	/**
	 * The test tree whose `*Test.hx` files the runner's class list must match one for one: the build macro
	 * (`testkit.TestDiscovery`) registers exactly one class per such file, so another count is a binary built from another tree.
	 */
	private static final TEST_ROOT: String = 'test';

	/** The file-name ending of a test module under `TEST_ROOT`. */
	private static final TEST_FILE_SUFFIX: String = 'Test.hx';

	/** The prefix of the lines the process driver adds to a shard's stderr for what its process group left running. */
	private static final ORPHAN_NOTE: String = 'orphan ';

	/** The file of a fixture-cache store that holds the per-class timings of the last green run that replayed from it. */
	private static final SHARED_WEIGHTS: String = 'suite-timings.tsv';

	/**
	 * The shard count of a run that named `asked` (`-n`): that, validated; else the threads its caller's lease `held` grants it,
	 * else `DEFAULT_SHARDS`.
	 */
	public static function shardCount(asked: Null<String>, held: Null<Int>): Int {
		final text: String = asked ?? '${held ?? DEFAULT_SHARDS}';
		if (!isCount(text)) throw new UsageError('-n expects a positive integer, got \'$text\'');
		final shards: Int = Std.parseInt(text) ?? 0;
		if (shards < 1) throw new UsageError('-n must be >= 1');
		return shards;
	}

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		final short: Null<String> = args.option('-n');
		final long: Null<String> = args.option('--shards');
		final verify: Bool = args.flag('--verify');
		final expectText: Null<String> = args.option('--expect');
		final partText: Null<String> = args.option('--part');
		final idleText: Null<String> = args.option('--idle');
		final planOnly: Bool = args.flag('--plan-only');
		final keep: Bool = args.flag('--keep');
		final bin: Null<String> = args.option('--bin');
		final timings: Null<String> = args.option('--timings');
		final repo: String = Repo.resolve(args.option('--repo'));
		args.done();
		final shards: Int = shardCount(short ?? long, PoolLease.threads());
		if (verify && expectText != null)
			throw new UsageError('pass --verify or --expect, not both — --verify measures the pair --expect asserts');
		final part: Null<Int> = partText == null ? null : partOf(partText, shards);
		if (part != null && (verify || expectText != null))
			throw new UsageError('--part runs one shard: its counts are no whole suite for --verify or --expect to compare');
		final own: String = Path.join([repo, 'bin/test.js']);
		// a relative --bin names a file in the tree, whatever the working directory
		final testJs: String = if (bin == null)
			own
		else if (Path.isAbsolute(bin))
			bin
		else
			Path.join([repo, bin]);
		if (!FileSystem.exists(testJs))
			throw new UsageError('no test runner at $testJs — build it with \'haxe test-js.hxml\' (or pass --bin)');
		// a private runner's engine sits beside it: the shards' own `hxq` calls must not fall back to the shared one
		final sibling: String = Path.join([Path.directory(FileSystem.fullPath(testJs)), 'apq.js']);
		if ((Sys.getEnv('APQ_BIN') ?? '') == '' && testJs != own && FileSystem.exists(sibling)) Sys.putEnv('APQ_BIN', sibling);
		return run({
			repo: repo,
			testJs: testJs,
			shards: shards,
			verify: verify,
			expect: expectText == null ? null : parseExpect(expectText),
			part: part,
			idleMs: idleText == null ? null : idleOf(idleText),
			planOnly: planOnly,
			keep: keep,
			timings: timings,
			fixtureCache: fixtureCacheOfEnv(),
			print: Sys.println,
			warn: line -> Sys.stderr().writeString('$line\n')
		}).status;
	}

	/**
	 * Run `job` in a work directory of its own, claimed after the startup sweep: removed when the run is green and not
	 * kept, otherwise kept and named on stderr.
	 */
	public static function run(job: ShardJob): ShardRun {
		final dirs: TmpLifecycle = TmpLifecycle.fromEnv();
		final work: String = dirs.claimAfterSweep(WORK_PREFIX, job.repo);
		final keep: Bool = job.keep || job.planOnly;
		final ended: ShardRun = try {
			execute(job, work);
		} catch (exception: Exception) {
			release(dirs, work, keep, 1, job.warn);
			throw exception;
		};
		release(dirs, work, keep, ended.status, job.warn);
		return ended;
	}

	/** The fixture-cache store the shards replay their probe compiles from, as the environment names it; null when it says not to. */
	public static function fixtureCacheOfEnv(): Null<String> {
		if (nonEmptyEnv('APQ_SUITE_NO_FIXTURE_CACHE') != null) return null;
		final home: String = Sys.getEnv('XDG_CACHE_HOME') ?? Path.join([Sys.getEnv('HOME') ?? '', '.cache']);
		return nonEmptyEnv('APQ_SUITE_FIXTURE_CACHE') ?? Path.join([home, 'anyparse/fixture-cache']);
	}

	/** `<tests>/<assertions>`, two counts and one slash, or a `UsageError`. */
	public static function parseExpect(text: String): SuiteCounts {
		final pair: Array<String> = text.split('/');
		if (pair.length != 2 || !isCount(pair[0]) || !isCount(pair[1]))
			throw new UsageError('--expect wants TESTS/ASSERTIONS (two integers, one slash), got \'$text\'');
		return { tests: Std.parseInt(pair[0]) ?? 0, assertions: Std.parseInt(pair[1]) ?? 0 };
	}

	/**
	 * How many `*Test.hx` files sit in a package directory under `root` — a file at `root` itself is an entry point, never a
	 * test — or null when there is no directory `root`.
	 */
	public static function testFileCount(root: String): Null<Int> {
		if (!FileSystem.exists(root) || !FileSystem.isDirectory(root)) return null;
		function count(dir: String, nested: Bool): Int {
			var total: Int = 0;
			for (entry in FileSystem.readDirectory(dir)) {
				final full: String = Path.join([dir, entry]);
				if (FileSystem.isDirectory(full))
					total += count(full, true);
				else if (nested && entry.endsWith(TEST_FILE_SUFFIX))
					total++;
			}
			return total;
		}
		return count(root, false);
	}

	/**
	 * `<ms>\t<tests>\t<class>` rows (`APQ_TEST_TIMING`), summed per class — a class dealt as slices has a row per shard
	 * that ran one — slowest first, then by name.
	 */
	public static function mergeTimings(rows: String): String {
		final ms: Map<String, Int> = [];
		final tests: Map<String, Int> = [];
		final classes: Array<String> = [];
		for (line in rows.split('\n')) {
			final cells: Array<String> = line.split('\t');
			if (cells.length != 3) continue;
			final cls: String = cells[2];
			if (!ms.exists(cls)) classes.push(cls);
			ms[cls] = (ms[cls] ?? 0) + (Std.parseInt(cells[0]) ?? 0);
			tests[cls] = (tests[cls] ?? 0) + (Std.parseInt(cells[1]) ?? 0);
		}
		classes.sort((a, b) -> {
			final slower: Int = (ms[b] ?? 0) - (ms[a] ?? 0);
			slower != 0 ? slower : Reflect.compare(a, b);
		});
		return classes.map(cls -> '${ms[cls]}\t${tests[cls]}\t$cls\n').join('');
	}

	/**
	 * `command` under the caller's own OCaml collector settings: the process driver tunes them for every `haxe` it
	 * starts, and the suite's compiles run in the environment the suite was given.
	 */
	public static function callerGc(command: Command): Command {
		return command.env('OCAMLRUNPARAM', Sys.getEnv('OCAMLRUNPARAM') ?? Sys.getEnv('CAMLRUNPARAM') ?? '');
	}

	/** The tests a red shard names, the first `FAILING_SHOWN` of them and how many more there are. */
	public static function failingLine(names: Array<String>): String {
		final more: String = names.length > FAILING_SHOWN ? ', … +${names.length - FAILING_SHOWN} more' : '';
		return 'failing: ${names.slice(0, FAILING_SHOWN).join(', ')}$more';
	}

	/** The shard `text` (`--part`) names out of `shards`, or a `UsageError`: a part outside the plan would run nothing. */
	public static function partOf(text: String, shards: Int): Int {
		final part: Int = isCount(text) ? Std.parseInt(text) ?? shards : shards;
		if (part >= shards) throw new UsageError('--part expects a shard from 0 to ${shards - 1}, got \'$text\'');
		return part;
	}

	/** The seconds `text` (`--idle`) names, as milliseconds, or a `UsageError`: a limit of 0 would switch the watchdog off. */
	public static function idleOf(text: String): Int {
		final seconds: Int = isCount(text) ? Std.parseInt(text) ?? 0 : 0;
		if (seconds < 1) throw new UsageError('--idle expects a positive number of seconds, got \'$text\'');
		return seconds * MS_PER_SECOND;
	}

	/** How long a shard of `job` may be silent before it is cut. */
	private static inline function idleLimit(job: ShardJob): Int {
		return job.idleMs ?? IDLE_MS;
	}

	/** Plan, run and report. Every file it writes goes into `work`. */
	private static function execute(job: ShardJob, work: String): ShardRun {
		final split: Null<ShardSplit> = split(job, work);
		if (split == null) return withoutVerdict(1);
		final shards: Int = split.lists.length;
		if (job.planOnly) {
			printPlan(job, work, split);
			return withoutVerdict(0);
		}
		final tally: String = Path.join([work, 'fixture-cache.tally']);
		final shim: Null<String> = job.fixtureCache == null ? null : fixtureShim(job, work, tally);
		final verdict: Verdict = new Verdict();
		final since: Float = Timer.stamp();
		final part: Null<Int> = job.part;
		final own: Array<Int> = part == null ? [ for (s in 0...shards) s ] : [part];
		final classes: Int = part == null ? split.classes : split.lists[part].length;
		final where: String = part == null ? '$shards shards' : 'shard $part of $shards';
		final runs: Array<Result> = started(job, work, split.filters, own, shim);
		final elapsed: Int = Math.round((Timer.stamp() - since) * MS_PER_SECOND);
		final sum: Tally = {
			tests: 0,
			assertions: 0,
			failures: 0,
			errors: 0
		};
		for (i => result in runs) add(sum, reportShard(job, work, own[i], split.lists[own[i]].length, result, verdict));
		job.print(
			'--- suite-shard: $classes classes / ${sum.tests} tests / ${sum.assertions} assertions / ${sum.failures} failures / '
			+ '${sum.errors} errors in ${Std.int(elapsed / MS_PER_SECOND)}.${pad(elapsed % MS_PER_SECOND, MILLIS_WIDTH, '0')}s '
			+ 'across $where ---'
		);
		job.print(
			if (job.fixtureCache == null)
				'fixture cache: off (APQ_SUITE_NO_FIXTURE_CACHE)'
			else if (shim == null)
				'fixture cache: unavailable, every compile ran for real'
			else
				'fixture cache: ${FixtureCache.tally(tally) ?? ''}'
		);
		handTotals(job, sum);
		if (verdict.partial) job.warn('dev shard: the totals above are a SUM OF WHAT RAN, not a total — at least one shard did not finish');
		if (sum.failures != 0 || sum.errors != 0) verdict.red = true;
		final checked: Null<String> = crossCheck(job, work, sum, verdict, split.classes);
		handFailing(job, verdict);
		final parity: String = checked ?? 'counts not cross-checked (class parity OK: ${split.classes} placed; ${split.producerNote})';
		refreshTimings(job, work, verdict, shim != null);
		final stale: Null<String> = CliIo.testJsStaleness(job.testJs, job.repo);
		if (stale != null) job.warn('dev shard: WARNING: $stale');
		job.print('parity: $parity');
		final line: String = verdict.red
			? 'suite-shard: FAILED — ${verdict.reasons.length == 0 ? 'see the messages above' : verdict.reasons.join('; ')}'
			: 'suite-shard: PASS — $classes classes / ${sum.tests} tests / ${sum.assertions} assertions over $where';
		job.print(line);
		return {
			status: verdict.red ? 1 : 0,
			verdict: line,
			locus: verdict.locus,
			signalled: verdict.signalled(),
			killed: verdict.unanswered()
		};
	}

	/**
	 * The shard plan, written into `work` (`classes.txt`, `assigned.txt`, `shard<s>.filter`, `shard<s>.list`); null, its
	 * refusal said on stderr, when the runner cannot list its classes, `ShardPlan` refuses, or the list's length is not the
	 * number of `*Test.hx` files on disk.
	 */
	private static function split(job: ShardJob, work: String): Null<ShardSplit> {
		final classesFile: String = Path.join([work, 'classes.txt']);
		final listed: Null<Array<ListedClass>> = classesOf(job, classesFile);
		if (listed == null) return null;
		final registered: Array<String> = listed.map(entry -> entry.cls);
		final tests: Map<String, Int> = [ for (entry in listed) entry.cls => entry.tests ];
		final only: Null<Array<String>> = job.only;
		final classes: Array<String> = only == null ? registered : [ for (name in registered) if (only.contains(name)) name ];
		if (classes.length == 0) {
			job.warn('dev shard: none of the ${only?.length ?? 0} classes asked for is registered in ${job.testJs}');
			return null;
		}
		// a subset deals over no more shards than it has classes
		final shards: Int = only == null ? job.shards : Std.int(Math.min(job.shards, classes.length));
		final weights: Null<String> = weightFiles(job).find(file -> FileSystem.exists(file) && FileSystem.stat(file).size > 0);
		final measured: Null<Map<String, ClassWeight>> = weights == null ? null : ShardPlan.parseWeights(File.getContent(weights));
		final placements: Array<ShardPlacement> =
			switch ShardPlan.planClasses(classes, shards, classesFile, measured, tests, only != null) {
				case Planned(placements): placements;
				case Refused(message):
					job.warn(message);
					return null;
			};
		File.saveContent(Path.join([work, 'assigned.txt']), ShardPlan.renderLines(placements));
		final filters: Array<String> = ShardPlan.renderFilters(placements, shards).split('\n').slice(0, shards);
		final total: Int = [ for (p in placements) p.cls => true ].count();
		// the producer check compares the whole list with the tree; a subset is a choice, not a producer's count
		final onDisk: Null<Int> = only == null ? testFileCount(Path.join([job.repo, TEST_ROOT])) : null;
		if (onDisk != null && total != onDisk) {
			job.warn('dev shard: the class-list producer printed $total classes, but');
			job.warn('  the test tree holds $onDisk *$TEST_FILE_SUFFIX files.');
			job.warn('  ${job.testJs} was built from another tree — rebuild it (`haxe test-js.hxml`); its list is $classesFile');
			return null;
		}
		final lists: Array<Array<String>> = filters.map(filter -> filter.split(','));
		for (s => filter in filters) {
			File.saveContent(Path.join([work, 'shard$s.filter']), '$filter\n');
			File.saveContent(Path.join([work, 'shard$s.list']), lists[s].join('\n') + '\n');
		}
		return {
			filters: filters,
			lists: lists,
			classes: total,
			producerNote: producerNote(only == null ? null : registered.length, onDisk)
		};
	}

	/**
	 * Prune the store `job.fixtureCache` and write the `haxe` shim that replays the shards' probe compiles from it into
	 * `work`; answers the shim's directory, or null — said on stderr — when it cannot be had.
	 */
	private static function fixtureShim(job: ShardJob, work: String, tally: String): Null<String> {
		final entries: String = job.fixtureCache ?? throw new Exception('no fixture-cache store to shim');
		FixtureCache.prune(entries, FixtureCache.maxAgeDays());
		final bindir: String = Path.join([work, 'fixture-cache-bin']);
		final why: Null<String> = try {
			FixtureCache.shim(job.repo, entries, bindir, tally);
		} catch (exception: Exception) {
			'fixture-cache: ${exception.message}';
		};
		if (why == null) return bindir;
		job.warn(why);
		return null;
	}

	/** Hand `sum` to the job's `counted`, when it asks for the totals. */
	private static function handTotals(job: ShardJob, sum: Tally): Void {
		final counted: Null<Tally -> Void> = job.counted;
		if (counted != null) counted(sum);
	}

	/** Hand the tests the red shards named to the job's `failing`, when it asks for them. */
	private static function handFailing(job: ShardJob, verdict: Verdict): Void {
		final failing: Null<Array<String> -> Void> = job.failing;
		if (failing != null) failing(verdict.failing);
		final wholeRed: Null<Bool -> Void> = job.wholeRed;
		if (wholeRed != null) wholeRed(verdict.whole);
	}

	/** Save shard `s`'s transcript, print its line (and its first failure), record what is wrong; answers its counts. */
	private static function reportShard(job: ShardJob, work: String, s: Int, classes: Int, result: Result, verdict: Verdict): Tally {
		final exit: Int = result.ok ? 0 : 1;
		final log: String = Path.join([work, 'shard$s.log']);
		saveLog(log, result);
		for (line in result.err.split('\n')) if (line.startsWith(ORPHAN_NOTE)) job.warn('dev shard: shard $s: $line');
		if (result.failure != '') verdict.fail('shard $s: ${result.failure}');
		// what a killed shard left is no report to complain about: the kill is the reason for all of it
		final killed: Bool = result.killed;
		if (killed) verdict.kill('shard $s', result);
		final summary: Summarised = summarise(log, exit, job.warn);
		if (summary.rc == 1) {
			job.warn('dev shard: shard $s log is at $log');
			if (!killed) verdict.fail('shard $s could not be summarised');
		}
		final counts: Tally = summary.counts;
		if (summary.rc == 2 && !killed) {
			verdict.partial = true;
			verdict.fail('shard $s exited $exit with no failing test in its report — it did not finish');
		}
		job.print(
			'shard $s: ${pad(classes, CLASS_WIDTH)} classes / ${pad(counts.tests, TEST_WIDTH)} tests / '
			+ '${pad(counts.assertions, ASSERTION_WIDTH)} assertions / ${counts.failures} failures / ${counts.errors} errors '
			+ '(exit $exit) in ${tenths(shardMillis(work, s))}s${summary.rc == 2 ? '  <-- did NOT finish: these counts are partial' : ''}'
		);
		if (counts.failures != 0 || counts.errors != 0) {
			final locus: Null<String> = summary.locus;
			if (locus != null) {
				job.print('  shard $s $locus');
				verdict.locus ??= 'shard $s $locus';
			}
			if (summary.failing.length > 1) job.print('  shard $s ${failingLine(summary.failing)}');
			for (name in summary.failing) verdict.failing.push(name);
			final why: String = 'shard $s is red (${counts.failures} failures / ${counts.errors} errors)';
			if (summary.failing.length == 0)
				verdict.fail(why)
			else
				verdict.named(why);
		}
		if (counts.tests == 0 && !killed) {
			job.warn('dev shard: shard $s reported 0 tests — its filter matched nothing, or the run aborted before the report (see $log)');
			verdict.fail('shard $s reported 0 tests');
		}
		if (exit != 0) verdict.red = true;
		return counts;
	}

	/**
	 * `--verify` (a monolith run, its counts compared and its own verdict read) or `--expect` against the shards' `sum`;
	 * answers the parity note, or null when neither was asked for. With ONE shard `--verify` starts no second process: that
	 * shard names every class whole and the runner registers in one fixed order whatever the filter, so it already is the
	 * in-order one-process run a monolith would be.
	 */
	private static function crossCheck(job: ShardJob, work: String, sum: Tally, verdict: Verdict, classes: Int): Null<String> {
		if (job.only != null || verdict.cut()) return null;
		final expect: Null<SuiteCounts> = job.expect;
		if (expect != null) {
			final asked: String = '${expect.tests}/${expect.assertions}';
			if (expect.tests == sum.tests && expect.assertions == sum.assertions) return 'counts match --expect $asked';
			final pair: String = 'shards ${sum.tests}/${sum.assertions} vs --expect $asked';
			job.warn('dev shard: COUNT PARITY FAIL — $pair');
			verdict.fail('count parity FAILED — $pair');
			return 'counts DIVERGED from --expect $asked';
		}
		if (!job.verify) return null;
		if (job.shards == 1) return 'the one shard is the monolith run (all $classes classes whole, in registry order); no second run';
		// an empty APQ_TEST runs everything: a filter exported by the caller must not shrink the monolith
		final mono: Result = callerGc(cmd('node ${job.testJs}').at(job.repo).env('APQ_TEST', '')).run();
		final exit: Int = mono.ok ? 0 : mono.status ?? 1;
		final log: String = Path.join([work, 'mono.log']);
		saveLog(log, mono);
		if (mono.killed) {
			verdict.kill('the monolith run', mono);
			return 'the monolith run did not finish';
		}
		final summary: Summarised = summarise(log, exit, job.warn);
		final m: Tally = summary.counts;
		if (summary.rc == 1) {
			job.warn('dev shard: could not summarise the monolith run — see $log');
			verdict.fail('the monolith run could not be summarised');
			return 'monolith run could not be summarised';
		}
		if (exit != 0 || m.failures != 0 || m.errors != 0) {
			final what: String = 'exit $exit, ${m.failures} failures, ${m.errors} errors';
			job.warn('dev shard: the monolith run is RED ($what) while the shards are green — see $log');
			// red on tests the shards already named is the same red; any other test, or none named, is a red no name carries
			final same: Bool = summary.failing.length > 0 && summary.failing.foreach(name -> verdict.failing.contains(name));
			final why: String = 'the monolith run is RED ($what) while the shards are green';
			if (same)
				verdict.named(why)
			else
				verdict.fail(why);
			return 'monolith run RED (${m.tests} tests / ${m.assertions} assertions / ${m.failures} failures / ${m.errors} errors)';
		}
		if (m.tests == sum.tests && m.assertions == sum.assertions)
			return 'counts verified against a monolith run (${m.tests} tests / ${m.assertions} assertions)';
		final pair: String = 'shards ${sum.tests}/${sum.assertions} vs monolith ${m.tests}/${m.assertions}';
		job.warn('dev shard: COUNT PARITY FAIL — $pair');
		verdict.fail('count parity FAILED — $pair');
		return 'counts DIVERGED from the monolith run (${m.tests} tests / ${m.assertions} assertions)';
	}

	/**
	 * Merge the shards' timing rows into `--timings` when asked, and into the plan's weights after a green, complete
	 * run — a red or partial one under-weights what it never finished. A run that `replayed` its probe compiles leaves them in its
	 * fixture-cache store too, for every other checkout's plan.
	 */
	private static function refreshTimings(job: ShardJob, work: String, verdict: Verdict, replayed: Bool): Void {
		final merged: String = mergeTimings([ for (s in 0...job.shards) {
			final file: String = timingFile(work, s);
			FileSystem.exists(file) ? File.getContent(file) : '';
		} ].join('\n'));
		final timings: Null<String> = job.timings;
		if (timings != null) File.saveContent(timings, merged);
		if (verdict.red || verdict.partial || merged == '' || job.only != null || job.part != null) return;
		// a run that compiled everything for real says nothing of what the classes cost the runs that replay
		final targets: Array<String> = replayed ? weightFiles(job) : [Path.join([job.repo, WEIGHTS])];
		for (target in targets) {
			// staged beside the target: a rename never crosses a filesystem, and a reader never sees half a file
			final staged: String = '$target.${js.Node.process.pid}.tmp';
			File.saveContent(staged, merged);
			FileSystem.rename(staged, target);
		}
	}

	/**
	 * The counts of the transcript `log`, reconciled with the exit status `exit` its run returned: `rc` 0 when they
	 * agree, 2 when they disagree (the run did not finish, or swallowed its own verdict), 1 when there is no report to
	 * count at all.
	 */
	private static function summarise(log: String, exit: Int, warn: String -> Void): Summarised {
		final result: TestSummaryResult = TestTranscript.parseTestSummary(File.getContent(log));
		if (!result.counted) {
			warn('dev shard: could not summarise $log — no utest report in it');
			return {
				counts: {
					tests: 0,
					assertions: 0,
					failures: 0,
					errors: 0
				},
				rc: 1,
				locus: null,
				failing: []
			};
		}
		final disagreement: Null<String> = TestTranscript.exitStatusDisagreement(exit, result, log);
		if (disagreement != null) warn(disagreement);
		return {
			counts: {
				tests: result.tests,
				assertions: result.assertions,
				failures: result.failures,
				errors: result.errors
			},
			rc: disagreement == null ? 0 : 2,
			locus: TestTranscript.firstFailureLine(result),
			failing: result.failureNames
		};
	}

	/** Remove `work` after a green run that is not kept; otherwise keep it — marked, when asked to be — and say where. */
	private static function release(dirs: TmpLifecycle, work: String, keep: Bool, status: Int, warn: String -> Void): Void {
		if (!keep && status == 0) {
			final refused: Null<String> = dirs.discard(work);
			if (refused != null) warn('dev shard: $refused');
			return;
		}
		if (keep) dirs.markKeep(work);
		warn('dev shard: work files kept in $work');
	}

	/** A run's transcript as one file: its stdout, its stderr, and why it gave no exit status when it gave none. */
	private static function saveLog(log: String, result: Result): Void {
		File.saveContent(log, result.out + result.err + (result.failure == '' ? '' : '${result.failure}\n'));
	}

	/** Shard `s`'s in-suite milliseconds: the sum of its `APQ_TEST_TIMING` rows, 0 when it wrote none. */
	private static function shardMillis(work: String, s: Int): Int {
		final file: String = timingFile(work, s);
		if (!FileSystem.exists(file)) return 0;
		var ms: Int = 0;
		for (line in File.getContent(file).split('\n')) ms += Std.parseInt(line.split('\t')[0]) ?? 0;
		return ms;
	}

	private static function add(sum: Tally, counts: Tally): Void {
		sum.tests += counts.tests;
		sum.assertions += counts.assertions;
		sum.failures += counts.failures;
		sum.errors += counts.errors;
	}

	/** `ms` as whole seconds and one decimal, the decimal truncated. */
	private static function tenths(ms: Int): String {
		return '${Std.int(ms / MS_PER_SECOND)}.${Std.int((ms % MS_PER_SECOND) / MS_PER_TENTH)}';
	}

	private static function pad(n: Int, width: Int, fill: String = ' '): String {
		return '$n'.lpad(fill, width);
	}

	private static function isCount(text: String): Bool {
		return ~/^[0-9]+$/.match(text);
	}

	private static function nonEmptyEnv(name: String): Null<String> {
		final value: Null<String> = Sys.getEnv(name);
		return value == null || value == '' ? null : value;
	}

	/** The file shard `s`'s runner rewrites with the test it starts (`APQ_TEST_PROGRESS`), for the watchdog. */
	private static function progressFile(work: String, s: Int): String {
		return Path.join([work, 'shard$s.progress']);
	}

	/** What the parity line says of the class list: a subset of `registered` classes, or how its producer was cross-checked. */
	private static function producerNote(registered: Null<Int>, onDisk: Null<Int>): String {
		return if (registered != null)
			'a subset of $registered registered classes'
		else if (onDisk == null)
			'producer count not cross-checked (no $TEST_ROOT/ tree)'
		else
			'producer count == *$TEST_FILE_SUFFIX files ($onDisk)';
	}

	/**
	 * `command` with every variable of `env` set on it.
	 */
	private static function overlaid(command: Command, env: Null<Map<String, String>>): Command {
		var out: Command = command;
		if (env != null) for (name => value in env) out = out.env(name, value);
		return out;
	}

	/** Run the shards `own` of the plan at once, each on its filter, and answer their results in that order. */
	private static function started(
		job: ShardJob, work: String, filters: Array<String>, own: Array<Int>, shim: Null<String>
	): Array<Result> {
		final path: String = Sys.getEnv('PATH') ?? '';
		final lease: Command -> Command = job.lease ?? (command -> command);
		return Pool.of(own.length).map(
			own,
			s -> lease(callerGc(
				overlaid(cmd('node ${job.testJs}'), job.env)
					.at(job.repo)
					.env('PATH', shim == null ? path : '$shim:$path')
					.env(ProcessSpawn.ANSWER_ENV, FixtureCache.answer(shim))
					.env('APQ_TEST', filters[s])
					.env('APQ_TEST_TIMING', timingFile(work, s))
					.env('APQ_TEST_PROGRESS', progressFile(work, s))
					.timeout(SHARD_TIMEOUT_MS)
					.watched(idleLimit(job), progressFile(work, s))
			)),
			watch(job, work, own)
		);
	}

	/** What `--plan-only` answers: the plan's file and each shard's class count and list. */
	private static function printPlan(job: ShardJob, work: String, split: ShardSplit): Void {
		job.print('dev shard: ${split.classes} classes over ${split.lists.length} shards (class parity OK)');
		job.print('  plan: ${Path.join([work, 'assigned.txt'])}');
		for (s => list in split.lists) job.print('  shard $s: ${list.length} classes -> ${Path.join([work, 'shard$s.list'])}');
	}

	/** The end of a run that started no shard. */
	private static function withoutVerdict(status: Int): ShardRun {
		return {
			status: status,
			verdict: null,
			locus: null,
			signalled: null,
			killed: null
		};
	}

	/** The file shard `s`'s runner writes its classes' timings to as its report ends (`APQ_TEST_TIMING`). */
	private static function timingFile(work: String, s: Int): String {
		return Path.join([work, 'shard$s.timing']);
	}

	/** What to call while the shards `own` run: it moves the job's sign and tells its `left` of each end; null when it has neither. */
	private static function watch(job: ShardJob, work: String, own: Array<Int>): Null<() -> Void> {
		final follow: Null<() -> Void> = job.sign?.follow(own.map(s -> progressFile(work, s)));
		final left: Null<Int -> Void> = job.left;
		return left == null ? follow : leaving(own.map(s -> timingFile(work, s)), follow ?? () -> {}, left);
	}

	/**
	 * The files that may hold the weights `job` deals by, the first that stands taken: what the last green run over the same
	 * fixture-cache store measured, whichever checkout it ran in, then the tree's own last green run. A part has none.
	 */
	private static function weightFiles(job: ShardJob): Array<String> {
		final own: String = Path.join([job.repo, WEIGHTS]);
		final store: Null<String> = job.fixtureCache;
		return if (job.part != null)
			[]
		else if (store == null)
			[own]
		else
			[Path.join([store, SHARED_WEIGHTS]), own];
	}

	/** `follow`, then `left` told how many shards have not written their file of `timings`, whenever that is fewer than before but some. */
	private static function leaving(timings: Array<String>, follow: () -> Void, left: Int -> Void): () -> Void {
		var running: Int = timings.length;
		return () -> {
			follow();
			final now: Int = timings.count(file -> !FileSystem.exists(file));
			if (now > 0 && now < running) left(now);
			running = now;
		};
	}

	/**
	 * The classes the runner of `job` registers, in its order, each with how many tests it has; the listing is left in `file`. An
	 * older commit's runner prints the bare names, which reads as 0: unknown. Null, said on stderr, when it cannot list them.
	 */
	private static function classesOf(job: ShardJob, file: String): Null<Array<ListedClass>> {
		final listed: Result = cmd('node ${job.testJs} --list-classes --with-tests').at(job.repo).run();
		if (!listed.ok) {
			job.warn((listed.err + listed.failure).rtrim());
			job.warn('dev shard: ${job.testJs} could not list its registered classes');
			return null;
		}
		File.saveContent(file, listed.out);
		return [ for (line in listed.out.split('\n')) if (line.trim() != '') {
			final cells: Array<String> = line.trim().split('\t');
			{ cls: cells[0], tests: cells.length > 1 ? (Std.parseInt(cells[1]) ?? 0) : 0 };
		} ];
	}

}
