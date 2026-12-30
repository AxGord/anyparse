package unit.grammar.haxe;

import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import utest.Assert;
import utest.Test;

/**
 * Under a weight cap a fit metadata run is placed by its weights alone: the same declaration formats to one text
 * whatever lines the source gives its metadata.
 */
class MetadataWeightCanonicalTest extends Test {

	private static final forceBuild: Class<HaxeModuleTriviaParser> = HaxeModuleTriviaParser;

	/** Every metadata key at fit, the cap at five, an expression body on its declaration's line when it fits. */
	private static final CONFIG: String = '{"lineEnds": {"metadataType": "fit", "metadataFunction": "fit", "metadataVar": "fit", '
		+ '"metadataOther": "fit", "metadataInlineMaxWeight": 5}, "sameLine": {"functionBody": "fitLine"}}';

	private static final PAIR_BROKEN: String =
		'class C {\n\t@:listen(keys - 1)\n\t@:listen(keys - 2)\n\tprivate function key():Void log.push(\'key\');\n}\n';

	private static final PAIR_JOINED: String =
		'class C {\n\t@:listen(keys - 1) @:listen(keys - 2) private function key():Void log.push(\'key\');\n}\n';

	/** The pair weighs four and joins one row; with the declaration's two the line would weigh six, so it goes below. */
	private static final PAIR_EXPECTED: String =
		'class C {\n\t@:listen(keys - 1) @:listen(keys - 2)\n\tprivate function key():Void log.push(\'key\');\n}\n';

	private static final CALL_BROKEN: String =
		'class C {\n\t@:op(a())\n\tpublic inline function dispatch():Void dispatchWithFlag(false);\n}\n';

	private static final CALL_JOINED: String =
		'class C {\n\t@:op(a()) public inline function dispatch():Void dispatchWithFlag(false);\n}\n';

	@:pin('control')
	@:killer('M-META-LAST-ROW-UNWEIGHED')
	public function testAnOverweightPairJoinsItsRowFromABrokenSource(): Void {
		Assert.equals(PAIR_EXPECTED, capped(PAIR_BROKEN));
	}

	@:pin('control')
	@:killer('M-META-LAST-ROW-UNWEIGHED')
	public function testAnOverweightPairJoinsItsRowFromAJoinedSource(): Void {
		Assert.equals(PAIR_EXPECTED, capped(PAIR_JOINED));
	}

	@:pin('guard')
	public function testTheOverweightPairIsIdempotent(): Void {
		Assert.equals(PAIR_EXPECTED, capped(PAIR_EXPECTED));
	}

	@:pin('control')
	@:killer('M-META-ROW-AT-CAP-BREAKS')
	public function testACallMetadataAtTheCapRidesItsDeclarationFromEitherSource(): Void {
		Assert.equals(CALL_JOINED, capped(CALL_BROKEN));
		Assert.equals(CALL_JOINED, capped(CALL_JOINED));
	}

	private static function capped(src: String): String {
		final opt: HxModuleWriteOptions = HaxeFormatConfigLoader.loadHxFormatJson(CONFIG);
		return HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opt);
	}

}
