package unit.grammar.haxe;

import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import utest.Assert;
import utest.Test;

/**
 * `emptyLines.<kind>.betweenSingleLineFunctions`: two adjacent functions of one kind that each render on one line take
 * this count in place of `betweenFunctions` / `betweenStaticFunctions`; every other gap keeps its own rule.
 */
final class HxBetweenSingleLineFunctionsTest extends Test {

	private static final TIGHT: String =
		'{"sameLine":{"functionBody":"same"},"emptyLines":{"classEmptyLines":{"betweenSingleLineFunctions":0}}}';

	private static final UNSET: String = '{"sameLine":{"functionBody":"same"}}';
	private static final ONE_LINERS: String = 'class C {\n\tfunction a() return 1;\n\tfunction b() return 2;\n}';

	private static final STATIC_ONE_LINERS: String =
		'class C {\n\tstatic function a(x:Float):Void d.dispatch(x, 1);\n\tstatic function b(x:Float):Void d.dispatch(x, 2);\n}';

	public function new(): Void {
		super();
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-COUNT-OFF')
	public function testTwoOneLinersStayTight(): Void {
		Assert.equals(ONE_LINERS, write(ONE_LINERS, TIGHT));
		Assert.equals(STATIC_ONE_LINERS, write(STATIC_ONE_LINERS, TIGHT));
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-COUNT-OFF')
	public function testTheKeyUnsetTakesTheBetweenFunctionsCount(): Void {
		Assert.equals('class C {\n\tfunction a() return 1;\n\n\tfunction b() return 2;\n}', write(ONE_LINERS, UNSET));
		Assert.equals(
			'class C {\n\tstatic function a(x:Float):Void d.dispatch(x, 1);\n\n\tstatic function b(x:Float):Void d.dispatch(x, 2);\n}',
			write(STATIC_ONE_LINERS, UNSET)
		);
		final adds: String =
			'{"sameLine":{"functionBody":"same"},"emptyLines":{"classEmptyLines":{"betweenFunctions":0,"betweenSingleLineFunctions":1}}}';
		Assert.equals('class C {\n\tfunction a() return 1;\n\n\tfunction b() return 2;\n}', write(ONE_LINERS, adds));
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-ELEM-UNMEASURED')
	public function testAOneLinerBeforeABlockFunctionKeepsTheBlank(): Void {
		final src: String = 'class C {\n\tfunction a() return 1;\n\tfunction b() {\n\t\ttrace(1);\n\t}\n}';
		Assert.equals('class C {\n\tfunction a() return 1;\n\n\tfunction b() {\n\t\ttrace(1);\n\t}\n}', write(src, TIGHT));
		final wide: String = 'class C {\n\tfunction a() return 1;\n\tfunction b() return aaaaaaaaaa + bbbbbbbbbb + cccccccccc;\n}';
		final narrow: String = '{"wrapping":{"maxLineLength":40},"sameLine":{"functionBody":"same"},'
			+ '"emptyLines":{"classEmptyLines":{"betweenSingleLineFunctions":0}}}';
		Assert.equals(
			'class C {\n\tfunction a() return 1;\n\n\tfunction b() return aaaaaaaaaa\n\t\t+ bbbbbbbbbb\n\t\t+ cccccccccc;\n}',
			write(wide, narrow)
		);
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-PRIOR-UNMEASURED')
	public function testABlockFunctionBeforeAOneLinerKeepsTheBlank(): Void {
		final src: String = 'class C {\n\tfunction a() {\n\t\ttrace(1);\n\t}\n\tfunction b() return 2;\n}';
		Assert.equals('class C {\n\tfunction a() {\n\t\ttrace(1);\n\t}\n\n\tfunction b() return 2;\n}', write(src, TIGHT));
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-DOC-ADD')
	public function testADocCommentedOneLinerKeepsItsBlank(): Void {
		final src: String = 'class C {\n\tfunction a() return 1;\n\t/** B. */\n\tfunction b() return 2;\n}';
		Assert.equals('class C {\n\tfunction a() return 1;\n\n\t/** B. */\n\tfunction b() return 2;\n}', write(src, TIGHT));
		final meta: String = 'class C {\n\tfunction a() return 1;\n\n\t@:keep\n\tfunction b() return 2;\n}';
		final metaAsDoc: String = '{"sameLine":{"functionBody":"same"},"emptyLines":{"metadataCountsAsDocComment":true,'
			+ '"classEmptyLines":{"betweenSingleLineFunctions":0}}}';
		Assert.equals(meta, write('class C {\n\tfunction a() return 1;\n\t@:keep\n\tfunction b() return 2;\n}', metaAsDoc));
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-ANY-KIND')
	public function testAStaticAndAnInstanceOneLinerKeepTheBetweenFunctionsBlank(): Void {
		final src: String = 'class C {\n\tstatic function a() return 1;\n\tfunction b() return 2;\n\tfunction c() return 3;\n}';
		Assert.equals(
			'class C {\n\tstatic function a() return 1;\n\n\tfunction b() return 2;\n\tfunction c() return 3;\n}', write(src, TIGHT)
		);
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-COUNT-OFF')
	public function testASetCountReplacesASourceBlank(): Void {
		final spaced: String = 'class C {\n\tfunction a() return 1;\n\n\tfunction b() return 2;\n}';
		Assert.equals(ONE_LINERS, write(spaced, TIGHT));
		Assert.equals(spaced, write(spaced, UNSET));
		final remove: String = '{"sameLine":{"functionBody":"same"},"emptyLines":{"classEmptyLines":'
			+ '{"existingBetweenFields":"remove","betweenSingleLineFunctions":0}}}';
		Assert.equals(ONE_LINERS, write(spaced, remove));
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-COUNT-OFF')
	public function testEveryTypeKindReadsItsOwnKey(): Void {
		final abs: String = 'abstract P(Int) {\n\tfunction a() return 1;\n\tfunction b() return 2;\n}';
		Assert.equals(abs, write(abs, kindConfig('abstractEmptyLines', '')));
		final enumAbs: String = 'enum abstract E(Int) {\n\tvar X = 1;\n\n\tfunction a() return 1;\n\tfunction b() return 2;\n}';
		Assert.equals(enumAbs, write(enumAbs, kindConfig('enumAbstractEmptyLines', '')));
		final iface: String = 'interface I {\n\tfunction a():Void;\n\tfunction b():Void;\n}';
		Assert.equals(iface, write(iface, kindConfig('interfaceEmptyLines', '"betweenFunctions":1,')));
		final ext: String = 'extern class X {\n\tfunction a():Void;\n\tfunction b():Void;\n}';
		Assert.equals(ext, write(ext, kindConfig('externClassEmptyLines', '"betweenFunctions":1,')));
		final mac: String = 'class M {\n\tfunction f() {\n\t\tvar c = macro class {\n\t\t\tfunction a() return 1;\n'
			+ '\t\t\tfunction b() return 2;\n\t\t};\n\t}\n}';
		Assert.equals(mac, write(mac, kindConfig('macroClassEmptyLines', '')));
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-REGION-UNSHARED')
	public function testAConditionalRegionSpacesItsOneLinersAsItsTypeBody(): Void {
		final src: String = 'class C {\n\t#if a\n\tstatic function a() return 1;\n\tstatic function b() return 2;\n\tfunction c() {\n'
			+ '\t\ttrace(1);\n\t}\n\t#else\n\tfunction d() return 3;\n\tfunction e() return 4;\n\t#end\n}';
		final tight: String = 'class C {\n\t#if a\n\tstatic function a() return 1;\n\tstatic function b() return 2;\n\n\tfunction c() {\n'
			+ '\t\ttrace(1);\n\t}\n\t#else\n\tfunction d() return 3;\n\tfunction e() return 4;\n\t#end\n}';
		Assert.equals(tight, write(src, TIGHT));
		final spaced: String = 'class C {\n\t#if a\n\tstatic function a() return 1;\n\n\tstatic function b() return 2;\n\n\tfunction c() '
			+ '{\n\t\ttrace(1);\n\t}\n\t#else\n\tfunction d() return 3;\n\n\tfunction e() return 4;\n\t#end\n}';
		Assert.equals(spaced, write(src, UNSET));
	}

	private static function kindConfig(section: String, extra: String): String {
		return '{"sameLine":{"functionBody":"same"},"emptyLines":{"$section":{${extra}"betweenSingleLineFunctions":0}}}';
	}

	private static function write(src: String, json: String): String {
		final opt: HxModuleWriteOptions = HaxeFormatConfigLoader.loadHxFormatJson(json);
		return HxWriteFixture.triviaWrite(src, opt);
	}

}
