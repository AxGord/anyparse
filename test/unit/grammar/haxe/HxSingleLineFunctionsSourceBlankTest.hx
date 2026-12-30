package unit.grammar.haxe;

import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import utest.Assert;
import utest.Test;

/**
 * A set `betweenSingleLineFunctions` is authoritative between two one-liners of one kind: a source blank there is replaced
 * by the count whatever `existingBetweenFields` says.
 */
final class HxSingleLineFunctionsSourceBlankTest extends Test {

	private static final TIGHT: String =
		'{"sameLine":{"functionBody":"same"},"emptyLines":{"classEmptyLines":{"betweenSingleLineFunctions":0}}}';

	private static final UNSET: String = '{"sameLine":{"functionBody":"same"}}';

	public function new(): Void {
		super();
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-SOURCE-BLANK-KEPT')
	public function testASourceBlankBetweenOneLinersIsReplacedByTheCount(): Void {
		final src: String = 'class C {\n\tfunction a() return 1;\n\n\tfunction b() return 2;\n}';
		Assert.equals('class C {\n\tfunction a() return 1;\n\tfunction b() return 2;\n}', write(src, TIGHT));
		Assert.equals(src, write(src, UNSET));
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-SOURCE-BLANK-KEPT')
	public function testStaticOneLinersInAMemberRegionBecomeTight(): Void {
		final src: String = 'class C {\n\t#if a\n\tstatic function a() return 1;\n\n\tstatic function b() return 2;\n\n'
			+ '\tstatic function c() return 3;\n\t#end\n}';
		final tight: String = 'class C {\n\t#if a\n\tstatic function a() return 1;\n\tstatic function b() return 2;\n'
			+ '\tstatic function c() return 3;\n\t#end\n}';
		Assert.equals(tight, write(src, TIGHT));
		Assert.equals(src, write(src, UNSET));
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-ELEM-UNMEASURED')
	public function testAOneLinerNextToABlockFunctionKeepsItsSourceBlank(): Void {
		final src: String = 'class C {\n\tfunction a() return 1;\n\n\tfunction b() {\n\t\ttrace(1);\n\t}\n\n\tfunction c() return 3;\n}';
		Assert.equals(src, write(src, TIGHT));
	}

	@:pin('control')
	@:killer('M-SINGLE-LINE-FN-COMMENT-LED-STRIPPED')
	public function testACommentLedOneLinerKeepsItsSourceBlank(): Void {
		final src: String = 'class C {\n\tfunction a() return 1;\n\n\t// group B\n\tfunction b() return 2;\n}';
		Assert.equals(src, write(src, TIGHT));
		final remove: String = '{"sameLine":{"functionBody":"same"},"emptyLines":{"classEmptyLines":'
			+ '{"existingBetweenFields":"remove","betweenSingleLineFunctions":0}}}';
		Assert.equals('class C {\n\tfunction a() return 1;\n\t// group B\n\tfunction b() return 2;\n}', write(src, remove));
	}

	private static function write(src: String, json: String): String {
		final opt: HxModuleWriteOptions = HaxeFormatConfigLoader.loadHxFormatJson(json);
		return HxWriteFixture.triviaWrite(src, opt);
	}

}
