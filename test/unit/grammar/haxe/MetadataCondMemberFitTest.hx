package unit.grammar.haxe;

import anyparse.format.MetadataLineEndPolicy;
import anyparse.grammar.haxe.HaxeFormat;
import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import utest.Assert;
import utest.Test;

/**
 * Under the `fit` value of `lineEnds.metadata*` a metadata before a conditional region of whole member declarations
 * keeps its own line: the region is not a conditional modifier, so it never rides the metadata line.
 */
class MetadataCondMemberFitTest extends Test {

	/** A lone metadata before an `#if` / `#else` region of two functions keeps its line. */
	@:pin('control')
	@:killer('M-COND-MEMBER-REGION-GLUES')
	public function testALoneMetadataKeepsItsLineBeforeADeclarationRegion(): Void {
		final src: String = 'class A {\n\t@SuppressWarnings(\'x\')\n\t#if (haxe_ver >= 4.2)\n\tprivate function f():Int\n\t\treturn 1;\n'
			+ '\t#else\n\tprivate function f():Int\n\t\treturn 2;\n\t#end\n}\n';
		Assert.equals(src, fit(src));
	}

	/** A run of two metadata keeps its line before such a region. */
	@:pin('control')
	@:killer('M-COND-MEMBER-REGION-GLUES')
	public function testARunOfMetadataKeepsItsLineBeforeADeclarationRegion(): Void {
		final src: String = 'class A {\n\t@:a @:b\n\t#if sys\n\tfunction f():Void {}\n\t#end\n}\n';
		Assert.equals(src, fit(src));
	}

	/** A region ending in a closed block, and one splicing parallel signatures over a shared body, are declaration regions too. */
	@:pin('control')
	@:killer('M-COND-MEMBER-CLOSED-GLUES', 'M-COND-MEMBER-SPLICE-GLUES')
	public function testEveryRegionFormOfDeclarationsKeepsTheMetadataLine(): Void {
		final src: String =
			'class A {\n\t@:a\n\t#if false {} #end\n\n\t@:a\n\t#if sys function f():Void #else function f(x:Int):Void #end {}\n}\n';
		Assert.equals(src, fit(src));
	}

	/** A modifier region still rides the metadata line, and a declaration region under `none` is byte-inert. */
	@:pin('guard')
	public function testAModifierRegionStillRidesAndNoneIsInert(): Void {
		final glued: String =
			'class A {\n\t@:op(A && B) #if (haxe_ver >= 4.2) extern #else @:extern #end\n\tpublic inline function f():Void {}\n}\n';
		Assert.equals(glued, fit(glued));
		final region: String = 'class A {\n\t@:a\n\t#if sys\n\tfunction f():Void {}\n\t#end\n}\n';
		final opt: HxModuleWriteOptions = new HxModuleWriteOptions(HaxeFormat.instance.defaultWriteOptions);
		Assert.equals(region, HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(region), opt));
	}

	/** A second write over a declaration region's output changes nothing. */
	@:pin('guard')
	public function testASecondWriteChangesNothing(): Void {
		final once: String = fit('class A {\n\t@:a #if sys\n\tfunction f():Void {}\n\t#end\n}\n');
		Assert.equals(once, fit(once));
	}

	/** A modifier between the metadata and a declaration region keeps the metadata on the modifier's line. */
	@:pin('control')
	@:killer('M-COND-MEMBER-REGION-AFTER-MODIFIER-SPLITS')
	public function testAModifierBeforeADeclarationRegionKeepsTheMetadataGlued(): Void {
		final src: String = 'class A {\n\t@:a public\n\t#if sys\n\tfunction f():Void {}\n\t#end\n}\n';
		Assert.equals(src, fit(src));
	}

	private static function fit(src: String): String {
		final opt: HxModuleWriteOptions = new HxModuleWriteOptions(HaxeFormat.instance.defaultWriteOptions);
		opt.lineWidth = 140;
		opt.metadataFunctionLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataTypeLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataVarLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataOtherLineEnd = MetadataLineEndPolicy.Fit;
		return HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opt);
	}

}
