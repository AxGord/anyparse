package unit.grammar.haxe;

import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import utest.Assert;
import utest.Test;

/**
 * Source-fidelity polish for conditional-compilation splices:
 *
 *  - ω-postfix-op-space: the gap between a splice-tail operand and its
 *    `#if` operator round-trips verbatim (`f()#if …` stays glued,
 *    `f() #if …` keeps its space) via the `opSpaceBefore` synth slot.
 *  - ω-cond-end-call-glue: a call whose callee ends with `#end`
 *    (`#if a X #elseif b Y #end (args)`) keeps the space before the
 *    open paren instead of the tight `callee(` glue.
 */
@:nullSafety(Strict) final class HxCondSpliceFidelitySliceTest extends Test {

	public function new(): Void {
		super();
	}

	public function testGluedSpliceTailStaysGlued(): Void {
		final src: String = 'class C {\n\tfunction f() {\n\t\tfinal w:Int = totalWidth()#if mobile - 120 #end;\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}

	public function testSpacedSpliceTailKeepsSpace(): Void {
		final src: String = 'class C {\n\tfunction f() {\n\t\tfinal w:Int = totalWidth() #if mobile - 120 #end;\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}

	public function testCondEndCalleeKeepsSpaceBeforeCallParen(): Void {
		final src: String = 'class C {\n\tfunction f() {\n'
			+ "\t\tvar process = #if sys new sys.io.Process #elseif nodejs js.node.ChildProcess.spawn #end ('curl', []);\n\t}\n}";
		Assert.equals(src, triviaWrite(src));
	}

	/**
	 * A `#if … #end` region wrapping switch `case` labels, with the shared body after `#end`, is an arm of the switch
	 * (`HxSwitchCase.CondSpliceCase`), so its `#if` marker stands at the case-list indent beside the verbatim
	 * `case` / `#else` / `#end` lines. Fork-parity: haxe-formatter emits `#if` at the case-list level.
	 */
	public function testSwitchCaseLabelSpliceIfMarkerAtCaseListLevel(): Void {
		final src: String = 'class C {\n\tfunction f(x) {\n\t\tswitch (x) {\n\t\t\tcase A:\n\t\t\t\tg();\n\t\t\t#if flag\n\t\t\tcase B:\n'
			+ '\t\t\t#else\n\t\t\tcase D:\n\t\t\t#end\n\t\t\t\th();\n\t\t}\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}


	/**
	 * A dangling-else token-splice (fragment is a statement head, not
	 * `case` clauses) keeps its `#if` at the enclosing statement indent.
	 */
	public function testDanglingElseSpliceIfMarkerStaysAtStatementLevel(): Void {
		final src: String =
			'class C {\n\tfunction f(file) {\n\t\t#if share\n\t\tif (file != null) upload(file); else\n\t\t#end\n\t\tsendForm();\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}

	private inline function triviaWrite(src: String): String {
		return HxWriteFixture.triviaWrite(src, HaxeFormatConfigLoader.loadHxFormatJson('{}'));
	}

}
