package unit.check.common.types;

import anyparse.check.Check;
import anyparse.check.common.types.ExplicitLocalType;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

/**
 * The fix annotating a local asks the grammar's `Constructs` for the declared type; a grammar that declares none gets no
 * edit, and the finding says why, instead of an annotation the rule spelled itself.
 */
@:nullSafety(Strict) class LocalTypeFixWithoutConstructsTest extends Test {

	/** Under the real grammar the local gets its type; under a grammar that declares no variable type, no edit and a reason. */
	@:pin('control')
	@:killer('M-ELT-ANNOTATION-UNBUILT')
	public function testALocalGetsNoAnnotationWhereTheGrammarDeclaresNoType(): Void {
		final rule: ExplicitLocalType = new ExplicitLocalType();
		final source: String = 'class C {\n\tfunction f():Void {\n\t\tvar x = 1;\n\t}\n}';
		final found: Array<Violation> = CheckFixture.violations(rule, source);
		Assert.equals(1, found.length);
		Assert.equals(1, CheckFixture.fixOf(rule, source, found).length);
		final refusing: RefusingConstructsPlugin = new RefusingConstructsPlugin(RefusingConstructs.withoutFragments);
		Assert.equals(0, CheckFixture.fixOf(rule, source, found, refusing).length);
		Assert.notNull(found[0].declineReason, 'the finding says why it got no edit');
	}

}
