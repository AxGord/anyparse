package unit.grammar.haxe;

import anyparse.format.comment.CommentLossException;
import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import utest.Assert;
import utest.Test;

using StringTools;

/**
 * Trivia-mode round-trip tests for a comment trailing a ternary OPERAND — the
 * condition (before `?`) and the then-branch (before `:`), the two seams the
 * `@:fmt(captureTernaryTrail)` slots cover.
 *
 * Before the slots existed the condition's comment had no slot at all and the
 * round trip REFUSED the file (`CommentLossException`), while the then-branch's
 * leaked out through the Pratt stash and was re-emitted BELOW the whole
 * statement — reading as a comment on the next line rather than on its branch.
 *
 * A LINE comment forces the broken `cond\n\t? then\n\t: else` shape: `//` runs
 * to the newline, so any glued continuation would comment the rest of the
 * ternary out. A BLOCK comment is inline-safe and leaves the layout to the
 * cascade. A comment on a line of its OWN above the operator, line or block, has
 * slots of its own and forces the broken shape too: nothing else keeps its line.
 */
class HxTernaryCommentWriteTest extends Test {

	private static final forceBuild: Class<HaxeModuleTriviaWriter> = HaxeModuleTriviaWriter;

	/** A ternary cascade with no rule falls back to a break after the operator. */
	private static final EMPTY_CASCADE: String =
		'{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {"maxLineLength": 140, "ternaryExpression": {"rules": []}}}';

	public function testThenBranchLineCommentStaysOnItsBranch(): Void {
		final source: String =
			'class Foo {\n\tfunction bar(a:Bool, b:Int, c:Int):Int {\n\t\treturn a\n\t\t\t? b // then note\n\t\t\t: c;\n\t}\n}';
		Assert.equals('$source\n', roundTrip(source));
	}

	public function testConditionLineCommentStaysOnTheCondition(): Void {
		final source: String =
			'class Foo {\n\tfunction bar(a:Bool, b:Int, c:Int):Int {\n\t\treturn a // cond note\n\t\t\t? b\n\t\t\t: c;\n\t}\n}';
		Assert.equals('$source\n', roundTrip(source));
	}

	/**
	 * A line comment on an operand of an UNBROKEN ternary forces the break: the
	 * `: c` cannot stay on the comment's line. The result is the canonical broken
	 * shape, so a second pass is byte-stable (asserted by the sibling
	 * `testThenBranchLineCommentStaysOnItsBranch` fixture, which IS this output).
	 */
	public function testLineCommentForcesTheTernaryBreak(): Void {
		final source: String = 'class Foo {\n\tfunction bar(a:Bool, b:Int, c:Int):Int {\n\t\treturn a ? b // then note\n\t\t\t: c;\n\t}\n}';
		final expected: String =
			'class Foo {\n\tfunction bar(a:Bool, b:Int, c:Int):Int {\n\t\treturn a\n\t\t\t? b // then note\n\t\t\t: c;\n\t}\n}\n';
		Assert.equals(expected, roundTrip(source));
	}

	/** A block comment is inline-safe — it rides its operand and the ternary stays flat. */
	public function testThenBranchBlockCommentStaysInline(): Void {
		final source: String = 'class Foo {\n\tfunction bar(a:Bool, b:Int, c:Int):Int {\n\t\treturn a ? b /* then */ : c;\n\t}\n}';
		Assert.equals('$source\n', roundTrip(source));
	}

	public function testConditionBlockCommentStaysInline(): Void {
		final source: String = 'class Foo {\n\tfunction bar(a:Bool, b:Int, c:Int):Int {\n\t\treturn a /* cond */ ? b : c;\n\t}\n}';
		Assert.equals('$source\n', roundTrip(source));
	}

	/** A comment-free ternary is untouched — the slots are null and nothing forces a shape. */
	public function testNoCommentUnaffected(): Void {
		final source: String = 'class Foo {\n\tfunction bar(a:Bool, b:Int, c:Int):Int {\n\t\treturn a ? b : c;\n\t}\n}';
		Assert.equals('$source\n', roundTrip(source));
	}

	/**
	 * The condition seam used to have NO capture slot, so the fail-closed
	 * `CommentInventory` guard refused the whole file. It must not refuse any
	 * more — that refusal is what made `fmt` a no-op on such a file.
	 */
	public function testConditionCommentNoLongerRefusesTheRoundTrip(): Void {
		final source: String = 'class Foo {\n\tfunction bar(a:Bool, b:Int, c:Int):Int {\n\t\treturn a // cond note\n\t\t\t? b : c;\n\t}\n}';
		final expected: String =
			'class Foo {\n\tfunction bar(a:Bool, b:Int, c:Int):Int {\n\t\treturn a // cond note\n\t\t\t? b\n\t\t\t: c;\n\t}\n}\n';
		try
			Assert.equals(expected, new HaxeQueryPlugin().writeRoundTrip(source))
		catch (exception: CommentLossException)
			Assert.fail('round trip still refuses: ${exception.comment}');
	}

	/**
	 * The forced `Keep` shape pins its wrapping LOCATION instead of taking the
	 * cascade's answer. Under a `ternaryExpression` config whose rules do not fire
	 * at `exceeds = true`, the cascade falls back to `AfterLast`, whose shape emits
	 * ` ?` BEFORE the break — putting the operator inside the comment
	 * (`return a // why ?`). `BeforeLast` is the only location a line comment
	 * survives, so it is passed explicitly.
	 */
	public function testForcedKeepPinsBeforeLastUnderEmptyCascade(): Void {
		final source: String =
			'class Foo {\n\tfunction bar(a:Bool, b:Int, c:Int):Int {\n\t\treturn a // why\n\t\t\t? b\n\t\t\t: c;\n\t}\n}';
		Assert.equals('$source\n', roundTripWith(source, EMPTY_CASCADE));
	}

	/** A comment on its own line above `?` keeps that line, and the operator stays below it. */
	@:pin('control')
	@:killer('M-TERNARY-COND-OWN-UNCAPTURED')
	public function testOwnLineCommentAboveTheQuestionMark(): Void {
		assertStable(ternary(['a', '// lead', '? b', ': c']));
		assertStable(ternary(['a', '/* lead */', '? b', ': c']));
	}

	/** The same above `:`, where the run closes the then branch's gap. */
	@:pin('control')
	@:killer('M-TERNARY-THEN-OWN-UNCAPTURED')
	public function testOwnLineCommentAboveTheColon(): Void {
		assertStable(ternary(['a', '? b', '// other', ': c']));
		assertStable(ternary(['a', '? b', '/* other */', ': c']));
	}

	@:pin('control')
	@:killer('M-TERNARY-OWN-RUN-FIRST-ONLY')
	public function testRunOfOwnLineCommentsKeepsItsOrder(): Void {
		assertStable(ternary(['a', '// one', '/* two */', '? b', ': c']));
		assertStable(ternary(['a', '? b', '/* one */', '// two', ': c']));
	}

	/** The same-line slot and the own-line slot of one gap are separate: neither takes the other's comment. */
	@:pin('control')
	@:killer('M-TERNARY-OWN-RUN-BEFORE-TRAIL')
	public function testOwnLineCommentBesideASameLineComment(): Void {
		assertStable(ternary(['a // note', '// lead', '? b', ': c']));
		assertStable(ternary(['a', '? b // note', '// other', ': c']));
	}

	/** Both runs take the operators' indent, although only the then branch stands inside the chain's nest. */
	@:pin('control')
	@:killer('M-TERNARY-COND-OWN-UNNESTED')
	public function testOwnLineCommentsInBothGaps(): Void {
		assertStable(ternary(['a', '// lead', '? b', '// other', ': c']));
	}

	/** An own-line comment forces the break: a flat rest of the ternary moves to the broken shape, and stays there. */
	public function testOwnLineCommentForcesTheTernaryBreak(): Void {
		assertStable(ternary(['a', '// lead', '? b : c']), ternary(['a', '// lead', '? b', ': c']));
	}

	/** The forced shape breaks before the operator whatever the config's cascade falls back to, so no operator joins the run. */
	@:pin('control')
	@:killer('M-TERNARY-OWN-RUN-UNFORCED')
	public function testOwnLineCommentPinsTheBreakUnderAnEmptyCascade(): Void {
		for (lines in [
			['a', '// lead', '? b', ': c'],
			['a', '/* lead */', '? b', ': c'],
			['a', '? b', '/* other */', ': c']
		]) {
			final source: String = ternary(lines);
			Assert.equals('$source\n', roundTripWith(source, EMPTY_CASCADE));
		}
	}

	/** Under space indentation the operator's indent is the configured run of spaces, not the tab width. */
	@:pin('control')
	@:killer('M-TERNARY-COND-OWN-TAB-WIDTH')
	public function testOwnLineCommentTakesTheOperatorIndentUnderSpaces(): Void {
		final source: String = ternary(['a', '// lead', '? b', ': c']).replace('\t', '  ');
		Assert.equals('$source\n', roundTripWith(source, '{"indentation": {"character": "  ", "tabWidth": 4}}'));
	}

	/** The same-line slot holds one comment, so a second one beside it moves to its own line. */
	@:pin('control')
	@:killer('M-TERNARY-COND-OWN-UNCAPTURED')
	public function testSecondSameLineBlockCommentMovesToItsOwnLine(): Void {
		assertStable(ternary(['a /* x */ /* y */ ? b : c']), ternary(['a /* x */', '/* y */', '? b', ': c']));
	}

	/** The condition's own operator loop walks the gap first and declines `?`; the run still reaches the ternary. */
	@:pin('control')
	@:killer('M-TERNARY-COND-OWN-UNCAPTURED')
	public function testOwnLineCommentAfterAnInfixCondition(): Void {
		assertStable(ternary(['a && b', '// lead', '? c', ': d']));
	}

	/** The inner ternary's loop walks the gap first and declines `:`; the run still reaches the outer ternary. */
	@:pin('control')
	@:killer('M-TERNARY-THEN-OWN-UNCAPTURED')
	public function testOwnLineCommentAfterANestedTernary(): Void {
		assertStable(ternary(['a', '? b ? c : d', '// other', ': e']));
	}

	/** The fail-closed comment inventory accepts the file: both gaps are captured, so no comment is missing. */
	public function testOwnLineCommentsNoLongerRefuseTheRoundTrip(): Void {
		final source: String = ternary(['a', '// lead', '? b', '// other', ': c']);
		try
			Assert.equals('$source\n', new HaxeQueryPlugin().writeRoundTrip(source))
		catch (exception: CommentLossException)
			Assert.fail('round trip still refuses: ${exception.comment}');
	}

	/** `source` writes as `expected` (itself when omitted), and a second pass changes nothing. */
	private function assertStable(source: String, ?expected: String): Void {
		final first: String = roundTrip(source);
		Assert.equals('${expected ?? source}\n', first);
		Assert.equals(first, roundTrip(first));
	}

	/** A class whose one `return` holds the ternary of `lines`: the first beside `return`, the rest one indent deeper. */
	private function ternary(lines: Array<String>): String {
		return 'class Foo {\n\tfunction bar(a:Bool, b:Int, c:Int):Int {\n\t\treturn ${lines.join('\n\t\t\t')};\n\t}\n}';
	}

	private function roundTrip(source: String): String {
		final ast: anyparse.grammar.haxe.trivia.Pairs.HxModuleT = HaxeModuleTriviaParser.parse(source);
		return HaxeModuleTriviaWriter.write(ast);
	}

	private function roundTripWith(source: String, cfg: String): String {
		final opts: HxModuleWriteOptions = HxWriteOptionsKit.strictJson(cfg);
		final ast: anyparse.grammar.haxe.trivia.Pairs.HxModuleT = HaxeModuleTriviaParser.parse(source);
		return HaxeModuleTriviaWriter.write(ast, opts);
	}

}
