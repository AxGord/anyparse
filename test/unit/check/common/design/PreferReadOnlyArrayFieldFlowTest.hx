package unit.check.common.design;

import anyparse.check.LintConfig;
import anyparse.check.common.design.PreferReadOnlyArray;

/**
 * The `prefer-read-only-array` flow tracking when the value handed on is a field path (`this.items`, `h.items`) and not a
 * plain name: the field follows the slot it flows into like a local does.
 */
class PreferReadOnlyArrayFieldFlowTest extends Test {

	private static final CLOSED: String = '{"rules": {"prefer-read-only-array": {"closedWorld": true}}}';

	private static final HOLDER: String = 'package app;\n\nclass Holder {\n'
		+ '\tpublic static function fill(out:Array<Int>):Void {\n\t\tout.push(1);\n\t}\n\n'
		+ '\tpublic static function size(a:Array<Int>):Int {\n\t\treturn a.length;\n\t}\n\n'
		+ '\tpublic var items:Array<Int> = [];\n\n\tpublic function new() {}\n\n'
		+ '\tpublic function run():Void {\n\t\tCALL;\n\t}\n}\n\n'
		+ 'class Main {\n\tstatic function main():Void {\n\t\tfinal h:Holder = new Holder();\n\t\tOUTER;\n\t}\n}\n';

	@:pin('control')
	@:killer('M-PROA-FIELD-ARG-FLOW')
	public function testAFieldPassedAsThisPathToAMutatedParameterKeepsItsType(): Void {
		Assert.isFalse(labels(source('Holder.fill(this.items)', 'h.run()')).contains('items (field)'));
	}

	@:pin('control')
	@:killer('M-PROA-FIELD-ARG-FLOW')
	public function testAFieldPassedThroughAnotherObjectToAMutatedParameterKeepsItsType(): Void {
		Assert.isFalse(labels(source('trace(0)', 'Holder.fill(h.items)')).contains('items (field)'));
	}

	@:pin('guard')
	public function testAFieldPassedAsThisPathToAReadOnlyParameterIsFlagged(): Void {
		Assert.isTrue(labels(source('trace(Holder.size(this.items))', 'h.run()')).contains('items (field)'));
	}

	@:pin('guard')
	public function testAFieldPassedThroughAnotherObjectToAReadOnlyParameterIsFlagged(): Void {
		Assert.isTrue(labels(source('trace(0)', 'trace(Holder.size(h.items))')).contains('items (field)'));
	}

	@:pin('control')
	@:killer('M-PROA-FIELD-VALUE-FLOW')
	public function testAFieldPathStoredInAFieldThatStaysAnArrayKeepsItsType(): Void {
		final source: String = 'package app;\n\nclass Holder {\n\tpublic var src:Array<Int> = [];\n\tpublic var items:Array<Int> = [];\n\n'
			+ '\tpublic function new() {\n\t\titems = this.src;\n\t\titems.push(0);\n\t}\n}\n';
		Assert.isFalse(labels(source).contains('src (field)'));
	}

	private function labels(source: String): Array<String> {
		final config: LintConfig = LintConfig.parse(CLOSED);
		final check: PreferReadOnlyArray = new PreferReadOnlyArray();
		check.setConfigResolver(_ -> config);
		return CheckFixture.violationsIn(check, [{ file: 'src/app/Main.hx', source: source }], null, _ -> config)
			.map(v -> '${v.message.split("'")[1]} (${v.message.split('(')[1].split(')')[0]})');
	}

	private static function source(call: String, outer: String): String {
		return HOLDER.replace('CALL', call).replace('OUTER', outer);
	}

}
