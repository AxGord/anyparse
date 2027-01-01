package unit.dev;

import dev.Dev;
import dev.MutationVerdict;
import dev.TestTranscript;
import devkit.Args.UsageError;
import sys.io.File;

using StringTools;

/**
 * Unit cover for `dev mutation-verdict` — the classifier `dev mutation-check`
 * used to carry as a second, untestable awk copy.
 *
 * Every case drives a hand-written utest transcript through the REAL
 * `TestTranscript.parseTestSummary`, not through a stubbed `TestSummaryResult`: the two
 * halves fail together in practice, since every historical bug here was the
 * PARSER reading the wrong line rather than the classifier mis-ranking a
 * parsed result. Stubbing the parse would have let both regressions through.
 *
 * The transcripts are shaped like the real thing on purpose — utest emits its
 * header block LAST, after everything the tests printed to stdout, and the
 * per-class listing comes after that. Several cases exist only to pin that
 * ordering, because a classifier that reads the FIRST `results:` line looks
 * correct on a tidy fixture and reports a red run as SURVIVED on a real one.
 */
@:nullSafety(Strict) class MutationVerdictTest extends Test {

	public function testGreenRunSurvives(): Void {
		final verdict: MutationVerdictResult = classify(transcript(0, 0, 0, true, ['unit.SampleTest', '  testOne: OK ..']), '');
		Assert.equals('SURVIVED', label(verdict));
		Assert.equals('0 tests failed / 12 assertions', verdict.detail);
	}

	public function testRedRunWithNoExpectationsIsKilled(): Void {
		final verdict: MutationVerdictResult = classify(
			transcript(1, 0, 0, false, ['unit.SampleTest', '  testOne: OK ..', '  testTwo: FAILURE expected 1 but was 2']), ''
		);
		Assert.equals('KILLED', label(verdict));
		Assert.equals('1 tests failed / 12 assertions: unit.SampleTest.testTwo', verdict.detail);
	}

	public function testMatchedExpectationIsKilled(): Void {
		final verdict: MutationVerdictResult = classify(
			transcript(1, 0, 0, false, ['unit.SampleTest', '  testTwo: FAILURE expected 1 but was 2']), 'SampleTest.testTwo'
		);
		Assert.equals('KILLED', label(verdict));
	}

	public function testUnmatchedExpectationIsMismatch(): Void {
		final verdict: MutationVerdictResult = classify(
			transcript(1, 0, 0, false, ['unit.SampleTest', '  testTwo: FAILURE expected 1 but was 2']), 'SampleTest.testNeverRan'
		);
		Assert.equals('MISMATCH', label(verdict));
		Assert.stringContains('missing: SampleTest.testNeverRan', verdict.detail);
	}

	/**
	 * A wider blast radius still answers the question the track asks, so the
	 * unnamed failure is REPORTED and does not demote the verdict.
	 */
	public function testFailureBeyondTheExpectationsIsReportedNotPenalised(): Void {
		final verdict: MutationVerdictResult = classify(transcript(2, 0, 0, false, [
			'unit.SampleTest',
			'  testTwo: FAILURE expected 1 but was 2',
			'unit.OtherTest',
			'  testThree: FAILURE expected 3 but was 4'
		]), 'SampleTest.testTwo');
		Assert.equals('KILLED', label(verdict));
		Assert.stringContains('+extra: unit.OtherTest.testThree', verdict.detail);
	}

	/**
	 * utest's `ITestHandler` auto-adds `Warning('no assertions')` to a test
	 * that completes without asserting, and `ResultStats.isOk` counts that as
	 * red. A classifier scanning for FAILURE/ERROR rows sees none and reports
	 * the mutation SURVIVED — a false finding, and the one verdict this code
	 * exists never to get wrong.
	 */
	public function testWarningOnlyRunIsRedNotSurvived(): Void {
		final verdict: MutationVerdictResult = classify(
			transcript(0, 0, 1, false, ['unit.SampleTest', '  testOne: WARNING no assertions']), ''
		);
		Assert.equals('KILLED', label(verdict));
		Assert.stringContains('unit.SampleTest.testOne', verdict.detail);
	}

	/** A typo'd filter must be loud; silently it would read as a finding. */
	public function testNoTestsExecutedIsItsOwnVerdict(): Void {
		final verdict: MutationVerdictResult = classify(
			transcript(0, 0, 1, false, ['unit.SampleTest', '  testOne: WARNING', '    line: 0, No tests executed.']), ''
		);
		Assert.equals('NO-TESTS', label(verdict));
	}

	/**
	 * The header is found by SHAPE, not by the first `results:` line. utest
	 * emits the block LAST, so a test printing its own `results:` line lands
	 * AHEAD of the real one — and a green-looking impostor there would report
	 * a red run as SURVIVED.
	 */
	public function testResultsLinePrintedByATestDoesNotSpoofTheVerdict(): Void {
		final chatter: Array<String> = ['results: ALL TESTS OK (success: true)', 'assertations: 999'];
		final verdict: MutationVerdictResult = classify(
			transcript(1, 0, 0, false, ['unit.SampleTest', '  testTwo: FAILURE expected 1 but was 2'], chatter), ''
		);
		Assert.equals('KILLED', label(verdict));
		Assert.stringContains('/ 12 assertions', verdict.detail, 'the count comes from the real header, not the chatter');
	}

	/** A transcript cut short before utest's block cannot be judged at all. */
	public function testTranscriptWithoutAHeaderIsRunFail(): Void {
		final verdict: MutationVerdictResult = classify('unit.SampleTest\n  testOne: OK ..\n', '');
		Assert.equals('RUN-FAIL', label(verdict));
	}

	/** Red by the header, but nothing names what went red. */
	public function testRedHeaderWithNoParsedRowIsRunFail(): Void {
		final verdict: MutationVerdictResult = classify(transcript(1, 0, 0, false, []), '');
		Assert.equals('RUN-FAIL', label(verdict));
	}

	/** Expectations are trimmed and blanks dropped, as the manifest allows. */
	public function testBlankExpectationEntriesAreIgnored(): Void {
		final verdict: MutationVerdictResult = classify(
			transcript(1, 0, 0, false, ['unit.SampleTest', '  testTwo: FAILURE expected 1 but was 2']), ' SampleTest.testTwo , '
		);
		Assert.equals('KILLED', label(verdict));
		Assert.isFalse(verdict.detail.indexOf('+extra') >= 0, 'a blank entry must not become an unmatched failure');
	}

	/**
	 * `cap` elides past ten names; `full` is the escape hatch — present
	 * only when it did, so a caller reading two lines by habit sees no change
	 * and one reading a third only has to check it is non-empty.
	 */
	public function testFullIsAbsentWhenNothingWasCapped(): Void {
		final verdict: MutationVerdictResult = classify(
			transcript(1, 0, 0, false, ['unit.SampleTest', '  testTwo: FAILURE expected 1 but was 2']), ''
		);
		Assert.isNull(verdict.full);
	}

	/**
	 * Twelve failures push the capped row to `…+2 more`; `full` must carry all
	 * twelve, uncapped, including the two the row itself cannot show.
	 */
	public function testFullCarriesEveryNameTheRowCapped(): Void {
		final rows: Array<String> = ['unit.SampleTest'];
		for (i in 0...12) rows.push('  test${'$i'.lpad('0', 2)}: FAILURE expected 1 but was $i');
		final verdict: MutationVerdictResult = classify(transcript(12, 0, 0, false, rows), '');
		Assert.stringContains('…+2 more', verdict.detail, 'the row itself stays capped');
		Assert.isFalse(verdict.detail.indexOf('test11') >= 0, 'the row elides the 11th and 12th names');
		final full: Null<String> = verdict.full;
		Assert.notNull(full);
		if (full == null) return;
		Assert.isFalse(full.indexOf('more') >= 0, 'full must not itself be capped');
		Assert.stringContains('unit.SampleTest.test10', full, 'a name the row elided must be present in full');
		Assert.stringContains('unit.SampleTest.test11', full, 'a name the row elided must be present in full');
		Assert.stringContains('unit.SampleTest.test00', full, 'names the row DID show stay in full too');
	}

	/** The slices of one run read as the run: green only when every slice is, the failures of all of them matched. */
	public function testSlicesOfOneRunAreReadAsTheirUnion(): Void {
		final green: String = transcript(0, 0, 0, true, []);
		final red: String = transcript(1, 0, 0, false, ['unit.SampleTest', '  testTwo: FAILURE expected 1 but was 2']);
		// utest's own shape for a slice no test fell into: one red row
		final none: String = transcript(1, 0, 0, false, ['  : FAILURE F', '    line: 1, No tests executed.']);
		inline function merged(raws: Array<String>, expectCsv: String): MutationVerdictResult {
			return MutationVerdict.classify(
				MutationVerdict.merge(raws.map(TestTranscript.parseTestSummary)),
				[ for (part in expectCsv.split(',')) if (part.trim().length > 0) part.trim() ]
			);
		}
		final survived: MutationVerdictResult = merged([green, none, green], 'unit.SampleTest.testTwo');
		Assert.equals('SURVIVED', label(survived));
		Assert.equals('0 tests failed / 24 assertions', survived.detail);
		Assert.equals('KILLED', label(merged([green, red], 'unit.SampleTest.testTwo')));
		Assert.equals('MISMATCH', label(merged([red, green], 'unit.SampleTest.testTwo,unit.SampleTest.testThree')));
		Assert.equals('RUN-FAIL', label(merged([green, 'killed mid-run\n'], '')));
		Assert.equals('NO-TESTS', label(merged([none, none], '')));
	}

	/**
	 * `dev mutation-verdict` refuses a log that is not there instead of classifying nothing: the reproduce step reads a
	 * failed run of the command as `could not classify` (exit 15), never a `RUN-FAIL` verdict off an empty transcript.
	 */
	@:pin('control')
	@:killer('M-VERDICT-READS-NO-LOG')
	public function testALogThatIsNotThereIsRefused(): Void {
		TempDir.with(dir -> {
			Assert.raises(() -> MutationVerdict.report([dir.file('missing.log')]));
			Assert.raises(() -> MutationVerdict.report([dir.path]));
			Assert.equals(2, Dev.run(['mutation-verdict', dir.file('missing.log'), '--expect', 'unit.SampleTest']));
		});
	}

	/** The command's lines: the verdict, then the row detail, read off the transcripts it is given and matched to `--expect`. */
	public function testTheReportIsTheVerdictThenTheDetail(): Void {
		final red: String = transcript(1, 0, 0, false, ['unit.SampleTest', '  testTwo: FAILURE expected 1 but was 2']);
		TempDir.with(dir -> {
			final log: String = dir.file('test.log');
			File.saveContent(log, red);
			Assert.same(
				['KILLED', '1 tests failed / 12 assertions: unit.SampleTest.testTwo'], MutationVerdict.report([log, '--expect', 'testTwo'])
			);
			Assert.equals('MISMATCH', MutationVerdict.report([log, '--expect', 'testThree'])[0]);
		});
	}

	/** With `--build` the one log is a haxe build log: the cause, then the compiler line; a second log is a usage error. */
	public function testABuildLogNamesItsCause(): Void {
		TempDir.with(dir -> {
			final log: String = dir.file('build.log');
			File.saveContent(log, 'src/a/B.hx:3: characters 1-2 : Missing ;\n');
			Assert.same(['syntax', 'src/a/B.hx:3: characters 1-2 : Missing ;'], MutationVerdict.report([log, '--build']));
			Assert.raises(() -> MutationVerdict.report([log, log, '--build']), UsageError);
		});
	}

	/** A failure red without the cut too is none of the cut's: alone it leaves a survivor, and no expectation is met by it. */
	@:pin('control')
	@:killer('M-VERDICT-KNOWN-COUNTED')
	public function testAFailureRedWithoutTheCutCountsForNothing(): Void {
		final raw: String = transcript(2, 0, 0, false, ['unit.SampleTest', '  testOne: FAILURE F', '  testTwo: FAILURE F']);
		final both: Array<String> = ['unit.SampleTest.testOne', 'unit.SampleTest.testTwo'];
		inline function without(expected: Array<String>, known: Array<String>): MutationVerdictResult {
			return MutationVerdict.classify(TestTranscript.parseTestSummary(raw), expected, known);
		}
		final survived: MutationVerdictResult = without([], both);
		Assert.equals('SURVIVED', label(survived));
		Assert.equals('0 tests failed / 12 assertions (red without the mutant too: ${both.join(', ')})', survived.detail);
		Assert.equals('1 tests failed / 12 assertions: ${both[1]}', without([], [both[0]]).detail);
		Assert.equals('KILLED', label(without([], ['unit.SampleTest.testThree'])));
		Assert.equals('MISMATCH', label(without([both[0]], [both[0]])));
	}

	// ------------------------------------------------------------ fixtures

	private inline function label(verdict: MutationVerdictResult): String {
		return MutationVerdict.label(verdict.kind);
	}

	private function classify(raw: String, expectCsv: String): MutationVerdictResult {
		final expected: Array<String> = [ for (part in expectCsv.split(',')) if (part.trim().length > 0) part.trim() ];
		return MutationVerdict.classify(TestTranscript.parseTestSummary(raw), expected);
	}

	/**
	 * A transcript in utest's real ORDER: whatever the tests printed, then the
	 * header block, then the per-class listing. `rows` is that listing;
	 * `chatter` is test stdout, which lands ahead of the header.
	 */
	private function transcript(failures: Int, errors: Int, warnings: Int, ok: Bool, rows: Array<String>, ?chatter: Array<String>): String {
		final lines: Array<String> = chatter != null ? chatter.copy() : [];
		lines.push('assertations: 12');
		lines.push('successes: 12');
		lines.push('errors: $errors');
		lines.push('failures: $failures');
		lines.push('warnings: $warnings');
		lines.push('execution time: 0.01');
		lines.push('');
		lines.push(ok ? 'results: ALL TESTS OK (success: true)' : 'results: FAILED (success: false)');
		for (row in rows) lines.push(row);
		return lines.join('\n') + '\n';
	}

}
