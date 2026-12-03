package unit.grammar.haxe;

import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import utest.Assert;
import utest.Test;

/**
 * A region branch holding only a comment keeps it when a blank line precedes the comment: the parse captures the comment
 * as the branch's trail whether or not a blank separates it from the marker.
 */
final class HxCondBranchCommentAfterBlankTest extends Test {

	public function new(): Void {
		super();
	}

	@:pin('control')
	@:killer('M-BRANCH-TRAIL-BLANK-GATE-ELSE')
	public function testMemberElseKeepsACommentAfterABlank(): Void {
		keeps('class C {\n\t#if php\n\tvar a:Int;\n\t#else\n\n\t// nothing here\n\t#end\n}');
	}

	@:pin('control')
	@:killer('M-BRANCH-TRAIL-BLANK-GATE-IF')
	public function testMemberElseifKeepsACommentAfterABlank(): Void {
		keeps('class C {\n\t#if php\n\tvar a:Int;\n\t#elseif x\n\n\t// nothing here\n\t#end\n}');
	}

	@:pin('control')
	@:killer('M-BRANCH-TRAIL-BLANK-GATE-IF')
	public function testMemberIfKeepsACommentAfterABlank(): Void {
		keeps('class C {\n\t#if php\n\tvar a:Int;\n\n\t// nothing here\n\t#end\n}');
	}

	@:pin('control')
	@:killer('M-BRANCH-TRAIL-BLANK-GATE-ELSE')
	public function testMemberElseBodyKeepsATrailingCommentAfterABlank(): Void {
		keeps('class C {\n\t#if php\n\tvar a:Int;\n\t#else\n\tvar b:Int;\n\n\t// nothing here\n\t#end\n}');
	}

	@:pin('control')
	@:killer('M-BRANCH-TRAIL-BLANK-GATE-ELSE')
	public function testStatementElseKeepsACommentAfterABlank(): Void {
		keeps('class C {\n\tfunction f() {\n\t\t#if php\n\t\tx();\n\t\t#else\n\n\t\t// nothing here\n\t\t#end\n\t}\n}');
	}

	private static function keeps(src: String): Void {
		final opt: HxModuleWriteOptions = HaxeFormatConfigLoader.loadHxFormatJson('{}');
		final out: String = HxWriteFixture.triviaWrite(src, opt);
		Assert.isTrue(out.indexOf('// nothing here') >= 0, out);
	}

}
