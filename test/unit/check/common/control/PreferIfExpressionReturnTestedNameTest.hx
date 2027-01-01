package unit.check.common.control;

import anyparse.check.common.control.PreferIfExpressionReturn;

/**
 * `prefer-if-expression-return` against a repeated value its own guards narrow: each `if (a != null && …) return a`
 * proves `a` for its own return, and the merged condition proves it for neither. Such a run keeps its statements or
 * becomes the if-expression chain, which narrows per branch; a repeated value no condition tests for null still merges.
 */
class PreferIfExpressionReturnTestedNameTest extends Test {

	/** `c1 || c2 ? a : w`: each operand proves `a`, their `||` proves it for no compiler. */
	@:pin('control')
	@:killer('M-PIER-TESTED-NAME')
	@:killer('M-BES-TESTED-NOT-EQ')
	@:killer('M-BES-TESTED-NESTED')
	public function testNameEachGuardProvesIsNotJoined(): Void {
		assertEdits([], "if (a != null && ok) return a;\n\t\treturn a != null && z ? a : '';");
		assertEdits(
			["return if (a != null && ok) a else if (a != null && z) a else '';"],
			"if (a != null && ok) return a;\n\t\tif (a != null && z) return a;\n\t\treturn '';"
		);
	}

	/** `!c1 && c2 ? w : a`: the else branch is reached from either guard, so neither fact holds there. */
	@:pin('control')
	@:killer('M-PIER-TESTED-NAME')
	@:killer('M-BES-TESTED-EQ')
	public function testNameTheElseBranchReturnsIsNotJoined(): Void {
		assertEdits(
			["return if (a != null && q) a else if (a == null) 'x' else a;"],
			"if (a != null && q) return a;\n\t\tif (a == null) return 'x';\n\t\treturn a;"
		);
		assertEdits([], "if (a != null && q) return a;\n\t\treturn a == null ? 'x' : a;");
		assertEdits([], "if (q) return a;\n\t\treturn a == null ? 'x' : a;");
	}

	/** A member is one name bare and behind the self reference; the literal on the left and parentheses are the same test. */
	@:pin('control')
	@:killer('M-NS-OWN-NAME-SELF')
	public function testMemberTestedThroughTheSelfReferenceIsNotJoined(): Void {
		assertEdits([], "if (this.h != null && ok) return h;\n\t\treturn this.h != null && z ? h : '';");
		assertEdits([], "if (null != (h) && ok) return h;\n\t\treturn ok || (null != h) ? h : '';");
	}

	/** `this` of an abstract over a nullable type narrows like a parameter. */
	@:pin('control')
	@:killer('M-NS-OWN-NAME-SELF-ALONE')
	public function testSelfReferenceEachGuardProvesIsNotJoined(): Void {
		assertEdits([], "if (this != null && ok) return this;\n\t\treturn this != null && z ? this : '';");
	}

	/** A longer run merges its last three values, so the question is about their two conditions. */
	@:pin('control')
	@:killer('M-PIER-TESTED-NAME')
	public function testTestedNameAtTheEndOfALongerRunIsNotJoined(): Void {
		assertEdits([], "if (w) return 'w';\n\t\tif (a != null && ok) return a;\n\t\treturn a != null && z ? a : '';");
	}

	/** A guard in front of the merge stays a statement, and what it proves holds for the merged return too. */
	@:pin('control')
	@:killer('M-PIER-TESTED-FRONT-RUNGS')
	public function testNameAFrontGuardProvesStillJoins(): Void {
		assertEdits(["return ok || z ? a : '';"], "if (a == null) return 'w';\n\t\tif (ok) return a;\n\t\treturn z ? a : '';");
	}

	/**
	 * Nothing is lost where the tested name is another one or another object's member, where null is an operand of something
	 * else than a comparison, or where the repeated value is a literal.
	 */
	@:pin('control')
	@:killer('M-PIER-TESTED-ANY-NAME')
	@:killer('M-BES-TESTED-ANY-OPERAND')
	@:killer('M-NS-OWN-NAME-ANY-RECEIVER')
	public function testValueNoConditionTestsStillJoins(): Void {
		assertEdits(["return ok || z ? a : '';"], "if (ok) return a;\n\t\treturn z ? a : '';");
		assertEdits(["return b != null || z ? a : '';"], "if (b != null) return a;\n\t\treturn z ? a : '';");
		assertEdits(["return o.a != null || z ? a : '';"], "if (o.a != null) return a;\n\t\treturn z ? a : '';");
		assertEdits(["return g(a ?? null) || z ? a : '';"], "if (g(a ?? null)) return a;\n\t\treturn z ? a : '';");
		assertEdits(
			['return a != null && ok || a != null && z ? 1 : 0;'], 'if (a != null && ok) return 1;\n\t\treturn a != null && z ? 1 : 0;'
		);
		assertEdits(['return a != null && ok ? a : null;'], 'if (a == null) return null;\n\t\treturn ok ? a : null;');
	}

	private function assertEdits(expected: Array<String>, body: String): Void {
		final src: String = 'class C {\n\tfunction f() {\n\t\t$body\n\t}\n}';
		Assert.same(expected, CheckFixture.edits(new PreferIfExpressionReturn(), src).map(e -> e.text), body);
	}

}
