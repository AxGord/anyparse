package unit;

import dev.TestTranscript;
import devkit.Command;
import devkit.Result;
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
