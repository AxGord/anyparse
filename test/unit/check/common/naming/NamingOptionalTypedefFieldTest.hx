package unit.check.common.naming;

using StringTools;

/**
 * An optional typedef field in class notation (`var ?X:T;` / `final ?X:T;`) is a structure
 * member like its short-notation sibling, never a parameter.
 */
class NamingOptionalTypedefFieldTest extends NamingCheckTestBase {

	@:pin('control')
	@:killer('M-STRUCTURAL-FIELD-ANON-ONLY')
	public function testOptionalTypedefFieldInClassNotationNotReported(): Void {
		final src: String =
			'typedef A = { var Name:String; var ?Image:String; final ?Email:String; }\ntypedef B = { Name:String, ?Image:String }';
		final vs: Array<Violation> = CheckFixture.violationsIn(new Naming(), [{ file: 'T.hx', source: src }]);
		Assert.equals(0, vs.length);
	}

	public function testOptionalFunctionParamStillClassedAsParam(): Void {
		final vs: Array<Violation> = violations('class C {\n\tpublic function f(?Bad:Int):Void {}\n}');
		Assert.equals(1, vs.length);
		Assert.isTrue(vs[0].message.contains('parameter'));
	}

}
