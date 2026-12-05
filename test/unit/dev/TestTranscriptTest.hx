package unit.dev;

import dev.TestTranscript;

/**
 * `TestTranscript` over utest and tink_testrunner (tink_unittest) transcripts.
 *
 * A downstream unit suite (`openfl test macos -DUNIT_TESTS`) runs on
 * tink_unittest/tink_testrunner, not utest — `parseTestSummary` only
 * recognized the utest `  testName: OK ...` shape, so a tink transcript
 * silently parsed to `0 tests / 0 assertions / 0 failures / 0 errors`
 * (reproduced against real client logs, with and without ANSI stripped —
 * the line SHAPE never matched, ANSI was never the blocker).
 *
 * Fixture bytes are hand-built (not copied from the real client log) to
 * mirror `tink_testrunner`'s `BasicReporter`/`AnsiFormatter`
 * (haxelib tink_testrunner 0.9.0, src/tink/testrunner/Reporter.hx)
 * byte-for-byte:
 *  - Suite header (0-indent): `<y>Name<r>: <c>[file:line]<r>`
 *  - Case header (2-indent): `<y>  desc<r>: <c>[file:line] <r>`
 *  - Assertion (4-indent, dashed): `- <g>[OK]<r> <c>[file:line]<r> desc`
 *    or `- <red>[FAIL]<r> <c>[file:line]<r> desc`
 *  - Assertion failure detail (8-indent, no dash): `<red>message<r>`
 *  - Case-level throw (4-indent, dashed, no brackets): `- <red>message<r>`
 *  - Final summary (0-indent): `<g|red>N Assertion(s)   N Success   N
 *    Failure(s)   N Error(s)   <r>` — confirmed against a real green
 *    client run: `1111 Assertions   1111 Success   0 Failure   0 Error   `.
 * `<y>`=yellow(33) `<c>`=cyan(36) `<g>`=green(32) `<red>`=red(31)
 * `<r>`=reset(39).
 */
@:nullSafety(Strict) class TestTranscriptTest extends Test {

	private static final ESC: String = '\x1b';

	// --- All-passing transcript, ANSI-colored (the real client shape) ---

	public function testTinkAllPassingTranscriptParsed(): Void {
		#if (sys || nodejs)
		final lines: Array<String> = [
			suiteHeader('SampleWatcherTest', 'src/tests/unit/SampleWatcherTest.hx', 17),
			caseHeader('locks are released after update', 'src/tests/unit/SampleWatcherTest.hx', 43),
			assertRow(true, 'src/tests/unit/SampleWatcherTest.hx', 55, 'Expected exactly one record'),
			caseHeader('save creates the file', 'src/tests/unit/SampleWatcherTest.hx', 60),
			assertRow(true, 'src/tests/unit/SampleWatcherTest.hx', 69, 'Path should round-trip'),
			assertRow(true, 'src/tests/unit/SampleWatcherTest.hx', 70, 'File should exist'),
			suiteHeader('SampleStoreTest', 'src/tests/unit/SampleStoreTest.hx', 15),
			caseHeader('put persists via the IO worker', 'src/tests/unit/SampleStoreTest.hx', 20),
			assertRow(true, 'src/tests/unit/SampleStoreTest.hx', 28, 'IO queue must drain'),
			'',
			summaryLine(4, 4, 0, 0),
			'',
			'Tests completed - watchdog thread will exit gracefully'
		];
		final r: TestSummaryResult = TestTranscript.parseTestSummary(lines.join('\n'));
		Assert.equals(4, r.assertions);
		Assert.equals(0, r.failures);
		Assert.equals(0, r.errors);
		// 3 case blocks total, all passing.
		Assert.equals(3, r.tests);
		Assert.isNull(r.firstFailure);
		#else
		Assert.pass('non-sys target');
		#end
	}

	// --- Same transcript, ANSI stripped by hand before parsing: parser must
	// still see the tink shape (proves the format regexes, not ANSI
	// stripping, were the original blocker). ---

	public function testTinkAllPassingTranscriptParsedWithoutAnsi(): Void {
		#if (sys || nodejs)
		final esc: EReg = new EReg('${ESC}\\[[0-9;]*m', 'g');
		final lines: Array<String> = [
			suiteHeader('SampleWatcherTest', 'src/tests/unit/SampleWatcherTest.hx', 17),
			caseHeader('locks are released after update', 'src/tests/unit/SampleWatcherTest.hx', 43),
			assertRow(true, 'src/tests/unit/SampleWatcherTest.hx', 55, 'Expected exactly one record'),
			summaryLine(1, 1, 0, 0)
		];
		final plain: String = esc.replace(lines.join('\n'), '');
		// Sanity: the ESC bytes are really gone.
		Assert.equals(-1, plain.indexOf(ESC));
		final r: TestSummaryResult = TestTranscript.parseTestSummary(plain);
		Assert.equals(1, r.assertions);
		Assert.equals(0, r.failures);
		Assert.equals(1, r.tests);
		#else
		Assert.pass('non-sys target');
		#end
	}

	// --- Plain (never-ANSI) tink transcript: BasicFormatter output (no
	// tty / `ansi` extension disabled) uses the identical bracket/dash
	// shape with no escape codes at all — must auto-detect too. ---

	public function testTinkPlainNonAnsiTranscriptDetected(): Void {
		#if (sys || nodejs)
		final transcript: String = 'SampleTest: [src/tests/unit/SampleTest.hx:5]\n  does the thing: [src/tests/unit/SampleTest.hx:9] \n'
			+ '    - [OK] [src/tests/unit/SampleTest.hx:11] ok\n    - [OK] [src/tests/unit/SampleTest.hx:12] ok\n'
			+ '2 Assertions   2 Success   0 Failure   0 Error   \n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(2, r.assertions);
		Assert.equals(0, r.failures);
		Assert.equals(1, r.tests);
		Assert.isNull(r.firstFailure);
		#else
		Assert.pass('non-sys target');
		#end
	}

	// --- Assertion failure: firstFailure locus + message from the
	// dedicated failure-detail row. ---

	public function testTinkAssertionFailureCapturesLocus(): Void {
		#if (sys || nodejs)
		final lines: Array<String> = [
			suiteHeader('SampleGateTest', 'src/tests/unit/SampleGateTest.hx', 8),
			caseHeader('rejects an out-of-range value', 'src/tests/unit/SampleGateTest.hx', 12),
			assertRow(true, 'src/tests/unit/SampleGateTest.hx', 14, 'setup ok'),
			assertRow(false, 'src/tests/unit/SampleGateTest.hx', 16, 'value should be rejected'),
			failDetail('expected false but got true'),
			summaryLine(2, 1, 1, 0)
		];
		final r: TestSummaryResult = TestTranscript.parseTestSummary(lines.join('\n'));
		Assert.equals(2, r.assertions);
		Assert.equals(1, r.failures);
		Assert.equals(0, r.errors);
		// The failed case must not count toward the passing-test tally.
		Assert.equals(0, r.tests);
		final ff: Null<TestSummaryFailureLocus> = r.firstFailure;
		Assert.notNull(ff);
		if (ff == null) return;
		Assert.equals('SampleGateTest', ff.className);
		Assert.equals('rejects an out-of-range value', ff.testName);
		Assert.equals(16, ff.line);
		Assert.equals('expected false but got true', ff.message);
		Assert.isTrue(ff.kind == TestSummaryFailureKind.Fail);
		#else
		Assert.pass('non-sys target');
		#end
	}

	// --- Only the FIRST failure across multiple is captured; counters
	// keep bumping for the rest. ---

	public function testTinkOnlyFirstFailureLocusCaptured(): Void {
		#if (sys || nodejs)
		final lines: Array<String> = [
			suiteHeader('SampleGateTest', 'src/tests/unit/SampleGateTest.hx', 8),
			caseHeader('case one', 'src/tests/unit/SampleGateTest.hx', 12),
			assertRow(false, 'src/tests/unit/SampleGateTest.hx', 14, 'first failure'),
			failDetail('boom one'),
			caseHeader('case two', 'src/tests/unit/SampleGateTest.hx', 20),
			assertRow(false, 'src/tests/unit/SampleGateTest.hx', 22, 'second failure'),
			failDetail('boom two'),
			summaryLine(2, 0, 2, 0)
		];
		final r: TestSummaryResult = TestTranscript.parseTestSummary(lines.join('\n'));
		Assert.equals(2, r.failures);
		final ff: Null<TestSummaryFailureLocus> = r.firstFailure;
		Assert.notNull(ff);
		if (ff == null) return;
		Assert.equals('case one', ff.testName);
		Assert.equals('boom one', ff.message);
		#else
		Assert.pass('non-sys target');
		#end
	}

	// --- Case-level throw (no assertion row at all — `CaseResultType.
	// Failed(e)`) buckets as an ERROR, not a failure, per tink_testrunner's
	// own `summary()` classification (AssertionFailed -> failures,
	// everything else -> errors). ---

	public function testTinkCaseLevelThrowCountsAsError(): Void {
		#if (sys || nodejs)
		final lines: Array<String> = [
			suiteHeader('SampleSetupTest', 'src/tests/unit/SampleSetupTest.hx', 3),
			caseHeader('throws before any assertion', 'src/tests/unit/SampleSetupTest.hx', 6),
			caseThrow('Null Object Reference'),
			summaryLine(0, 0, 0, 1)
		];
		final r: TestSummaryResult = TestTranscript.parseTestSummary(lines.join('\n'));
		Assert.equals(0, r.failures);
		Assert.equals(1, r.errors);
		Assert.equals(0, r.tests);
		final ff: Null<TestSummaryFailureLocus> = r.firstFailure;
		Assert.notNull(ff);
		if (ff == null) return;
		Assert.equals('throws before any assertion', ff.testName);
		Assert.equals('Null Object Reference', ff.message);
		Assert.isTrue(ff.kind == TestSummaryFailureKind.Error);
		#else
		Assert.pass('non-sys target');
		#end
	}

	// --- Pin against the exact real-log summary-line text observed in a
	// green client run (`/tmp/client-unit-tests.txt`, `/tmp/client-unit-tests-2.txt`):
	// `1111 Assertions   1111 Success   0 Failure   0 Error   `. Numbers
	// only — no client class/test names, to keep the fixture generic. ---

	public function testTinkRealSummaryLineShapePinned(): Void {
		#if (sys || nodejs)
		final real: String = ansi('32', '1111 Assertions   1111 Success   0 Failure   0 Error   ');
		final transcript: String = '${suiteHeader('SampleFinalTest', 'src/tests/unit/SampleFinalTest.hx', 1)}\n'
			+ '${caseHeader('trivial', 'src/tests/unit/SampleFinalTest.hx', 2)}\n'
			+ '${assertRow(true, 'src/tests/unit/SampleFinalTest.hx', 3, 'ok')}\n$real\nTests completed - watchdog thread will exit '
			+ 'gracefully\nStopping FileSystem background threads...\nStore stopped\nEXIT=0\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(1111, r.assertions);
		Assert.equals(1111, r.assertions); // Success mirrors assertions in an all-green run
		Assert.equals(0, r.failures);
		Assert.equals(0, r.errors);
		Assert.isNull(r.firstFailure);
		#else
		Assert.pass('non-sys target');
		#end
	}

	// --- Regression pin: a utest transcript (no tink markers anywhere)
	// must still take the utest path — auto-detection must not
	// misclassify it. ---

	public function testUtestTranscriptStillTakesUtestPath(): Void {
		#if (sys || nodejs)
		final transcript: String = '  testFoo: OK ...\n  testBar: OK .\n  testBaz: FAIL: expected 1\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(2, r.tests);
		Assert.equals(4, r.assertions);
		Assert.equals(1, r.failures);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryParsesUtestTranscript(): Void {
		#if (sys || nodejs)
		final transcript: String = '  testFoo: OK ...\n  testBar: OK .\n  testBaz: FAIL: expected 1\n  testQux: ERROR: NPE\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(2, r.tests);
		Assert.equals(4, r.assertions);
		Assert.equals(1, r.failures);
		Assert.equals(1, r.errors);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryFirstFailureCapturesClassAndLine(): Void {
		#if (sys || nodejs)
		// utest 1.13.x FAILURE shape: `  testName: FAILURE F\n    line: N, <msg>`.
		// Class header sits one line above the test group at column 0.
		final transcript: String = 'FailProbe\n  testOk: OK .\n  testIntentionalFail: FAILURE F\n    line: 9, intentional\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		// `tests` is the OK-pass count (legacy contract — matches the
		// existing `N tests / F failures / E errors` semantics where N is
		// passes, not the run total).
		Assert.equals(1, r.tests);
		Assert.equals(1, r.assertions);
		Assert.equals(1, r.failures);
		Assert.equals(0, r.errors);
		final ff: Null<TestSummaryFailureLocus> = r.firstFailure;
		Assert.notNull(ff);
		if (ff == null) return;
		Assert.equals('FailProbe', ff.className);
		Assert.equals('testIntentionalFail', ff.testName);
		Assert.equals(9, ff.line);
		Assert.equals('intentional', ff.message);
		Assert.isTrue(ff.kind == TestSummaryFailureKind.Fail);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A row behind an erase-line sequence (`ESC[2K`, what a progress printer redraws its line with) still counts: every CSI
	 * sequence is stripped, not only a colour code (`SourceText.stripAnsi`), so the row's indent is the first thing on it.
	 */
	public function testTestSummaryReadsRowsBehindAnEraseLine(): Void {
		#if (sys || nodejs)
		final erase: String = '\x1b[2K';
		final transcript: String = 'FailProbe\n$erase  testOk: OK .\n$erase  testIntentionalFail: FAILURE F\n    line: 9, intentional\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(1, r.tests);
		Assert.equals(1, r.failures);
		Assert.equals('testIntentionalFail', r.firstFailure?.testName);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryFirstErrorCapturesMessage(): Void {
		#if (sys || nodejs)
		// utest ERROR shape: `  testName: ERROR E\n    <bare message>` —
		// no `line:` prefix, just the thrown payload. line stays -1.
		final transcript: String = 'FailProbe\n  testIntentionalError: ERROR E\n    intentional error\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(0, r.tests);
		Assert.equals(1, r.errors);
		Assert.equals(0, r.failures);
		final ff: Null<TestSummaryFailureLocus> = r.firstFailure;
		Assert.notNull(ff);
		if (ff == null) return;
		Assert.isTrue(ff.kind == TestSummaryFailureKind.Error);
		Assert.equals(-1, ff.line);
		Assert.equals('intentional error', ff.message);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryFirstFailureOnlyCapturesFirst(): Void {
		#if (sys || nodejs)
		// Mixed transcript with both FAILURE and ERROR — counters bump for
		// both, firstFailure stays on the earliest (FAILURE before ERROR
		// in source order).
		final transcript: String = 'ClassA\n  testOne: FAILURE F\n    line: 5, first\n  testTwo: ERROR E\n    second\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(1, r.failures);
		Assert.equals(1, r.errors);
		final ff: Null<TestSummaryFailureLocus> = r.firstFailure;
		Assert.notNull(ff);
		if (ff == null) return;
		Assert.equals('testOne', ff.testName);
		Assert.isTrue(ff.kind == TestSummaryFailureKind.Fail);
		Assert.equals(5, ff.line);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryNoFailuresHasNullLocus(): Void {
		#if (sys || nodejs)
		final transcript: String = '  testFoo: OK ...\n  testBar: OK .\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(2, r.tests);
		Assert.equals(4, r.assertions);
		Assert.isNull(r.firstFailure);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryFailureWithoutDetailDoesNotEatNextRow(): Void {
		#if (sys || nodejs)
		// Two adjacent failures with NO detail row between them —
		// awaitingDetail must NOT silently consume the second fail's
		// header line.
		final transcript: String = 'ClassA\n  testOne: FAILURE F\n  testTwo: FAILURE F\n    line: 7, second\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(2, r.failures);
		final ff: Null<TestSummaryFailureLocus> = r.firstFailure;
		Assert.notNull(ff);
		if (ff == null) return;
		Assert.equals('testOne', ff.testName);
		// No detail row followed testOne — line / message stay empty.
		Assert.equals(-1, ff.line);
		Assert.equals('', ff.message);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryReadsQuietUtestSummaryBlock(): Void {
		#if (sys || nodejs)
		final transcript: String = 'tests executed: 4\n\nassertations: 12\nsuccesses: 12\nerrors: 0\nfailures: 0\n'
			+ 'warnings: 0\nexecution time: 1\n\nresults: ALL TESTS OK (success: true)\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(4, r.tests);
		Assert.equals(12, r.assertions);
		Assert.equals(0, r.failures);
		Assert.equals(0, r.errors);
		final h: Null<TestSummaryHeader> = r.header;
		Assert.notNull(h);
		if (h == null) return;
		Assert.isTrue(h.ok);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryHeaderOutranksRowDots(): Void {
		#if (sys || nodejs)
		// Red quiet run: the ONE failing test still prints its row, the 8
		// passing ones do not. The row dots would report 0 assertions; the
		// header's 9 is the real figure. Failure counts stay row-derived,
		// so `failures` counts the failing TEST, not utest's assertation.
		final transcript: String = 'tests executed: 9\nFoo\n  testBad: FAILURE F\n    line: 7, boom\n\nassertations: 9\nsuccesses: 8\n'
			+ 'errors: 0\nfailures: 1\nwarnings: 0\n\nresults: SOME TESTS FAILURES (success: false)\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(9, r.tests);
		Assert.equals(9, r.assertions);
		Assert.equals(1, r.failures);
		Assert.equals(0, r.errors);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryExecutedLineTakesTheLastMatch(): Void {
		#if (sys || nodejs)
		// A failing test's buffered stdout is flushed into the same stream
		// AHEAD of the runner's own line, so a transcript that merely quotes
		// the phrase must not outrank it.
		final transcript: String = 'tests executed: 999\nsome test chatter\ntests executed: 4\n\nassertations: 12\nsuccesses: 12\n'
			+ 'errors: 0\nfailures: 0\nwarnings: 0\n\nresults: ALL TESTS OK (success: true)\n';
		Assert.equals(4, TestTranscript.parseTestSummary(transcript).tests);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryUncountableTranscriptIsNotCounted(): Void {
		#if (sys || nodejs)
		// No header, no `tests executed:` line, no result row — the run died
		// before its report. `0 tests / 0 assertions` read exactly like a
		// clean count to every reader, so it is not counted.
		Assert.isFalse(TestTranscript.parseTestSummary('build noise\nnothing countable here\n').counted);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryAllZeroReportIsCountable(): Void {
		#if (sys || nodejs)
		// A REPORT that says zero is an answer. Every count here is 0 and the run
		// is countable because utest's block is present — the refusal asks whether
		// a report was found, never whether its numbers are zero. An all-zero test
		// passes this one vacuously; only a `counted` derived from the numbers
		// flips it.
		final transcript: String = 'tests executed: 0\n\nassertations: 0\nsuccesses: 0\nerrors: 0\nfailures: 0\n'
			+ 'warnings: 0\n\nresults: ALL TESTS OK (success: true)\n';
		Assert.isTrue(TestTranscript.parseTestSummary(transcript).counted);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryEmptyTinkRunIsCountable(): Void {
		#if (sys || nodejs)
		// tink_testrunner emits no utest header, so `counted` cannot come from
		// one — reaching that parser at all is the report, and a suite that ran
		// nothing prints its summary line with four zeros. An all-zero refusal
		// condition rejected this outright: rc 1, "the run died before printing
		// its report", on a transcript whose last line IS the report.
		final transcript: String = 'Suite:\n  case: [OK]\n\n0 Assertions 0 Success 0 Failures 0 Errors\n';
		Assert.isTrue(TestTranscript.parseTestSummary(transcript).counted);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTestSummaryExecutedLineWithoutAHeaderIsNotTrusted(): Void {
		#if (sys || nodejs)
		// The runner prints `tests executed:` immediately before utest's block,
		// after every test's output — so the line without the block is not the
		// runner's. A run that died after a failing test whose flushed stdout
		// carried the phrase reported `999 tests` at exit 0; the count now falls
		// back to the rows, and the failure the transcript DOES carry survives.
		final transcript: String = 'SomeClass\n  testBad: FAILURE F\n    line: 3, boom\ntests executed: 999\n';
		final r: TestSummaryResult = TestTranscript.parseTestSummary(transcript);
		Assert.equals(0, r.tests);
		Assert.equals(1, r.failures);
		Assert.isTrue(r.counted);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A run killed after one result row: its transcript reads green on its own, and only the non-zero exit dissents.
	 * `dev shard` adds no such partial prefix to its total as though the missing tests had passed.
	 */
	@:pin('control')
	@:killer('M-EXIT-STATUS-AGREES')
	public function testTruncatedTranscriptDisagreesWithANonZeroExit(): Void {
		final truncated: String = 'unit.runtime.SpanTest\n  testZeroWidthSpanToString: OK .\n';
		Assert.stringContains('the run exited 137 while its transcript reports 0 failures / 0 errors', disagreement(truncated, 137) ?? '');
	}

	/** The opposite disagreement, also green on its own: a zero exit over a transcript with a failure in it. */
	public function testRedTranscriptDisagreesWithAZeroExit(): Void {
		Assert.stringContains(
			'the run exited 0 while its transcript reports 1 failures / 0 errors', disagreement(redTranscript(), 0) ?? ''
		);
	}

	/** A red transcript under a non-zero exit and a green one under exit 0 agree; a green one under a non-zero exit does not. */
	public function testExitStatusAgreesOnlyWithTheTranscriptColour(): Void {
		Assert.isNull(disagreement(redTranscript(), 1));
		Assert.isNull(disagreement(greenTranscript(), 0));
		Assert.notNull(disagreement(greenTranscript(), 1));
	}

	private static function ansi(code: String, text: String): String {
		return '${ESC}[${code}m$text${ESC}[39m';
	}

	private static function suiteHeader(name: String, path: String, line: Int): String {
		return '${ansi('33', name)}: ${ansi('36', '[$path:$line]')}';
	}

	private static function caseHeader(desc: String, path: String, line: Int): String {
		return '${ansi('33', '  $desc')}: ${ansi('36', '[$path:$line] ')}';
	}

	private static function assertRow(ok: Bool, path: String, line: Int, desc: String): String {
		final tag: String = ok ? ansi('32', '[OK]') : ansi('31', '[FAIL]');
		return '    - $tag ${ansi('36', '[$path:$line]')} $desc';
	}

	private static function failDetail(msg: String): String {
		return ansi('31', '        $msg');
	}

	private static function caseThrow(msg: String): String {
		return ansi('31', '    - $msg');
	}

	private static function summaryLine(total: Int, success: Int, failures: Int, errors: Int): String {
		final ok: Bool = failures == 0 && errors == 0;
		final assertWord: String = total > 1 ? 'Assertions' : 'Assertion';
		final failWord: String = failures > 1 ? 'Failures' : 'Failure';
		final errWord: String = errors > 1 ? 'Errors' : 'Error';
		final text: String = '$total $assertWord   $success Success   $failures $failWord   $errors $errWord   ';
		return ansi(ok ? '32' : '31', text);
	}

	private static function disagreement(transcript: String, status: Int): Null<String> {
		return TestTranscript.exitStatusDisagreement(status, TestTranscript.parseTestSummary(transcript), 'fixture');
	}

	private static function greenTranscript(): String {
		return '  testA: OK ..\nassertations: 2\nsuccesses: 1\nerrors: 0\nfailures: 0\nwarnings: 0\nresults: (success: true)\n'
			+ 'tests executed: 1\n';
	}

	private static function redTranscript(): String {
		return '  testA: FAIL: nope\nassertations: 2\nsuccesses: 0\nerrors: 0\nfailures: 1\nwarnings: 0\nresults: (success: false)\n'
			+ 'tests executed: 1\n';
	}

}
