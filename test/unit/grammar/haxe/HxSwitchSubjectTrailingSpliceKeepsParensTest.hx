package unit.grammar.haxe;

import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import utest.Assert;
import utest.Test;

/**
 * `switchSubjectParens: "remove"` must keep the parens of a subject whose LAST token is a bare `$ident`
 * splice: `switch a + $x {` reads as the reification `$x{...}` inside a `macro` quote. A subject that
 * closes with a token (call, index, parens, `$e{x}`, `++`) still strips.
 */
@:nullSafety(Strict) final class HxSwitchSubjectTrailingSpliceKeepsParensTest extends Test {

	private static final REMOVE: HxModuleWriteOptions = HxWriteOptionsKit.forkWith(edited -> edited.dropSwitchSubjectParens = true);

	public function new(): Void {
		super();
	}

	/** `(a + $x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-NOT-FOUND')
	public function testBinaryRightSpliceKeepsParens(): Void {
		keeps("(a + $x)");
	}

	/** `(!$x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-NO-DESCENT')
	public function testPrefixOperandSpliceKeepsParens(): Void {
		keeps("(!$x)");
	}

	/** `(a ? b : $x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-LAST-ARG-ONLY')
	public function testTernaryElseSpliceKeepsParens(): Void {
		keeps("(a ? b : $x)");
	}

	/** `(a = $x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-NO-DESCENT')
	public function testAssignRightSpliceKeepsParens(): Void {
		keeps("(a = $x)");
	}

	/** `(untyped $x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-LAST-ARG-ONLY')
	public function testUntypedSpliceKeepsParens(): Void {
		keeps("(untyped $x)");
	}

	/** `(if (a) b else $x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-IF-ELSE-UNREAD')
	public function testIfElseSpliceKeepsParens(): Void {
		keeps("(if (a) b else $x)");
	}

	/** A subject closing with a token strips, though a splice sits inside it. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-PAREN-OPEN')
	public function testClosedTailStillStrips(): Void {
		for (subject in [
			"a + f($x)",
			"a + b[$x]",
			"a + $x.y",
			"a + $e{x}",
			"a + ${e}",
			"$x++",
			"a + (b + $x)"
		]) Assert.equals(quoted(subject), writeRemove(quoted('($subject)')), subject);
	}

	/** `(for (i in a) $x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-FOR-UNREAD')
	public function testForBodySpliceKeepsParens(): Void {
		keeps("(for (i in a) $x)");
	}

	/** `(while (a) $x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-WHILE-UNREAD')
	public function testWhileBodySpliceKeepsParens(): Void {
		keeps("(while (a) $x)");
	}

	/** `((a) -> $x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-THIN-LAMBDA-UNREAD')
	public function testThinParenLambdaBodySpliceKeepsParens(): Void {
		keeps("((a) -> $x)");
	}

	/** `((a, b) => $x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-PAREN-LAMBDA-UNREAD')
	public function testParenLambdaBodySpliceKeepsParens(): Void {
		keeps("((a, b)=>$x)");
	}

	/** `(function() return $x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-FN-UNREAD')
	public function testFunctionBodySpliceKeepsParens(): Void {
		keeps("(function() return $x)");
	}

	/** `(@:m $x)` keeps its parens. */
	@:pin('control')
	@:killer('M-SUBJECT-SPLICE-TAIL-META-UNREAD')
	public function testMetaExprSpliceKeepsParens(): Void {
		keeps("(@:m $x)");
	}

	private inline function writeRemove(src: String): String {
		final opts: HxModuleWriteOptions = REMOVE;
		return HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opts);
	}

	private function keeps(subject: String): Void {
		Assert.equals(quoted(subject), writeRemove(quoted(subject)), subject);
	}

	private static function quoted(subject: String): String {
		return 'class C {\n\tfunction f() {\n\t\treturn macro switch $subject {\n\t\t\tcase _: a;\n\t\t};\n\t}\n}\n';
	}

}
