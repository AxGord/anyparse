package unit.grammar.haxe;

import utest.Assert;
import utest.Test;

/**
 * The `longFormItemCount >= n` wrap condition: how many fields of an anonymous type are declared with `var` / `final`,
 * read off each field's constructor. `CONFIG` gives `typedefBody` and `anonType` one rule — four items with one long-form
 * field — and a `noWrap` default, so a list breaks exactly when both counts reach the rule.
 */
@:nullSafety(Strict) final class HxLongFormItemWrapTest extends Test {

	private static final PLAIN_RULES: String = '[{"conditions":[{"cond":"itemCount >= n","value":5}],"type":"onePerLine"}]';

	private static final RULES: String =
		'[{"conditions":[{"cond":"itemCount >= n","value":4},{"cond":"longFormItemCount >= n","value":1}],"type":"onePerLine"}]';

	private static final CONFIG: String = '{"indentation":{"character":"tab","tabWidth":4},'
		+ '"wrapping":{"maxLineLength":140,"anonType":{"defaultWrap":"noWrap","rules":$RULES},'
		+ '"typedefBody":{"defaultWrap":"noWrap","rules":$RULES}}}';

	/** The same lists under a rule that never reads the count: five items, which none of them has. */
	private static final PLAIN_CONFIG: String = '{"indentation":{"character":"tab","tabWidth":4},"wrapping":{"maxLineLength":140,'
		+ '"anonType":{"defaultWrap":"noWrap","rules":$PLAIN_RULES},"typedefBody":{"defaultWrap":"noWrap","rules":$PLAIN_RULES}}}';

	/** Four long-form fields; three with an optional one; four short-form; an inline anonymous type of four `final` fields. */
	private static final SRC: String = 'typedef A = {var a:Float; final b:Int; var c:Int; final d:Int;};\n'
		+ 'typedef B = {var a:Int; final b:Int; var ?c:String;};\ntypedef C = {a:Int, b:Int, c:Int, d:Int};\n'
		+ 'class K {\n\tfunction f(o:{final a:Int; final b:Int; final c:Int; final d:Int;}):Void {}\n}';

	private static final OUT: String = 'typedef A = {\n\tvar a:Float;\n\tfinal b:Int;\n\tvar c:Int;\n\tfinal d:Int;\n};\n\n'
		+ 'typedef B = {var a:Int; final b:Int; var ?c:String;};\ntypedef C = {a:Int, b:Int, c:Int, d:Int};\n\nclass K {\n'
		+ '\tfunction f(o:{\n\t\tfinal a:Int;\n\t\tfinal b:Int;\n\t\tfinal c:Int;\n\t\tfinal d:Int;\n\t}):Void {}\n}';

	/** Short-form fields with a `?`, and four `function` fields, count zero; four `final` fields count four. */
	private static final MIXED_SRC: String = 'typedef M = {?a:Int, b:Int, c:Int, d:Int};\n'
		+ 'typedef N = {function f():Void; function g():Void; function h():Void; function i():Void;};\n'
		+ 'typedef P = {final a:Int; final b:Int; final c:Int; final d:Int;};';

	private static final MIXED_OUT: String = 'typedef M = {?a:Int, b:Int, c:Int, d:Int};\n'
		+ 'typedef N = {function f():Void; function g():Void; function h():Void; function i():Void;};\n\n'
		+ 'typedef P = {\n\tfinal a:Int;\n\tfinal b:Int;\n\tfinal c:Int;\n\tfinal d:Int;\n};';

	/** A rule on the count alone, so the other items of a list cannot make it break. */
	private static final COUNT_ONLY_CONFIG: String = '{"indentation":{"character":"tab","tabWidth":4},'
		+ '"wrapping":{"maxLineLength":140,"anonType":{"defaultWrap":"noWrap","rules":[{"conditions":[{"cond":"longFormItemCount >= '
		+ 'n","value":4}],"type":"onePerLine"}]},"typedefBody":{"defaultWrap":"noWrap","rules":[{"conditions":[{"cond":"longFormItemCount '
		+ '>= n","value":4}],"type":"onePerLine"}]}}}';

	/** Field metadata in front of each of four long-form fields. */
	private static final META_SRC: String = 'typedef A = {@:m var a:Int; @:m final b:Int; @:x var c:Int; @:y final d:Int;};';

	/** An `extends` clause and a `#if` group are items but count zero: three `var` fields beside each stay under four. */
	private static final UNCOUNTED_SRC: String =
		'typedef E = {> Foo, var a:Int; var b:Int; var c:Int;};\ntypedef G = {#if x var a:Int; #end var b:Int; var c:Int; var d:Int;};';

	public function new(): Void {
		super();
	}

	/** Four items with a long-form one break; three long-form items, or four short-form ones, stay on one line. */
	@:pin('control')
	@:killer('M-LONG-FORM-COND-OFF')
	public function testFourItemsWithALongFormOneBreak(): Void {
		Assert.equals(OUT, write(SRC, CONFIG));
		Assert.equals(OUT, write(OUT, CONFIG));
	}

	/** A `final` field counts as long form; an optional short-form `?a:Int` and a `function` field do not. */
	@:pin('control')
	@:killer('M-LONG-FORM-FINAL-OFF')
	public function testOnlyVarAndFinalFieldsCount(): Void {
		Assert.equals(MIXED_OUT, write(MIXED_SRC, CONFIG));
	}

	/** Without a rule that reads the count, the same lists keep their layout. */
	public function testWithoutTheKeyNothingBreaks(): Void {
		final flat: String = 'typedef A = {var a:Float; final b:Int; var c:Int; final d:Int;};\ntypedef C = {a:Int, b:Int, c:Int, d:Int};';
		Assert.equals(flat, write(flat, PLAIN_CONFIG));
	}

	/** Field metadata does not hide a `var` / `final` field from the count. */
	public function testFieldMetadataChangesNothing(): Void {
		Assert.equals(
			'typedef A = {\n\t@:m\n\tvar a:Int;\n\t@:m\n\tfinal b:Int;\n\t@:x\n\tvar c:Int;\n\t@:y\n\tfinal d:Int;\n};',
			write(META_SRC, CONFIG)
		);
	}

	/** An `extends` clause and a `#if` group count zero, so a rule on the count alone leaves them one line. */
	public function testExtendsAndConditionalCountZero(): Void {
		Assert.equals(UNCOUNTED_SRC, write(UNCOUNTED_SRC, COUNT_ONLY_CONFIG));
	}

	private inline function write(src: String, config: String): String {
		return HxWriteFixture.triviaWrite(src, config);
	}

}
