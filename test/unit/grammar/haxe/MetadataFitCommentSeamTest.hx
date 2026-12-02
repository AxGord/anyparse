package unit.grammar.haxe;

import anyparse.format.MetadataLineEndPolicy;
import anyparse.grammar.haxe.HaxeFormat;
import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import utest.Assert;
import utest.Test;

/**
 * Under `fit` a comment at the seam between a metadata and the next metadata or the declaration
 * blocks the join there: the metadata keeps its own line and the comment stays where the source has it.
 */
class MetadataFitCommentSeamTest extends Test {

	private static final forceBuild: Class<HaxeModuleTriviaParser> = HaxeModuleTriviaParser;

	/** A line comment on a lone metadata's line keeps the metadata and the comment above the declaration. */
	@:pin('control')
	@:killer('M-META-FIT-TAIL-COMMENT-IGNORED', 'M-TAIL-READ-CLOSE-BLIND')
	public function testASameLineCommentAfterALoneMetadataStays(): Void {
		final src: String = "@:a // c0\nclass X {\n\t@:pin('g') // noqa: c1\n\tfunction f() {}\n\n\t@:pin('g') // c2\n"
			+ '\tpublic function g():Void {}\n\n\t@:a // c3\n\tvar v:Int;\n}\n\nenum E {\n\t@:a // c4\n\tA;\n}\n';
		Assert.equals(src, fit(src, 0));
		Assert.equals(src, fit(src, 5));
	}

	/** A block comment on a lone metadata's line keeps its place as a line comment does. */
	@:pin('control')
	@:killer('M-META-FIT-TAIL-COMMENT-IGNORED', 'M-TAIL-READ-CLOSE-BLIND')
	public function testASameLineBlockCommentAfterALoneMetadataStays(): Void {
		final src: String = "class X {\n\t@:pin('g') /* c */\n\tfunction f() {}\n}\n";
		Assert.equals(src, fit(src, 0));
	}

	/** A comment on its own line between a metadata and the declaration stays there. */
	@:pin('control')
	@:killer('M-META-FIT-GAP-COMMENT-IGNORED')
	public function testAnOwnLineCommentAfterALoneMetadataStays(): Void {
		final src: String = "class X {\n\t@:pin('x')\n\t// noqa: c\n\tfunction f() {}\n\n\t@:pin('x')\n\t/* c */\n\tfunction g() {}\n}\n";
		Assert.equals(src, fit(src, 0));
	}

	/** A comment between two metadata of a run keeps every metadata on its own line. */
	@:pin('control')
	@:killer('M-META-FIT-COMMENT-IGNORED')
	public function testACommentBetweenTwoMetadataStays(): Void {
		final src: String = 'class X {\n\t@:a // c\n\t@:b\n\tfunction f() {}\n\n\t@:a\n\t// c\n\t@:b\n\tfunction g() {}\n}\n';
		Assert.equals(src, fit(src, 0));
	}

	/** The trivia writer with every metadata key at `Fit`, under the weight cap `cap` when it is positive. */
	private static function fit(src: String, cap: Int): String {
		final opt: HxModuleWriteOptions = new HxModuleWriteOptions(HaxeFormat.instance.defaultWriteOptions);
		opt.metadataFunctionLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataTypeLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataVarLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataOtherLineEnd = MetadataLineEndPolicy.Fit;
		if (cap > 0) opt.metadataInlineMaxWeight = cap;
		return HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opt);
	}

}
