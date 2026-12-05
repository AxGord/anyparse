package unit.check.common.types;

import anyparse.check.Check;
import anyparse.check.common.types.ExplicitType;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

/**
 * The fix annotating a member, a parameter or a function's result asks the grammar's `Constructs` for the declared type; a
 * grammar that declares none gets no edit, and the finding says why, instead of an annotation the rule spelled itself.
 */
@:nullSafety(Strict) class TypeFixWithoutConstructsTest extends Test {

	/** A function returning nothing gets its result type only where the grammar declares one. */
	@:pin('control')
	@:killer('M-ET-ASCRIBED-RESULT-UNBUILT')
	public function testAResultGetsNoAnnotationWhereTheGrammarDeclaresNone(): Void {
		assertUnwritten('class C {\n\tfunction f() {}\n}', ':Void');
	}

	/** A field with a literal initializer gets its type only where the grammar declares one. */
	@:pin('control')
	@:killer('M-ET-ASCRIBED-VARIABLE-UNBUILT')
	public function testAFieldGetsNoAnnotationWhereTheGrammarDeclaresNone(): Void {
		assertUnwritten('class C {\n\tvar x = 1;\n}', ':Int');
	}

	/** A parameter with a literal default gets its type only where the grammar declares one. */
	@:pin('control')
	@:killer('M-ET-ASCRIBED-PARAMETER-UNBUILT')
	public function testAParameterGetsNoAnnotationWhereTheGrammarDeclaresNone(): Void {
		assertUnwritten('class C {\n\tfunction f(a = 1):Void {}\n}', ':Int');
	}

	/** The finding a grammar left unannotated says the grammar wrote nothing, not that no rule names its type. */
	@:pin('control')
	@:killer('M-ET-UNWRITTEN-REASON')
	public function testAnUnwrittenAnnotationSaysTheGrammarWroteNone(): Void {
		final rule: ExplicitType = new ExplicitType();
		final source: String = 'class C {\n\tvar x = 1;\n}';
		final found: Array<Violation> = CheckFixture.violations(rule, source);
		CheckFixture.fixOf(rule, source, found, new RefusingConstructsPlugin(RefusingConstructs.withoutFragments));
		Assert.equals(1, found.length);
		Assert.stringContains('grammar', found[0].declineReason ?? '');
	}

	/** A result the grammar left unannotated says the grammar wrote nothing, not that no rule names its type. */
	@:pin('control')
	@:killer('M-ET-VOID-UNWRITTEN-REASON')
	public function testAnUnwrittenResultSaysTheGrammarWroteNone(): Void {
		final rule: ExplicitType = new ExplicitType();
		final source: String = 'class C {\n\tfunction f() {}\n}';
		final found: Array<Violation> = CheckFixture.violations(rule, source);
		CheckFixture.fixOf(rule, source, found, new RefusingConstructsPlugin(RefusingConstructs.withoutFragments));
		Assert.equals(1, found.length);
		Assert.stringContains('grammar', found[0].declineReason ?? '');
	}

	private static function assertUnwritten(source: String, annotation: String): Void {
		final rule: ExplicitType = new ExplicitType();
		final found: Array<Violation> = CheckFixture.violations(rule, source);
		Assert.equals(1, found.length);
		Assert.same([annotation], CheckFixture.fixOf(rule, source, found).map(edit -> edit.text));
		final refusing: RefusingConstructsPlugin = new RefusingConstructsPlugin(RefusingConstructs.withoutFragments);
		Assert.equals(0, CheckFixture.fixOf(rule, source, found, refusing).length);
		Assert.stringContains('grammar', found[0].declineReason ?? '', 'the finding says the grammar wrote no annotation');
	}

}
