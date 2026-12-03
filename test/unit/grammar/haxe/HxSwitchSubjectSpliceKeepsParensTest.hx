package unit.grammar.haxe;

import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import utest.Assert;
import utest.Test;

/**
 * `switchSubjectParens: "remove"` must keep the parens of a reification
 * splice subject: a bare `switch $x {` reads as the reification `$x{...}`,
 * so a macro-quoted `switch ($x) {` would no longer build.
 */
@:nullSafety(Strict)
final class HxSwitchSubjectSpliceKeepsParensTest extends Test {

	private static final REMOVE: HxModuleWriteOptions = HxWriteOptionsKit.forkWith(edited -> edited.dropSwitchSubjectParens = true);

	public function new(): Void {
		super();
	}

	/** `macro switch ($x) {` keeps its parens under "remove". */
	@:pin('control')
	@:killer('M-SWITCH-SUBJECT-IDENT-SPLICE-STRIPPED')
	public function testIdentSpliceKeepsParens(): Void {
		Assert.equals(quoted("($x)"), writeRemove(quoted("($x)")));
	}

	/** `macro switch ($e{x}) {` keeps its parens under "remove". */
	@:pin('control')
	@:killer('M-SWITCH-SUBJECT-REIF-SPLICE-STRIPPED')
	public function testReifSpliceKeepsParens(): Void {
		Assert.equals(quoted("($e{x})"), writeRemove(quoted("($e{x})")));
	}

	/** `macro switch (${e}) {` keeps its parens under "remove". */
	@:pin('control')
	@:killer('M-SWITCH-SUBJECT-BLOCK-SPLICE-STRIPPED')
	public function testBlockSpliceKeepsParens(): Void {
		Assert.equals(quoted("(${e})"), writeRemove(quoted("(${e})")));
	}

	/** A plain subject still strips in the same position. */
	public function testPlainSubjectInMacroStillStrips(): Void {
		Assert.equals(quoted('v'), writeRemove(quoted('(v)')));
	}

	private inline function writeRemove(src: String): String {
		final opts: HxModuleWriteOptions = REMOVE;
		return HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opts);
	}

	private static function quoted(subject: String): String {
		return 'class C {\n\tfunction f() {\n\t\treturn macro switch $subject {\n\t\t\tcase _: a;\n\t\t};\n\t}\n}\n';
	}

}
