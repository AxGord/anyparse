package unit;

import testkit.ReachRecorder;
import utest.Assert;
import utest.Test;

/** The recorder of a recording run credits each switched member once per test, and a call between tests to both classes around it. */
@:nullSafety(Strict)
final class ReachRecorderTest extends Test {

	@:pin('control')
	@:killer('M-REACH-RECORDER-BETWEEN-ONE-CLASS', 'M-REACH-RECORDER-EVERY-CALL')
	public function testEachIdIsCreditedOncePerTestAndACallBetweenTestsToTheClassesAroundIt(): Void {
		final recorder: ReachRecorder = new ReachRecorder(ReachRecorder.LOAD);
		recorder.hit(1);
		recorder.hit(1);
		recorder.enter('p.ATest', 'testOne');
		recorder.hit(1);
		recorder.hit(2);
		recorder.hit(1);
		recorder.leave();
		recorder.hit(3);
		recorder.hit(3);
		recorder.enter('p.BTest', 'testTwo');
		recorder.hit(2);
		recorder.leave();
		recorder.hit(4);
		Assert.equals(
			'1\t(load)\n1\tp.ATest.testOne\n2\tp.ATest.testOne\n3\tp.ATest.(class)\n3\tp.BTest.(class)\n2\tp.BTest.testTwo\n'
			+ '4\tp.BTest.(class)\n',
			recorder.text()
		);
	}

}
