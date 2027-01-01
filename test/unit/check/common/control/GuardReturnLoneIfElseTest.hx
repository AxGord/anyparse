package unit.check.common.control;

import anyparse.check.Check;
import anyparse.check.common.control.GuardReturn;
import anyparse.query.CanonicalEdit;

/**
 * `guard-return` at a Void tail whose braced branch holds ONE statement: an `if` with an `else` inverts into an
 * early-return guard like a longer run, and every other lone statement keeps its positive branch.
 */
@:nullSafety(Strict) final class GuardReturnLoneIfElseTest extends Test {

	/** Lone statements that are another rule's shape, or gain nothing from a guard. */
	private static final KEPT: Array<{ name: String, statement: String }> = [
		{ name: 'a call', statement: 'add();' },
		{ name: 'an assignment', statement: 'a = 1;' },
		{ name: 'a for loop', statement: 'for (i in 0...a) add();' },
		{ name: 'a while loop', statement: 'while (a < 3) add();' },
		{ name: 'a switch', statement: 'switch a { case 1: add(); case _: rm(); }' },
		{ name: 'a try', statement: 'try add() catch (e:haxe.Exception) rm();' }
	];

	/** The whole body is the `if`, and its branch picks one of two loops. */
	@:pin('control')
	@:killer('M-GUARD-RETURN-LONE-IF-ELSE-KEPT')
	public function testALoneIfElseInverts(): Void {
		assertInverts('parent != null', 'parent == null', 'if (a < 3) while (a < 3) add(); else while (a > 3) rm();');
	}

	/** A chain is one statement too, with or without a closing `else`. */
	@:pin('control')
	@:killer('M-GUARD-RETURN-LONE-IF-ELSE-KEPT')
	public function testALoneElseIfChainInverts(): Void {
		assertInverts('parent != null', 'parent == null', 'if (a == 1) add(); else if (a == 2) rm(); else clear();');
		assertInverts('parent != null', 'parent == null', 'if (a == 1) add(); else if (a == 2) rm();');
	}

	/** A conjunction of negations reads as a plain disjunction once inverted. */
	@:pin('control')
	@:killer('M-GUARD-RETURN-LONE-IF-ELSE-KEPT')
	public function testAConjunctionOfNegationsInvertsToADisjunction(): Void {
		assertInverts('!p && !q', 'p || q', 'if (a == 1) add(); else rm();');
	}

	@:pin('control')
	@:killer('M-GUARD-RETURN-LONE-ANY-STATEMENT')
	public function testAnyOtherLoneStatementKeepsItsBranch(): Void {
		for (entry in KEPT) assertSilent(voidBody('if (parent != null) { ${entry.statement} }'), entry.name);
	}

	/** `collapsible-if` joins the two conditions instead. */
	@:pin('control')
	@:killer('M-GUARD-RETURN-LONE-ELSELESS-IF')
	public function testALoneIfWithoutElseKeepsItsBranch(): Void {
		assertSilent(voidBody('if (parent != null) { if (a == 1) add(); }'), 'an else-less if');
	}

	/** Before a trailing `return` the lone `if` / `else` may fall through to it, so that arm stays silent. */
	@:pin('control')
	@:killer('M-GUARD-RETURN-TERMINAL-UNASKED')
	public function testTheExplicitReturnArmKeepsALoneIfElse(): Void {
		assertSilent(method('Int', 'if (parent != null) { if (a == 1) add(); else return 2; } return 3;'), 'an explicit return');
	}

	@:pin('control')
	@:killer('M-GUARD-RETURN-VOID-UNPROVED')
	public function testAFunctionOfAValueKeepsALoneIfElse(): Void {
		assertSilent(method('Int', 'throw a; if (parent != null) { if (a == 1) add(); else rm(); }'), 'a value function');
	}

	@:pin('control')
	@:killer('M-GUARD-RETURN-COMMENT-UNASKED')
	public function testACommentOnTheClosingBraceKeepsALoneIfElse(): Void {
		assertSilent(voidBody('if (parent != null) { if (a == 1) add(); else rm(); } // note\n'), 'a trailing comment');
	}

	@:pin('control')
	@:killer('M-GUARD-RETURN-REGION-UNASKED')
	public function testAConditionalRegionInsideKeepsALoneIfElse(): Void {
		assertSilent(
			voidBody('if (parent != null) { if (a == 1) { add();\n#if debug\nlog();\n#end\n} else rm(); }'), 'a conditional region'
		);
	}

	/** An ordered comparison of floats has no clean complement, so the positive branch reads better. */
	@:pin('control')
	@:killer('M-GUARD-UNCLEAN-INVERSION-REPORTED')
	public function testAnUncleanNegationKeepsALoneIfElse(): Void {
		assertSilent(voidBody('if (ratio < 0.5) { if (a == 1) add(); else rm(); }'), 'a float comparison');
	}

	@:pin('control')
	@:killer('M-GUARD-MIN-THEN-IGNORED')
	public function testAnEmptyBranchIsLeftAlone(): Void {
		assertSilent(voidBody('if (parent != null) {}'), 'an empty branch');
	}

	/** `if (cond) { run }` is reported once and becomes `if (negated) return; run`, which is then left alone. */
	private static function assertInverts(cond: String, negated: String, run: String): Void {
		final source: String = voidBody('if ($cond) { $run }');
		final check: Check = new GuardReturn();
		Assert.equals(1, CheckFixture.violations(check, source).length, run);
		final fixed: String = CheckFixture.fixedSource(check, source);
		Assert.equals(canon(voidBody('if ($negated) return; $run')), canon(fixed), run);
		assertSilent(fixed, 'the inverted form of $run');
	}

	private static function assertSilent(source: String, what: String): Void {
		Assert.equals(0, CheckFixture.violations(new GuardReturn(), source).length, what);
	}

	private static function voidBody(body: String): String {
		return method('Void', body);
	}

	private static function method(result: String, body: String): String {
		return 'class C { function f(parent:Node, a:Int, p:Bool, q:Bool, ratio:Float):$result { $body } }';
	}

	private static function canon(source: String): String {
		return switch CanonicalEdit.canonicalize(source, [], true, new HaxeQueryPlugin()) {
			case Ok(text): text;
			case Err(message): throw message;
		};
	}

}
