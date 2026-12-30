package unit.grammar.haxe.format;

/**
 * `wrapping.objectLiteralMaxWeight`: above zero, an object or array literal whose items' layout weights sum to no more than
 * the key goes on one line when it fits, ahead of the built-in cascade and ahead of a configured one; zero leaves the
 * cascades as they are.
 */
@:nullSafety(Strict) final class HxObjectLiteralMaxWeightTest extends Test {

	/** Five fields weighing 1 each; a sixth field `x + 1` would weigh 2. */
	private static final LIGHT_OBJECT: String = '{a: 1, b: 2, c: 3, d: 4, e: 5}';

	private static final HEAVY_OBJECT: String = '{a: 1, b: 2, c: 3, d: 4, e: x + 1}';
	private static final BROKEN_LIGHT: String = '{\n\t\t\ta: 1,\n\t\t\tb: 2,\n\t\t\tc: 3,\n\t\t\td: 4,\n\t\t\te: 5\n\t\t}';
	private static final BROKEN_HEAVY: String = '{\n\t\t\ta: 1,\n\t\t\tb: 2,\n\t\t\tc: 3,\n\t\t\td: 4,\n\t\t\te: x + 1\n\t\t}';

	private static final ARRAY_14: String =
		'[aaaaaa, bbbbbb, cccccc, dddddd, eeeeee, ffffff, gggggg, hhhhhh, iiiiii, jjjjjj, kkkkkk, llllll, mmmmmm, nnnnnn]';

	private static final ARRAY_17: String = '[\n\t\t\taaaaaa,\n\t\t\tbbbbbb,\n\t\t\tcccccc,\n\t\t\tdddddd,\n\t\t\teeeeee,\n\t\t\tffffff,\n'
		+ '\t\t\tgggggg,\n\t\t\thhhhhh,\n\t\t\tiiiiii,\n\t\t\tjjjjjj,\n\t\t\tkkkkkk,\n\t\t\tllllll,\n'
		+ '\t\t\tmmmmmm,\n\t\t\tnnnnnn,\n\t\t\tooooooo,\n\t\t\tpppppppp,\n\t\t\tqqqqqqq\n\t\t]';

	private static final ARRAY_14_MULTILINE: String = '[\n\t\t\taaaaaa,\n\t\t\tbbbbbb,\n\t\t\tcccccc,\n\t\t\tdddddd,\n\t\t\teeeeee,\n'
		+ '\t\t\tffffff,\n\t\t\tgggggg,\n\t\t\thhhhhh,\n\t\t\tiiiiii,\n\t\t\tjjjjjj,\n'
		+ '\t\t\tkkkkkk,\n\t\t\tllllll,\n\t\t\tmmmmmm,\n\t\t\tnnnnnn\n\t\t]';

	private static final FILL_14: String =
		'[\n\t\t\taaaaaa, bbbbbb, cccccc, dddddd, eeeeee, ffffff, gggggg, hhhhhh, iiiiii, jjjjjj, kkkkkk, llllll, mmmmmm, nnnnnn\n\t\t]';

	public function new(): Void {
		super();
	}

	/** An object literal the built-in cascade breaks (more than four fields) stays on one line at weight five; one over breaks. */
	@:pin('control')
	@:killer('M-LITERAL-WEIGHT-OBJECT-OFF')
	public function testObjectLiteralWithinWeightGoesOneLine(): Void {
		Assert.equals(
			wrap('var a = $BROKEN_LIGHT;', 'var b = $BROKEN_HEAVY;'), write(0, 'var a = $LIGHT_OBJECT;', 'var b = $HEAVY_OBJECT;')
		);
		Assert.equals(
			wrap('var a = $LIGHT_OBJECT;', 'var b = $BROKEN_HEAVY;'), write(5, 'var a = $LIGHT_OBJECT;', 'var b = $HEAVY_OBJECT;')
		);
	}

	/** A source-multiline object literal is collapsed too, as the first built-in rule does for a short one. */
	@:pin('control')
	@:killer('M-LITERAL-WEIGHT-OBJECT-OFF')
	public function testSourceMultilineObjectCollapses(): Void {
		Assert.equals(wrap('var a = $LIGHT_OBJECT;'), write(5, 'var a = $BROKEN_LIGHT;'));
	}

	/** A source-multiline array literal the built-in cascade fills collapses at weight fourteen; one of weight seventeen is left as is. */
	@:pin('control')
	@:killer('M-LITERAL-WEIGHT-ARRAY-OFF')
	public function testArrayLiteralWithinWeightGoesOneLine(): Void {
		Assert.equals(wrap('var a = $FILL_14;'), write(0, 'var a = $ARRAY_14_MULTILINE;'));
		Assert.equals(wrap('var a = $ARRAY_14;'), write(14, 'var a = $ARRAY_14_MULTILINE;'));
		Assert.equals(write(0, 'var a = $ARRAY_17;'), write(14, 'var a = $ARRAY_17;'));
	}

	/** A light literal that does not fit its line keeps the cascade: the weight rule asks to fit. */
	@:pin('control')
	@:killer('M-LITERAL-WEIGHT-IGNORES-FIT')
	public function testLightLiteralPastTheLineWidthStaysBroken(): Void {
		Assert.equals(write(0, 'var a = $ARRAY_14;', null, 60), write(100, 'var a = $ARRAY_14;', null, 60));
	}

	/** The key reaches a literal under a configured cascade too: the rule goes in after the config rules apply. */
	@:pin('guard')
	public function testWeightRuleStandsAheadOfAConfiguredCascade(): Void {
		final src: String = 'var a = $LIGHT_OBJECT;';
		final cascade: String = '"objectLiteral":{"defaultWrap":"onePerLine","rules":[]}';
		Assert.equals(wrap(src), write(5, src, null, 140, cascade));
		Assert.equals(wrap('var a = $BROKEN_LIGHT;'), write(0, src, null, 140, cascade));
	}

	/** A line comment between fields blocks the join: the literal keeps its breaks. */
	@:pin('guard')
	public function testCommentBetweenFieldsKeepsTheBreak(): Void {
		final src: String = 'var a = {a: 1, // x\n\t\t\tb: 2};';
		Assert.equals(wrap('var a = {\n\t\t\ta: 1, // x\n\t\t\tb: 2\n\t\t};'), write(5, src));
	}

	/** Zero is off: the output is the one a config without the key gives. */
	@:pin('guard')
	public function testZeroIsOff(): Void {
		final src: String = 'var a = $LIGHT_OBJECT;';
		Assert.equals(write(0, src, null, 140, ''), write(-1, src, null, 140, ''));
		Assert.equals(wrap('var a = $BROKEN_LIGHT;'), write(0, src));
	}

	private static function wrap(first: String, ?second: String): String {
		return 'class K {\n\tfunction f() {\n\t\t$first' + (second != null ? '\n\t\t$second' : '') + '\n\t}\n}';
	}

	private static function write(maxWeight: Int, first: String, ?second: String, width: Int = 140, ?extra: String): String {
		final src: String = 'class K {\n\tfunction f() {\n\t\t$first' + (second != null ? '\n\t\t$second' : '') + '\n\t}\n}';
		final key: String = maxWeight >= 0 ? '"objectLiteralMaxWeight":$maxWeight,' : '';
		final config: String = '{"indentation":{"character":"tab","tabWidth":4},"wrapping":{$key"maxLineLength":$width'
			+ (extra != null && extra != '' ? ',$extra' : '')
			+ '}}';
		return HxWriteFixture.triviaWrite(src, config);
	}

}
