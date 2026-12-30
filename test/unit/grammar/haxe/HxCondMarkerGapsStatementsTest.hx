package unit.grammar.haxe;

import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import utest.Assert;
import utest.Test;

/**
 * `emptyLines.conditionalsEmptyLines.membersOnly`: the blank-line counts reach a `#if` region of type members alone, and
 * every marker of a region of statements stays tight, whatever blank lines the source had there.
 */
final class HxCondMarkerGapsStatementsTest extends Test {

	private static final COUNTS: String = '"afterIf":1,"beforeElse":1,"afterElse":1,"beforeEnd":1,"multilineOnly":true';
	private static final EVERYWHERE: String = '{"emptyLines":{"conditionalsEmptyLines":{$COUNTS}}}';
	private static final MEMBERS_ONLY: String = '{"emptyLines":{"conditionalsEmptyLines":{$COUNTS,"membersOnly":true}}}';

	private static final TIGHT_STATEMENTS: String =
		'\tfunction f() {\n\t\t#if a\n\t\tx();\n\t\ty();\n\t\t#elseif b\n\t\tz();\n\t\t#else\n\t\tv();\n\t\tw();\n\t\t#end\n\t}\n';

	private static final SPACED_STATEMENTS: String = '\tfunction f() {\n\t\t#if a\n\n\t\tx();\n\t\ty();\n\n\t\t#elseif b\n\n\t\tz();\n\n'
		+ '\t\t#else\n\n\t\tv();\n\t\tw();\n\n\t\t#end\n\t}\n';

	public function new(): Void {
		super();
	}

	@:pin('control')
	@:killer('M-COND-EMPTY-LINES-MEMBERS-ONLY-UNREAD')
	public function testAStatementRegionStaysTight(): Void {
		final tight: String = 'class C {\n$TIGHT_STATEMENTS}';
		Assert.equals(tight, write(tight, MEMBERS_ONLY));
	}

	@:pin('control')
	@:killer('M-COND-EMPTY-LINES-MEMBERS-ONLY-UNREAD')
	public function testAStatementRegionLosesTheBlanksTheSourceHad(): Void {
		Assert.equals('class C {\n$TIGHT_STATEMENTS}', write('class C {\n$SPACED_STATEMENTS}', MEMBERS_ONLY));
	}

	@:pin('control')
	@:killer('M-COND-EMPTY-LINES-MEMBERS-ONLY-DEFAULT')
	public function testWithoutTheKeyAStatementRegionTakesTheCounts(): Void {
		Assert.equals('class C {\n$SPACED_STATEMENTS}', write('class C {\n$TIGHT_STATEMENTS}', EVERYWHERE));
	}

	@:pin('control')
	@:killer('M-COND-EMPTY-LINES-MEMBERS-ONLY-MEMBERS-LOST')
	public function testAMemberRegionKeepsTheCounts(): Void {
		final tight: String = '\t#if a\n\tvar a:Int;\n\tvar b:Int;\n\t#elseif b\n\tvar c:Int;\n\t#else\n\tvar d:Int;\n\t#end\n';
		final spaced: String =
			'\t#if a\n\n\tvar a:Int;\n\tvar b:Int;\n\n\t#elseif b\n\n\tvar c:Int;\n\n\t#else\n\n\tvar d:Int;\n\n\t#end\n';
		for (head in ['class C', 'interface I', 'abstract A(Int)', 'enum abstract E(Int)'])
			Assert.equals('$head {\n$spaced}', write('$head {\n$tight}', MEMBERS_ONLY));
	}

	@:pin('control')
	@:killer('M-COND-STMT-IF-BODY-MEMBER-GAPS')
	@:killer('M-COND-STMT-ELSEIF-BODY-MEMBER-GAPS')
	@:killer('M-COND-STMT-ELSE-BODY-MEMBER-GAPS')
	public function testAStatementRegionInsideAMemberRegionStaysTight(): Void {
		Assert.equals(
			'class C {\n\t#if m\n\n$TIGHT_STATEMENTS\n\t#else\n\n\tvar d:Int;\n\n\t#end\n}',
			write('class C {\n\t#if m\n$SPACED_STATEMENTS\t#else\n\tvar d:Int;\n\t#end\n}', MEMBERS_ONLY)
		);
	}

	private static function write(src: String, json: String): String {
		final opt: HxModuleWriteOptions = HaxeFormatConfigLoader.loadHxFormatJson(json);
		return HxWriteFixture.triviaWrite(src, opt);
	}

}
