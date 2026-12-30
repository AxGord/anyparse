package unit.grammar.haxe;

import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import utest.Assert;
import utest.Test;

/**
 * The blank lines between a `#if` region's markers and its branch bodies (`emptyLines.conditionalsEmptyLines`): exact
 * counts after `#if` / `#elseif`, before `#elseif` / `#else`, after `#else` and before `#end`, and under `multilineOnly`
 * only for a region one of whose branches spans several lines.
 */
final class HxCondMarkerGapsTest extends Test {

	private static final ELSE_GAPS: String = '{"emptyLines":{"conditionalsEmptyLines":{"beforeElse":1,"afterElse":1}}}';
	private static final IF_GAPS: String = '{"emptyLines":{"conditionalsEmptyLines":{"afterIf":1,"beforeElse":1}}}';
	private static final BEFORE_ELSE: String = '{"emptyLines":{"conditionalsEmptyLines":{"beforeElse":1}}}';

	private static final ALL_GAPS: String =
		'{"emptyLines":{"conditionalsEmptyLines":{"afterIf":1,"beforeElse":1,"afterElse":1,"beforeEnd":1}}}';

	private static final MULTILINE_ONLY: String =
		'{"sameLine":{"functionBody":"same"},"emptyLines":{"conditionalsEmptyLines":{"beforeElse":1,"afterElse":1,"multilineOnly":true}}}';

	public function new(): Void {
		super();
	}

	@:pin('control')
	@:killer('M-MARKER-GAPS-UNDECIDED')
	public function testElseTakesABlankOnEachSide(): Void {
		Assert.equals(
			'class C {\n\t#if a\n\tvar a:Int;\n\n\t#else\n\n\tvar b:Int;\n\t#end\n}',
			write('class C {\n\t#if a\n\tvar a:Int;\n\t#else\n\tvar b:Int;\n\t#end\n}', ELSE_GAPS)
		);
	}

	@:pin('guard')
	public function testTheDefaultsKeepTheMarkersTight(): Void {
		Assert.equals(
			'class C {\n\t#if a\n\tvar a:Int;\n\t#else\n\tvar b:Int;\n\t#end\n}',
			write('class C {\n\t#if a\n\n\tvar a:Int;\n\n\t#else\n\n\tvar b:Int;\n\n\t#end\n}', '{}')
		);
	}

	@:pin('control')
	@:killer('M-COND-EMPTY-LINES-AFTER-IF-UNREAD')
	public function testElseifReadsTheIfKeys(): Void {
		final src: String = 'class C {\n\t#if a\n\tvar a:Int;\n\t#elseif b\n\tvar b:Int;\n\t#else\n\tvar c:Int;\n\t#end\n}';
		Assert.equals(
			'class C {\n\t#if a\n\n\tvar a:Int;\n\n\t#elseif b\n\n\tvar b:Int;\n\n\t#else\n\tvar c:Int;\n\t#end\n}', write(src, IF_GAPS)
		);
	}

	@:pin('control')
	@:killer('M-MARKER-GAP-ELSE-LEAD')
	public function testElseOpensWithItsOwnCount(): Void {
		Assert.equals(
			'class C {\n\t#if a\n\n\tvar a:Int;\n\n\t#else\n\tvar b:Int;\n\t#end\n}',
			write('class C {\n\t#if a\n\tvar a:Int;\n\t#else\n\tvar b:Int;\n\t#end\n}', IF_GAPS)
		);
	}

	@:pin('control')
	@:killer('M-MARKER-GAP-LAST-TRAIL')
	public function testOnlyTheLastBodyClosesBeforeEnd(): Void {
		Assert.equals(
			'class C {\n\t#if a\n\tvar a:Int;\n\n\t#elseif b\n\tvar b:Int;\n\t#end\n}',
			write('class C {\n\t#if a\n\tvar a:Int;\n\t#elseif b\n\tvar b:Int;\n\t#end\n}', BEFORE_ELSE)
		);
	}

	@:pin('control')
	@:killer('M-MARKER-GAPS-UNDECIDED')
	public function testANestedRegionSpacesItsOwnMarkers(): Void {
		final src: String = 'class C {\n\t#if a\n\tvar a:Int;\n\t#if b\n\tvar b:Int;\n\t#else\n\tvar c:Int;\n\t#end\n\t#end\n}';
		Assert.equals(
			'class C {\n\t#if a\n\n\tvar a:Int;\n\t#if b\n\n\tvar b:Int;\n\n\t#else\n\n\tvar c:Int;\n\n\t#end\n\n\t#end\n}',
			write(src, ALL_GAPS)
		);
	}

	@:pin('control')
	@:killer('M-MARKER-GAP-EMPTY-BRANCH')
	public function testAnEmptyBranchTakesTheClosingMarkersCount(): Void {
		Assert.equals(
			'class C {\n\t#if a\n\n\t#else\n\tvar b:Int;\n\t#end\n}',
			write('class C {\n\t#if a\n\t#else\n\tvar b:Int;\n\t#end\n}', BEFORE_ELSE)
		);
	}

	@:pin('control')
	@:killer('M-MARKER-GAP-MULTILINE-ONLY')
	public function testOneLineBranchesStayTight(): Void {
		Assert.equals(
			'class C {\n\t#if a\n\tvar a:Int;\n\t#else\n\tvar b:Int;\n\t#end\n\n\t#if a\n\tfunction f() return x;\n\t#end\n}',
			write(
				'class C {\n\t#if a\n\tvar a:Int;\n\t#else\n\tvar b:Int;\n\t#end\n\n\t#if a\n\tfunction f() return x;\n\t#end\n}',
				MULTILINE_ONLY
			)
		);
	}

	@:pin('control')
	@:killer('M-MARKER-GAP-BODY-ONE-LINE')
	public function testAMultilineBranchSetsTheRegionOff(): Void {
		final src: String = 'class C {\n\t#if a\n\tvar a:Int;\n\t#else\n\tvar b:Int;\n\tvar c:Int;\n\t#end\n\n'
			+ '\t#if a\n\tfunction f() {\n\t\ttrace(1);\n\t}\n\t#else\n\tvar d:Int;\n\t#end\n}';
		Assert.equals(
			'class C {\n\t#if a\n\tvar a:Int;\n\n\t#else\n\n\tvar b:Int;\n\tvar c:Int;\n\t#end\n\n'
			+ '\t#if a\n\tfunction f() {\n\t\ttrace(1);\n\t}\n\n\t#else\n\n\tvar d:Int;\n\t#end\n}',
			write(src, MULTILINE_ONLY)
		);
	}

	@:pin('control')
	@:killer('M-MARKER-GAPS-UNDECIDED')
	public function testAStatementRegionTakesTheGaps(): Void {
		Assert.equals(
			'class C {\n\tfunction f() {\n\t\t#if a\n\t\tx();\n\n\t\t#else\n\n\t\ty();\n\t\t#end\n\t}\n}',
			write('class C {\n\tfunction f() {\n\t\t#if a\n\t\tx();\n\t\t#else\n\t\ty();\n\t\t#end\n\t}\n}', ELSE_GAPS)
		);
	}

	@:pin('control')
	@:killer('M-MARKER-GAP-COMMENT-ONLY')
	public function testACommentOnlyBranchIsTheLastBeforeEnd(): Void {
		final src: String = 'class C {\n\t#if a\n\tvar a:Int;\n\tvar b:Int;\n\t#else\n\t// none\n\t#end\n}';
		Assert.equals(
			'class C {\n\t#if a\n\tvar a:Int;\n\tvar b:Int;\n\t#else\n\t// none\n\n\t#end\n}',
			write(src, '{"emptyLines":{"conditionalsEmptyLines":{"beforeEnd":1}}}')
		);
		Assert.equals('class C {\n\t#if a\n\tvar a:Int;\n\tvar b:Int;\n\n\t#else\n\t// none\n\t#end\n}', write(src, BEFORE_ELSE));
	}

	@:pin('control')
	@:killer('M-MARKER-GAP-COMMENT-TRAIL')
	public function testABranchEndingInACommentClosesAfterIt(): Void {
		Assert.equals(
			'class C {\n\t#if a\n\tvar a:Int;\n\t// c\n\n\t#else\n\tvar b:Int;\n\t#end\n}',
			write('class C {\n\t#if a\n\tvar a:Int;\n\t// c\n\t#else\n\tvar b:Int;\n\t#end\n}', BEFORE_ELSE)
		);
	}

	@:pin('control')
	@:killer('M-MARKER-GAP-COND-TRAIL-HELD')
	public function testANestingConditionalPolicyKeepsTheGaps(): Void {
		final json: String = '{"indentation":{"conditionalPolicy":"alignedIncrease"},'
			+ '"emptyLines":{"conditionalsEmptyLines":{"beforeElse":1,"afterElse":1}}}';
		Assert.equals(
			'class C {\n\t#if a\n\t\tvar a:Int;\n\n\t#else\n\n\t\tvar b:Int;\n\t#end\n}',
			write('class C {\n\t#if a\n\tvar a:Int;\n\t#else\n\tvar b:Int;\n\t#end\n}', json)
		);
		Assert.equals(
			'class C {\n\tfunction f() {\n\t\t#if a\n\t\t\tx();\n\n\t\t#else\n\n\t\t\ty();\n\t\t#end\n\t}\n}',
			write('class C {\n\tfunction f() {\n\t\t#if a\n\t\tx();\n\t\t#else\n\t\ty();\n\t\t#end\n\t}\n}', json)
		);
	}

	private static function write(src: String, json: String): String {
		final opt: HxModuleWriteOptions = HaxeFormatConfigLoader.loadHxFormatJson(json);
		return HxWriteFixture.triviaWrite(src, opt);
	}

}
