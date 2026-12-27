package unit;

import dev.TestTranscript;
import devkit.Command;
import devkit.Result;
import devkit.TempDir;
import sys.io.File;
import utest.Assert;
import utest.Test;

/**
 * `APQ_TEST_FAIL_FAST=1` ends a run at the first test that does not pass and keeps its report. The probes of this class are green
 * unless a run asks for them red, which only the runs started here do.
 */
@:nullSafety(Strict) final class FailFastTest extends Test {

	private static final RED: String = 'APQ_TEST_FAIL_FAST_PROBE';
	private static final SWITCH: String = 'APQ_TEST_FAIL_FAST';

	public function testProbeOne(): Void {
		Assert.isNull(Sys.getEnv(RED));
	}

	public function testProbeTwo(): Void {
		Assert.isNull(Sys.getEnv(RED));
	}

	/** Every test sees the switch off: a runner it starts must run whole. */
	public function testChildrenDoNotInheritTheSwitch(): Void {
		Assert.equals('', Sys.getEnv(SWITCH) ?? '');
	}

	@:pin('control')
	@:killer('M-RUNNER-FAIL-FAST-IGNORED')
	public function testARunStopsAtItsFirstRedTestAndReportsIt(): Void {
		final whole: TestSummaryResult = redRun('');
		Assert.equals(2, whole.tests);
		Assert.equals(2, whole.failures);
		final cut: TestSummaryResult = redRun('1');
		Assert.isTrue(cut.counted, 'the cut run still ends on its report');
		Assert.equals(1, cut.tests);
		Assert.equals(1, cut.failures);
		Assert.equals(1, cut.failureNames.length);
	}

	@:pin('control')
	@:killer('M-RUNNER-FAIL-FAST-INHERITED')
	public function testAGreenRunUnderTheSwitchRunsWholeAndHidesItFromItsTests(): Void {
		final ran: Result = child('unit.FailFastTest.testChildren', '1').run();
		Assert.equals(0, ran.status, ran.out + ran.err);
	}

	/** The filter's order is the order of the classes, whichever the registry lists first. */
	@:pin('control')
	@:killer('M-RUNNER-FAIL-FAST-UNORDERED')
	public function testARunThatStopsTakesItsClassesInTheOrderOfItsFilter(): Void {
		final red: String = 'test:unit.FailFastTest.testProbeOne';
		final green: String = 'test:unit.dev.KillerOrderTest.testWhatRan';
		for (row in [{ filter: '$red,$green', tests: 1 }, { filter: '$green,$red', tests: 2 }]) {
			final ran: Result = child(red, '1').env('APQ_TEST', row.filter).env(RED, '1').run();
			final read: TestSummaryResult = TestTranscript.parseTestSummary(ran.out);
			Assert.equals(row.tests, read.tests, row.filter);
			Assert.equals(1, read.failures, row.filter);
		}
	}

	/** Without the switch the filter only selects: both of its orders run the classes in the registry's. */
	@:pin('control')
	@:killer('M-RUNNER-ORDERED-WITHOUT-FAIL-FAST')
	public function testAWholeRunKeepsTheRegistrysOrderWhateverItsFilterSays(): Void {
		TempDir.with(dir -> {
			final own: String = 'unit.FailFastTest.testChildren';
			final other: String = 'unit.dev.KillerOrderTest.testWhatRan';
			final last: Array<String> = [ for (filter in ['test:$own,test:$other', 'test:$other,test:$own']) {
				final progress: String = dir.file('progress');
				final ran: Result = child(own, '').env('APQ_TEST', filter).env('APQ_TEST_PROGRESS', progress).run();
				Assert.equals(0, ran.status, ran.out + ran.err);
				Assert.equals(2, TestTranscript.parseTestSummary(ran.out).tests, filter);
				File.getContent(progress);
			} ];
			Assert.equals(last[0], last[1]);
		});
	}

	/** The probes run red under the switch set to `value`, summarised. */
	private static function redRun(value: String): TestSummaryResult {
		final ran: Result = child('unit.FailFastTest.testProbe', value).env(RED, '1').run();
		Assert.equals(1, ran.status, ran.out + ran.err);
		return TestTranscript.parseTestSummary(ran.out);
	}

	/** This runner started again on the tests `text` selects, with the switch set to `value`. */
	private static function child(text: String, value: String): Command {
		return Command.of([js.Node.process.execPath, js.Node.__filename]).env('APQ_TEST', 'test:$text').env(SWITCH, value);
	}

}
