package unit.check.common.nullsafety;

import anyparse.check.Check;
import anyparse.check.common.nullsafety.DeadSafeNav;
import anyparse.check.common.nullsafety.UnnecessarySafeNav;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

/**
 * The fixes that drop the guard of a null-safe access ask the grammar's `Constructs` for the plain access; a grammar that
 * writes none gets no edit from them instead of an operator the rule spelled itself.
 */
@:nullSafety(Strict) class SafeNavFixWithoutConstructsTest extends Test {

	private static final CASES: Array<{ name: String, rule: Check, source: String }> = [
		{
			name: 'dead-safe-nav',
			rule: new DeadSafeNav(),
			source: 'class C { function f(?x:String) { if (x != null) { var n = x?.length; } } }'
		},
		{ name: 'unnecessary-safe-nav', rule: new UnnecessarySafeNav(), source: 'class C { function f(i:Int) { var s = i?.foo; } }' }
	];

	/** Under the real grammar each fix writes the plain operator over the guarded one; under a grammar with no plain access, nothing. */
	@:pin('control')
	@:killer('M-USN-PLAIN-SPELLED')
	@:killer('M-DSN-PLAIN-SPELLED')
	public function testASafeNavFixWritesNothingWhereTheGrammarWritesNoPlainAccess(): Void {
		for (entry in CASES) {
			final found: Array<Violation> = CheckFixture.violations(entry.rule, entry.source);
			final id: String = entry.name;
			Assert.equals(1, found.length, '$id flags its fixture');
			final edits: Array<FixEdit> = CheckFixture.fixOf(entry.rule, entry.source, found);
			Assert.equals(1, edits.length, '$id fixes its fixture');
			Assert.equals('?.', entry.source.substring(edits[0].span.from, edits[0].span.to), '$id replaces the guarded operator');
			final refusing: RefusingConstructsPlugin = new RefusingConstructsPlugin(RefusingConstructs.withoutFragments);
			Assert.equals(0, CheckFixture.fixOf(entry.rule, entry.source, found, refusing).length, id);
		}
	}

}
