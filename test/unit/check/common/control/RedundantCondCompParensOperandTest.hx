package unit.check.common.control;

import anyparse.check.common.control.RedundantCondCompParens;
import sys.io.File;
import unit.cli.CliFixture;

/**
 * `redundant-condcomp-parens` INSIDE a condition: a pair around a lone flag, or a negated one, that is an operand goes, and
 * a pair that groups stays, the outer one of a compound condition included. The whole-condition pair is
 * `RedundantCondCompParensCheckTest`'s.
 */
class RedundantCondCompParensOperandTest extends Test {

	@:pin('control')
	@:killer('M-CONDFLAG-OPERANDS-UNREAD')
	public function testLoneFlagOperandsLoseTheirParens(): Void {
		Assert.equals(2, found('((debugTimes) && (js))'));
		Assert.equals('(debugTimes && js)', fixed('((debugTimes) && (js))'));
	}

	@:pin('control')
	@:killer('M-CONDFLAG-OPERANDS-UNREAD')
	public function testElseifConditionIsReadToo(): Void {
		final source: String = 'class C {\n\t#if a\n\t#elseif ((b) || c)\n\t#end\n}';
		Assert.equals('class C {\n\t#if a\n\t#elseif (b || c)\n\t#end\n}', CheckFixture.fixedSource(new RedundantCondCompParens(), source));
	}

	@:pin('control')
	@:killer('M-CONDFLAG-NEGATED-KEPT')
	public function testANegatedFlagOperandLosesItsParens(): Void {
		Assert.equals('(!a || b)', fixed('((!a) || b)'));
		Assert.equals('(b && !a)', fixed('(b && (!a))'));
	}

	@:pin('control')
	@:killer('M-CONDFLAG-ANY-OPERAND')
	public function testAGroupingPairStays(): Void {
		Assert.equals(0, found('((a || b) && c)'));
		Assert.equals('((a || b) && c)', fixed('((a || b) && (c))'));
		Assert.equals('((a || b) && c)', fixed('(((a) || b) && c)'));
	}

	@:pin('control')
	@:killer('M-CONDFLAG-OPERANDS-UNREAD')
	public function testAFlagUnderANegationOrAComparisonLosesItsParens(): Void {
		Assert.equals('!a', fixed('!(a)'));
		Assert.equals('(haxe_ver >= "4.0")', fixed('((haxe_ver) >= "4.0")'));
	}

	/** `!a == b` and `!!a` read worse than the pair they would save. */
	@:pin('control')
	@:killer('M-CONDFLAG-NEGATED-ANYWHERE')
	public function testANegatedFlagUnderAComparisonOrANegationStays(): Void {
		Assert.equals(0, found('((!a) == b)'));
		Assert.equals(0, found('!(!a)'));
	}

	@:pin('control')
	@:killer('M-CONDCOMP-GAP-IGNORED')
	public function testAPairHoldingMoreThanItsFlagStays(): Void {
		Assert.equals(0, found('((/* why */ a) && b)'));
		Assert.equals(0, found('((a /* why */) && b)'));
		Assert.equals(0, found('((\n\ta\n) && b)'));
	}

	@:pin('control')
	@:killer('M-CONDFLAG-ANY-OPERAND')
	public function testADottedDefineOperandStays(): Void {
		Assert.equals(0, found('((target.unicode) && b)'));
	}

	@:pin('control')
	@:killer('M-CONDFLAG-OPERANDS-UNREAD')
	public function testOperandsGluedToTheirOperatorStaySeparate(): Void {
		Assert.equals('(a&&b)', fixed('((a)&&( b ))'));
	}

	/** `member-order` writes a member of two nested regions under `((A) && (B))`; the same run ends at `(A && B)`. */
	@:pin('control')
	@:killer('M-CONDFLAG-OPERANDS-UNREAD')
	public function testOneFixRunWithMemberOrderEndsWithoutTheParens(): Void {
		final root: String = CliFixture.writeTree('condcomp', [{
			name: 'C.hx',
			source: 'class C {\n\n\t#if A\n\tpublic function a():Void {}\n\n\t#if B\n\tpublic function b():Void {}\n\t#end\n\n'
			+ '\t#if (D || E)\n\tpublic function d():Void {}\n\t#end\n\t#end\n\n\tpublic var x:Int = 0;\n\n}\n'
		}]);
		CliFixture.always(CliFixture.removeDir.bind(root), () -> {
			final said: String = CliFixture.captureStderr(() -> CliFixture.runIn(root, [
				'lint',
				'C.hx',
				'--rule',
				'member-order',
				'--rule',
				'redundant-condcomp-parens',
				'--no-oracle',
				'--fix'
			]));
			final after: String = File.getContent('$root/C.hx');
			Assert.isTrue(after.indexOf('#if (A && B)\n\tpublic function b') != -1, '$said\n$after');
			Assert.isTrue(after.indexOf('#if (A && (D || E))\n\tpublic function d') != -1, '$said\n$after');
		});
	}

	/** A dot right after the flag would make it a dotted define, which swallows the code of the region. */
	@:pin('control')
	@:killer('M-CONDCOMP-WELD-UNREAD')
	public function testAPairGluedToADotLeavesASeparator(): Void {
		Assert.equals('var n = "abc" #if !a .length #end;', fixedText('var n = "abc" #if !(a).length #end;'));
		Assert.equals('var n = "abc" #if a .length #end;', fixedText('var n = "abc" #if (a).length #end;'));
	}

	private function found(condition: String): Int {
		return CheckFixture.violations(new RedundantCondCompParens(), region(condition)).length;
	}

	/** The condition the fix leaves of `condition`. */
	private function fixed(condition: String): String {
		final after: String = CheckFixture.fixedSource(new RedundantCondCompParens(), region(condition));
		final empty: String = region('');
		return after.substring(empty.indexOf('\n\t#end'), after.length - '\n\t#end\n}'.length);
	}

	private function region(condition: String): String {
		return 'class C {\n\t#if $condition\n\t#end\n}';
	}

	private function fixedText(source: String): String {
		return CheckFixture.fixedSource(new RedundantCondCompParens(), source);
	}

}
