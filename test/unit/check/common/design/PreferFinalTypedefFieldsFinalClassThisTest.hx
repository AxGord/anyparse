package unit.check.common.design;

import anyparse.check.LintConfig;
import anyparse.check.SourceEntry;
import anyparse.check.common.design.PreferFinalTypedefFields;

/**
 * `prefer-final-typedef-fields`: a `this.<f> = …` write is the enclosing class's own field whatever the class's
 * modifiers or metadata, so it never keeps a typedef field a `var`.
 */
class PreferFinalTypedefFieldsFinalClassThisTest extends Test {

	private static final PER_FIELD: String = '{"rules": {"prefer-final-typedef-fields": {"mode": "perField"}}}';
	private static final S: String = 'package pkg;\n\ntypedef S = { a:Int, b:Int }\n';

	@:pin('control')
	@:killer('M-PFTF-THIS-IN-FINAL-CLASS')
	public function testAThisWriteKeepsNoTypedefFieldInAnyClassForm(): Void {
		for (head in ['class', 'final class', '@:nullSafety(Strict) final class'])
			Assert.same(["typedef 'S': fields a, b never written — declare them final"], reported(head), head);
	}

	private function reported(head: String): Array<String> {
		final config: LintConfig = LintConfig.parse(PER_FIELD);
		final check: PreferFinalTypedefFields = new PreferFinalTypedefFields();
		check.setConfigResolver(_ -> config);
		final owner: SourceEntry = {
			file: 'src/pkg/C.hx',
			source: 'package pkg;\n\n$head C {\n\tpublic var a(default, null):Int = 1;\n\n\tpublic function new() {}\n\n'
				+ '\tpublic inline function set(a:Int):Void {\n\t\tthis.a = a;\n\t}\n\n'
				+ '\tpublic static function read(s:S):Int {\n\t\treturn s.a + s.b;\n\t}\n}\n'
		};
		return CheckFixture.violationsIn(check, [{ file: 'src/pkg/S.hx', source: S }, owner], null, _ -> config).map(v -> v.message);
	}

}
