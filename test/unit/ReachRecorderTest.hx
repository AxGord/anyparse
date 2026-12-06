package unit;

import testkit.ReachRecorder;
import utest.Assert;
import utest.Async;
import utest.Runner;
import utest.Test;

/** The recorder of a recording run credits each switched member once per test, and a call outside a test to its own class. */
@:nullSafety(Strict) final class ReachRecorderTest extends Test {

	@:pin('control')
	@:killer('M-REACH-RECORDER-CLASS-HOOK-UNCREDITED', 'M-REACH-RECORDER-LEAVE-KEEPS-TEST', 'M-REACH-RECORDER-EVERY-CALL')
	public function testEachIdIsCreditedOncePerTestAndACallOutsideATestToItsOwnClass(): Void {
		final recorder: ReachRecorder = new ReachRecorder(ReachRecorder.LOAD);
		recorder.hit(1);
		recorder.hit(1);
		recorder.inClass('p.ATest');
		recorder.hit(5);
		recorder.enter('p.ATest', 'testOne');
		recorder.hit(1);
		recorder.hit(2);
		recorder.hit(1);
		recorder.leave();
		recorder.hit(3);
		recorder.inClass('p.ATest');
		recorder.hit(3);
		recorder.inClass('p.BTest');
		recorder.hit(3);
		recorder.enter('p.BTest', 'testTwo');
		recorder.hit(2);
		recorder.leave();
		recorder.hit(4);
		Assert.equals(
			'1\t(load)\n5\tp.ATest.(class)\n1\tp.ATest.testOne\n2\tp.ATest.testOne\n3\tp.ATest.(class)\n3\tp.BTest.(class)\n'
			+ '2\tp.BTest.testTwo\n4\tp.BTest.(class)\n',
			recorder.text()
		);
	}

	/**
	 * A runner the recorder follows calls each class's `setupClass` and `teardownClass` through it: what they call is credited
	 * to their class whatever ran before, and a child process they start is told that class.
	 */
	@:pin('control')
	@:killer('M-REACH-RECORDER-SETUP-UNWRAPPED', 'M-REACH-RECORDER-TEARDOWN-UNWRAPPED', 'M-REACH-RECORDER-FOLLOW-UNWRAPPED')
	@:access(utest.Runner)
	@:access(utest.Async)
	public function testAClassHookOfAFollowedRunnerIsCreditedToItsClass(): Void {
		final recorder: ReachRecorder = new ReachRecorder(ReachRecorder.LOAD);
		final runner: Runner = new Runner();
		runner.iTestFixtures.set('p.ATest', {
			caseInstance: this,
			setupClass: () -> {
				recorder.hit(1);
				return Async.getResolved();
			},
			dependencies: [],
			fixtures: [],
			teardownClass: () -> {
				recorder.hit(2);
				return Async.getResolved();
			}
		});
		final previous: Null<String> = Sys.getEnv(ReachRecorder.TEST_VAR);
		recorder.follow(runner);
		final hooks: Null<{ var setupClass: Void -> Async; var teardownClass: Void -> Async; }> = runner.iTestFixtures['p.ATest'];
		if (hooks == null) {
			Assert.fail('the entry is gone');
			return;
		}
		hooks.setupClass();
		recorder.enter('p.BTest', 'testOther');
		hooks.teardownClass();
		final told: Null<String> = Sys.getEnv(ReachRecorder.TEST_VAR);
		Sys.putEnv(ReachRecorder.TEST_VAR, previous ?? '');
		Assert.equals('1\tp.ATest.(class)\n2\tp.ATest.(class)\n', recorder.text());
		Assert.equals('p.ATest.(class)', told);
	}

}
