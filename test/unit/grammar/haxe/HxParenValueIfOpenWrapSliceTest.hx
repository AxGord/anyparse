package unit.grammar.haxe;

import utest.Assert;
import utest.Test;

/**
 * omega-paren-value-if-open: an expression paren whose inner is a value-position
 * `if` / `else if` chain OWNS AN INDENT LEVEL once the line overflows — break
 * after `(`, the ladder nested one level, close `)` on its own line — instead of
 * hard-flattening the ladder onto the `(` line and laying its `else` at the
 * ENCLOSING STATEMENT's indent.
 *
 * Sibling of the ternary arm (`HxParenTernaryOpenWrapSliceTest`) and gated the
 * same way: only a fillLine-family `wrapping.expressionWrapping` opens the paren,
 * so a fork-default config stays byte-identical. A chain that FITS keeps its
 * glue on both sides. Identifiers are fully synthetic and bear no relation to any
 * downstream code.
 */
@:nullSafety(Strict) final class HxParenValueIfOpenWrapSliceTest extends Test {

	private static final BASE: String = '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {"maxLineLength": 140'
		+ ', "expressionWrapping": {"defaultWrap": "fillLineWithLeadingBreak"'
		+ ', "rules": [{"conditions": [{"cond": "exceedsMaxLineLength", "value": 0}], "type": "noWrap"}]}}';

	private static final CFG: String = '$BASE, "sameLine": {"expressionIf": "next", "expressionIfFit": true}}';

	private static final NO_EXPR_WRAP: String = '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {"maxLineLength": 140}'
		+ ', "sameLine": {"expressionIf": "next", "expressionIfFit": true}}';

	private static final LADDER: String = 'if (!bucket) MeasureMap.PANEL_ROW_GRID_MARKICON_BOTTOM_PAD else if (sharedBucket) '
		+ 'MeasureMap.PANEL_ROW_GRID_MARKICON_SHARED_BUCKET_BOT_PAD else MeasureMap.PANEL_ROW_GRID_MARKICON_BUCKET_BOTTOM_PAD';

	private static final OPEN_LADDER_3: String = '\t\t\tif (!bucket)\n\t\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_BOTTOM_PAD\n'
		+ '\t\t\telse if (sharedBucket)\n\t\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_SHARED_BUCKET_BOT_PAD\n'
		+ '\t\t\telse\n\t\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_BUCKET_BOTTOM_PAD\n';

	public function new(): Void {
		super();
	}

	/**
	 * The anchor shape: an over-wide value-`if` in an expression paren at the tail of an
	 * opAddSub chain opens the paren and indents the ladder inside it. Source is written
	 * FLAT, so the answer is width-driven, not a reproduction of a source newline.
	 */
	public function testOverWideParenValueIfOpens(): Void {
		final src: String = 'class Sample {\n\tfunction run() {\n'
			+ '\t\tmarkerSprite.y = MeasureMap.PANEL_ROW_GRID_ITEM_HEIGHT - image.height - ($LADDER);\n\t}\n}';
		final out: String = 'class Sample {\n\tfunction run() {\n'
			+ '\t\tmarkerSprite.y = MeasureMap.PANEL_ROW_GRID_ITEM_HEIGHT - image.height - (\n$OPEN_LADDER_3\t\t);\n\t}\n}';
		Assert.equals(out, triviaWrite(src, CFG));
	}

	/** The same shape with NO arithmetic around it — the paren alone is what owns the indent level. */
	public function testOverWideParenValueIfOpensWithoutChain(): Void {
		final src: String = 'class Sample {\n\tfunction run() {\n\t\tmarkerSpriteBucketHolder.yPositionValue = ($LADDER);\n\t}\n}';
		final out: String =
			'class Sample {\n\tfunction run() {\n\t\tmarkerSpriteBucketHolder.yPositionValue = (\n$OPEN_LADDER_3\t\t);\n\t}\n}';
		Assert.equals(out, triviaWrite(src, CFG));
	}

	/** Idempotent: the opened shape re-formats to itself byte-for-byte. */
	public function testOpenedParenValueIfIsIdempotent(): Void {
		final out: String = 'class Sample {\n\tfunction run() {\n'
			+ '\t\tmarkerSprite.y = MeasureMap.PANEL_ROW_GRID_ITEM_HEIGHT - image.height - (\n$OPEN_LADDER_3\t\t);\n\t}\n}';
		Assert.equals(out, triviaWrite(out, CFG));
	}

	/** A value-`if` that FITS on its line keeps the paren glued on both sides. */
	public function testFittingParenValueIfStaysGlued(): Void {
		final src: String = 'class Sample {\n\tfunction run() {\n\t\tmarkerSprite.y = (if (bucket) 1 else 2);\n\t}\n}';
		Assert.equals(src, triviaWrite(src, CFG));
	}

	/**
	 * BOUNDARY, glued half: a paren-value-`if` whose rendered line is EXACTLY
	 * maxLineLength (140) stays flat — the open probe is the strict `>` one the
	 * ternary arm shares (`lineWidth + 1`), so a line AT the limit does not exceed it.
	 */
	public function testExactMaxLineLengthKeepsParenValueIfFlat(): Void {
		final src: String = 'class Sample {\n\tfunction run() {\n\t\tfinal padValue = (if (bucketFlagHere) alphaOne'
			+ ' else if (sharedBucketFlag) betaTwoValue else gammaThreeValueXXXXXXXXXXXXXXXXXXXXXXX);\n\t}\n}';
		Assert.equals(src, triviaWrite(src, CFG));
	}

	/** BOUNDARY, open half: one column wider (141) and the same paren opens. */
	public function testOneOverMaxLineLengthOpensParenValueIf(): Void {
		final ladder: String =
			'if (bucketFlagHere) alphaOne else if (sharedBucketFlag) betaTwoValue else gammaThreeValueXXXXXXXXXXXXXXXXXXXXXXXX';
		final src: String = 'class Sample {\n\tfunction run() {\n\t\tfinal padValue = ($ladder);\n\t}\n}';
		final out: String = 'class Sample {\n\tfunction run() {\n\t\tfinal padValue = (\n\t\t\t$ladder\n\t\t);\n\t}\n}';
		Assert.equals(out, triviaWrite(src, CFG));
	}

	/**
	 * Config gate: without a fillLine-family `expressionWrapping` the paren stays
	 * hard-flattened, exactly as before the slice — fork default-config parity.
	 */
	public function testDefaultExpressionWrapKeepsParenValueIfGlued(): Void {
		final src: String = 'class Sample {\n\tfunction run() {\n\t\tmarkerSpriteBucketHolder.yPositionValue = ($LADDER);\n\t}\n}';
		final out: String = 'class Sample {\n\tfunction run() {\n\t\tmarkerSpriteBucketHolder.yPositionValue = (if (!bucket)\n'
			+ '\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_BOTTOM_PAD\n\t\telse if (sharedBucket)\n'
			+ '\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_SHARED_BUCKET_BOT_PAD\n\t\telse\n'
			+ '\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_BUCKET_BOTTOM_PAD);\n\t}\n}';
		Assert.equals(out, triviaWrite(src, NO_EXPR_WRAP));
	}

	/**
	 * The paren still owns the level when content TRAILS its close — the division
	 * lands after `)` on the close line rather than dragging the ladder back out.
	 */
	public function testParenValueIfWithTrailingOperatorOpens(): Void {
		final src: String = 'class Sample {\n\tfunction run() {\n\t\treturn ($LADDER) / scaleDivisorValue;\n\t}\n}';
		final out: String = 'class Sample {\n\tfunction run() {\n\t\treturn (\n$OPEN_LADDER_3\t\t) / scaleDivisorValue;\n\t}\n}';
		Assert.equals(out, triviaWrite(src, CFG));
	}

	/**
	 * SIBLING GATE — object literal. Its first emitted token is `{`, so it never
	 * reaches the value-`if` arm and stays on the generic `CollapseProbe` tail,
	 * where the fit gate keeps the paren glued. The established `-> ({ … })` shape
	 * is protected by CONSTRUCTION (a different arm), not by a width accident.
	 * The literal its cascade commits to one-per-line measures as the deferred body the
	 * next write reads back, so the first write glues the paren to the arrow as well
	 * (it opened the call and moved the paren to its own line, which the next write
	 * glued); the glued shape is the fixed point.
	 */
	public function testParenObjectLiteralKeepsItsShape(): Void {
		final src: String = 'class Sample {\n\tfunction run() {\n\t\tbucketList.map(m -> ({ headMarkOne: m.alphaValueOne, headMarkTwo: '
			+ 'm.alphaValueTwo, headMarkThree: m.alphaValueThree, headMarkFour: m.alphaValueFour }));\n\t}\n}';
		final out: String = 'class Sample {\n\tfunction run() {\n\t\tbucketList.map(m -> ({\n'
			+ '\t\t\theadMarkOne: m.alphaValueOne,\n\t\t\theadMarkTwo: m.alphaValueTwo,\n'
			+ '\t\t\theadMarkThree: m.alphaValueThree,\n\t\t\theadMarkFour: m.alphaValueFour\n\t\t}));\n\t}\n}';
		Assert.equals(out, triviaWrite(src, CFG));
		Assert.equals(out, triviaWrite(out, CFG));
	}

	/**
	 * SIBLING GATE — multi-line `switch`. First token `switch`, so the value-`if` arm never
	 * sees it: the paren stays CONTENT-glued (`- (switch … {`) and never opens. What DID change
	 * is the chain around it — ω-opadd-hardline-paren-glue drops the leading break before the
	 * last operand, so both leading operands stay on the head line. The paren-level shape this
	 * gate exists for is untouched.
	 */
	public function testParenSwitchKeepsItsShape(): Void {
		final src: String = 'class Sample {\n\tfunction run() {\n\t\tmarkerSprite.y = MeasureMap.PANEL_ROW_GRID_ITEM_HEIGHT - image.height '
			+ '- (switch bucketKind {\n\t\t\tcase Alpha: MeasureMap.PANEL_ROW_GRID_MARKICON_BOTTOM_PAD;\n'
			+ '\t\t\tcase _: MeasureMap.PANEL_ROW_GRID_MARKICON_BUCKET_BOTTOM_PAD;\n\t\t});\n\t}\n}';
		final out: String = 'class Sample {\n\tfunction run() {\n\t\tmarkerSprite.y = MeasureMap.PANEL_ROW_GRID_ITEM_HEIGHT - image.height'
			+ ' - (switch bucketKind {\n\t\t\tcase Alpha: MeasureMap.PANEL_ROW_GRID_MARKICON_BOTTOM_PAD;\n'
			+ '\t\t\tcase _: MeasureMap.PANEL_ROW_GRID_MARKICON_BUCKET_BOTTOM_PAD;\n\t\t});\n\t}\n}';
		Assert.equals(out, triviaWrite(src, CFG));
	}

	/**
	 * SIBLING GATE — nested paren. The INNER paren owns the level, the OUTER stays
	 * glued (its own first token is `(`), so one ladder gets one indent level and
	 * the closes cuddle as `))`.
	 */
	public function testNestedParenOnlyInnerOpens(): Void {
		final src: String = 'class Sample {\n\tfunction run() {\n\t\tmarkerSprite.y = (($LADDER));\n\t}\n}';
		final out: String = 'class Sample {\n\tfunction run() {\n\t\tmarkerSprite.y = ((\n\t\t\tif (!bucket)\n'
			+ '\t\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_BOTTOM_PAD\n\t\t\telse if (sharedBucket)\n'
			+ '\t\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_SHARED_BUCKET_BOT_PAD\n\t\t\telse\n'
			+ '\t\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_BUCKET_BOTTOM_PAD\n\t\t));\n\t}\n}';
		Assert.equals(out, triviaWrite(src, CFG));
	}

	/**
	 * SIBLING GATE — a `Call`'s argument paren is not `ParenExpr` and carries no
	 * `expressionParenHardFlatten`, so a sole `if`-chain argument is untouched.
	 */
	public function testCallArgumentValueIfUnchanged(): Void {
		final src: String = 'class Sample {\n\tfunction run() {\n\t\titemsCollection.push($LADDER);\n\t}\n}';
		final out: String = 'class Sample {\n\tfunction run() {\n\t\titemsCollection.push(if (!bucket)\n'
			+ '\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_BOTTOM_PAD\n'
			+ '\t\telse if (sharedBucket)\n\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_SHARED_BUCKET_BOT_PAD\n'
			+ '\t\telse\n\t\t\tMeasureMap.PANEL_ROW_GRID_MARKICON_BUCKET_BOTTOM_PAD);\n\t}\n}';
		Assert.equals(out, triviaWrite(src, CFG));
	}

	private inline function triviaWrite(src: String, cfg: String): String {
		return HxWriteFixture.triviaWrite(src, HxWriteFixture.listsKeepSource(cfg));
	}

}
