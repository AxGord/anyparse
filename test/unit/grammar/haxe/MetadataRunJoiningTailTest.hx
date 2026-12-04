package unit.grammar.haxe;

import anyparse.format.MetadataLineEndPolicy;
import anyparse.grammar.haxe.HaxeFormat;
import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import utest.Assert;
import utest.Test;

/**
 * `lineEnds.metadataRunMaxWeight` weighs only the tail of a `fit` run that joins the declaration's line: the
 * metadata after the last one that takes a line of its own (wider than `metadataInlineMaxLength`, complex, or
 * inside a `#if` region). A light tail under a long metadata joins its declaration; a run that joins whole and
 * weighs over the cap still goes one per line.
 */
class MetadataRunJoiningTailTest extends Test {

	private static final forceBuild: Class<HaxeModuleTriviaParser> = HaxeModuleTriviaParser;

	/** A tail of one under two wide metadata joins the class. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-WHOLE-RUN')
	public function testATailUnderWideMetadataJoins(): Void {
		final split: String =
			'@:access(openfl.display.Stage)\n@:access(openfl.events.UncaughtErrorEvents)\n@:nullSafety\nfinal class A {}\n';
		final want: String = '@:access(openfl.display.Stage)\n@:access(openfl.events.UncaughtErrorEvents)\n@:nullSafety final class A {}\n';
		for (src in [split, want]) Assert.equals(want, layout(src));
	}

	/** A short metadata after a wide one joins, the short one before the wide one keeps its own line. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-WHOLE-RUN')
	public function testATailAfterAWideMetadataJoins(): Void {
		final joined: String =
			'@:nullSafety(Strict) @:access(a.b.LongerThanThirtyTwoChars) @:timeout(5000) final class T {\n\tvar a:Int;\n}\n';
		final want: String =
			'@:nullSafety(Strict)\n@:access(a.b.LongerThanThirtyTwoChars)\n@:timeout(5000) final class T {\n\tvar a:Int;\n}\n';
		for (src in [joined, want]) Assert.equals(want, layout(src));
	}

	/** A metadata inside a `#if` region is no part of the joining tail. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-WHOLE-RUN')
	public function testAConditionalMetadataIsNotWeighed(): Void {
		final want: String = "#if windows\n@:cppFileCode('...')\n#end\n@:nullSafety(Strict) final class X {\n\tvar a:Int;\n}\n";
		final split: String = "#if windows\n@:cppFileCode('...')\n#end\n@:nullSafety(Strict)\nfinal class X {\n\tvar a:Int;\n}\n";
		for (src in [want, split]) Assert.equals(want, layout(src));
	}

	/** A run that joins whole and weighs over the cap goes one per line. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-ROW-KEPT')
	public function testAWholeJoiningRunOverTheCapGoesOnePerLine(): Void {
		final split: String = "@:structAccess\n@:include('memory')\n@:native('x')\nextern class B {}\n";
		for (src in [split, "@:structAccess @:include('memory') @:native('x') extern class B {}\n"]) Assert.equals(split, layout(src));
	}

	/** A lone light metadata stays on its function's line. */
	@:pin('guard')
	public function testALoneLightMetadataStaysJoined(): Void {
		final want: String = "class C {\n\t@:from public static inline function f(v:Int):String\n\t\treturn '$v';\n}\n";
		for (src in [
			want,
			"class C {\n\t@:from\n\tpublic static inline function f(v:Int):String return '$v';\n}\n"
		]) Assert.equals(want, layout(src));
	}

	/** The trivia writer under the line's config: `fit` on types and functions, width 32, line weight 5, run weight 2. */
	private static function layout(src: String): String {
		final opt: HxModuleWriteOptions = new HxModuleWriteOptions(HaxeFormat.instance.defaultWriteOptions);
		opt.metadataTypeLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataFunctionLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataInlineMaxLength = 32;
		opt.metadataInlineMaxWeight = 5;
		opt.metadataRunMaxWeight = 2;
		return HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opt);
	}

}
