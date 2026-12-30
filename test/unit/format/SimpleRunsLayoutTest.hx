package unit.format;

import unit.grammar.haxe.HxWriteFixture;

/**
 * `SimpleRunsLayout`: the lines of an operator chain that breaks under `fillSimpleRuns`, where they nest and which operands end
 * one. The caps of a `??` chain are pinned in `HxNullCoalChainWeightTest`.
 */
@:nullSafety(Strict) final class SimpleRunsLayoutTest extends Test {

	public function new(): Void {
		super();
	}

	/**
	 * Inside an opened condition a chain lines up with its first operand, except a `+` chain with trailing operators, whose bare
	 * operands take one level more.
	 */
	@:pin('control')
	@:killer('M-SIMPLE-RUNS-ADD-CO-INDENTED')
	public function testTrailingPlusIndentsInsideAnOpenedCondition(): Void {
		final add: String = 'aaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + call(d)';
		final bool: String = 'aaaaaaaaaaaaaaaaaaaaaa && bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && call(d)';
		final wide: String = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
		assertWrites(
			'if (\n\t\t\taaaaaaaaaaaaaaaaaaaaaa +\n\t\t\t\t$wide +\n\t\t\t\tcall(d)\n\t\t)\n\t\t\tg();', 'if ($add) g();', 'afterLast'
		);
		assertWrites(
			'if (\n\t\t\taaaaaaaaaaaaaaaaaaaaaa &&\n\t\t\t$wide &&\n\t\t\tcall(d)\n\t\t)\n\t\t\tg();', 'if ($bool) g();', 'afterLast'
		);
		assertWrites(
			'if (\n\t\t\taaaaaaaaaaaaaaaaaaaaaa\n\t\t\t+ $wide\n\t\t\t+ call(d)\n\t\t)\n\t\t\tg();', 'if ($add) g();', 'beforeLast'
		);
	}

	/** A run of simple operands at the head of the chain goes on past the limit as the other lines do. */
	@:pin('control')
	@:killer('M-SIMPLE-RUNS-HEAD-UNNESTED')
	public function testAnOverlongHeadRunContinuesIndented(): Void {
		final src: String = 'return aaaaaaaaaaaaaaaaaaaaaaaaaa && bbbbbbbbbbbbbbbbbbbbbbb && ccccc && call(d);';
		final expected: String = 'return aaaaaaaaaaaaaaaaaaaaaaaaaa\n\t\t\t&& bbbbbbbbbbbbbbbbbbbbbbb && ccccc\n\t\t\t&& call(d);';
		assertWrites(expected, src, 'beforeLast');
	}

	/** A conditional region of plain names is multi-line without a bracket: no operand joins its closing marker. */
	@:pin('control')
	@:killer('M-OPERAND-BREAK-IS-SIMPLE')
	public function testAMultiLineRegionIsNotSimple(): Void {
		final region: String = '#if js\n\t\t\t\tb\n\t\t\t#else\n\t\t\t\tc\n\t\t\t#end';
		final src: String = 'return aaaaaaaaaaaaaaaaaaaaaaaaaa && $region && ccccc && call(d);';
		assertWrites('return aaaaaaaaaaaaaaaaaaaaaaaaaa\n\t\t\t&& $region\n\t\t\t&& ccccc\n\t\t\t&& call(d);', src, 'beforeLast');
	}

	/** The last line leaves a column for the `;` after the chain, a line another one follows fills the limit whole. */
	@:pin('control')
	@:killer('M-SIMPLE-RUNS-NO-RESERVE', 'M-SIMPLE-RUNS-ALL-RESERVE')
	public function testOnlyTheLastLineLeavesAColumn(): Void {
		final x: String = 'xxxxxxxxxxxxxxxxxxxx';
		final fits: String = 'yyyyyyyyyyyyyyyyyyyy';
		final over: String = '${fits}y';
		assertWrites('return call(d)\n\t\t\t&& $x && $fits;', 'return call(d) && $x && $fits;', 'beforeLast');
		assertWrites('return call(d)\n\t\t\t&& $x\n\t\t\t&& $over;', 'return call(d) && $x && $over;', 'beforeLast');
		assertWrites('return call(d)\n\t\t\t&& $x && $over\n\t\t\t&& call(e);', 'return call(d) && $x && $over && call(e);', 'beforeLast');
	}

	/** `expected` is what `stmt` writes with the operators placed by `location`, and is its own fixpoint. */
	private static function assertWrites(expected: String, stmt: String, location: String): Void {
		final chain: String = '{"defaultWrap": "noWrap", "rules": [{"conditions": [{"cond": "exceedsMaxLineLength", "value": 1}], '
			+ '"type": "fillSimpleRuns", "location": "$location"}]}';
		final condition: String = '{"defaultWrap": "fillLineWithLeadingBreak", '
			+ '"rules": [{"conditions": [{"cond": "exceedsMaxLineLength", "value": 0}], "type": "noWrap"}]}';
		final config: String = '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {"maxLineLength": 60, '
			+ '"conditionWrapping": $condition, "opAddSubChain": $chain, "opBoolChain": $chain}}';
		final laid: String = HxWriteFixture.statementBody(expected);
		Assert.equals(laid, HxWriteFixture.triviaWrite(HxWriteFixture.statementBody(stmt), config));
		Assert.equals(laid, HxWriteFixture.triviaWrite(laid, config));
	}

}
