package unit.grammar.haxe;

import anyparse.grammar.haxe.AstPreds;
import anyparse.grammar.haxe.decl.HxAnonField;
import anyparse.grammar.haxe.types.HxType;
import utest.Assert;
import utest.Test;

/**
 * The item-weight wrap conditions on the fields of an anonymous type (`anonType`, `typedefBody`): each field weighs its
 * type's additive layout weight, a named type 1 plus each type parameter, a function or intersection type 1 plus its
 * parts, a structure extension 1 plus its parameters, a `#if` group as unjoinable, so a parameter adds weight and
 * nesting adds more.
 */
@:nullSafety(Strict) final class HxTypeItemWeightWrapTest extends Test {

	/** A typedef of heavy fields (weights 3, 3 and 1) beside one of light fields (1, 1 and 1), both packed. */
	private static final TYPEDEFS: String = 'typedef FocusReceivers = {final actions:Array<Array<InteractiveObject>>; '
		+ 'final manager:ReadOnlyArray<Array<InteractiveObject>>; final object:InteractiveObject;}\n\n'
		+ 'typedef Point = {final x:Int; final y:Int; final z:Int;}';

	/** The heavy typedef one field per line, the light one still packed. */
	private static final TYPEDEFS_SPLIT: String = 'typedef FocusReceivers = {\n\tfinal actions:Array<Array<InteractiveObject>>;\n'
		+ '\tfinal manager:ReadOnlyArray<Array<InteractiveObject>>;\n\tfinal object:InteractiveObject;\n}\n\n'
		+ 'typedef Point = {final x:Int; final y:Int; final z:Int;}';

	/** The count rules a typedef body is given without a weight rule: five fields, or four with a generic one. */
	private static final COUNT_RULES: String = '{"conditions":[{"cond":"itemCount >= n","value":5}],"type":"onePerLine"},'
		+ '{"conditions":[{"cond":"itemCount >= n","value":4},{"cond":"typeParamItemCount >= n","value":1}],"type":"onePerLine"}';

	public function new(): Void {
		super();
	}

	/** `totalItemWeight >= 6` beside the count rules: the fields' weights sum to 7 and split, those summing to 3 stay. */
	@:pin('control')
	@:killer('M-ITEM-WEIGHT-ANON-UNWEIGHED')
	public function testTypedefBodySplitsByTotalItemWeight(): Void {
		Assert.equals(
			TYPEDEFS_SPLIT,
			HxWriteFixture.triviaWrite(
				TYPEDEFS, typedefConfig('{"conditions":[{"cond":"totalItemWeight >= n","value":6}],"type":"onePerLine"},$COUNT_RULES')
			)
		);
	}

	/** Under the count rules alone the heavy typedef keeps its line: three fields, so no count rule fires. */
	@:pin('guard')
	public function testCountRulesAloneKeepTheTypedefPacked(): Void {
		Assert.equals(TYPEDEFS, HxWriteFixture.triviaWrite(TYPEDEFS, typedefConfig(COUNT_RULES)));
	}

	/** `anyItemWeight >= 3`: `Array<Array<Int>>` weighs 3 and splits, `Array<Int>` weighs 2 and keeps its line. */
	@:pin('control')
	@:killer('M-TYPE-WEIGHT-PARAM-FLAT')
	public function testNestedTypeParameterAddsWeight(): Void {
		Assert.equals(
			'class K {\n\tfunction h(o:{\n\t\ta:Array<Array<Int>>,\n\t\tb:Int\n\t}) {}\n\n\tfunction g(o:{a:Array<Int>, b:Int}) {}\n}',
			anyAtLeast('class K {\n\tfunction h(o:{a:Array<Array<Int>>, b:Int}) {}\n\n\tfunction g(o:{a:Array<Int>, b:Int}) {}\n}', 3)
		);
	}

	/**
	 * `anyItemWeight >= 3`: the function type `Int->Void` and the `function` field add their parts and split, a plain
	 * `Int` does not.
	 */
	@:pin('control')
	@:killer('M-TYPE-WEIGHT-ARROW-FLAT')
	public function testFunctionTypeAddsItsParts(): Void {
		Assert.equals(
			'class K {\n\tfunction f(o:{\n\t\ta:Int->Void\n\t}) {}\n\n\tfunction e(o:{\n\t\tfunction a(x:Int):Void;\n\t}) {}\n\n'
			+ '\tfunction g(o:{a:Int}) {}\n}',
			anyAtLeast(
				'class K {\n\tfunction f(o:{a:Int->Void}) {}\n\n\tfunction e(o:{function a(x:Int):Void;}) {}\n\n'
				+ '\tfunction g(o:{a:Int}) {}\n}',
				3
			)
		);
	}

	/** `anyItemWeight >= 3`: the extension `> B<C<D>>` adds its parameters and splits, a bare `> B` does not. */
	@:pin('control')
	@:killer('M-TYPE-WEIGHT-EXTENDS-FLAT')
	public function testExtensionAddsItsParameters(): Void {
		Assert.equals(
			'class K {\n\tfunction q(o:{\n\t\ta:Int,\n\t\t> B<C<D>>\n\t}) {}\n\n\tfunction d(o:{a:Int, > B}) {}\n}',
			anyAtLeast('class K {\n\tfunction q(o:{a:Int, > B<C<D>>}) {}\n\n\tfunction d(o:{a:Int, > B}) {}\n}', 3)
		);
	}

	/** A `#if` field group weighs as unjoinable: an `anyItemWeight >= 9` rule breaks the type, one at 10 does not. */
	@:pin('control')
	@:killer('M-TYPE-WEIGHT-GROUP-LIGHT')
	public function testConditionalFieldGroupWeighsUnjoinable(): Void {
		final src: String = 'class K {\n\tfunction c(o:{a:Int, #if x b:Int #end}) {}\n}';
		Assert.equals('class K {\n\tfunction c(o:{\n\t\ta:Int,\n\t\t#if x b:Int #end\n\t}) {}\n}', anyAtLeast(src, 9));
		Assert.equals(src, anyAtLeast(src, 10));
	}

	/**
	 * A field held bare weighs as one in a trivia wrapper: `a:Array<Int>` weighs 2 either way. No writer holds a bare
	 * anonymous-type field today (the sep-Star item facts are trivia-only), so the predicate is asked directly.
	 */
	@:pin('control')
	@:killer('M-ITEM-WEIGHT-BARE-FIELD-UNWEIGHED')
	public function testABareFieldWeighsAsAWrappedOne(): Void {
		final int: HxType = Type.createEnum(HxType, 'Named', [{ name: 'Int', params: null }]);
		final arrayOfInt: HxType = Type.createEnum(HxType, 'Named', [{ name: 'Array', params: [{ type: int }] }]);
		final member: Any = { // noqa: avoid-any
			meta: [],
			modifiers: [],
			field: Type.createEnum(HxAnonField, 'Required', [{ name: 'a', type: arrayOfInt }])
		};
		Assert.same([2, 2], AstPreds.itemWeights([member, { node: member }]));
	}

	/** `src` written under one `anyItemWeight >= n` rule on `anonType` over a `noWrap` default. */
	private static function anyAtLeast(src: String, n: Int): String {
		return HxWriteFixture.triviaWrite(src, anyConfig(n));
	}

	/** A config whose `typedefBody` holds `rules` over a `noWrap` default. */
	private static function typedefConfig(rules: String): String {
		return config('"typedefBody":{"defaultWrap":"noWrap","rules":[$rules]}');
	}

	/** A config with a wide line, so width never decides, and the `wrapping` entry `knob`. */
	private static function config(knob: String): String {
		return '{"indentation":{"character":"tab","tabWidth":4},"wrapping":{"maxLineLength":160,$knob}}';
	}

	/** A config with one `anyItemWeight >= n` rule on `anonType` over a `noWrap` default. */
	private static function anyConfig(n: Int): String {
		return config(
			'"anonType":{"defaultWrap":"noWrap","rules":[{"conditions":[{"cond":"anyItemWeight >= n","value":$n}],"type":"onePerLine"}]}'
		);
	}

}
