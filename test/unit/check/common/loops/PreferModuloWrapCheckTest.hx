package unit.check.common.loops;

import anyparse.check.Check;
import anyparse.check.Severity;
import anyparse.check.common.loops.PreferModuloWrap;
import anyparse.check.common.loops.RedundantIfBeforeWhile;
import anyparse.query.CanonicalEdit;

/**
 * The `prefer-modulo-wrap` check: two adjacent loops wrapping a local into `[0, N)` one step at a time are
 * `v %= N; if (v < 0) v += N;`. The fix applies to a local declared `Int`, and to a Float wrapped upper loop first by a
 * whole-number literal `N`, which also gets the `else if (v == 0) v = 0;` that keeps a negative multiple of `N` on `+0`;
 * any other Float, or a type nothing declares, is reported only.

 */
class PreferModuloWrapCheckTest extends Test {

	private static final UPPER: String = 'while (v >= 360) v -= 360;';
	private static final LOWER: String = 'while (v < 0) v += 360;';
	private static final WRAPPED: String = 'v %= 360;\n\t\tif (v < 0) v += 360;';

	public function testUpperThenLowerIsFlaggedAndFixed(): Void {
		final src: String = wrap('$UPPER\n\t\t$LOWER');
		final vs: Array<Violation> = violations(src);
		Assert.equals(1, vs.length);
		Assert.equals('prefer-modulo-wrap', vs[0].rule);
		Assert.equals(Severity.Warning, vs[0].severity);
		Assert.isTrue(fixed(src).indexOf(WRAPPED) >= 0);
	}

	@:pin('control')
	@:killer('M-PMW-FIX-TEXT')
	public function testFixSpellsTheModuloWrap(): Void {
		final text: String = fixed(wrap('$UPPER\n\t\t$LOWER'));
		Assert.isTrue(text.indexOf(WRAPPED) >= 0);
		Assert.isTrue(text.indexOf('while') == -1);
	}

	@:pin('control')
	@:killer('M-PMW-FIX-TEXT')
	public function testLowerThenUpperIsFixedInTheSameShape(): Void {
		Assert.isTrue(fixed(wrap('$LOWER\n\t\t$UPPER')).indexOf(WRAPPED) >= 0);
	}

	public function testBracedBodiesAreTheSameLoops(): Void {
		final text: String = fixed(wrap('while (v >= 360) { v -= 360; }\n\t\twhile (v < 0) { v += 360; }'));
		Assert.isTrue(text.indexOf(WRAPPED) >= 0);
	}

	public function testNamedBoundIsKept(): Void {
		final text: String = fixed(wrap('while (v >= DEG) v -= DEG;\n\t\twhile (v < 0) v += DEG;'));
		Assert.isTrue(text.indexOf('v %= DEG;\n\t\tif (v < 0) v += DEG;') >= 0);
	}

	public function testParameterBoundIsKept(): Void {
		final src: String = wrap('while (v >= n) v -= n;\n\t\twhile (v < 0) v += n;');
		Assert.equals(1, violations(src).length);
		Assert.isTrue(fixed(src).indexOf('v %= n;') >= 0);
	}

	@:pin('control')
	@:killer('M-PMW-STABLE-NAME')
	public function testBoundANestedFunctionWritesIsNotFlagged(): Void {
		final src: String = wrap('final bump = () -> n++;\n\t\twhile (v >= n) v -= n;\n\t\twhile (v < 0) v += n;\n\t\tbump();');
		Assert.equals(0, violations(src).length);
	}

	@:pin('control')
	@:killer('M-PMW-STEP-EQUAL')
	public function testDifferentStepIsNotFlagged(): Void {
		Assert.equals(0, violations(wrap('$UPPER\n\t\twhile (v < 0) v += 180;')).length);
	}

	@:pin('control')
	@:killer('M-PMW-ZERO-LOWER')
	public function testLowerBoundOtherThanZeroIsNotFlagged(): Void {
		Assert.equals(0, violations(wrap('$UPPER\n\t\twhile (v < 1) v += 360;')).length);
	}

	@:pin('control')
	@:killer('M-NUMLIT-HEX')
	public function testHexadecimalLowerBoundIsNotZero(): Void {
		Assert.equals(0, violations(wrap('$UPPER\n\t\twhile (v < 0x10) v += 360;')).length);
	}

	@:pin('control')
	@:killer('M-PMW-POSITIVE')
	public function testZeroStepIsNotFlagged(): Void {
		Assert.equals(0, violations(wrap('while (v >= 0) v -= 0;\n\t\twhile (v < 0) v += 0;')).length);
	}

	@:pin('control')
	@:killer('M-PMW-OPPOSITE')
	public function testTwoUpperLoopsAreNotAWrap(): Void {
		Assert.equals(0, violations(wrap('$UPPER\n\t\t$UPPER')).length);
	}

	@:pin('control')
	@:killer('M-PMW-LOCAL')
	public function testFieldIsNotFlagged(): Void {
		final src: String = 'class C {\n\tvar angle:Int = 0;\n\tfunction f():Void {\n\t\twhile (angle >= 360) angle -= 360;\n'
			+ '\t\twhile (angle < 0) angle += 360;\n\t}\n}';
		Assert.equals(0, violations(src).length);
	}

	@:pin('guard')
	public function testStatementBetweenTheLoopsIsNotFlagged(): Void {
		Assert.equals(0, violations(wrap('$UPPER\n\t\ttrace(v);\n\t\t$LOWER')).length);
	}

	@:pin('control')
	@:killer('M-PMW-FLOAT-ZERO')
	public function testFloatWholeBoundIsFoldedWithTheZeroReset(): Void {
		final text: String = ~/\s+/g.replace(fixed(floatWrap('$UPPER\n\t\t$LOWER')), ' ');
		Assert.isTrue(text.indexOf('v %= 360; if (v < 0) v += 360; else if (v == 0) v = 0;') >= 0);
		Assert.isTrue(text.indexOf('while') == -1);
	}

	@:pin('control')
	@:killer('M-PMW-FLOAT-UPPER-FIRST')
	public function testFloatWithTheLowerLoopFirstIsReportedButNotFixed(): Void {
		assertReportOnly(floatWrap('$LOWER\n\t\t$UPPER'), 'not declared Int');
	}

	@:pin('control')
	@:killer('M-PMW-FLOAT-WHOLE')
	public function testFloatWithAFractionalOrNamedBoundIsReportedButNotFixed(): Void {
		assertReportOnly(floatWrap('while (v >= 0.5) v -= 0.5;\n\t\twhile (v < 0) v += 0.5;'), 'not declared Int');
		assertReportOnly(floatWrap('while (v >= n) v -= n;\n\t\twhile (v < 0) v += n;'), 'not declared Int');
	}

	/** The loops and the fold the fix writes, run on the target: one value and one sign of zero for every input but a `-0` one. */
	public function testFloatFoldEndsWhereTheLoopsEnd(): Void {
		final inputs: Array<Float> = [143.999, 144, -144, -0.5, 0, 287.5, -143.999, -0.0001, 1e-9, 0.1, -288];
		for (i in -3000...3001) inputs.push(i);
		for (i in -300...301) inputs.push(i / 7);
		for (v in inputs) {
			final expected: Float = loops(v);
			final actual: Float = fold(v);
			Assert.isTrue(expected == actual, 'value of $v');
			Assert.isTrue(1 / expected == 1 / actual, 'sign of zero of $v');
		}
	}

	@:pin('control')
	@:killer('M-PMW-FLOAT-FIX')
	public function testUndeclaredTypeIsReportedButNotFixed(): Void {
		assertReportOnly('class C {\n\tfunction f(x:Int):Void {\n\t\tvar v = x;\n\t\t$UPPER\n\t\t$LOWER\n\t}\n}', 'not declared Int');
	}

	@:pin('control')
	@:killer('M-PMW-COMMENT')
	public function testCommentBetweenTheLoopsKeepsTheFindingReportOnly(): Void {
		assertReportOnly(wrap('$UPPER // keep\n\t\t$LOWER'), 'comment');
	}

	public function testIfLeftBehindTheUpperLoopIsFixedToo(): Void {
		final text: String = fixed(wrap('if (v >= 360) $UPPER\n\t\t$LOWER'));
		Assert.isTrue(text.indexOf(WRAPPED) >= 0);
		Assert.isTrue(text.indexOf('if (v >= 360)') == -1);
	}

	@:pin('control')
	@:killer('M-PMW-IF-SAME')
	public function testIfWithAnotherConditionIsNotTheLoop(): Void {
		Assert.equals(0, violations(wrap('if (v >= 100) $UPPER\n\t\t$LOWER')).length);
	}

	@:pin('control')
	@:killer('M-PMW-FIX-TEXT')
	public function testComposesWithRedundantIfBeforeWhileInEitherOrder(): Void {
		final src: String = wrap('if (v >= 360) $UPPER\n\t\t$LOWER');
		final ifFirst: String = applied(applied(src, new RedundantIfBeforeWhile()), new PreferModuloWrap());
		final wrapFirst: String = applied(applied(src, new PreferModuloWrap()), new RedundantIfBeforeWhile());
		Assert.isTrue(ifFirst.indexOf(WRAPPED) >= 0);
		Assert.equals(ifFirst, wrapFirst);
	}

	private function floatWrap(body: String): String {
		return 'class C {\n\tfunction f(v:Float, n:Float):Void {\n\t\t$body\n\t}\n}';
	}

	private function assertReportOnly(src: String, note: String): Void {
		final check: PreferModuloWrap = new PreferModuloWrap();
		final vs: Array<Violation> = CheckFixture.violations(check, src);
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.indexOf(note) >= 0);
		Assert.equals(0, CheckFixture.fixOf(check, src, vs).length);
	}

	private function loops(start: Float): Float {
		var v: Float = start;
		while (v >= 144) v -= 144;
		while (v < 0) v += 144; // noqa: prefer-modulo-wrap
		return v;
	}

	private function fold(start: Float): Float {
		var v: Float = start;
		v %= 144;
		if (v < 0)
			v += 144
		else if (v == 0)
			v = 0;
		return v;
	}

	private function wrap(body: String): String {
		return 'class C {\n\tstatic final DEG:Int = 360;\n\tfunction f(v:Int, n:Int):Void {\n\t\t$body\n\t}\n}';
	}

	private function violations(source: String): Array<Violation> {
		return CheckFixture.violations(new PreferModuloWrap(), source);
	}

	private function fixed(src: String): String {
		return applied(src, new PreferModuloWrap());
	}

	/** The source after `check`'s fix, canonicalized; `ERR: …` when the edit does not round-trip. */
	private function applied(src: String, check: Check): String {
		final vs: Array<Violation> = CheckFixture.violations(check, src);
		return switch CanonicalEdit.canonicalize(src, CheckFixture.fixOf(check, src, vs), true, new HaxeQueryPlugin()) {
			case Ok(text): text;
			case Err(message): 'ERR: $message';
		};
	}

}
