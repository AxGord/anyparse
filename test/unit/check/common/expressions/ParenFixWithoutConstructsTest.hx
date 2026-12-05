package unit.check.common.expressions;

import anyparse.check.Check;
import anyparse.check.common.expressions.CPrecedenceTrap;
import anyparse.check.common.expressions.RedundantParens;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

/**
 * The fixes that put a fragment in parentheses ask the grammar's `Constructs` for the parenthesized fragment; a grammar
 * that builds none gets no edit from them instead of parentheses the rule spelled itself.
 */
@:nullSafety(Strict) class ParenFixWithoutConstructsTest extends Test {

	private static final CASES: Array<{ name: String, rule: Check, source: String }> = [
		{
			name: 'c-precedence-trap',
			rule: new CPrecedenceTrap(),
			source: 'class C {\n\tfunction f(a:Int, b:Int):Void {\n\t\tvar x = a & b != 0;\n\t}\n}'
		},
		{
			name: 'redundant-parens',
			rule: new RedundantParens(),
			source: 'class C {\n\tfunction f(a:Int, b:Int, c:Int):Void {\n\t\tvar x = ((a + b)) * c;\n\t}\n}'
		}
	];

	/** Under the real grammar each fix writes an edit; under a grammar that holds no fragment in parentheses, none. */
	@:pin('control')
	@:killer('M-CPT-WRAP-UNBUILT')
	@:killer('M-RP-WRAP-UNBUILT')
	public function testAParenthesizingFixWritesNothingWhereTheGrammarHoldsNoFragment(): Void {
		for (entry in CASES) {
			final found: Array<Violation> = CheckFixture.violations(entry.rule, entry.source);
			final id: String = entry.name;
			Assert.equals(1, found.length, '$id flags its fixture');
			Assert.isTrue(CheckFixture.fixOf(entry.rule, entry.source, found).length > 0, '$id fixes its fixture');
			final refusing: RefusingConstructsPlugin = new RefusingConstructsPlugin(RefusingConstructs.withoutFragments);
			Assert.equals(0, CheckFixture.fixOf(entry.rule, entry.source, found, refusing).length, id);
		}
	}

}
