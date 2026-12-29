package unit.grammar.haxe;

import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import utest.Assert;
import utest.Test;

using StringTools;

/**
 * `betweenSingleLineFunctions` against a function whose body `sameLine.functionBody: fitLine` moves to its own line: it
 * renders on two lines, so its gaps take the `betweenFunctions` count while the one-line functions around it stay tight.
 */
final class HxTwoLineFunctionGapTest extends Test {

	/** The identifier length that ends `<tab>function b() return <ident>;` on column 140. */
	private static inline final LAST_FITTING: Int = 115;

	private static final FIT: String = '{"wrapping":{"maxLineLength":140},"sameLine":{"functionBody":"fitLine"},'
		+ '"lineEnds":{"metadataFunction":"fit"},"whitespace":{"typeHintColonPolicy":"after",'
		+ '"typeCheckColonPolicy":"after","bracesConfig":{"objectLiteralBraces":{"openingPolicy":"after",'
		+ '"closingPolicy":"before"}}},"emptyLines":{"classEmptyLines":{"betweenSingleLineFunctions":0},'
		+ '"abstractEmptyLines":{"betweenSingleLineFunctions":0}}}';

	public function new(): Void {
		super();
	}

	@:pin('control')
	@:killer('M-MEMBER-BODY-GROUP-WIDTH-OFF')
	public function testATwoLineMethodAmongOneLinersTakesBlanks(): Void {
		final head: String = 'class C {\n\tpublic static inline function v(f: Dynamic): Dynamic return f;\n'
			+ '\tpublic static inline function w(f: Dynamic): Dynamic return f;\n';
		final typed: String = '\tpublic static inline function getTyped<T: DisplayObject>(o: DisplayObjectContainer, name: String, cl: '
			+ 'Class<T>): T\n\t\treturn cast get(o, name);\n';
		final tail: String = '\tpublic static inline function get(o: DisplayObjectContainer, name: String): DisplayObject return o[name];\n'
			+ '\tpublic static inline function has(o: DisplayObjectContainer, name: String): Bool return o[name] != null;\n}';
		assertFormats('$head\n$typed\n$tail', head + typed + tail);
	}

	@:pin('control')
	@:killer('M-MEMBER-BODY-GROUP-WIDTH-OFF')
	public function testATwoLineOperatorWithMetadataAmongOneLinersTakesBlanks(): Void {
		final head: String = 'abstract P(Int) {\n\t@:op(A + B) public static inline function a(lhs: P, rhs: P): P return lhs;\n'
			+ '\t@:op(A * B) public static inline function m(lhs: P, rhs: P): P return lhs;\n';
		final sub: String = '\t@:op(A - B) public static inline function sub2<T: Float>(lhs: Point<T>, rhs: Point<T>): Point<T>\n'
			+ '\t\treturn { x: lhs.x - rhs.x, y: lhs.y - rhs.y };\n';
		final tail: String = '\t@:op(A / B) public static inline function d(lhs: P, rhs: P): P return lhs;\n'
			+ '\t@:op(A % B) public static inline function r(lhs: P, rhs: P): P return lhs;\n}';
		assertFormats('$head\n$sub\n$tail', head + sub + tail);
	}

	@:pin('control')
	@:killer('M-MEMBER-BODY-GROUP-WIDTH-OFF')
	public function testTheGapOpensAtTheColumnTheBodyMoves(): Void {
		final fits: String = 'class C {\n\tfunction a() return 1;\n\tfunction b() return ${ident(LAST_FITTING)};\n}';
		assertFormats(fits, fits);
		final name: String = ident(LAST_FITTING + 1);
		assertFormats(
			'class C {\n\tfunction a() return 1;\n\n\tfunction b()\n\t\treturn $name;\n}',
			'class C {\n\tfunction a() return 1;\n\tfunction b() return $name;\n}'
		);
	}

	private static function ident(length: Int): String {
		return ''.rpad('x', length);
	}

	private static function assertFormats(expected: String, src: String): Void {
		final opt: HxModuleWriteOptions = HaxeFormatConfigLoader.loadHxFormatJson(FIT);
		Assert.equals(expected, HxWriteFixture.triviaWrite(src, opt));
		Assert.equals(expected, HxWriteFixture.triviaWrite(expected, opt));
	}

}
