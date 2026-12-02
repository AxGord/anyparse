package unit.check.common.design;

import anyparse.check.Check.FixEdit;
import anyparse.check.LintConfig;
import anyparse.check.common.design.PreferReadOnlyArray;
import anyparse.query.CanonicalEdit;

/**
 * The `prefer-read-only-array` check under `closedWorld`: an array that flows into a slot the rule leaves `Array<T>`, or a
 * return type nobody visibly calls, is not flagged (the edit would not compile), and a fix names the type by its short
 * name with an import.
 */
class PreferReadOnlyArrayFlowTest extends Test {

	private static final CLOSED: String = '{"rules": {"prefer-read-only-array": {"closedWorld": true}}}';
	private static final HOLDER: String = 'package app;\n\nclass Holder {\n'
		+ '\tpublic static function fill(out:Array<Int>):Void {\n\t\tout.push(1);\n\t}\n\n'
		+ '\tpublic static function size(a:Array<Int>):Int {\n\t\treturn a.length;\n\t}\n\n'
		+ '\tpublic var items:Array<Int> = [];\n\n\tpublic function new() {}\n}\n\n';
	private static final MAIN: String = 'class Main {\n\t@:describe("x")\n\tpublic function produced():Array<String> {\n\t\treturn [];\n'
		+ '\t}\n\n\tstatic function main():Void {\n\t\tfinal a:Array<Int> = [];\n\t\tHolder.fill(a);\n'
		+ '\t\ttrace(a.length);\n\t\tfinal b:Array<Int> = [1, 2];\n\t\ttrace(Holder.size(b));\n'
		+ '\t\tfinal c:Array<Int> = [3];\n\t\tfinal h:Holder = new Holder();\n\t\th.items = c;\n\t\ttrace(h.items.length);\n\t}\n}\n';

	@:pin('control')
	@:killer('M-PROA-FLOW-BLOCKED')
	public function testTheFixtureFlagsOnlyWhatCompilesTogether(): Void {
		Assert.same(['a (parameter)', 'items (field)', 'b (local)', 'c (local)'], labels(HOLDER + MAIN));
	}

	@:pin('control')
	@:killer('M-PROA-FIELD-FLOW')
	public function testAValueAssignedToAFieldThatStaysAnArrayKeepsItsType(): Void {
		final mutated: String = HOLDER.replace('\tpublic function new() {}', '\tpublic function new() {\n\t\titems.push(0);\n\t}');
		Assert.same(['a (parameter)', 'b (local)'], labels(mutated + MAIN));
	}

	@:pin('guard')
	public function testAReturnTypeSomeCallerCallsIsFlagged(): Void {
		final called: String = MAIN.replace(
			'static function main():Void {', 'static function main():Void {\n\t\ttrace(new Main().produced());'
		);
		Assert.isTrue(labels(HOLDER + called).contains('produced (return type)'));
	}

	@:pin('control')
	@:killer('M-PROA-FLOW-FIXPOINT')
	public function testAValueFlowingIntoASlotThatLosesItsFindingLosesItsOwn(): Void {
		final source: String = 'package app;\n\nclass Main {\n\tstatic function main():Void {\n\t\tfinal b:Array<Int> = [1];\n'
			+ '\t\ttrace(Holder.size(b));\n\t}\n}\n\nclass Holder {\n\tpublic static function size(a:Array<Int>):Int {\n'
			+ '\t\treturn other(a);\n\t}\n\n\tpublic static function other(x:Array<Int>):Int {\n\t\tx.push(1);\n\t\treturn 0;\n\t}\n}\n';
		Assert.same([], labels(source));
	}

	@:pin('control')
	@:killer('M-PROA-CTOR-FLOW')
	public function testAConstructorArgumentFollowsTheConstructorParameter(): Void {
		final box: String = 'package app;\n\nclass Box {\n\tpublic function new(xs:Array<Int>) {\n\t\ttrace(xs.length);\n\t}\n}\n\n'
			+ 'class Main {\n\tstatic function main():Void {\n\t\tfinal b:Array<Int> = [1];\n\t\ttrace(new Box(b));\n\t}\n}\n';
		Assert.same(['xs (parameter)', 'b (local)'], labels(box));
		Assert.same([], labels(box.replace('trace(xs.length)', 'xs.push(1)')));
	}

	@:pin('control')
	@:killer('M-PROA-NO-IMPORT')
	public function testTheFixNamesTheTypeByItsShortNameAndImportsIt(): Void {
		final source: String = 'package app;\n\nfinal class Holder {\n\tvar xs:Array<Int> = [];\n}\n';
		Assert.equals(
			'package app;\n\nimport haxe.ds.ReadOnlyArray;\n\nfinal class Holder {\n\tvar xs:ReadOnlyArray<Int> = [];\n}\n', fixed(source)
		);
	}

	@:pin('guard')
	public function testAShadowedShortNameKeepsTheFullPath(): Void {
		final source: String = 'package app;\n\nclass ReadOnlyArray {}\n\nfinal class Holder {\n\tvar xs:Array<Int> = [];\n}\n';
		Assert.equals(source.replace('xs:Array<Int>', 'xs:haxe.ds.ReadOnlyArray<Int>'), fixed(source));
	}

	@:pin('control')
	@:killer('M-PROA-CALL-FLOW')
	public function testALocalPassedToAParameterTheCalleeMutatesKeepsItsType(): Void {
		Assert.isFalse(labels(HOLDER + MAIN).contains('a (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-RETURN-UNSEEN')
	public function testAPublicReturnTypeNoCallOfTheRunNamesIsNotFlagged(): Void {
		Assert.isFalse(labels(HOLDER + MAIN).contains('produced (return type)'));
	}

	private function labels(source: String): Array<String> {
		return violations(source).map(label);
	}

	private function violations(source: String): Array<Violation> {
		final config: LintConfig = LintConfig.parse(CLOSED);
		final check: PreferReadOnlyArray = new PreferReadOnlyArray();
		check.setConfigResolver(_ -> config);
		return CheckFixture.violationsIn(check, [{ file: 'src/app/Main.hx', source: source }], null, _ -> config);
	}

	private function fixed(source: String): String {
		final config: LintConfig = LintConfig.parse(CLOSED);
		final edits: Array<FixEdit> = CheckFixture.fixRun(
			new PreferReadOnlyArray(), [{ file: 'src/app/Main.hx', source: source }], null, null, _ -> config
		)
			.edits;
		return CanonicalEdit.applyEdits(source, edits);
	}

	/** `name (what)`, as the message of `v` quotes them. */
	private static function label(v: Violation): String {
		final name: String = v.message.split("'")[1];
		final what: String = v.message.split('(')[1].split(')')[0];
		return '$name ($what)';
	}

}
