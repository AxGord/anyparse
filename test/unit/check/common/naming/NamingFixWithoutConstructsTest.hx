package unit.check.common.naming;

import anyparse.check.common.naming.ShadowingLocal;
import anyparse.query.GrammarPlugin;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

using Lambda;

/**
 * The naming fixes that turn a redeclaration into an assignment or qualify a member a rename would capture ask the
 * grammar's `Constructs` for that text; a grammar that builds none gets no edit from them, never text the rule spelled itself.
 */
@:nullSafety(Strict)
class NamingFixWithoutConstructsTest extends Test {

	/** A same-block redeclaration becomes an assignment only where the grammar says what assigns a value. */
	@:pin('control')
	@:killer('M-SHADOWING-LOCAL-ASSIGNMENT-SPELLED')
	public function testARedeclarationBecomesNoAssignmentWhereTheGrammarAssignsNothing(): Void {
		final rule: ShadowingLocal = new ShadowingLocal();
		final source: String =
			'class C {\n\tfunction h():Void {\n\t\tvar dayPos:Int = 0;\n\t\tdayPos++;\n\t\tvar dayPos:Int = g();\n\t\tf(dayPos);\n\t}\n}';
		Assert.isTrue(CheckFixture.fixedSource(rule, source).indexOf('\t\tdayPos = g();') >= 0, 'the redeclaration assigns');
		Assert.equals(source, CheckFixture.fixedSource(rule, source, new RefusingConstructsPlugin(RefusingConstructs.withoutFragments)));
	}

	/** A local rename that would capture a member qualifies it through the grammar, and is refused where that qualifies nothing. */
	@:pin('control')
	@:killer('M-NAMING-QUALIFIER-SPELLED')
	public function testARenameCapturingAMemberIsRefusedWhereTheGrammarQualifiesNothing(): Void {
		final files: Array<{ file: String, source: String }> = [{
			file: 'pkg/C.hx',
			source: 'package pkg;\nclass C {\n\tpublic var width:Int = 0;\n\tpublic function f():Void {\n\t\tfinal wIDTH:Int = 1;\n'
				+ '\t\ttrace(width + wIDTH);\n\t}\n}'
		}];
		Assert.isTrue(CheckFixture.fixRun(new Naming(), files).edits.exists(e -> e.text == 'this.width'), 'the member is qualified');
		final refusing: GrammarPlugin = new RefusingConstructsPlugin(c -> new RefusingConstructs(c, [], ['width']));
		Assert.equals(0, CheckFixture.fixRun(new Naming(), files, null, refusing).edits.length);
	}

}
