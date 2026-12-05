package unit.grammar.haxe;

import utest.Assert;
import utest.Test;

/**
 * `sameLine.expressionIfWithBrackets` gives a value-`if` chain ONE verdict, taken from its head: its `[` branches hug
 * their heads only while every then-branch of the whole chain is a `[`. A then-branch of any other shape (a call, a
 * parenthesised ternary, a metadata-wrapped `[`) makes the whole chain keep the `next` ladder, so no `else if` link
 * below a laddered value glues its own `[`, and the final `else` value takes its own line too. The final `else` value
 * alone may be another shape without refusing the chain (`] else` then that value), which is the reported
 * `Matrix.hor` layout `HxValueIfBracketHugSliceTest` pins.
 *
 * The expected strings are the knob-off ladder (every value on its own line) except for the all-`[` chain, which
 * stays on one line.
 */
@:nullSafety(Strict) final class HxValueIfBracketChainSliceTest extends Test {

	public function new(): Void {
		super();
	}

	/** A parenthesised head value refuses the hug for the `else if (…) [] else [v]` tail too. */
	@:pin('control')
	@:killer('M-BRACKET-CHAIN-LINK-UNMARKED')
	public function testAParenthesisedHeadLaddersTheWholeChain(): Void {
		Assert.equals(body([
			'final cargs: Array<String> = if (h)',
			'\t(v == null ? [q] : [v])',
			'else if (v == null)',
			'\t[]',
			'else',
			'\t[v];'
		]), write('final cargs: Array<String> = if (h) (v == null ? [q] : [v]) else if (v == null) [] else [v];'));
	}

	/** A call head value refuses it the same way. */
	@:pin('control')
	@:killer('M-BRACKET-CHAIN-LINK-UNMARKED')
	public function testACallHeadLaddersTheWholeChain(): Void {
		Assert.equals(
			body(['final c = if (h)', '\tg(v)', 'else if (v == null)', '\t[]', 'else', '\t[v];']),
			write('final c = if (h) g(v) else if (v == null) [] else [v];')
		);
	}

	/** A `[` head over a call in the tail: the head does not hug either, the chain ladders from its first line. */
	@:pin('control')
	@:killer('M-BRACKET-CHAIN-THEN-UNREAD')
	public function testACallInTheTailLaddersTheHeadToo(): Void {
		Assert.equals(
			body(['final c = if (h)', '\t[q]', 'else if (v == null)', '\tg(v)', 'else', '\t[v];']),
			write('final c = if (h) [q] else if (v == null) g(v) else [v];')
		);
	}

	/** A laddered chain puts its final `[` value on its own line as well, never glued to its `else`. */
	@:pin('control')
	@:killer('M-BRACKET-CHAIN-THEN-UNREAD')
	public function testTheFinalBracketOfALadderTakesItsOwnLine(): Void {
		Assert.equals(
			body(['return if (c1)', '\ts1()', 'else if (c2)', '\ts2()', 'else', '\t[name];']),
			write('return if (c1) s1() else if (c2) s2() else [name];')
		);
	}

	/** A metadata-wrapped `[` is not a `[`: it refuses the hug, and the long tail ladders instead of breaking a condition. */
	@:pin('control')
	@:killer('M-BRACKET-CHAIN-LINK-UNMARKED')
	public function testAMetadataWrappedHeadLaddersTheWholeChain(): Void {
		Assert.equals(body([
			'final args: Array<String> = if (lib.version == GIT)',
			'\t@:nullSafety(Off) [GIT, lib.name, lib.git]',
			'else if (lib.version == DEV && lib.path != null)',
			'\t[DEV, lib.name, getLibPath(lib)]',
			'else if (lib.version != null)',
			"\t['install', lib.name, lib.version]",
			'else',
			"\t['install', lib.name];"
		]), write(
			'final args: Array<String> = if (lib.version == GIT) @:nullSafety(Off) [GIT, lib.name, lib.git] '
			+ 'else if (lib.version == DEV && lib.path != null) [DEV, lib.name, getLibPath(lib)] '
			+ "else if (lib.version != null) ['install', lib.name, lib.version] else ['install', lib.name];"
		));
	}

	/** A chain whose every value is a `[` keeps every value on its line. */
	@:pin('guard')
	public function testAnAllBracketChainStaysOnOneLine(): Void {
		final line: String = 'final c = if (h) [q] else if (v == null) [] else [v];';
		Assert.equals(body([line]), write(line));
	}

	/** An all-`[` chain inside a refused link's CONDITION is a chain of its own: the link's refusal stops at its frame. */
	@:pin('control')
	@:killer('M-BRACKET-CHAIN-EXPR-FRAME-KEPT')
	public function testAnAllBracketChainInALinkConditionKeepsItsHug(): Void {
		Assert.equals(body([
			'final n = if (h)',
			'\tg(v)',
			'else if (has(if (a) [1] else [2]))',
			'\t[]',
			'else',
			'\t[v];'
		]), write('final n = if (h) g(v) else if (has(if (a) [1] else [2])) [] else [v];'));
	}

	/** An all-`[` chain inside a call in a refused chain's then-value keeps its own hug. */
	@:pin('guard')
	public function testAnAllBracketChainInACallValueKeepsItsHug(): Void {
		Assert.equals(body([
			'final n = if (h)',
			'\t[q]',
			'else if (c)',
			'\tfoo(if (a) [1] else [2])',
			'else',
			'\t[v];'
		]), write('final n = if (h) [q] else if (c) foo(if (a) [1] else [2]) else [v];'));
	}

	/** An all-`[` chain that IS a refused link's then-value keeps its own hug: the then write clears the link's refusal. */
	@:pin('control')
	@:killer('M-BRACKET-CHAIN-THEN-KEPT')
	public function testAnAllBracketChainAsALinkValueKeepsItsHug(): Void {
		Assert.equals(body([
			'final n = if (h)',
			'\t[q]',
			'else if (c)',
			'\tif (a) [1] else [2]',
			'else',
			'\t[v];'
		]), write('final n = if (h) [q] else if (c) if (a) [1] else [2] else [v];'));
	}

	/** The function body holding `lines`, each written two tabs in. */
	private static function body(lines: Array<String>): String {
		return 'class C {\n\tfunction f() {\n' + lines.map(line -> '\t\t$line').join('\n') + '\n\t}\n}';
	}

	/** `statement` written as the only statement of a function body under the bracket knob and `expressionIf: next`. */
	private static function write(statement: String): String {
		return HxWriteFixture.triviaWrite(
			'class C {\n\tfunction f() {\n\t\t$statement\n\t}\n}',
			'{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {"maxLineLength": 140}, "whitespace": {'
			+ '"typeHintColonPolicy": "after"}, "sameLine": {"expressionIf": "next", "expressionIfWithBrackets": true}}'
		);
	}

}
