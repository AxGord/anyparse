package unit.grammar.haxe;

import anyparse.format.MetadataLineEndPolicy;
import anyparse.grammar.haxe.HaxeFormat;
import anyparse.grammar.haxe.HaxeModuleParser;
import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.HxModuleWriter;
import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import utest.Assert;
import utest.Test;

/**
 * `lineEnds.metadataRunMaxWeight` caps the weight of what a `fit` metadata run joins to its declaration's line, the
 * declaration's tail not counted: with every metadata short that is the whole run, and a run over the cap goes one
 * metadata per line whatever the declaration is, from a joined and from a split source alike, while
 * `metadataInlineMaxWeight` still caps each line the run joins.
 */
class MetadataRunMaxWeightTest extends Test {

	private static final forceBuild: Class<HaxeModuleTriviaParser> = HaxeModuleTriviaParser;

	/** Three metadata of weight 1 before an extern class: a run of 3. */
	private static final EXTERN_SPLIT: String = "@:structAccess\n@:include('x')\n@:native('ns::x')\nextern class X {}\n";

	private static final EXTERN_JOINED: String = "@:structAccess @:include('x') @:native('ns::x') extern class X {}\n";

	/** Four metadata of weight 1 before a final class: a run of 4. */
	private static final FINAL_SPLIT: String = '@:nullSafety(Strict)\n@:access(a.B)\n@:access(c.D)\n@:access(E)\nfinal class F {}\n';

	private static final FINAL_JOINED: String = '@:nullSafety(Strict) @:access(a.B) @:access(c.D) @:access(E) final class F {}\n';

	/** A run of 3 and a run of 4 over a run cap of 2 go one metadata per line, though the line would weigh no more than 5. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-ROW-KEPT', 'M-META-RUN-CAP-TYPE-UNWIRED', 'M-META-RUN-KNOB-UNREAD')
	public function testARunOverItsCapGoesOnePerLine(): Void {
		for (src in [EXTERN_SPLIT, EXTERN_JOINED]) Assert.equals(EXTERN_SPLIT, layout(src, 2, 5));
		for (src in [FINAL_SPLIT, FINAL_JOINED]) Assert.equals(FINAL_SPLIT, layout(src, 2, 5));
	}

	/** A run of 1 before a one-liner (1 + 2 within 5) and a run of 2 before a type stay on the declaration's line. */
	@:pin('control')
	@:killer('M-META-ROW-AT-CAP-BREAKS')
	public function testARunWithinItsCapStaysOnItsLine(): Void {
		final pair: String = '@:forward(dispose) @:nullSafety abstract A(B) {}\n';
		for (src in [pair, '@:forward(dispose)\n@:nullSafety\nabstract A(B) {}\n']) Assert.equals(pair, layout(src, 2, 5));
		final from: String = "abstract T(Int) {\n\t@:from public static inline function fromInt(v:Int):T\n\t\treturn '$v';\n}\n";
		for (src in [
			from,
			"abstract T(Int) {\n\t@:from\n\tpublic static inline function fromInt(v:Int):T return '$v';\n}\n"
		]) Assert.equals(from, layout(src, 2, 5));
		final native: String = "class N {\n\t@:native('nativeX') private static function nativeX(a:String, b:Int):Int\n\t\treturn 0;\n}\n";
		for (src in [
			native,
			"class N {\n\t@:native('nativeX')\n\tprivate static function nativeX(a:String, b:Int):Int return 0;\n}\n"
		]) Assert.equals(native, layout(src, 2, 5));
	}

	/** Without the key a run is placed as `metadataInlineMaxWeight` places it: the run of 4 joins its class (4 + 0 within 5). */
	@:pin('control')
	@:killer('M-META-WEIGHT-ZERO-CAPS-ROW')
	public function testNoRunCapJoinsAsBefore(): Void {
		Assert.equals(FINAL_JOINED, layout(FINAL_SPLIT, 0, 5));
		Assert.equals(EXTERN_JOINED, layout(EXTERN_SPLIT, 0, 5));
	}

	/** A lone call metadata (3) over a run cap of 2 takes a line of its own with no line cap set; without the run cap it joins. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-LONE-KEPT', 'M-META-RUN-CAP-UNWEIGHED', 'M-META-RUN-CAP-MEMBER-UNWIRED')
	public function testALoneMetadataOverTheRunCapTakesItsOwnLine(): Void {
		final src: String = 'class C {\n\t@:op(a()) function f():Void g();\n}\n';
		Assert.equals('class C {\n\t@:op(a())\n\tfunction f():Void\n\t\tg();\n}\n', layout(src, 2, 0));
		Assert.equals('class C {\n\t@:op(a()) function f():Void\n\t\tg();\n}\n', layout(src, 0, 0));
	}

	/** An enum constructor and an anon field answer to the same run cap, from a split and from a joined source alike. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-ENUM-UNWIRED', 'M-META-RUN-CAP-ANON-UNWIRED')
	public function testTheRunCapReachesEveryDeclarationSite(): Void {
		final split: String = 'enum E {\n\t@:a\n\t@:b\n\t@:c\n\tA;\n}\n\ntypedef D = {\n\t@:a\n\t@:b\n\t@:c\n\tvar a:Int;\n}\n';
		final joined: String = 'enum E {\n\t@:a @:b @:c A;\n}\n\ntypedef D = {@:a @:b @:c var a:Int;}\n';
		Assert.equals(split, layout(split, 2, 0));
		Assert.equals(split, layout(joined, 2, 0));
		Assert.equals(joined, layout(split, 3, 0));
	}

	/** The plain writer reads the run cap as the trivia writer does. */
	@:pin('control')
	@:killer('M-META-WEIGHT-PLAIN-UNWIRED')
	public function testThePlainWriterBreaksARunOverItsCap(): Void {
		final opt: HxModuleWriteOptions = options();
		opt.metadataRunMaxWeight = 2;
		Assert.equals(EXTERN_SPLIT, HxModuleWriter.write(HaxeModuleParser.parse(EXTERN_JOINED), opt));
	}

	/** The key reaches the writer option from a config; a config without it leaves no cap. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-UNMAPPED')
	public function testTheRunKeyReachesTheWriterOption(): Void {
		Assert.equals(2, HaxeFormatConfigLoader.loadHxFormatJson('{"lineEnds": {"metadataRunMaxWeight": 2}}').metadataRunMaxWeight);
		Assert.equals(0, HaxeFormatConfigLoader.loadHxFormatJson('{"lineEnds": {"metadataType": "fit"}}').metadataRunMaxWeight);
	}

	/** A second write over a capped output changes nothing. */
	@:pin('guard')
	public function testASecondWriteChangesNothing(): Void {
		for (src in [EXTERN_JOINED, FINAL_JOINED]) {
			final once: String = layout(src, 2, 5);
			Assert.equals(once, layout(once, 2, 5));
		}
	}

	/**
	 * A knob that is not `fit` places a run as before whatever the run cap:
	 * `afterLast` keeps the run of 3 on one row, `none` keeps the source.
	 */
	@:pin('control')
	@:killer('M-META-RUN-CAP-NON-FIT-WEIGHED')
	public function testTheRunCapLeavesANonFitKnobAlone(): Void {
		final opt: HxModuleWriteOptions = options();
		opt.metadataRunMaxWeight = 2;
		opt.metadataTypeLineEnd = MetadataLineEndPolicy.AfterLast;
		final row: String = "@:structAccess @:include('x') @:native('ns::x')\nextern class X {}\n";
		for (src in [EXTERN_SPLIT, EXTERN_JOINED]) Assert.equals(row, HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opt));
		opt.metadataTypeLineEnd = MetadataLineEndPolicy.None;
		for (src in [EXTERN_SPLIT, EXTERN_JOINED]) Assert.equals(src, HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opt));
	}

	/** The trivia writer at `Fit` under the run cap `run` and the line cap `line`. */
	private static function layout(src: String, run: Int, line: Int): String {
		final opt: HxModuleWriteOptions = options();
		opt.metadataRunMaxWeight = run;
		opt.metadataInlineMaxWeight = line;
		return HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opt);
	}

	/** The write options with every metadata knob at `Fit`. */
	private static function options(): HxModuleWriteOptions {
		final opt: HxModuleWriteOptions = new HxModuleWriteOptions(HaxeFormat.instance.defaultWriteOptions);
		opt.metadataFunctionLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataTypeLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataVarLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataOtherLineEnd = MetadataLineEndPolicy.Fit;
		return opt;
	}

}
