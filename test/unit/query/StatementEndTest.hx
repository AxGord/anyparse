package unit.query;

import anyparse.query.ParseGate;
import anyparse.query.QueryNode;
import anyparse.query.StatementEnd;
import anyparse.runtime.Span;

using StringTools;

/** `StatementEnd`: which statements must close on a token of their own, and which of them lack one. */
@:nullSafety(Strict) final class StatementEndTest extends Test {

	/** Code closes on the terminator or on the brace that needs none after it, whatever comment follows, and on no other text. */
	@:pin('control')
	@:killer('M-STATEMENT-END-COMMENT-READ')
	public function testCodeClosesOnTheTerminatorOrTheBrace(): Void {
		for (text in ['return a;', 'switch x {}', 'return a; // }', 'return switch x {} /* a */']) Assert.isTrue(closes(text), text);
		for (text in ['return a', 'return a // ;', "return '}'", 'return f(;)', '']) Assert.isFalse(closes(text), text);
	}

	/** Two stretches of code end together when their last token is one, the trivia after it aside. */
	public function testTwoSpansEndTogetherOnOneToken(): Void {
		final source: String = 'return a /* b */ ;';
		final ends: StatementEnd = new StatementEnd(source, new HaxeQueryPlugin());
		Assert.isTrue(ends.endTogether(new Span(0, 8), new Span(7, 17)));
		Assert.isFalse(ends.endTogether(new Span(0, 18), new Span(7, 17)));
		Assert.isFalse(ends.endTogether(new Span(8, 9), new Span(8, 9)), 'no code in either');
		Assert.isTrue(ends.endTogether(new Span(0, 7), new Span(0, 6)), 'the first token of the source');
	}

	/** A block, a switch arm, a lambda's block and the expression body of a declared function each hold such statements. */
	@:pin('control')
	@:killer('M-STATEMENT-END-ARM-BODY-UNREAD', 'M-STATEMENT-END-EXPRESSION-BODY-UNREAD')
	public function testAStatementNothingClosesIsFoundWhereverAListHoldsIt(): Void {
		Assert.same(['return 1'], open('function f() { return 1 }'));
		Assert.same(['a()'], open('function f() { { a() } b(); }'));
		Assert.same(['a()'], open('function f() { switch x { case 1: a() case _: } }'));
		Assert.same(['b()'], open('function f() { final g = () -> { b() } }'));
		Assert.same(['return 1'], open('function f() return 1'));
		Assert.same(['if (x) return 1'], open('function f() { if (x) return 1 b(); }'), 'the whole statement, once');
	}

	/** What the compiler takes is not open: a pattern, a guard, a branch, an argument, a value a brace ends. */
	@:pin('control')
	@:killer('M-STATEMENT-END-PATTERN-AS-STATEMENT')
	public function testWhatTheCompilerTakesIsNotOpen(): Void {
		Assert.same([], open('function f() { switch x { case A(1), B if (c): a(); case _: } }'));
		Assert.same([], open('function f() { if (x) return 1 else return 2; }'));
		Assert.same([], open('function f() { g(function() return 1); }'));
		Assert.same([], open('function f() { return switch x { case _: 1; } }'));
		Assert.same([], open('function f() return switch x { case _: 1; }'));
	}

	/** A terminator after a region closes the last statement of each of its branches; without one each branch closes its own. */
	@:pin('control')
	@:killer('M-STATEMENT-END-REGION-TERMINATOR-UNREAD', 'M-STATEMENT-END-REGION-JUDGED')
	public function testATerminatorAfterARegionClosesItsBranches(): Void {
		Assert.same([], open('function f() { #if js a() #else b() #end; }'));
		Assert.same(['b()'], open('function f() { #if js a(); #else b() #end }'));
		Assert.same([], open('function f() { if (x) a(); else #if js b(); #else c(); #end }'), 'a statement that ends in a region');
	}

	/** Reified code is no code of this program, and a hole of a literal is one token with the literal. */
	@:pin('control')
	@:killer('M-STATEMENT-END-REIFICATION-WALKED', 'M-STATEMENT-END-HOLE-JUDGED')
	public function testReificationAndTheHolesOfALiteralAreNotJudged(): Void {
		Assert.same([], open('function f() { final e = macro { a() }; }'));
		Assert.same([], open("function f() { g('${switch x { case _: 1; }}'); }"));
	}

	private static function closes(text: String): Bool {
		return new StatementEnd(text, new HaxeQueryPlugin()).closes(new Span(0, text.length));
	}

	/** The code of each open statement of the member `text`. */
	private static function open(text: String): Array<String> {
		final source: String = 'class A { $text }';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = ParseGate.parseOrNull(plugin, source) ?? throw 'does not parse: $text';
		return [ for (statement in new StatementEnd(source, plugin).open(tree)) {
			final span: Null<Span> = statement.span;
			if (span != null) source.substring(span.from, span.to).trim();
		} ];
	}

}
