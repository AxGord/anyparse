package unit.check.common.nullsafety;

import anyparse.check.common.nullsafety.DeadNullGuard;

/**
 * Every arm of a `switch` is a branch of its own, whether it stands in a `#if` region or not: what one arm proves holds in
 * that arm alone, read through `dead-null-guard`. A region that opens the `switch` once per branch leaves its arms the same way.
 */
class DeadNullGuardRegionArmsTest extends Test {

	/** An arm that goes on only with a non-null `name`. */
	private static final PROVING: String = 'case "a": if (name == null) return 1; trace(name);';

	/** An arm whose guard is live unless another arm's proof reaches it. */
	private static final GUARDED: String = 'case "b": if (name != null) return 2;';

	/** The guard of a statement that follows a `switch`. */
	private static final AFTER: String = 'if (name != null) return 3;';

	@:pin('control')
	@:killer('M-SWITCHPARTS-REGION-ARMS-LOST')
	public function testTwoArmsOfOneRegion(): Void {
		silent('switch a { #if foo $PROVING $GUARDED #end case _: } return 0;');
		silent('switch a { #if foo $PROVING #else $GUARDED #end case _: } return 0;');
		silent(
			'switch a { #if foo #if bar $PROVING #end $GUARDED #elseif baz case "c": if (name != null) return 4; #end case _: } return 0;'
		);
	}

	@:pin('control')
	@:killer('M-SWITCHPARTS-REGION-ARMS-LOST')
	public function testAnArmAfterTheRegion(): Void {
		silent('switch a { #if foo $PROVING #end $GUARDED case _: } return 0;');
		silent('switch a { #if foo $PROVING #end default: if (name != null) return 2; } return 0;');
	}

	@:pin('control')
	@:killer('M-SWITCHPARTS-REGION-ARMS-LOST')
	public function testAValueSwitch(): Void {
		silent(
			'return switch a { #if foo case "a": if (name == null) throw "x"; name.length; #end case "b": if (name != null) throw "y"; 1;'
			+ ' case _: 0; };'
		);
	}

	@:pin('control')
	@:killer('M-SWITCHPARTS-REGION-ARM-EVERY-BUILD')
	@:killer('M-NULLFLOW-REGION-ARMS-PROVE')
	public function testARegionArmProvesNothingPastTheSwitch(): Void {
		silent('switch a { #if foo $PROVING #end } $AFTER return 0;');
		silent('switch a { case "b": if (name == null) return 1; #if foo case _: if (name == null) return 2; #end } $AFTER return 0;');
		silent('switch a { #if foo $PROVING #end case _: return 5; } $AFTER return 0;');
	}

	@:pin('control')
	@:killer('M-SWITCHPARTS-REGION-ARMS-LOST')
	public function testWhatEveryArmProvesHoldsPastTheSwitch(): Void {
		reported('switch a { #if foo $PROVING #end case _: if (name == null) return 2; } $AFTER return 0;');
	}

	/** Code no arm falls through to is unreachable, and carries no fact from before the `switch`. */
	public function testCodeAfterASwitchNoArmLeavesHasNoFact(): Void {
		silent('if (name == null) return 0; switch a { case "a": return 1; case _: return 2; } $AFTER return 0;');
	}

	@:pin('guard')
	public function testARedundantGuardInsideARegionArm(): Void {
		reported('switch a { #if foo case "a": if (name == null) return 1; if (name != null) return 2; #end case _: } return 0;');
	}

	@:pin('guard')
	public function testARegionOfTheSubjectStaysTheSubject(): Void {
		reported('switch (#if foo name = "x" #else name = "y" #end) { case _: if (name != null) return 2; } return 0;');
	}

	@:pin('control')
	@:killer('M-SWITCHPARTS-OPENED-NOT-A-SWITCH')
	public function testArmsOfASwitchARegionOpens(): Void {
		silent(opened('', '$PROVING $GUARDED case _:', ''));
		reported(opened('', 'case "a": if (name == null) return 1; if (name != null) return 2; case _:', ''));
	}

	@:pin('control')
	@:killer('M-NULLFLOW-OPENED-ONE-PASS')
	public function testABlockARegionOpensMayRunAgainOrNotAtAll(): Void {
		silent('if (name == null) return 0; ' + opened('', 'case "a": if (name != null) return 2; case _:', 'name = g();'));
		silent(opened('', 'case _: if (name == null) return 1;', '') + ' $AFTER');
		reported(opened('', 'case _: trace(1);', 'if (name == null) return 1; if (name != null) trace(name);'));
		reported('if (name == null) return 0; ' + opened('', 'case "a": if (name != null) return 2; case _:', ''));
	}

	@:pin('control')
	@:killer('M-SWITCHPARTS-OPENING-TEXT-IGNORED')
	public function testANameTheOpeningTextWritesLosesItsFact(): Void {
		silent('if (name == null) return 0; ' + opened('name = ', 'case "a": if (name != null) return 2; case _:', ''));
		silent('if (name == null) return 0; ' + opened('name = ', 'case _:', '') + ' $AFTER');
	}

	/** A loop around a `switch` per `#if` branch, its subject after `write`, over the shared `arms` and the statements `after` them. */
	private function opened(write: String, arms: String, after: String): String {
		return '#if foo\nfor (c in it(a)) {\nswitch (${write}c) {\n#else\nfor (i in 0...3) {\nswitch (${write}at(a, i)) {\n#end\n'
			+ '$arms } $after }';
	}

	/** The body `body` draws no finding, and no edit. */
	private function silent(body: String): Void {
		Assert.equals(0, violations(body).length, body);
		final src: String = source(body);
		Assert.equals(src, CheckFixture.fixedSource(new DeadNullGuard(), src), body);
	}

	private function reported(body: String): Void {
		Assert.equals(1, violations(body).length, body);
	}

	private function violations(body: String): Array<Violation> {
		return CheckFixture.violationsIn(new DeadNullGuard(), CheckFixture.withStd(source(body)));
	}

	private function source(body: String): String {
		return 'class C { function f(a: String, ?name: String): Int { $body return 9; } }';
	}

}
