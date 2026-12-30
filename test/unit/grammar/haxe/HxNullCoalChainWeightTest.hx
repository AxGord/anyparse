package unit.grammar.haxe;

import anyparse.grammar.haxe.HaxeFormat;
import utest.Assert;
import utest.Test;

using StringTools;

/**
 * The two weight caps of a `??` chain that breaks under `fillSimpleRuns`: `wrapping.opNullCoalChainMaxWeight` lets the operands
 * after the first share a continuation line while their summed weight stays within it (`?? index ?? over(…)`), and
 * `wrapping.opNullCoalChainLightTailMaxWeight` lets a last line no heavier than it ride the closing line of the multi-line
 * operand before it (`}) ?? body`). `0`, the default of both, keeps one operand per line.
 */
@:nullSafety(Strict) final class HxNullCoalChainWeightTest extends Test {

	/** The line limit of every fixture. */
	private static final WIDTH: Int = 60;

	/** What a statement's line takes before its text: two indents of four columns. */
	private static final INDENT: Int = 8;

	/** An operand that is multi-line whatever its width. */
	private static final BLOCK: String = 'pick(x -> {\n\t\t\ttrace(x);\n\t\t\treturn x;\n\t\t})';

	/** `BLOCK` on a continuation line of the chain. */
	private static final NESTED_BLOCK: String = 'pick(x -> {\n\t\t\t\ttrace(x);\n\t\t\t\treturn x;\n\t\t\t})';

	/** A plain operand and a call of weight 4, after a head call. */
	private static final WEIGHED: Array<String> = ['firstLookup(plugin)', 'index', 'over([{a: b, c: d}], plugin)'];

	/** `WEIGHED` with the two operands after the head on one line. */
	private static final SHARED: String = 'return firstLookup(plugin)\n\t\t\t?? index ?? over([{a: b, c: d}], plugin);';

	/** `WEIGHED` with one operand per line. */
	private static final LADDER: String = 'return firstLookup(plugin)\n\t\t\t?? index\n\t\t\t?? over([{a: b, c: d}], plugin);';

	/** A call that no continuation line holds. */
	private static final TOO_WIDE: String = 'pick(firstArgumentThatIsLong, secondArgumentThatIsLong)';

	/** `TOO_WIDE` broken on a continuation line of the chain. */
	private static final TOO_WIDE_BROKEN: String = 'pick(\n\t\t\t\tfirstArgumentThatIsLong,\n\t\t\t\tsecondArgumentThatIsLong\n\t\t\t)';

	public function new(): Void {
		super();
	}

	/** Operands whose weights sum to the cap share the continuation line; one less and each takes its own. */
	@:pin('control')
	@:killer('M-CHAIN-WEIGHT-RUNS-NONE', 'M-CHAIN-WEIGHT-CAP-EXCLUSIVE', 'M-NULLCOAL-WEIGHT-UNREAD')
	public function testOperandsWithinTheCapShareALine(): Void {
		assertWrites(SHARED, WEIGHED, 5, 0);
		assertWrites(LADDER, WEIGHED, 4, 0);
	}

	/** The writer of a module parsed without trivia weighs the same operands. */
	@:pin('control')
	@:killer('M-CHAIN-WEIGHT-RUNS-NONE')
	public function testThePlainWriterReadsTheCaps(): Void {
		final src: String = HxWriteFixture.statementBody('return ${WEIGHED.join(' ?? ')};');
		Assert.equals(HxWriteFixture.statementBody(SHARED), HxWriteFixture.plainWrite(src, caps(5, 0)));
	}

	/** The head line keeps the first operand alone, whatever the cap would admit beside it. */
	@:pin('control')
	@:killer('M-CHAIN-WEIGHT-HEAD-JOINS')
	public function testTheHeadLineTakesNoOperandByWeight(): Void {
		assertWrites(SHARED, WEIGHED, 99, 0);
	}

	/** A shared line must fit, the chain's last one with the `;` after it: one column more and each operand keeps its line. */
	@:pin('control')
	@:killer('M-CHAIN-RUN-UNFITTED')
	public function testTheSharedLineMustFit(): Void {
		final wide: String = 'fallbackIndexOfTheWholeTree';
		final ending: Array<String> = ['firstLookup(plugin)', wide];
		assertWrites('return firstLookup(plugin)\n\t\t\t?? $wide ?? over(plugin1);', ending.concat(['over(plugin1)']), 5, 0);
		assertWrites('return firstLookup(plugin)\n\t\t\t?? $wide\n\t\t\t?? over(plugin12);', ending.concat(['over(plugin12)']), 5, 0);
		final heavy: String = 'last(over([{a: b, c: d}], plugin))';
		final inner: Array<String> = ending.concat(['over(plugin12)', heavy]);
		assertWrites('return firstLookup(plugin)\n\t\t\t?? $wide ?? over(plugin12)\n\t\t\t?? $heavy;', inner, 5, 0);
	}

	/**
	 * An operand that renders on several lines shares none by weight, neither as the first of a line nor after another, and its own
	 * weight does not count against the line below it.
	 */
	@:pin('control')
	@:killer('M-CHAIN-WEIGHT-MULTILINE-JOINS', 'M-CHAIN-WEIGHT-MULTILINE-COUNTS')
	public function testAMultiLineOperandKeepsItsLines(): Void {
		assertWrites('return first(plugin)\n\t\t\t?? $NESTED_BLOCK\n\t\t\t?? b;', ['first(plugin)', BLOCK, 'b'], 99, 0);
		assertWrites('return first(plugin)\n\t\t\t?? a\n\t\t\t?? $NESTED_BLOCK\n\t\t\t?? b;', ['first(plugin)', 'a', BLOCK, 'b'], 99, 0);
		final below: Array<String> = ['first(plugin)', BLOCK, 'b', 'other(c)'];
		assertWrites('return first(plugin)\n\t\t\t?? $NESTED_BLOCK\n\t\t\t?? b ?? other(c);', below, 6, 0);
	}

	/**
	 * A light last operand rides the closing line of a block operand, at the head of the chain and on a continuation line; an
	 * argument after the block may stand on that line too.
	 */
	@:pin('control')
	@:killer('M-CHAIN-TAIL-RIDE-NONE', 'M-NULLCOAL-TAIL-WEIGHT-UNREAD', 'M-CHAIN-WEIGHTS-TAIL-UNGATED')
	public function testALightTailRidesTheClosingLine(): Void {
		assertWrites('return $BLOCK ?? body;', [BLOCK, 'body'], 0, 1);
		assertWrites('return first(plugin)\n\t\t\t?? $NESTED_BLOCK ?? body;', ['first(plugin)', BLOCK, 'body'], 0, 1);
		final more: String = 'pick(x -> {\n\t\t\ttrace(x);\n\t\t\treturn x;\n\t\t}, more)';
		assertWrites('return $more ?? body;', [more, 'body'], 0, 1);
	}

	/** An operand that breaks only because it does not fit its line closes the same way, on the first write as on the next. */
	@:pin('control')
	@:killer('M-CHAIN-TAIL-RIDE-NONE')
	public function testATailRidesACallBrokenByWidth(): Void {
		final operands: Array<String> = ['pick(firstArgument, secondArgument, thirdArgument, fourth)', '[]'];
		assertWrites('return pick(\n\t\t\tfirstArgument, secondArgument, thirdArgument,\n\t\t\tfourth\n\t\t) ?? [];', operands, 0, 1);
	}

	/** An operand that stays on one line has no closing line to ride: the chain breaks at its operator. */
	@:pin('control')
	@:killer('M-CHAIN-TAIL-FLAT-HOST-RIDES')
	public function testATailAfterAFittingCallBreaks(): Void {
		final operands: Array<String> = ['pick(firstArgument, secondArgument, third)', 'fallback'];
		assertWrites('return pick(firstArgument, secondArgument, third)\n\t\t\t?? fallback;', operands, 0, 1);
		final three: Array<String> = ['pick(first)', 'pick(firstArgument, secondArgument)', 'e'];
		assertWrites('return pick(first)\n\t\t\t?? pick(firstArgument, secondArgument)\n\t\t\t?? e;', three, 0, 1);
	}

	/** A last line heavier than the cap keeps its own line, a call as two plain operands. */
	@:pin('control')
	@:killer('M-CHAIN-TAIL-WEIGHT-IGNORED')
	public function testAHeavierTailBreaks(): Void {
		assertWrites('return $BLOCK\n\t\t\t?? other(b);', [BLOCK, 'other(b)'], 0, 1);
		assertWrites('return $BLOCK\n\t\t\t?? a ?? b;', [BLOCK, 'a', 'b'], 0, 1);
		assertWrites('return $BLOCK ?? a ?? b;', [BLOCK, 'a', 'b'], 0, 2);
	}

	/** The closing line must fit with the `;` after it: one column past the limit breaks. */
	@:pin('control')
	@:killer('M-CHAIN-TAIL-UNPROBED')
	public function testTheClosingLineMustFit(): Void {
		final widest: String = ''.rpad('a', WIDTH - INDENT - '}) ?? ;'.length);
		assertWrites('return $BLOCK ?? $widest;', [BLOCK, widest], 0, 1);
		assertWrites('return $BLOCK\n\t\t\t?? ${widest}a;', [BLOCK, '${widest}a'], 0, 1);
	}

	/** A method chain broken at its links ends deeper than it starts, so nothing rides its last line. */
	@:pin('control')
	@:killer('M-CHAIN-TAIL-NO-CLOSER')
	public function testAnOperandClosingDeeperTakesNoTail(): Void {
		final operands: Array<String> = ['first.second(aaaaaaaaaaaa).third(bbbbbbbbbbbbb).fourth(ccccccccc)', '[]'];
		final links: String = 'first.second(aaaaaaaaaaaa)\n\t\t\t.third(bbbbbbbbbbbbb)\n\t\t\t.fourth(ccccccccc)';
		assertWrites('return $links\n\t\t\t?? [];', operands, 0, 1);
	}

	/** An operand that shared a line by weight may still fit a line of its own, so the tail after it breaks. */
	@:pin('control')
	@:killer('M-CHAIN-TAIL-SHARED-LINE')
	public function testAnOperandOfASharedLineTakesNoTail(): Void {
		final call: String = 'bbbbbbbbbbbbbb(ccccccccccccccccc, ddd)';
		final operands: Array<String> = ['first(p)', 'aaaaaaa', call, 'e'];
		assertWrites('return first(p)\n\t\t\t?? aaaaaaa\n\t\t\t?? $call\n\t\t\t?? e;', operands, 4, 1);
	}

	/** A multi-line last operand never rides, whatever the cap. */
	@:pin('control')
	@:killer('M-CHAIN-TAIL-MULTILINE-RIDES')
	public function testAMultiLineTailBreaks(): Void {
		assertWrites('return $BLOCK\n\t\t\t?? $NESTED_BLOCK;', [BLOCK, BLOCK], 0, 99);
	}

	/** Both caps are off by default, and an absent key writes what `0` writes. */
	@:pin('control')
	@:killer('M-NULLCOAL-WEIGHT-DEFAULT-ON', 'M-NULLCOAL-TAIL-WEIGHT-DEFAULT-ON')
	public function testZeroIsTheDefault(): Void {
		Assert.equals(0, HaxeFormat.instance.defaultWriteOptions.opNullCoalChainMaxWeight);
		Assert.equals(0, HaxeFormat.instance.defaultWriteOptions.opNullCoalChainLightTailMaxWeight);
		final below: String = 'return $BLOCK\n\t\t\t?? body;';
		assertWrites(LADDER, WEIGHED, 0, 0);
		assertWrites(below, [BLOCK, 'body'], 0, 0);
		for (kept in [LADDER, below]) {
			final src: String = HxWriteFixture.statementBody(kept);
			Assert.equals(src, HxWriteFixture.triviaWrite(src, document('')));
		}
	}

	/** The caps belong to `??`: an `&&` chain under the same cascade keeps a call on its own line and nothing on a closing line. */
	@:pin('control')
	@:killer('M-BOOL-CHAIN-WEIGHED')
	public function testABoolChainReadsNoCap(): Void {
		assertWrites(LADDER.replace('??', '&&'), WEIGHED, 5, 1, '&&');
		assertWrites('return $BLOCK\n\t\t\t&& body;', [BLOCK, 'body'], 5, 1, '&&');
	}

	/** A chain with a comment keeps the breaks of its source, whatever the caps say. */
	@:pin('guard')
	public function testACommentedChainKeepsItsBreaks(): Void {
		final src: String = HxWriteFixture.statementBody('return first // why\n\t\t\t?? index\n\t\t\t?? over(plugin);');
		Assert.equals(src, HxWriteFixture.triviaWrite(src, caps(5, 1)));
	}

	/** Each continuation line is weighed on its own: what does not fit beside a full line starts the next one. */
	@:pin('control')
	@:killer('M-CHAIN-WEIGHT-SUM-KEPT')
	public function testEachLineIsWeighedOnItsOwn(): Void {
		final operands: Array<String> = WEIGHED.concat(['b', 'other(c)']);
		final five: String = 'return firstLookup(plugin)\n\t\t\t?? index ?? over([{a: b, c: d}], plugin)\n\t\t\t?? b ?? other(c);';
		final six: String = 'return firstLookup(plugin)\n\t\t\t?? index ?? over([{a: b, c: d}], plugin) ?? b\n\t\t\t?? other(c);';
		assertWrites(five, operands, 5, 0);
		assertWrites(six, operands, 6, 0);
	}

	/**
	 * An operand that breaks by its width ends its line, on the last line of the chain or before it: the operands that would have
	 * shared the line start below its closing line.
	 */
	@:pin('control')
	@:killer('M-CHAIN-WRAPPED-JOINS', 'M-CHAIN-WRAPPED-TAIL-HEAVY')
	public function testAnOperandBrokenByWidthEndsItsLine(): Void {
		final head: Array<String> = ['firstLookup(plugin)', TOO_WIDE];
		final broken: String = 'return firstLookup(plugin)\n\t\t\t?? $TOO_WIDE_BROKEN';
		assertWrites('$broken\n\t\t\t?? c;', head.concat(['c']), 5, 0);
		assertWrites('$broken\n\t\t\t?? c ?? d;', head.concat(['c', 'd']), 5, 1);
		assertWrites('$broken\n\t\t\t?? c\n\t\t\t?? other(d);', head.concat(['c', 'other(d)']), 5, 1);
		assertWrites('$broken\n\t\t\t?? c ?? other(d);', head.concat(['c', 'other(d)']), 9, 1);
	}

	/** The light tail rides the closing line of an operand that broke by its width also where it would have shared its line by weight. */
	@:pin('control')
	@:killer('M-CHAIN-WRAPPED-TAIL-NONE')
	public function testATailWithinBothCapsRidesAnOperandBrokenByWidth(): Void {
		final broken: String = 'return firstLookup(plugin)\n\t\t\t?? $TOO_WIDE_BROKEN';
		assertWrites('$broken ?? c;', ['firstLookup(plugin)', TOO_WIDE, 'c'], 5, 1);
		assertWrites('$broken ?? c ?? d;', ['firstLookup(plugin)', TOO_WIDE, 'c', 'd'], 5, 2);
		assertWrites(
			'return firstLookup(plugin)\n\t\t\t?? x\n\t\t\t?? $TOO_WIDE_BROKEN ?? c;', ['firstLookup(plugin)', 'x', TOO_WIDE, 'c'], 5, 1
		);
		final fits: String = 'over(fallbackIndex)';
		assertWrites('return firstLookup(plugin)\n\t\t\t?? x ?? $fits ?? c;', ['firstLookup(plugin)', 'x', fits, 'c'], 5, 1);
	}

	/** `expected` is what the operands joined on one line by `op` write, and is its own fixpoint. */
	private static function assertWrites(expected: String, operands: Array<String>, maxSum: Int, maxTail: Int, op: String = '??'): Void {
		final config: String = caps(maxSum, maxTail);
		final laid: String = HxWriteFixture.statementBody(expected);
		Assert.equals(laid, HxWriteFixture.triviaWrite(HxWriteFixture.statementBody('return ${operands.join(' $op ')};'), config));
		Assert.equals(laid, HxWriteFixture.triviaWrite(laid, config));
	}

	private static function caps(maxSum: Int, maxTail: Int): String {
		return document(', "opNullCoalChainMaxWeight": $maxSum, "opNullCoalChainLightTailMaxWeight": $maxTail');
	}

	/** A config whose `??` and bool chains break as `fillSimpleRuns`, with `more` keys in its `wrapping` section. */
	private static function document(more: String): String {
		final chain: String = '{"defaultWrap": "noWrap", "rules": [{"conditions": [{"cond": "exceedsMaxLineLength", "value": 1}], '
			+ '"type": "fillSimpleRuns", "location": "beforeLast"}]}';
		final call: String = '{"defaultWrap": "fillLineWithLeadingBreak", '
			+ '"rules": [{"conditions": [{"cond": "exceedsMaxLineLength", "value": 0}], "type": "noWrap"}]}';
		return '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {"maxLineLength": $WIDTH, "callParameter": $call, '
			+ '"opBoolChain": $chain, "opNullCoalChain": $chain$more}}';
	}

}
