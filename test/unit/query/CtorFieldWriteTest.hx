package unit.query;

import anyparse.query.CtorFieldWrite;

/** `CtorFieldWrite.eachFieldMember` hands each rule a field with the visibility its modifier, or its type, gives it. */
class CtorFieldWriteTest extends Test {

	@:pin('control')
	@:killer('M-FIELD-WALK-TYPE-BLIND')
	@:killer('M-EXPOSED-PUBLISHED-BLIND')
	public function testAFieldWithoutAModifierTakesTheVisibilityOfItsType(): Void {
		final body: String = 'C { var a:Int; private var b:Int; public var c:Int; }';
		Assert.same(['a' => false, 'b' => false, 'c' => true], exported('class $body'));
		Assert.same(['a' => true, 'b' => false, 'c' => true], exported('@:publicFields class $body'));
		Assert.same(['a' => true, 'b' => false, 'c' => true], exported('@:publicFields final class $body'));
		Assert.same(['a' => true, 'b' => false, 'c' => true], exported('extern class $body'));
	}

	@:pin('control')
	@:killer('M-FIELD-WALK-PRIVATE-IGNORED')
	public function testAPrivateFieldOfAPublishingTypeIsPrivate(): Void {
		Assert.same(['a' => false], exported('@:publicFields class C { private var a:Int; }'));
	}

	/** A modifier only some builds compile leaves the other builds to the type, and the public reading wins. */
	@:pin('control')
	@:killer('M-FIELD-WALK-JOIN-TYPE-BLIND')
	public function testAModifierUnderAConditionJoinsWithTheType(): Void {
		final guarded: String = 'C {\n#if x\nprivate\n#end\nvar a:Int;\n}';
		Assert.same(['a' => false], exported('class $guarded'));
		Assert.same(['a' => true], exported('@:publicFields class $guarded'));
		Assert.same(['a' => true], exported('class C {\n#if x\npublic\n#else\nprivate\n#end\nvar a:Int;\n}'));
		Assert.same(['a' => true], exported('class C {\n#if x\nprivate\n#else\npublic\n#end\nvar a:Int;\n}'));
	}

	/** A field inside a region ends its own modifier run there, so the member after the region starts a fresh one. */
	@:pin('control')
	@:killer('M-FIELD-WALK-JOIN-LEAKS')
	public function testAFieldUnderAConditionLeavesTheNextOneItsOwnModifier(): Void {
		Assert.same(['a' => true, 'b' => false], exported('@:publicFields class C {\n#if x\nvar a:Int;\n#end\nprivate var b:Int;\n}'));
	}

	/** Every mutable field of `source` by name, with whether the walk calls it exported. */
	private function exported(source: String): Map<String, Bool> {
		final out: Map<String, Bool> = [];
		CtorFieldWrite.eachFieldMember([{ file: 'C.hx', source: source }], new HaxeQueryPlugin(), (_, field, _, _, isExported) -> {
			final name: Null<String> = field.name;
			if (name != null) out[name] = isExported;
		});
		return out;
	}

}
