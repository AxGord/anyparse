package unit.check.common.unused;

import anyparse.check.Severity;
import anyparse.check.common.unused.RedundantGuardedAssignment;

/**
 * The `redundant-guarded-assignment` check: an else-less `if` whose whole branch stores the value its `==` guard has
 * just compared equal is a no-op, flagged `Warning` and deleted (a chain's last link with its `else`). A store that
 * runs an accessor, a link an `else` follows, a different value and anything between guard and store refuse.
 */
class RedundantGuardedAssignmentCheckTest extends Test {

	public function testGuardedLocalStoreIsFlaggedAndDeleted(): Void {
		final src: String = 'class C {\n\tfunction f():Void {\n\t\tvar x = g();\n\t\tif (x == 0) x = 0;\n\t\ttrace(x);\n\t}\n}';
		final vs: Array<Violation> = violations(src);
		Assert.equals(1, vs.length);
		Assert.equals('redundant-guarded-assignment', vs[0].rule);
		Assert.equals(Severity.Warning, vs[0].severity);
		Assert.equals('class C {\n\tfunction f():Void {\n\t\tvar x = g();\n\t\ttrace(x);\n\t}\n}', applyFix(src));
	}

	public function testZeroResetLinkAfterTheWrapIsDropped(): Void {
		final src: String = 'class C {\n\tfunction f(v:Float):Float {\n\t\tv %= 360;\n\t\tif (v < 0) v += 360; else if (v == 0) v = 0;\n'
			+ '\t\treturn v;\n\t}\n}';
		Assert.equals(
			'class C {\n\tfunction f(v:Float):Float {\n\t\tv %= 360;\n\t\tif (v < 0) v += 360;\n\t\treturn v;\n\t}\n}', applyFix(src)
		);
	}

	public function testLastLinkAfterACallIsDropped(): Void {
		final src: String = 'class C {\n\tfunction f(a:Bool, x:Int):Void {\n\t\tif (a) f(); else if (x == 0) x = 0;\n\t}\n}';
		Assert.equals('class C {\n\tfunction f(a:Bool, x:Int):Void {\n\t\tif (a) f();\n\t}\n}', applyFix(src));
	}

	public function testReversedGuardBracedStoreAndOwnFieldAreFlagged(): Void {
		final src: String = 'class C {\n\tvar n:Int;\n\tfunction f():Void {\n\t\tif (0 == this.n) {\n\t\t\tthis.n = 0;\n\t\t}\n'
			+ '\t\tif (n == 1) n = 1;\n\t}\n}';
		Assert.equals(2, violations(src).length);
	}

	public function testTheSameValueSpelledTwoWaysIsFlagged(): Void {
		final src: String =
			'class C {\n\tstatic inline final ZERO:Int = 0;\n\tfunction f(x:Int):Void {\n\t\tif (x == ZERO) x = ZERO;\n\t}\n}';
		Assert.equals(1, violations(src).length);
		Assert.equals(1, violations('class C {\n\tfunction f(x:Float):Void {\n\t\tif (x == 0) x = 0.0;\n\t}\n}').length);
	}

	@:pin('control')
	@:killer('M-RGA-SAME-VALUE')
	public function testADifferentValueIsNotFlagged(): Void {
		Assert.equals(0, violations('class C {\n\tfunction f(x:Int):Void {\n\t\tif (x == 0) x = 1;\n\t}\n}').length);
	}

	@:pin('control')
	@:killer('M-RGA-STORE-SETTER')
	public function testAPropertyWithASetterIsNotFlagged(): Void {
		final src: String = 'class C {\n\tpublic var p(default, set):Int;\n\tfunction set_p(v:Int):Int {\n\t\treturn p = v;\n\t}\n'
			+ '\tfunction f():Void {\n\t\tif (p == 0) p = 0;\n\t}\n}';
		Assert.equals(0, violations(src).length);
	}

	@:pin('control')
	@:killer('M-RGA-STORE-GETTER')
	public function testAPropertyWithAGetterIsNotFlagged(): Void {
		final src: String = 'class C {\n\tpublic var p(get, default):Int;\n\tfunction get_p():Int {\n\t\treturn 0;\n\t}\n'
			+ '\tfunction f():Void {\n\t\tif (p == 0) p = 0;\n\t}\n}';
		Assert.equals(0, violations(src).length);
	}

	@:pin('control')
	@:killer('M-RGA-CALL-BETWEEN')
	public function testACallBetweenGuardAndStoreIsNotFlagged(): Void {
		Assert.equals(
			0, violations('class C {\n\tfunction f(x:Int):Void {\n\t\tif (x == 0) {\n\t\t\tg();\n\t\t\tx = 0;\n\t\t}\n\t}\n}').length
		);
	}

	@:pin('control')
	@:killer('M-RGA-LAST-LINK')
	public function testALinkAnElseFollowsIsNotFlagged(): Void {
		final src: String = 'class C {\n\tfunction f(a:Bool, x:Int):Void {\n\t\tif (a) f(); else if (x == 0) x = 0; else g();\n\t}\n}';
		Assert.equals(0, violations(src).length);
	}

	@:pin('control')
	@:killer('M-RGA-COMMENT')
	public function testACommentInsideKeepsTheFindingReportOnly(): Void {
		final src: String = 'class C {\n\tfunction f(x:Int):Void {\n\t\tif (x == 0) {\n\t\t\t// reset\n\t\t\tx = 0;\n\t\t}\n\t}\n}';
		Assert.equals(1, violations(src).length);
		Assert.equals(src, applyFix(src));
	}

	@:pin('control')
	@:killer('M-RGA-BLOCK-POSITION')
	public function testALoopBodyIsReportedNotDeleted(): Void {
		final src: String = 'class C {\n\tfunction f(x:Int):Void {\n\t\tfor (i in 0...3) if (x == 0) x = 0;\n\t}\n}';
		Assert.equals(1, violations(src).length);
		Assert.equals(src, applyFix(src));
	}

	public function testRegisteredInBuiltins(): Void {
		CheckFixture.assertRegistered('redundant-guarded-assignment');
	}

	@:pin('control')
	@:killer('M-RGA-DYNAMIC')
	public function testADynamicOperandIsNotFlagged(): Void {
		// a Dynamic `==` is the target's loose equality: "0" compares equal to 0, so the store is no no-op
		Assert.equals(0, violations('class C {\n\tfunction f(d:Dynamic):Void {\n\t\tif (d == 0) d = 0;\n\t}\n}').length);
		Assert.equals(0, violations('class C {\n\tfunction f(x:Int, d:Dynamic):Void {\n\t\tif (x == d) x = d;\n\t}\n}').length);
	}

	@:pin('control')
	@:killer('M-RGA-OVERLOADED-EQ')
	public function testAnOverloadedEqualityIsNotFlagged(): Void {
		final src: String = 'abstract Money(Int) from Int {\n\t@:op(A == B) static function eq(a:Money, b:Money):Bool {\n'
			+ '\t\treturn true;\n\t}\n}\n\nclass C {\n\tfunction f(a:Money):Void {\n\t\tif (a == 0) a = 0;\n\t}\n}';
		Assert.equals(0, violations(src).length);
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(new RedundantGuardedAssignment(), src);
	}

	private function applyFix(src: String): String {
		return CheckFixture.fixedSource(new RedundantGuardedAssignment(), src);
	}

}
