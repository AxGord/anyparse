package dev;

import anyparse.ds.Set;
import anyparse.util.Compare;
import dev.BuildFailure.BuildFailureResult;
import dev.TestTranscript.TestSummaryHeader;
import dev.TestTranscript.TestSummaryResult;
import devkit.Args;
import haxe.Exception;
import sys.FileSystem;
import sys.io.File;

using StringTools;
using Lambda;

/**
 * The five verdicts `tools/mutation-check.sh` reports per track.
 * `SURVIVED` is the finding the tool exists for — a green suite over a
 * mechanism no fixture reaches.
 */
enum MutationVerdictKind {
	Killed;
	Survived;
	Mismatch;
	NoTests;
	RunFail;
}

/**
 * One classified track: the verdict plus the human-readable row detail. `full` carries the SAME detail
 * uncapped, present only when `cap` actually elided something — the caller (`tools/mutation-check.sh`)
 * appends it to the track's own transcript file rather than the console row, so a name `cap`'s window
 * pushed out is still findable without re-deriving it from the raw utest dump.
 */
typedef MutationVerdictResult = {
	final kind: MutationVerdictKind;
	final detail: String;
	final ?full: String;
	final ?diagnostics: Array<String>;
};

/**
 * `dev mutation-verdict` — turn one parsed utest transcript into a
 * mutation-check verdict.
 *
 * This lives here, and not in `tools/mutation-check.sh`, because the shell copy was a SECOND utest-report
 * parser: `TestTranscript` had existed for exactly this job since before the script was written, and
 * the shard runner reuses it precisely so a divergent parser cannot grow. One grew anyway,
 * and the price is on record: two separate bugs lived in the duplicate — a red run reported SURVIVED, and a
 * utest header found by position rather than by SHAPE — neither reachable by any test, because a shell
 * function is not testable.
 *
 * The classification is PURE over `TestSummaryResult`, so the whole of it is
 * covered by `MutationVerdictTest`; the CLI layer only reads the file and
 * prints two lines.
 *
 * Order matters and is not arbitrary:
 *
 *  1. No header at all → `RunFail`. A transcript truncated before utest's
 *     end-of-run block cannot be judged, and guessing from the rows is how a
 *     red run gets reported green.
 *  2. "No tests executed." → `NoTests`, loud on purpose: a typo'd filter would
 *     otherwise read as `Survived`, i.e. as a finding.
 *  3. `header.ok` → `Survived`. This is utest's OWN predicate, which counts
 *     WARNINGS as red — a mutation that stops a test asserting produces
 *     `failures: 0, warnings: N`, and a failure-row scan would call that a
 *     survival. See `TestSummaryHeader`.
 *  4. Red but no result row parsed → `RunFail`: the run is red and the report
 *     cannot name what went red, which is a defect in this classifier or a
 *     transcript shape it has not met.
 *  5. Otherwise match the expectations. An expectation naming nothing is a
 *     `Mismatch` — the track broke something, but not what it claimed.
 *     Failures the expectations did NOT name are reported as `+extra:` and do
 *     NOT demote the verdict: the question a track asks is "does the suite
 *     notice", and a wider blast radius still answers yes.
 */
@:nullSafety(Strict) class MutationVerdict {

	/** The usage `dev --help` lists. */
	public static final USAGE: String = 'usage: dev mutation-verdict <transcript>... [--expect <csv>] | <haxe-build-log> --build';

	/** Longest failure/expectation list rendered before eliding the tail. */
	private static inline final DETAIL_ITEM_LIMIT: Int = 10;

	/** `KILLED` / `NO-TESTS` / … — the row label the report prints. */
	public static function label(kind: MutationVerdictKind): String {
		return switch kind {
			case Killed: 'KILLED';
			case Survived: 'SURVIVED';
			case Mismatch: 'MISMATCH';
			case NoTests: 'NO-TESTS';
			case RunFail: 'RUN-FAIL';
		};
	}

	/**
	 * Classify one parsed transcript against a track's expectations.
	 * `expected` holds already-trimmed, non-empty substrings; an empty array
	 * means "any red kills". A failure named in `known` is red without the
	 * mutation too and counts for nothing: a run red in nothing else survived.
	 */
	public static function classify(result: TestSummaryResult, expected: Array<String>, ?known: Array<String>): MutationVerdictResult {
		final header: Null<TestSummaryHeader> = result.header;
		if (header == null) return { kind: RunFail, detail: 'no utest header block in the transcript' };
		if (result.noTests) return { kind: NoTests, detail: 'filter matched no test class' };
		final assertions: Int = header.assertions;
		if (header.ok) return { kind: Survived, detail: '0 tests failed / $assertions assertions' };
		final red: Array<String> = dedupeSorted(result.failureNames);
		if (red.length == 0) return { kind: RunFail, detail: 'header reports a red run but no result row parsed' };
		final failures: Array<String> = red.filter(name -> !(known ?? []).contains(name));
		if (failures.length == 0)
			return { kind: Survived, detail: '0 tests failed / $assertions assertions (red without the mutant too: ${cap(red)})' };

		final missing: Array<String> = [];
		final extra: Array<String> = [];
		if (expected.length > 0) {
			for (want in expected) if (!anyContains(failures, want)) missing.push(want);
			for (name in failures) if (!containsAny(name, expected)) extra.push(name);
		}

		inline function render(join: Array<String> -> String): String {
			final counted: String = '${failures.length} tests failed / $assertions assertions: ${join(failures)}';
			return if (missing.length > 0)
				'$counted (missing: ${join(missing)})'
			else if (extra.length > 0)
				'$counted +extra: ${join(extra)}'
			else
				counted;
		}
		final detail: String = render(cap);
		// `full` is set only when `cap` actually elided something — an unconditional
		// second string would make every KILLED row carry a redundant identical `full`.
		final capped: Bool = failures.length > DETAIL_ITEM_LIMIT || missing.length > DETAIL_ITEM_LIMIT || extra.length > DETAIL_ITEM_LIMIT;
		final full: Null<String> = capped ? render(items -> items.join(', ')) : null;
		return {
			kind: missing.length > 0 ? Mismatch : Killed,
			detail: detail,
			full: full,
			diagnostics: result.failureDiagnostics
		};
	}

	/**
	 * Several transcripts of ONE run read as one — the slices `tools/mutation-check.sh` deals a fallback run into
	 * (`<class>#<i>/<k>`), whose union is the filtered run. The merged header is green only when every slice's is,
	 * its counts are the sums, and the failure names are every slice's; a slice with no header leaves the merge with
	 * none, so a truncated slice reads `RunFail` exactly as a truncated run does. "No tests executed" holds only when
	 * it holds for EVERY slice: a slice a short class contributed nothing to is not a typo'd filter.
	 */
	public static function merge(results: Array<TestSummaryResult>): TestSummaryResult {
		if (results.length == 0) throw 'merge needs at least one transcript';
		var header: Null<TestSummaryHeader> = {
			assertions: 0,
			successes: 0,
			errors: 0,
			failures: 0,
			warnings: 0,
			ok: true
		};
		final ran: Array<TestSummaryResult> = results.filter(result -> !result.noTests);
		for (result in ran) {
			final sum: Null<TestSummaryHeader> = header;
			final part: Null<TestSummaryHeader> = result.header;
			header = if (sum == null || part == null)
				null
			else
				{
					assertions: sum.assertions + part.assertions,
					successes: sum.successes + part.successes,
					errors: sum.errors + part.errors,
					failures: sum.failures + part.failures,
					warnings: sum.warnings + part.warnings,
					ok: sum.ok && part.ok
				};
		}
		return {
			tests: ran.fold((result, n) -> n + result.tests, 0),
			assertions: ran.fold((result, n) -> n + result.assertions, 0),
			failures: ran.fold((result, n) -> n + result.failures, 0),
			errors: ran.fold((result, n) -> n + result.errors, 0),
			firstFailure: ran.map(result -> result.firstFailure).find(locus -> locus != null),
			header: ran.length == 0 ? results[0].header : header,
			noTests: ran.length == 0,
			failureNames: [ for (result in ran) for (name in result.failureNames) name ],
			failureDiagnostics: [ for (result in ran) for (diagnostic in result.failureDiagnostics) diagnostic ],
			counted: results.foreach(result -> result.counted)
		};
	}

	/**
	 * `dev mutation-verdict`: prints `report`'s lines. Every verdict exits 0, `RUN-FAIL` included: the status says
	 * whether the run could be classified, so a caller's `out=$(…) || refuse` guard means what it says.
	 */
	public static function main(argv: Array<String>): Int {
		for (line in report(argv)) Sys.println(line);
		return 0;
	}

	/**
	 * The verdict on line 1, the row detail on line 2 and, only when `cap` elided something, the uncapped detail on
	 * line 3 — omitted rather than blank, so a caller reading two lines sees no change. Several transcripts are the
	 * slices of one run, read as their union. With `--build` the one log is a haxe build log, and the lines name the
	 * cause and quote the compiler line. Throws `UsageError` on a bad command line and `Exception` on a log it cannot read.
	 */
	public static function report(argv: Array<String>): Array<String> {
		final args: Args = new Args(argv);
		final build: Bool = args.flag('--build');
		final expectCsv: String = args.option('--expect') ?? '';
		final logs: Array<String> = args.rest(['<log>']);
		if (build) {
			if (logs.length > 1) throw new UsageError('--build reads one build log (got ${logs.length})');
			final failure: BuildFailureResult = BuildFailure.classify(readLog(logs[0]));
			return [BuildFailure.label(failure.cause), failure.line];
		}
		final expected: Array<String> = [ for (part in expectCsv.split(',')) if (part.trim().length > 0) part.trim() ];
		final parsed: Array<TestSummaryResult> = logs.map(readTranscript);
		final verdict: MutationVerdictResult = classify(merge(parsed), expected);
		final lines: Array<String> = [label(verdict.kind), verdict.detail];
		final full: Null<String> = verdict.full;
		if (full != null) lines.push(full);
		return lines.concat(verdict.diagnostics ?? []);
	}

	public static function readTranscript(log: String): TestSummaryResult {
		final report: Null<MutationFixtureReport> = MutationFixtureFile.read(log);
		if (report == null) return TestTranscript.parseTestSummary(readLog(log));
		final results: Array<TestSummaryResult> = report.runs.map(run -> {
			final header: TestSummaryHeader = run;
			return {
				tests: run.executed,
				assertions: run.assertions,
				failures: run.failures,
				errors: run.errors,
				firstFailure: null,
				header: header,
				noTests: run.noTests,
				counted: true,
				failureNames: run.fixtures.map(fixture -> fixture.name),
				failureDiagnostics: [ for (fixture in run.fixtures) '${fixture.name}\n${fixture.diagnostics.join('\n')}' ]
			};
		});
		return merge(results);
	}

	/** Does any of `names` carry `needle` as a substring? */
	private static function anyContains(names: Array<String>, needle: String): Bool {
		return names.exists(name -> name.indexOf(needle) >= 0);
	}

	/** Does `name` carry any of `needles` as a substring? */
	private static function containsAny(name: String, needles: Array<String>): Bool {
		return needles.exists(needle -> name.indexOf(needle) >= 0);
	}

	/**
	 * Sorted unique copy — the shell pipeline ended in `sort -u`, and the
	 * count in the detail row is of DISTINCT failing tests. utest can emit
	 * one test twice (a failure row plus a later warning row for the same
	 * method), which would otherwise inflate the number the report prints.
	 */
	private static function dedupeSorted(names: Array<String>): Array<String> {
		final seen: Set<String> = new Set<String>();
		final out: Array<String> = [];
		for (name in names) if (!seen.has(name)) {
			seen.add(name);
			out.push(name);
		}
		out.sort(Compare.compareString);
		return out;
	}

	/** `a, b, c, …+N more` — a long list must not push the row off screen. */
	private static function cap(items: Array<String>): String {
		if (items.length <= DETAIL_ITEM_LIMIT) return items.join(', ');
		final head: Array<String> = items.slice(0, DETAIL_ITEM_LIMIT);
		return '${head.join(', ')}, …+${items.length - DETAIL_ITEM_LIMIT} more';
	}

	/**
	 * The text of the log at `path`; a path that names no file throws, so
	 * the caller's guard refuses rather than reading a verdict off nothing.
	 */
	private static function readLog(path: String): String {
		if (!FileSystem.exists(path) || FileSystem.isDirectory(path)) throw new Exception('no log at $path');
		return File.getContent(path);
	}

}
