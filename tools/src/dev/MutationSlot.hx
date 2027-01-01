package dev;

import anyparse.proc.ProcessLiveness;
import anyparse.proc.ProcessSpawn;
import anyparse.proc.Sleep;
import anyparse.util.Compare;
import dev.BuildFailure;
import dev.MutationCheck.TrackRow;
import dev.MutationVerdict;
import dev.ShardPlan.ClassWeight;
import dev.TestTranscript;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.CpuMeter;
import devkit.FixtureCache;
import devkit.NarrowBuild;
import devkit.Pool;
import devkit.Result;
import haxe.Exception;
import haxe.crypto.Md5;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using anyparse.util.Groups;
using Lambda;
using StringTools;

/** What every track of one slot shares. */
typedef SlotContext = {

	var workroot: String;
	var slot: Int;

	/** The slot's worktree. */
	var wt: String;

	var server: Null<SlotServer>;
	var buildOnly: Bool;
	var killerFirst: Bool;

	/** The composed build's directory, or null. */
	var schema: Null<String>;

}

/** How a track's build ended: `kind` says how it was built, null when it was not, and `cut` says why when the compiler had to be killed. */
typedef Built = { var kind: Null<String>; var cut: Null<String>; }

/**
 * One classified run: the verdict label, the row detail, the uncapped detail when the row elided names, and every fixture that was
 * red, by name.
 */
typedef Classified = {
	final verdict: String;
	final detail: String;
	final full: Null<String>;
	final ?diagnostics: Array<String>;
	final ?failures: Array<String>;
}

/** A track's tests run: which run answered, its reading (null when unreadable), and the transcript(s) it read. */
typedef SuiteRun = { var phase: String; var reading: Null<Classified>; var read: String; }

/** The tests of one suite run, as `APQ_TEST` names them, and its transcript. */
typedef SuiteTokens = { final tokens: String; final log: String; }

/** One ended suite run of a track: its only run, or a slice of it. */
typedef SuitePart = SuiteTokens & { final result: Result; }

/** What a run without a track's cut read: its verdict label, and the fixtures red there. */
typedef Without = { final verdict: String; final failures: Array<String>; }

/** The seconds a narrow attempt spent building and running, charged to the track's timing row. */
typedef NarrowClock = { var build: Float; var run: Float; }

/**
 * One job slot of a `dev mutation-check` run (`--slot <n> <workroot>`): a worktree of its own and, unless the run says
 * otherwise, one warm `haxe --wait` server, taking the run's tracks in deal order until none is left. A track resets the
 * slot to the base, applies its patch, builds (or switches the composed build's arm on), runs its tests and leaves its
 * verdict in the workroot, where the parent's report reads it. A killer-first track first tries a narrow build of its
 * pinned classes alone and takes the full build only when that does not settle it. The verdict comes from `MutationVerdict` in THIS
 * process, built from the unmutated tree: a track's own build is compiled from the mutated source.
 */
@:nullSafety(Strict) final class MutationSlot {

	/** The workroot's files the parent writes for its slots. */
	public static final ROWS: String = 'rows';

	public static final ORDER: String = 'order';

	/** The pid every slot follows: a slot whose parent is gone takes no further track. */
	public static final OWNER: String = 'owner';

	public static final KILLER_FIRST: String = 'killer-first';
	public static final BUILD_ONLY: String = 'build-only';
	public static final SCHEMA: String = 'schema';

	/** Present when the slots keep compiler servers. */
	public static final SERVERS: String = 'servers';

	/** The environment variable naming the file a slot rewrites as each track ends: a gate's sign of life for the arms row. */
	public static final PROGRESS_VAR: String = 'APQ_ARMS_PROGRESS';

	/** The automatic row's watchdog advances once per completed track. */
	public static final VERDICT_PROGRESS_VAR: String = 'APQ_AUTO_VERDICT_PROGRESS';

	/** Workroot file containing the destination of this check's verdict progress. */
	public static final VERDICT_PROGRESS: String = 'verdict-progress';

	/**
	 * The environment variable naming the directory a failed build's log is kept in (`keepFailure`): a track's workroot is
	 * removed when its run ends, and a build that broke once may not break again.
	 */
	public static final FAIL_LOGS_VAR: String = 'APQ_ARMS_FAIL_LOGS';

	/**
	 * The verdict of a track whose suite never finished inside a test the arm expects to go red: a run that hangs under the cut
	 * is one a gate reads red, so the pin tells the cut apart, and the track counts as killed.
	 */
	public static final HUNG: String = 'HUNG';

	/** The environment variable a suite run's runner rewrites with each test it starts (`RunTests`): the run's sign of life. */
	public static final TEST_PROGRESS_VAR: String = 'APQ_TEST_PROGRESS';

	/** The workroot's file of what each class of the suite took, as `ShardPlan.parseWeights` reads it. */
	public static final CLASS_TIMES: String = 'class-times';

	/** Seconds a warm build may take before its server counts as hung, unless `APQ_MUTATION_BUILD_TIMEOUT` says otherwise. */
	private static inline final BUILD_TIMEOUT_S: Int = 300;

	/** The slices a killer-first track's fallback run is dealt into, unless `APQ_MUTATION_FALLBACK_SLICES` says otherwise. */
	private static inline final FALLBACK_SLICES: Int = 4;

	/**
	 * What one suite run may take before it is killed, unless `APQ_MUTATION_SUITE_TIMEOUT` (seconds) says otherwise: under the
	 * limit the arms row's branch is watched by (`BranchWatch`), so a run the stall watch never cuts, one that keeps writing
	 * bytes, ends as a verdict before the gate calls the branch stalled.
	 */
	private static inline final SUITE_TIMEOUT_S: Int = 40 * 60;

	/**
	 * Seconds a suite run may go without starting a test or writing a byte before it counts as hung, unless
	 * `APQ_MUTATION_STALL_TIMEOUT` says otherwise: past the slowest single test of an unmutated suite with room to spare,
	 * since a cut may slow a test without hanging it.
	 */
	private static inline final STALL_S: Int = 300;

	/** How often a track the composed build may stand for looks whether that build has answered. */
	private static inline final SCHEMA_POLL_MS: Int = 2000;

	private static inline final MS_PER_SECOND: Int = 1000;

	/** The directory a slot claims a track in, one `mkdir` per track: the first slot to make it runs it. */
	private static final CLAIMS: String = 'claims';

	/** The verdict of a track that produced no usable transcript. */
	private static final RUN_FAIL: String = 'RUN-FAIL';

	/** The environment variable a suite run's compiler shim goes first on. */
	private static final PATH: String = 'PATH';

	/** The environment variable that turns the narrow build off, so every track takes the full build. */
	private static final NO_NARROW: String = 'APQ_MUTATION_NO_NARROW';

	private static final TEST_JS: String = 'test.js';

	/**
	 * The workroot's file of the classes a run without a mutant did not see green, one a line, which every slot reads.
	 */
	private static final NOT_GREEN: String = 'not-green';

	/**
	 * Whether a track may try a narrow build: only under killer-first, never in a build-only run — `--check-apply` asks
	 * whether the WHOLE tree compiles, which a narrow build cannot answer — and not when `off` (`APQ_MUTATION_NO_NARROW`) is set.
	 */
	public static inline function narrows(killerFirst: Bool, buildOnly: Bool, off: Null<String>): Bool {
		return killerFirst && !buildOnly && (off ?? '') == '';
	}

	/** Take tracks in deal order until none is left or the parent is gone; always answers 0 (a verdict is a file). */
	public static function run(slot: Int, workroot: String): Int {
		final rows: Array<TrackRow> = decodeRows(File.getContent(Path.join([workroot, ROWS])));
		final order: Array<String> = File.getContent(Path.join([workroot, ORDER])).split('\n').filter(n -> n != '');
		final owner: Null<Int> = Std.parseInt(File.getContent(Path.join([workroot, OWNER])).trim());
		final schema: Null<String> = FileSystem.exists(Path.join([workroot, SCHEMA]))
			? File.getContent(Path.join([workroot, SCHEMA])).trim() : null;
		final slotCtx: SlotContext = {
			workroot: workroot,
			slot: slot,
			wt: slotDir(workroot, slot),
			server: FileSystem.exists(Path.join([workroot, SERVERS])) ? new SlotServer(workroot, slot) : null,
			buildOnly: FileSystem.exists(Path.join([workroot, BUILD_ONLY])),
			killerFirst: FileSystem.exists(Path.join([workroot, KILLER_FIRST])),
			schema: schema
		};
		if (!FileSystem.exists(Path.join([workroot, CLAIMS]))) try
			js.node.Fs.mkdirSync(Path.join([workroot, CLAIMS]))
		catch (exception: Exception)
			{ // noqa: swallowed-exception
				// another slot made it first
			}
		CpuMeter.begin(Path.join([workroot, 'cpu-$slot']));
		for (name in order) {
			if (owner != null && !ProcessLiveness.alive(owner)) break;
			if (!claim(workroot, name)) continue;
			final row: Null<TrackRow> = rows.find(r -> r.name == name);
			if (row == null) {
				writeVerdict(workroot, name, RUN_FAIL, 'track \'$name\' vanished between the parent\'s parse and this slot\'s');
				continue;
			}
			try {
				track(slotCtx, row);
			} catch (exception: Exception) {
				writeVerdict(workroot, name, RUN_FAIL, 'slot $slot failed on it: ${oneLine(exception.message)}');
			}
		}
		slotCtx.server?.stop();
		CpuMeter.end();
		return 0;
	}

	/** The worktree of slot `s`. */
	public static function slotDir(workroot: String, s: Int): String {
		return Path.join([workroot, 'slot-$s']);
	}

	/** `row` as one line of the workroot's rows file. */
	public static function encodeRow(row: TrackRow): String {
		return [row.name, row.patch, row.filter, row.expected, row.killers].join('\t');
	}

	/** The rows file `text`, as `encodeRow` wrote it. */
	public static function decodeRows(text: String): Array<TrackRow> {
		return [
			for (line in text.split('\n')) if (line != '') {
				final cells: Array<String> = line.split('\t');
				{
					name: cells[0],
					patch: cells[1] ?? '',
					filter: cells[2] ?? '',
					expected: cells[3] ?? '',
					killers: cells[4] ?? ''
				};
			}
		];
	}

	/**
	 * Leave `verdict` and its `detail` as track `name`'s answer, and say so in the file `PROGRESS_VAR` names when it names one: a
	 * gate watching this run for silence sees each track end.
	 */
	public static function writeVerdict(workroot: String, name: String, verdict: String, detail: String, ?evidence: String): Void {
		final body: String = evidence == null ? '$verdict\n$detail\n' : '$verdict\n$detail\n$evidence\n';
		File.saveContent(Path.join([workroot, '$name.verdict']), body);
		signOfLife(name, verdict);
		final progress: String = Path.join([workroot, VERDICT_PROGRESS]);
		if (FileSystem.exists(progress)) new BranchSign(File.getContent(progress), SliceGate.AUTO_ROW).at('$name $verdict');
	}

	/**
	 * Say in the file `PROGRESS_VAR` names, when it names one, that track `name` is at `step`: a gate watching this run for silence
	 * sees each phase of a track start, so the silence it can see is one build or one suite run, each bounded below the gate's limit.
	 */
	public static function signOfLife(name: String, step: String): Void {
		final progress: String = Sys.getEnv(PROGRESS_VAR) ?? '';
		if (progress != '') new BranchSign(progress, SliceGate.ARMS_ROW).at('$name $step');
	}

	/** Track `name`'s verdict and detail; `RUN-FAIL` when it left none. */
	public static function readVerdict(workroot: String, name: String): Array<String> {
		final file: String = Path.join([workroot, '$name.verdict']);
		if (!FileSystem.exists(file)) return [RUN_FAIL, 'no verdict written'];
		final lines: Array<String> = File.getContent(file).split('\n');
		if (lines[lines.length - 1] == '') lines.pop();
		final row: Array<String> = [lines[0] ?? '', lines[1] ?? ''];
		if (lines.length > 2) row.push(lines.slice(2).join('\n'));
		return row;
	}

	/** `text` on one line, each line break a space — how a log is quoted in a verdict detail. */
	public static function oneLine(text: String): String {
		return text.split('\n').join(' ');
	}

	/**
	 * The `APQ_TEST` value running exactly the tests that can answer the expectations `expected` (comma-separated):
	 * `test:<e>` selects every test whose `<fq.Class>.<method>` contains `<e>`, the substring rule `MutationVerdict`
	 * matches an expectation by. Such a run holds every test that can match an expectation and nothing else, so an
	 * expectation is matched there exactly when it is matched in the filtered run.
	 */
	public static function killerTokens(expected: String): String {
		return [ for (e in expected.split(',')) if (e.trim() != '') 'test:${e.ltrim()}'.rtrim() ].join(',');
	}

	/**
	 * Whether a killer-first reading `c` answers the verdict for the filtered run: KILLED, or a MISMATCH that matched at
	 * least one of `expected`. A run that matched none leaves the filtered run's own question open — green, or red only
	 * among tests this run left out.
	 */
	public static function matchedAny(c: Classified, expected: String): Bool {
		if (c.verdict == 'KILLED') return true;
		if (c.verdict != 'MISMATCH') return false;
		final missing: EReg = ~/^.*\(missing: (.*)\)$/;
		if (!missing.match(c.full ?? c.detail)) return false;
		final named: String = missing.matched(1);
		return named != '' && named.split(', ').length < expected.split(',').length;
	}

	/**
	 * The `APQ_TEST` value of each of `slices` slices of the filtered run `filter` (`<class>#<i>/<k>` for every class),
	 * whose union is that run; null when `filter` is not a plain class list.
	 */
	public static function fallbackTokens(filter: String, slices: Int): Null<Array<String>> {
		return filter == '' || filter == 'ALL' || filter.indexOf('#') >= 0 || filter.indexOf('test:') >= 0
			? null : [ for (i in 0...slices) filter.split(',').map(cls -> '$cls#$i/$slices').join(',') ];
	}

	/**
	 * The transcripts `logs` — the slices of one run when there are several — classified against `expected`, the fixtures `known` to be
	 * red without the cut left out.
	 */
	public static function classify(expected: String, logs: Array<String>, ?known: Array<String>): Classified {
		final want: Array<String> = [ for (e in expected.split(',')) if (e.trim() != '') e.trim() ];
		final summary: TestSummaryResult = MutationVerdict.merge(logs.map(MutationVerdict.readTranscript));
		final result: MutationVerdictResult = MutationVerdict.classify(summary, want, known);
		return {
			verdict: MutationVerdict.label(result.kind),
			detail: result.detail,
			full: result.full,
			diagnostics: result.diagnostics,
			failures: summary.failureNames
		};
	}

	/**
	 * The report cell naming why the build whose log is `log` failed, out of `BuildFailure`; the log's path when unreadable. The
	 * path shown is `kept` when the log was copied out of the workroot. A build the compiler had to be killed in (`cut`) is named
	 * by that, since a killed compiler leaves no error line for `BuildFailure` to read.
	 */
	public static function buildDetail(log: String, ?kept: String, ?cut: String): String {
		if (cut != null) return '$cut (${kept ?? log})';
		final text: Null<String> = try File.getContent(log) catch (exception: Exception) null;
		if (text == null) return log;
		final failure: BuildFailureResult = BuildFailure.classify(text);
		return '${BuildFailure.label(failure.cause)} | ${failure.line} (${kept ?? log})';
	}

	/**
	 * Copy the output of a failed build out of the workroot into `dir` as `<name>-<n>.log`, `n` one past the highest a
	 * kept log of `name` already has, so a later run of the same arm never overwrites it: `header` lines first, then each of
	 * `logs` (the patch, a warm attempt's, then the cold build's) under its own heading. The one answer to "where does the output of a
	 * failed arm build live after its run": the path it returns, which the arm's row names.
	 */
	public static function keepFailure(dir: String, name: String, header: Array<String>, logs: Array<String>): String {
		FileSystem.createDirectory(dir);
		final stem: String = '$name-';
		var last: Int = 0;
		for (entry in FileSystem.readDirectory(dir)) {
			final index: Null<Int> = entry.startsWith(stem) && entry.endsWith('.log')
				? Std.parseInt(entry.substring(stem.length, entry.length - '.log'.length)) : null;
			if (index != null && index > last) last = index;
		}
		final kept: String = Path.join([dir, '$stem${last + 1}.log']);
		final sections: Array<String> = [
			for (log in logs) if (FileSystem.exists(log)) '--- ${Path.withoutDirectory(log)} ---\n${File.getContent(log)}'
		];
		File.saveContent(kept, header.join('\n') + '\n\n' + sections.join('\n'));
		return kept;
	}

	/**
	 * The test classes `expected` names, each once and sorted: an expectation is a class `isClass` answers for, or a
	 * `<class>.<method>` whose class it answers for. Null when an expectation names neither or none is given: such a
	 * track has no narrow build.
	 */
	public static function narrowClasses(expected: String, isClass: String -> Bool): Null<Array<String>> {
		final classes: Array<String> = [];
		for (entry in expected.split(',')) {
			final want: String = entry.trim();
			if (want == '') continue;
			final dot: Int = want.lastIndexOf('.');
			// a bare name has no owner: `substr(0, -1)` would read as the name minus its last character
			final owner: String = dot > 0 ? want.substr(0, dot) : '';
			final cls: Null<String> = if (isClass(want)) want else if (owner != '' && isClass(owner)) owner else null;
			if (cls == null) return null;
			classes.pushUnique(cls);
		}
		if (classes.length == 0) return null;
		classes.sort(Compare.compareString);
		return classes;
	}

	/**
	 * Whether a narrow build's `reading` settles a track expecting `expected`: only a kill does, and only when the same
	 * classes all passed in a narrow build of the unmutated tree (`base`), since a class that fails outside the full
	 * registry would read as a kill.
	 */
	public static function takesNarrowKill(reading: Null<Classified>, expected: String, base: String): Bool {
		return reading != null && matchedAny(reading, expected) && base == 'SURVIVED';
	}

	/**
	 * `suite` watched for a hang: its runner rewrites `<log>.progress` with each test it starts (`TEST_PROGRESS_VAR`), and a run
	 * that starts no test and writes no byte for the stall limit (`stallMs`) is killed, the file naming the test it stopped in.
	 */
	public static function watchedSuite(suite: Command, log: String): Command {
		final progress: String = '$log.progress';
		return suite.env(TEST_PROGRESS_VAR, progress).watched(stallMs(), progress);
	}

	/**
	 * The reading of a suite `run` whose transcript is `log` when the run never finished (no exit status: it was cut for its
	 * silence or its timeout), else null. A run that stopped inside a test one of `expected` names is `HUNG`; one that stopped in
	 * any other test, or before its first, is a `MISMATCH`: the pin the arm names is not what tells the cut apart. With nothing
	 * `expected` (a generated mutant, which any failure kills) every such run is `HUNG`.
	 */
	public static function hungOf(expected: String, run: Result, log: String): Null<Classified> {
		if (run.status != null) return null;
		final progress: String = '$log.progress';
		final test: String = FileSystem.exists(progress) ? File.getContent(progress).trim() : '';
		final hit: Bool = expected.trim() == ''
			|| (test != '' && expected.split(',').map(e -> e.trim()).exists(e -> e != '' && test.indexOf(e) >= 0));
		final where: String = test == '' ? 'before its first test' : 'in $test';
		final detail: String = 'hung $where: ${oneLine(run.failure)}';
		return hit
			? { verdict: HUNG, detail: detail, full: null }
			: { verdict: 'MISMATCH', detail: '$detail, no test the arm expects', full: null };
	}

	/** The limit of one suite run: `SUITE_TIMEOUT_S` unless `APQ_MUTATION_SUITE_TIMEOUT` says otherwise. */
	public static function suiteTimeoutMs(): Int {
		return envInt('APQ_MUTATION_SUITE_TIMEOUT', SUITE_TIMEOUT_S) * MS_PER_SECOND;
	}

	/** The effective limits under which completed mutation verdicts were produced. */
	public static function timeoutInputs(): Array<String> {
		return ['${buildTimeoutMs()}', '${suiteTimeoutMs()}', '${stallMs()}'];
	}

	/** The workroot's file naming the fixture an earlier run of track `name`'s mutant ended at. */
	public static function firstOf(workroot: String, name: String): String {
		return Path.join([workroot, '$name.first']);
	}

	/** One track in this slot, its verdict left in the workroot. */
	private static function track(ctx: SlotContext, row: TrackRow): Void {
		final workroot: String = ctx.workroot;
		final name: String = row.name;
		signOfLife(name, 'started');
		final claimed: Float = Sys.time();
		final cpu: Null<CpuStamp> = CpuMeter.stamp();
		if (!prepare(ctx, row)) return;
		final started: Float = Sys.time();
		final reset: Int = TrackTiming.ms(started - claimed);
		final mutant: Null<String> = schemaArm(ctx, name);
		if (mutant == null && narrowTrack(ctx, row, reset, cpu)) return;
		final buildLog: String = Path.join([workroot, '$name.build.log']);
		final own: String = Path.join([workroot, 'build-$name']);
		final answer: Built = mutant != null ? { kind: TrackTiming.SCHEMA, cut: null } : buildTrack(ctx, name, own, buildLog);
		final made: Null<String> = answer.kind;
		if (made == null) {
			writeVerdict(workroot, name, 'BUILD-FAIL', buildDetail(buildLog, keptFailure(ctx, row, own, buildLog), answer.cut));
			return;
		}
		final kind: String = made;
		// candidates are dealt last, so a slot that reaches one is done building: its server's memory goes back
		if (mutant != null) ctx.server?.stop();
		final built: Float = Sys.time();
		final build: Int = TrackTiming.ms(built - started);
		if (ctx.buildOnly) {
			TrackTiming.save(workroot, name, {
				kind: kind,
				reset: reset,
				build: build,
				cpu: TrackTiming.cpuOf(kind, cpu)
			});
			writeVerdict(workroot, name, 'APPLIES', 'the patched tree compiles');
			return;
		}
		final log: String = Path.join([workroot, '$name.log']);
		final testJs: String = Path.join([mutant != null ? ctx.schema ?? own : own, TEST_JS]);
		// one red fixture is all a generated mutant needs, and only the composed build can run its fixtures without it
		final stops: Bool = mutant != null && row.expected == '';
		final ran: SuiteRun = runTests(ctx, row, suiteCommand(ctx, testJs, mutant), log, stops);
		TrackTiming.save(workroot, name, {
			kind: kind,
			reset: reset,
			build: build,
			run: TrackTiming.ms(Sys.time() - built),
			phase: ran.phase,
			cpu: TrackTiming.cpuOf(kind, cpu)
		});
		final reading: Null<Classified> = ran.reading;
		if (reading == null) {
			writeVerdict(workroot, name, RUN_FAIL, 'classifier aborted on ${ran.read}');
			return;
		}
		settle(workroot, name, log, reading);
	}

	/**
	 * The track's private `test.js` in `build`, through the slot's warm server when there is one; answers how it was
	 * built (`warm`, `restarted`, `cold`), or null when it does not build. A server answer is trusted only as a SUCCESS:
	 * a failed warm build is repeated through a fresh server, and a second failure cold, whose log is the verdict's.
	 */
	private static function buildTrack(ctx: SlotContext, name: String, build: String, log: String): Built {
		FileSystem.createDirectory(build);
		final out: String = Path.join([build, TEST_JS]);
		final server: Null<SlotServer> = ctx.server;
		if (server != null) for (attempt in TrackTiming.SERVER_KINDS) {
			final port: Null<Int> = server.port(ctx.wt);
			if (port == null) break;
			signOfLife(name, 'building $attempt');
			final warm: Result = cmd('haxe --connect 127.0.0.1:$port test-js-common.hxml ${Binaries.CODEGEN} -js $out')
				.at(ctx.wt)
				.timeout(buildTimeoutMs())
				.run();
			saveLog(log, warm);
			if (warm.ok) {
				server.recycleIfLarge();
				return { kind: attempt, cut: null };
			}
			server.stop();
			FileSystem.rename(log, '$log.$attempt');
		}
		signOfLife(name, 'building cold');
		final cold: Result = coldBuild(out).at(ctx.wt).run();
		saveLog(log, cold);
		final cut: Null<String> = cold.status == null
			? 'build timed out after ${Std.int(buildTimeoutMs() / MS_PER_SECOND)}s: ${oneLine(cold.failure)}'
			: null;
		return { kind: cold.ok ? TrackTiming.COLD : null, cut: cut };
	}

	/**
	 * The arm id of track `name` when the composed build (`--schema`) stands for it, else null. A candidate waits here
	 * until the build answered; one it left out, or every candidate of a build that failed, is built per arm.
	 */
	private static function schemaArm(ctx: SlotContext, name: String): Null<String> {
		final dir: Null<String> = ctx.schema;
		if (dir == null) return null;
		final candidates: String = Path.join([dir, 'candidates']);
		if (!FileSystem.exists(candidates) || !File.getContent(candidates).split('\n').contains(name)) return null;
		final state: String = Path.join([dir, 'state']);
		while (!FileSystem.exists(state)) Sleep.pause(SCHEMA_POLL_MS);
		if (File.getContent(state).trim() != 'ready') return null;
		final id: Null<Int> = MutationSchemaBuild.copiesOf(File.getContent(Path.join([dir, 'map'])))[name];
		return id == null ? null : '$id';
	}

	/** Whether this slot takes track `name`: the first slot to make its claim directory does. */
	private static function claim(workroot: String, name: String): Bool {
		return try {
			js.node.Fs.mkdirSync(Path.join([workroot, CLAIMS, name]));
			true;
		} catch (exception: Exception) {
			false;
		};
	}

	/** A run's transcript as one file: its stdout, its stderr, and why it gave no exit status when it gave none. */
	private static function saveLog(file: String, result: Result): Void {
		File.saveContent(file, transcript(result));
	}

	private static function transcript(result: Result): String {
		return result.out + result.err + (result.failure == '' ? '' : '${result.failure}\n');
	}

	/** The positive integer the environment variable `name` holds, else `fallback`. */
	private static function envInt(name: String, fallback: Int): Int {
		final value: Null<Int> = Std.parseInt(Sys.getEnv(name) ?? '');
		return value != null && value > 0 ? value : fallback;
	}

	/**
	 * Reset the slot to the base and apply `row`'s patch; false, the track's verdict left, when either fails. git rewrites
	 * only the files that differ, so every other file keeps the mtime the slot's server cached it under.
	 */
	private static function prepare(ctx: SlotContext, row: TrackRow): Bool {
		final reset: Result = cmd('git -C ${ctx.wt} reset --hard -q').run();
		final clean: Null<Result> = reset.ok ? cmd('git -C ${ctx.wt} clean -fdxq').run() : null;
		final wtLog: String = Path.join([ctx.workroot, '${row.name}.wt.log']);
		File.saveContent(wtLog, transcript(reset) + (clean == null ? '' : transcript(clean)));
		if (clean == null || !clean.ok) {
			writeVerdict(ctx.workroot, row.name, 'WT-FAIL', 'slot ${ctx.slot} could not be reset: ${oneLine(File.getContent(wtLog))}');
			return false;
		}
		// `--` so a patch path beginning with `-` is a path
		final applied: Result = cmd('git -C ${ctx.wt} apply -- ${row.patch}').run();
		File.saveContent(Path.join([ctx.workroot, '${row.name}.apply.log']), applied.err + applied.failure);
		if (applied.ok) return true;
		writeVerdict(ctx.workroot, row.name, 'PATCH-FAIL', oneLine(applied.err + applied.failure));
		return false;
	}

	/**
	 * The tests of `row`, their transcript at `log`, classified. Under killer-first the pinned tests run alone first, and
	 * their reading is the verdict whenever it matched an expectation (`matchedAny`) or the run hung (`hungOf`); otherwise the
	 * filtered run answers — dealt into slices run at once when the filter is a plain class list, whose union it is. A track
	 * that `stops` ends its killer-first run at its first red fixture (`stoppedRun`), and a fixture red without its mutant too
	 * is no kill of it (`judged`).
	 */
	private static function runTests(
		ctx: SlotContext, row: TrackRow, suite: (String, String) -> Command, log: String, stops: Bool
	): SuiteRun {
		if (ctx.killerFirst && row.killers != '') {
			final killers: String = '$log.killers';
			signOfLife(row.name, 'running killers');
			final whole: String = killerTokens(row.killers);
			final stopped: Null<Result> = stops ? stoppedRun(ctx, row, suite, killers) : null;
			final run: Result = stopped ?? savedRun(suite(whole, killers), killers);
			// what a stopped run is red in, `stoppedRun` has seen green without the mutant
			final reading: Null<Classified> = judged(
				ctx, row, suite, [{ tokens: whole, log: killers, result: run }], stops && stopped == null
			);
			if (reading != null && (reading.verdict == HUNG || matchedAny(reading, row.expected))) {
				moveSuiteLog(killers, log);
				return { phase: TrackTiming.KILLERS, reading: reading, read: log };
			}
			final slices: Null<Array<String>> = fallbackTokens(row.filter, envInt('APQ_MUTATION_FALLBACK_SLICES', FALLBACK_SLICES));
			if (slices != null) {
				signOfLife(row.name, 'running slices');
				final logs: Array<String> = [ for (i in 0...slices.length) '$log.slice$i' ];
				final runs: Array<Result> = Pool.of(slices.length).map([ for (i in 0...slices.length) i ], i -> suite(slices[i], logs[i]));
				for (i => run in runs) saveSuiteLog(logs[i], run);
				final parts: Array<SuitePart> = [ for (i => run in runs) { tokens: slices[i], log: logs[i], result: run } ];
				final sliced: Null<Classified> = judged(ctx, row, suite, parts, stops);
				// one transcript to open, the slices in order
				File.saveContent(log, logs.map(file -> File.getContent(file)).join(''));
				MutationFixtureFile.combine(log, logs);
				return { phase: 'sliced', reading: sliced, read: '$log.slice*' };
			}
		}
		signOfLife(row.name, 'running filtered');
		final run: Result = savedRun(suite(row.filter, log), log);
		return { phase: 'filtered', reading: judged(ctx, row, suite, [{ tokens: row.filter, log: log, result: run }], stops), read: log };
	}

	/**
	 * One suite run of the runner `testJs` in the slot over an `APQ_TEST` filter (`ALL`: every class), its transcript bound
	 * for the log it is given (`watchedSuite`), the fixture cache's shim first on its `PATH` when the run has one, and the
	 * composed build's arm `mutant` switched on when given. A track never inherits a filter or an arm from the caller.
	 */
	private static function suiteCommand(ctx: SlotContext, testJs: String, mutant: Null<String>): (String, String) -> Command {
		final shim: String = Path.join([ctx.workroot, 'fixture-cache/bin']);
		final inherited: String = Sys.getEnv(PATH) ?? '';
		final shimmed: Bool = FileSystem.exists(Path.join([shim, 'haxe']));
		final path: String = shimmed ? '$shim:$inherited' : inherited;
		return (filter, log) -> Shard.callerGc(watchedSuite(
			cmd('node $testJs')
				.at(ctx.wt)
				.env(PATH, path)
				.env(ProcessSpawn.ANSWER_ENV, FixtureCache.answer(shimmed ? shim : null))
				.env('APQ_TEST', filter == 'ALL' ? '' : filter)
				.env(MutationSchema.ACTIVE_VAR, mutant ?? '')
				.env(ShardFilter.FAIL_FAST_VAR, '')
				.env(MutationFixtureFile.ENV, MutationFixtureFile.destination(log))
				.timeout(suiteTimeoutMs()),
			log
		));
	}

	/** `classify`, or null when a transcript cannot be read. */
	private static function classifyOrNull(expected: String, logs: Array<String>, ?known: Array<String>): Null<Classified> {
		return try classify(expected, logs, known) catch (exception: Exception) null;
	}

	/** Leave `reading` as the verdict of track `name`, whose transcript is `log`. */
	private static function settle(workroot: String, name: String, log: String, reading: Classified): Void {
		final full: Null<String> = reading.full;
		// The appendix has its own file so fixture messages can contain any spelling.
		final summaries: Array<String> = [];
		if (full != null) {
			File.saveContent('$log.uncapped', '${reading.verdict}\n$full\n');
			summaries.push(full);
		}
		final blocks: Array<String> = summaries.concat(reading.diagnostics ?? []);
		final evidence: Null<String> = blocks.length == 0 ? null : blocks.join('\n');
		final detail: String = reading.verdict == RUN_FAIL ? '${reading.detail} ($log)' : reading.detail;
		MutationResume.publish(workroot, name, log, { verdict: reading.verdict, detail: detail, evidence: evidence });
		writeVerdict(workroot, name, reading.verdict, detail, evidence);
	}

	/**
	 * Settle `row` from a narrow build of its expectations' classes alone, the rest of the suite left untyped. False when
	 * the track still needs the full build, with the slot's tree mutated as `prepare` left it.
	 */
	private static function narrowTrack(ctx: SlotContext, row: TrackRow, reset: Int, cpu: Null<CpuStamp>): Bool {
		if (!narrows(ctx.killerFirst, ctx.buildOnly, Sys.getEnv(NO_NARROW))) return false;
		final classes: Null<Array<String>> = narrowClasses(
			row.expected, name -> FileSystem.exists(Path.join([ctx.wt, 'test', '${name.split('.').join('/')}.hx']))
		);
		if (classes == null) return false;
		final workroot: String = ctx.workroot;
		final log: String = Path.join([workroot, '${row.name}.log']);
		final clock: NarrowClock = { build: 0, run: 0 };
		if (!narrowRun(
			ctx, row.name, classes, Path.join([workroot, 'narrow-${row.name}']), killerTokens(row.expected), '$log.narrow', clock
		))
			return false;
		final reading: Null<Classified> = classifyOrNull(row.expected, ['$log.narrow']);
		if (reading == null || !matchedAny(reading, row.expected)) return false;
		// one base run per class set and run
		final baseDir: String = Path.join([workroot, 'narrow-base-${Md5.encode(classes.join(','))}']);
		final base: Without = verdictWithout(
			ctx, row, '$baseDir.verdict',
			() -> narrowRun(ctx, row.name, classes, baseDir, 'ALL', '$baseDir.log', clock) ? classifyOrNull('', ['$baseDir.log']) : null
		);
		if (!takesNarrowKill(reading, row.expected, base.verdict)) return false;
		moveSuiteLog('$log.narrow', log);
		TrackTiming.save(workroot, row.name, {
			kind: TrackTiming.NARROW,
			reset: reset,
			build: TrackTiming.ms(clock.build),
			run: TrackTiming.ms(clock.run),
			phase: TrackTiming.KILLERS,
			cpu: TrackTiming.cpuOf(TrackTiming.NARROW, cpu)
		});
		settle(workroot, row.name, log, reading);
		return true;
	}

	/**
	 * Build the narrow test binary of `classes` into `dir` and run `filter` on it into `log`, charging `clock`; false when
	 * the build fails.
	 */
	private static function narrowRun(
		ctx: SlotContext, name: String, classes: Array<String>, dir: String, filter: String, log: String, clock: NarrowClock
	): Bool {
		FileSystem.createDirectory(dir);
		signOfLife(name, 'building narrow');
		final from: Float = Sys.time();
		final built: Result = cmd(
			'haxe test-js-common.hxml ${Binaries.CODEGEN} -D ${NarrowBuild.define(classes)} -js ${Path.join([dir, TEST_JS])}'
		).at(ctx.wt).timeout(buildTimeoutMs()).run();
		saveLog('$log.build', built);
		final ran: Float = Sys.time();
		clock.build += ran - from;
		if (!built.ok) return false;
		signOfLife(name, 'running narrow');
		saveSuiteLog(log, suiteCommand(ctx, Path.join([dir, TEST_JS]), null)(filter, log).run());
		clock.run += Sys.time() - ran;
		return true;
	}

	/** What one build may take before it counts as hung: `BUILD_TIMEOUT_S` unless `APQ_MUTATION_BUILD_TIMEOUT` says otherwise. */
	private static function buildTimeoutMs(): Int {
		return envInt('APQ_MUTATION_BUILD_TIMEOUT', BUILD_TIMEOUT_S) * MS_PER_SECOND;
	}

	/**
	 * The cold build of the runner `out`: what a track's verdict stands on when no warm server built it. It is bounded like a warm
	 * build, since a cut can hang the compiler through a macro, and a build nothing ends would silence the track until its slot's end.
	 */
	private static function coldBuild(out: String): Command {
		return cmd('haxe test-js-common.hxml ${Binaries.CODEGEN} -js $out').timeout(buildTimeoutMs());
	}

	/**
	 * The build of track `row` that failed, kept under the directory `FAIL_LOGS_VAR` names (nothing when it names none): its
	 * command, the slot's tree it ran in, its copy `own`, the patch's text, and every attempt's output, the cold build's last. Answers the
	 * kept file's path, or null when nothing was kept.
	 */
	private static function keptFailure(ctx: SlotContext, row: TrackRow, own: String, buildLog: String): Null<String> {
		final dir: String = Sys.getEnv(FAIL_LOGS_VAR) ?? '';
		if (dir == '') return null;
		final header: Array<String> = [
			'arm: ${row.name}',
			'command: ${coldBuild(Path.join([own, TEST_JS])).argv.join(' ')}',
			'cwd: ${ctx.wt}',
			'copy: $own'
		];
		return keepFailure(
			dir, row.name, header, [row.patch].concat(TrackTiming.SERVER_KINDS.map(kind -> '$buildLog.$kind')).concat([buildLog])
		);
	}

	/** The stall limit of one suite run: `STALL_S` unless `APQ_MUTATION_STALL_TIMEOUT` says otherwise. */
	private static function stallMs(): Int {
		return envInt('APQ_MUTATION_STALL_TIMEOUT', STALL_S) * MS_PER_SECOND;
	}

	/** Diagnostic output has its own channel and cannot extend the last fixture's payload. */
	private static function saveSuiteLog(log: String, result: Result): Void {
		File.saveContent(log, result.out);
		File.saveContent('$log.stderr', result.err + result.failure);
	}

	private static function moveSuiteLog(from: String, to: String): Void {
		FileSystem.rename(from, to);
		FileSystem.rename('$from.stderr', '$to.stderr');
		MutationFixtureFile.move(from, to);
	}

	/**
	 * The killer-first run of the generated mutant `row` in the order of `KillerOrder`, ended at its first red fixture: its
	 * result, the transcript at `log`. A red one ends the run only when every fixture up to its class is green in that order
	 * without the mutant and its patch, so neither a fixture red by itself in a slot nor one the order alone turns red is taken for
	 * a kill; a class not seen green so goes last, for every later track too, and the run is repeated. Null when only the whole
	 * run can answer: the red class is one of those, or the run does not name its red fixture.
	 */
	private static function stoppedRun(ctx: SlotContext, row: TrackRow, suite: (String, String) -> Command, log: String): Null<Result> {
		final times: Map<String, ClassWeight> = ShardPlan.parseWeights(readOr(Path.join([ctx.workroot, CLASS_TIMES])));
		final first: String = readOr(firstOf(ctx.workroot, row.name));
		final notGreen: String = Path.join([ctx.workroot, NOT_GREEN]);
		while (true) {
			final last: Array<String> = readOr(notGreen).split('\n');
			final ordered: Array<String> = KillerOrder.of(row.killers, { times: times, first: first, last: last });
			final run: Result = savedRun(suite(killerTokens(ordered.join(',')), log).env(ShardFilter.FAIL_FAST_VAR, '1'), log);
			if (classifyOrNull(row.expected, [log])?.verdict != MutationAuto.KILLED) return run;
			final red: Null<String> = MutationResume.failuresOf(log)[0];
			if (red == null) return null;
			final cls: String = KillerOrder.classOf(red);
			if (last.contains(cls)) return null;
			final tokens: String = killerTokens(KillerOrder.through(ordered, red).join(','));
			if (runWithout(ctx, row, suite, { tokens: tokens, log: log }).verdict == MutationAuto.SURVIVED) return run;
			js.node.Fs.appendFileSync(notGreen, '$cls\n');
		}
	}

	/** `suite` run, its output kept at `log`. */
	private static function savedRun(suite: Command, log: String): Result {
		final run: Result = suite.run();
		saveSuiteLog(log, run);
		return run;
	}

	/** The text of `file`, trimmed; empty when there is none. */
	private static function readOr(file: String): String {
		return FileSystem.exists(file) ? File.getContent(file).trim() : '';
	}

	/**
	 * What `run` reads, made in the slot's tree with `row`'s patch taken off and the patch put back after. It is kept as the
	 * workroot's file `kept`, which every slot reads: one run answers for every track that asks the same, or one a slot where
	 * several ask at once. `RUN_FAIL`, nothing kept, when the patch does not come off. Throws when it does not go back on: the tree
	 * is no longer the track's.
	 */
	private static function verdictWithout(ctx: SlotContext, row: TrackRow, kept: String, run: () -> Null<Classified>): Without {
		if (!FileSystem.exists(kept)) {
			if (!cmd('git -C ${ctx.wt} apply -R -- ${row.patch}').run().ok) return { verdict: RUN_FAIL, failures: [] };
			signOfLife(row.name, 'running without its cut');
			final reading: Null<Classified> = run();
			final reapplied: Result = cmd('git -C ${ctx.wt} apply -- ${row.patch}').run();
			if (!reapplied.ok) throw new Exception('its patch was not re-applied: ${reapplied.err + reapplied.failure}');
			// renamed into place: another slot never reads half an answer
			final staged: String = '$kept.${ctx.slot}';
			File.saveContent(staged, [reading?.verdict ?? RUN_FAIL].concat(reading?.failures ?? []).join('\n'));
			FileSystem.rename(staged, kept);
		}
		final lines: Array<String> = File.getContent(kept).split('\n');
		return { verdict: lines[0], failures: lines.slice(1) };
	}

	/**
	 * What `parts`, together one run of `row`, read. When `asks`, the fixtures of a red part are asked for without the mutant, and
	 * one red there too counts for nothing. Throws when a red part cannot be read without the mutant: nothing says then that the
	 * mutant is what it is red for.
	 */
	private static function judged(
		ctx: SlotContext, row: TrackRow, suite: (String, String) -> Command, parts: Array<SuitePart>, asks: Bool
	): Null<Classified> {
		final logs: Array<String> = parts.map(part -> part.log);
		final reading: Null<Classified> = parts.map(part -> hungOf(row.expected, part.result, part.log)).find(c -> c != null)
			?? classifyOrNull(row.expected, logs);
		if (!asks || reading?.verdict != MutationAuto.KILLED) return reading;
		final known: Array<String> = [];
		for (part in parts) if (classifyOrNull('', [part.log])?.verdict == MutationAuto.KILLED) {
			final without: Without = runWithout(ctx, row, suite, part);
			if (without.verdict != MutationAuto.SURVIVED && without.verdict != MutationAuto.KILLED)
				throw new Exception('red, but the same run without the mutant reads ${without.verdict} (${part.log})');
			for (fixture in without.failures) known.push(fixture);
		}
		return classifyOrNull(row.expected, logs, known);
	}

	/**
	 * What the tests of `part`, each of them, read without the mutant of `row` and its patch.
	 */
	private static function runWithout(ctx: SlotContext, row: TrackRow, suite: (String, String) -> Command, part: SuiteTokens): Without {
		return verdictWithout(ctx, row, Path.join([ctx.workroot, 'without-${Md5.encode(part.tokens)}']), () -> {
			final log: String = '${part.log}.without';
			final run: Result = savedRun(suite(part.tokens, log).env(MutationSchema.ACTIVE_VAR, ''), log);
			hungOf('', run, log) ?? classifyOrNull('', [log]);
		});
	}

}
