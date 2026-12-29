package unit.grammar.haxe;

import anyparse.grammar.haxe.HxModuleWriteOptions;
import utest.Assert;
import utest.Test;

/**
 * `lineEnds.leftCurlyBeforeHeadComment`: the line comment that closes a construct's head is written after the brace that
 * opens its body (`if (a) { // c`), not above it. Each moved form is also what the writer keeps when the source has it,
 * so one pass settles the file.
 */
@:nullSafety(Strict) final class HxLeftCurlyBeforeHeadCommentTest extends Test {

	private static final ON: String = '{"lineEnds": {"leftCurlyBeforeHeadComment": true}}';

	/** `if`, `else if`, `for`, `while` and `catch`: the comment follows the head's closing paren. */
	@:pin('control')
	@:killer('M-HEADC-GAP-OFF')
	public function testTheBraceMovesBeforeTheCommentOfAParenHead(): Void {
		assertMoves('if (a)');
		assertMoves('if (a) {\n\t\t\tx();\n\t\t} else if (b)');
		assertMoves('for (i in a)');
		assertMoves('while (a)');
		assertMoves('try {\n\t\t\tx();\n\t\t} catch (e:Any)');
	}

	/** `else`, `do` and `try`: the comment follows the keyword itself. */
	@:pin('control')
	@:killer('M-HEADC-KW-OFF')
	public function testTheBraceMovesBeforeTheCommentOfAKeywordHead(): Void {
		assertMoves('if (a) {\n\t\t\tx();\n\t\t} else');
		assertMoves('do', ' while (a);');
		assertMoves('try', ' catch (e:Any) {\n\t\t\tx();\n\t\t}');
	}

	/** The value forms of the same constructs follow the statement ones. */
	@:pin('control')
	@:killer('M-HEADC-GAP-OFF', 'M-HEADC-KW-OFF')
	public function testTheBraceMovesInValuePosition(): Void {
		assertMoves('final v = if (a)', ' else {\n\t\t\tx();\n\t\t};');
		assertMoves('final v = if (a) {\n\t\t\tx();\n\t\t} else', ';');
		assertMoves('final v = try', ' catch (e:Any) {\n\t\t\tx();\n\t\t};');
		assertMoves('final v = try {\n\t\t\tx();\n\t\t} catch (e:Any)', ';');
	}

	/** A signature with and without a return type, a constructor and a local function. */
	@:pin('control')
	@:killer('M-HEADC-FN-SEAM-OFF')
	public function testTheBraceMovesBeforeTheCommentOfASignature(): Void {
		assertMoves('function g()');
		assertMoves('function g(a:Int, b:Int)');
		assertMoves('function g(a:Int):Int');
		for (signature in ['function g()', 'function g(a:Int):Int', 'public function new()']) {
			final moved: String = 'class C {\n\t$signature { // note\n\t\tone();\n\t\ttwo();\n\t}\n}';
			Assert.equals(moved, HxWriteFixture.triviaWrite('class C {\n\t$signature // note\n\t{\n\t\tone();\n\t\ttwo();\n\t}\n}', on()));
			Assert.equals(moved, HxWriteFixture.triviaWrite(moved, on()));
		}
	}

	/** A `switch` opens a case list, not a block, and its brace moves the same way. */
	@:pin('control')
	@:killer('M-HEADC-SWITCH-SEAM-OFF')
	public function testTheBraceMovesBeforeTheCommentOfASwitch(): Void {
		final cases: String = '\n\t\t\tcase 1:\n\t\t\t\tone();\n\t\t}';
		assertWritten('\t\tswitch (a) { // note$cases', '\t\tswitch (a) // note\n\t\t{$cases');
	}

	/** An empty body opens onto two lines: the comment cannot share a line with the closing brace. */
	@:pin('control')
	@:killer('M-HEADC-EMPTY-BODY-KEPT')
	public function testAnEmptyBodyOpensForTheComment(): Void {
		assertWritten('\t\tif (a) { // note\n\t\t}', '\t\tif (a) // note\n\t\t{}');
		assertWritten('\t\tfunction g() { // note\n\t\t}', '\t\tfunction g() // note\n\t\t{}');
	}

	/** Without the key every head keeps its brace below the comment. */
	@:pin('control')
	@:killer('M-HEADC-GAP-KEY-IGNORED', 'M-HEADC-KW-KEY-IGNORED', 'M-HEADC-JOIN-KEY-IGNORED')
	public function testWithoutTheKeyTheBraceStaysBelowTheComment(): Void {
		for (head in [
			'if (a)',
			'if (a) {\n\t\t\tx();\n\t\t} else',
			'function g()',
			'function g(a:Int):Int'
		]) {
			final source: String = inFunction(allman(head));
			Assert.equals(source, HxWriteFixture.triviaWrite(source, HxWriteOptionsKit.strictJson('{}')));
		}
	}

	/** The JSON key reaches the writer's option. */
	@:pin('control')
	@:killer('M-HEADC-KEY-DROPPED')
	public function testTheKeyIsLoaded(): Void {
		Assert.isTrue(on().leftCurlyBeforeHeadComment);
		Assert.isFalse(HxWriteOptionsKit.strictJson('{}').leftCurlyBeforeHeadComment);
	}

	/** A config that puts the brace on a line of its own decides: the comment stays on the head. */
	@:pin('control')
	@:killer('M-HEADC-ALLMAN-BRACE', 'M-HEADC-KW-ALLMAN')
	public function testABraceOnItsOwnLineByPolicyStaysThere(): Void {
		final options: HxModuleWriteOptions = HxWriteOptionsKit.strictJson(
			'{"lineEnds": {"leftCurly": "both", "leftCurlyBeforeHeadComment": true}}'
		);
		for (head in ['if (a)', 'if (a)\n\t\t{\n\t\t\tx();\n\t\t} else', 'function g()']) {
			final written: String = HxWriteFixture.triviaWrite(inFunction(allman(head)), options);
			Assert.isTrue(written.indexOf('// note\n\t\t{\n\t\t\tone();') >= 0, written);
		}
	}

	/** Several comments between the head and the brace stay together where they are. */
	@:pin('control')
	@:killer('M-HEADC-RUN-SPLIT')
	public function testARunOfCommentsIsNotSplit(): Void {
		assertKept('\t\tif (a) // first\n\t\t// second\n\t\t{\n\t\t\tone();\n\t\t\ttwo();\n\t\t}');
		final written: String = HxWriteFixture.triviaWrite(
			inFunction('\t\tfunction g():Int // first\n\t\t// second\n\t\t{\n\t\t\tone();\n\t\t\ttwo();\n\t\t}'), on()
		);
		Assert.isTrue(written.indexOf('// second\n\t\t{\n\t\t\tone();') >= 0, written);
	}

	/** A block comment before the line comment makes a run too; one inside the signature's parens does not. */
	@:pin('control')
	@:killer('M-HEADC-MIXED-RUN-SPLIT')
	public function testABlockCommentBeforeTheLineCommentKeepsBothOnTheHead(): Void {
		assertKept(allman('function g() /* a */'));
		assertKept(allman('function g():Int /* a */'));
		assertMoves('function g(a:Int /* q */)');
	}

	/** A block comment is legal before a brace, so it stays before it. */
	@:pin('control')
	@:killer('M-HEADC-ANY-COMMENT')
	public function testABlockCommentStaysOnTheHead(): Void {
		assertKept('\t\tif (a) /* note */\n\t\t{\n\t\t\tone();\n\t\t\ttwo();\n\t\t}');
	}

	/** The place after the brace holds one comment: with one there already, the head keeps its own. */
	@:pin('control')
	@:killer('M-HEADC-SLOT-TAKEN')
	public function testABraceWithACommentOfItsOwnTakesNoSecond(): Void {
		assertKept('\t\tif (a) // head\n\t\t{ // body\n\t\t\tone();\n\t\t\ttwo();\n\t\t}');
	}

	/** `{}` as a value is an object literal, not a body: its brace opens nothing the comment could describe. */
	@:pin('control')
	@:killer('M-HEADC-GAP-ANY-BODY')
	public function testAnObjectLiteralTakesNoComment(): Void {
		final written: String = HxWriteFixture.triviaWrite(inFunction('\t\tfinal v = if (a) // note\n\t\t{} else null;'), on());
		Assert.isTrue(written.indexOf('if (a) // note\n') >= 0, written);
	}

	/** A comment that was the first line inside the body stays a line of its own under the moved one. */
	@:pin('control')
	@:killer('M-HEADC-GAP-OFF')
	public function testTheBodysOwnFirstCommentKeepsItsLine(): Void {
		assertWritten(
			'\t\tif (a) { // head\n\t\t\t// first step\n\t\t\tone();\n\t\t\ttwo();\n\t\t}',
			'\t\tif (a) // head\n\t\t{\n\t\t\t// first step\n\t\t\tone();\n\t\t\ttwo();\n\t\t}'
		);
	}

	/** A body that loses its braces has none to move: the comment stays on the head. */
	@:pin('guard')
	public function testABodyWithoutBracesKeepsTheCommentOnTheHead(): Void {
		final options: HxModuleWriteOptions = HxWriteOptionsKit.strictJson(
			'{"lineEnds": {"leftCurlyBeforeHeadComment": true}, "whitespace": {"bracesConfig": {"singleStatementBraces": "remove"}}}'
		);
		final written: String = HxWriteFixture.triviaWrite(inFunction('\t\tif (a) // note\n\t\t{\n\t\t\tone();\n\t\t}'), options);
		Assert.equals(inFunction('\t\tif (a) // note\n\t\t\tone();'), written);
		Assert.equals(written, HxWriteFixture.triviaWrite(written, options));
	}

	/** A head that wraps at the line limit wraps as it does with the comment written inside the brace. */
	@:pin('control')
	@:killer('M-HEADC-GAP-OFF')
	public function testAWrappedHeadSettlesInOnePass(): Void {
		final options: HxModuleWriteOptions = HxWriteOptionsKit.strictJson(
			'{"lineEnds": {"leftCurlyBeforeHeadComment": true}, "wrapping": {"maxLineLength": 60}}'
		);
		final head: String = '\t\tif (alphaBetaGamma && deltaEpsilonZeta && etaThetaIota)';
		final body: String = '\n\t\t\tone();\n\t\t\ttwo();\n\t\t}';
		final glued: String = HxWriteFixture.triviaWrite(inFunction('$head { // a note$body'), options);
		Assert.equals(glued, HxWriteFixture.triviaWrite(inFunction('$head // a note\n\t\t{$body'), options));
		Assert.equals(glued, HxWriteFixture.triviaWrite(glued, options));
	}

	private static function on(): HxModuleWriteOptions {
		return HxWriteOptionsKit.strictJson(ON);
	}

	/** `body`, statements of a method, inside the module every fixture shares. */
	private static function inFunction(body: String): String {
		return 'class C {\n\tfunction f() {\n$body\n\t}\n}';
	}

	/** `head` with its comment, and the brace of a two-statement body on the next line. */
	private static function allman(head: String, tail: String = ''): String {
		return '\t\t$head // note\n\t\t{\n\t\t\tone();\n\t\t\ttwo();\n\t\t}$tail';
	}

	private static function assertMoves(head: String, tail: String = ''): Void {
		assertWritten('\t\t$head { // note\n\t\t\tone();\n\t\t\ttwo();\n\t\t}$tail', allman(head, tail));
	}

	/** `source` is written as `expected`, and `expected` as itself. */
	private static function assertWritten(expected: String, source: String): Void {
		Assert.equals(inFunction(expected), HxWriteFixture.triviaWrite(inFunction(source), on()));
		assertKept(expected);
	}

	private static function assertKept(body: String): Void {
		Assert.equals(inFunction(body), HxWriteFixture.triviaWrite(inFunction(body), on()));
	}

}
