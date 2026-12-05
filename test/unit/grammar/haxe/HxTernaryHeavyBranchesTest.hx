package unit.grammar.haxe;

import utest.Assert;
import utest.Test;

/**
 * Under `wrapping.ternarySimpleBranchesMaxWeight` a branch's layout weight counts what it holds: an index holding an
 * expression adds that expression, a non-empty object or array literal sums its values, an operator chain sums its
 * operands. Heavy branches keep the `?` / `:` ladder at a cap of 5; plain ones still join `? a : b`.
 */
@:nullSafety(Strict) final class HxTernaryHeavyBranchesTest extends Test {

	/** Both ternary keys at `oneLine` and a branch weight cap of 5. */
	private static final CAP_5: String = '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {'
		+ '"ternarySimpleBranches": "oneLine", "ternarySimpleHead": "oneLine", "ternarySimpleBranchesMaxWeight": 5, "maxLineLength": 140}}';

	/** A head long enough that `head ? a : b` never fits one line. */
	private static final LONG_HEAD: String = 'return longCondition && somethingElseLongEnoughToBreak && yetAnotherConditionToBreakTheLine '
		+ '&& oneMoreConditionHere && moreAndMore';

	public function new(): Void {
		super();
	}

	/** An index holding an expression adds its weight, and an access chain sums its indices. */
	@:pin('control')
	@:killer('M-WEIGHT-SUM-IGNORED', 'M-WEIGHT-ADDITIVE-ROOT-IGNORED')
	public function testAnExpressionIndexKeepsTheLadder(): Void {
		assertLadder(
			'return longCondition && somethingElseLongEnoughToBreak', '_rows[index.row - 1].innerPoints[index.col - 1]',
			'_columns[index.col - 1].innerPoints[index.row - 1]'
		);
	}

	/** A plain index weighs what a field does. */
	@:pin('control')
	@:killer('M-WEIGHT-SUM-FLOOR-IGNORED')
	public function testAPlainIndexJoins(): Void {
		assertJoins(LONG_HEAD, '_rows[i].innerPoints[j]', '_columns[j].innerPoints[i]');
	}

	/** A plain branch over a call of three plain arguments sums to 4. */
	@:pin('guard')
	public function testAPlainBranchOverACallJoins(): Void {
		assertJoins(LONG_HEAD, 'null', 'HaxeNodes.asProperty(node, prefixes, x)');
		assertJoins(LONG_HEAD, 'null', 'call(x)');
	}

	/** A non-empty literal weighs at least the sum of its values. */
	@:pin('control')
	@:killer('M-WEIGHT-SUM-IGNORED', 'M-WEIGHT-ADDITIVE-ROOT-IGNORED')
	public function testHeavyLiteralsKeepTheLadder(): Void {
		assertLadder(
			'final picture:PdfPicture = preview != null', '{bitmap: preview, opaque: true}',
			"{bitmap: Assets.getBitmapData('assets/img/icons/stop-icon.png'), opaque: false}"
		);
	}

	/** An empty literal stays light. */
	@:pin('guard')
	public function testAnEmptyLiteralJoins(): Void {
		assertJoins(LONG_HEAD, '{}', 'null');
	}

	/** An operator chain sums its operands. */
	@:pin('control')
	@:killer('M-WEIGHT-SUM-IGNORED', 'M-WEIGHT-ADDITIVE-ROOT-IGNORED')
	public function testLongOperatorChainsKeepTheLadder(): Void {
		assertLadder(
			'final width:Float = nextSiblingOfTheChild != null', 'next.x - child.x - LABEL_SEPARATION + Label.GUTTER * 2',
			'rightEdge - child.x + Label.GUTTER'
		);
	}

	/** One operator over plain operands stays light. */
	@:pin('guard')
	public function testOneOperatorJoins(): Void {
		assertJoins(LONG_HEAD, 'keys - 1', '0');
		assertJoins(LONG_HEAD, 'a + b', 'c');
	}

	/**
	 * A lambda is an operator too (`->`), so a call holding `x -> x + 1` weighs past a plain call and keeps the ladder even
	 * over a plain branch.
	 */
	@:pin('control')
	@:killer('M-WEIGHT-SUM-IGNORED')
	public function testACallHoldingALambdaKeepsTheLadder(): Void {
		assertLadder(LONG_HEAD, 'null', 'items.map(x -> x + 1)');
	}

	/**
	 * A type in a branch weighs nothing of its own: the sum over a type's parameters belongs to the anonymous-type field
	 * weight, not to the expression weight, so an `is` or a `cast` naming a nested generic type still joins.
	 */
	@:pin('control')
	@:killer('M-WEIGHT-EXPR-SUMS-TYPES')
	public function testATypeInABranchAddsNothing(): Void {
		assertJoins(LONG_HEAD, 'x is Foo<Bar<Baz>>', 'y');
		assertJoins(LONG_HEAD, 'a + b', 'cast(v, Map<String, Array<Int>>)');
	}

	private static function assertJoins(head: String, then: String, otherwise: String): Void {
		Assert.equals(body('$head\n\t\t\t? $then : $otherwise;'), HxWriteFixture.triviaWrite(body('$head ? $then : $otherwise;'), CAP_5));
	}

	private static function assertLadder(head: String, then: String, otherwise: String): Void {
		Assert.equals(
			body('$head\n\t\t\t? $then\n\t\t\t: $otherwise;'), HxWriteFixture.triviaWrite(body('$head ? $then : $otherwise;'), CAP_5)
		);
	}

	/** A class whose one function holds `stmt`. */
	private static function body(stmt: String): String {
		return 'class T {\n\tfunction f() {\n\t\t$stmt\n\t}\n}';
	}

}
