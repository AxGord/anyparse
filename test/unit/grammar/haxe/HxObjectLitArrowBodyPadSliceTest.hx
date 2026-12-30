package unit.grammar.haxe;

import anyparse.format.WhitespacePolicy;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.format.HxListsKeepSource;
import utest.Assert;
import utest.Test;

/**
 * ω-arrow-body-objlit-pad scope: under `objectLiteralBraces.openingPolicy:
 * "after"` with `arrowBodyOpenPad: false` (the default is `true`, see
 * `HxArrowBodyPadDefaultTest`) the open-side inner pad (`{ alpha`) is DROPPED when the object
 * literal is the leftmost leaf of an arrow-lambda body — its `{` sits
 * directly after the `->` token (`u -> {alpha: v }`). Mirrors fork
 * `MarkWhitespace.successiveParenthesis` compress-mode `case Arrow:
 * return;`, which never applies the opening-brace policy to an opening
 * delimiter whose previous token is Arrow. Every other context — nested
 * literal, parenthesised body, call arg, `function return`, var-init —
 * keeps the configured pad; the close-side pad is never affected.
 */
@:nullSafety(Strict) final class HxObjectLitArrowBodyPadSliceTest extends Test {

	private static final CONFIG: HxModuleWriteOptions = HxWriteOptionsKit.forkWith(edited -> {
		HxListsKeepSource.keep(edited);
		edited.lineWidth = 140;
		edited.objectLiteralBracesOpen = WhitespacePolicy.After;
		edited.objectLiteralBracesClose = WhitespacePolicy.Before;
		edited.objectLiteralArrowBodyOpenPad = false;
	});

	private static final CONFIG_KEEP_PAD: HxModuleWriteOptions = HxWriteOptionsKit.forkWith(edited -> {
		HxListsKeepSource.keep(edited);
		edited.lineWidth = 140;
		edited.objectLiteralBracesOpen = WhitespacePolicy.After;
		edited.objectLiteralBracesClose = WhitespacePolicy.Before;
	});

	private static final CONFIG_REFLOW: HxModuleWriteOptions = HxWriteOptionsKit.forkWith(edited -> {
		HxListsKeepSource.keep(edited);
		edited.lineWidth = 140;
		edited.objectLiteralBracesOpen = WhitespacePolicy.After;
		edited.objectLiteralBracesClose = WhitespacePolicy.Before;
		edited.objectLiteralArrowBodyReflow = true;
	});

	public function new(): Void {
		super();
	}

	public function testArrowBodyLeadingObjectLitDropsOpenPad(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> {alpha: u.a, beta: u.b });\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}

	public function testParenLambdaBodyLeadingObjectLitDropsOpenPad(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map((u, w) -> {alpha: u.a, beta: w.b });\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}

	public function testPaddedArrowBodyObjectLitStripsOpenPad(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> { alpha: u.a, beta: u.b });\n\t}\n}';
		final expected: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> {alpha: u.a, beta: u.b });\n\t}\n}';
		Assert.equals(expected, triviaWrite(src));
	}

	public function testNestedObjectLitInsideArrowBodyKeepsPad(): Void {
		final src: String =
			'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> {alpha: { gamma: u.g }, beta: u.b });\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}

	public function testParenthesisedArrowBodyKeepsPad(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> ({ alpha: u.a }));\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}

	public function testCallArgInsideArrowBodyKeepsPad(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> makeEntry({ alpha: u.a }));\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}

	public function testAnonFunctionReturnKeepsPad(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(function(u) return { alpha: u.a });\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}

	public function testVarInitKeepsPad(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal entry = { alpha: 1, beta: 2 };\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}

	public function testInfixLeftOperandLeafDropsOpenPad(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal flags = users.filter(u -> {alpha: u.a }.alpha > 0);\n\t}\n}';
		Assert.equals(src, triviaWrite(src));
	}

	/**
	 * ω-arrow-body-objlit-pad-keep: `arrowBodyOpenPad: true` disables the
	 * arrow-body open-pad suppression — the literal keeps the configured
	 * `openingPolicy` pad like every other context.
	 */
	public function testArrowBodyOpenPadKeptWithConfigKnob(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> { alpha: u.a, beta: u.b });\n\t}\n}';
		Assert.equals(src, triviaWriteKeepPad(src));
	}

	public function testArrowBodyOpenPadAddedWithConfigKnob(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> {alpha: u.a, beta: u.b });\n\t}\n}';
		final expected: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> { alpha: u.a, beta: u.b });\n\t}\n}';
		Assert.equals(expected, triviaWriteKeepPad(src));
	}

	public function testParenLambdaBodyOpenPadKeptWithConfigKnob(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map((u, w) -> { alpha: u.a, beta: w.b });\n\t}\n}';
		Assert.equals(src, triviaWriteKeepPad(src));
	}

	/**
	 * ω-arrow-body-objlit-reflow: `arrowBodyReflow: true` drops the source
	 * newlines of an arrow-lambda-body literal so the wrap cascade re-flows
	 * it by width — a source-multiline body collapses to the canonical
	 * inline form when it fits.
	 */
	public function testArrowBodyMultilineSourceReflowsInline(): Void {
		final src: String =
			'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> {\n\t\t\talpha: u.a,\n\t\t\tbeta: u.b\n\t\t});\n\t}\n}';
		final expected: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> { alpha: u.a, beta: u.b });\n\t}\n}';
		Assert.equals(expected, triviaWriteReflow(src));
	}

	/** Without the reflow knob a source-multiline arrow body follows the cascade too: its source lines are no signal. */
	public function testArrowBodyMultilineSourceFollowsTheCascadeWithoutReflowKnob(): Void {
		final src: String =
			'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> {\n\t\t\talpha: u.a,\n\t\t\tbeta: u.b\n\t\t});\n\t}\n}';
		final expected: String = 'class C {\n\tfunction test() {\n\t\tfinal entries = users.map(u -> { alpha: u.a, beta: u.b });\n\t}\n}';
		Assert.equals(expected, triviaWriteKeepPad(src));
	}

	/** A source-multiline literal outside an arrow body follows the cascade whatever the knob says. */
	public function testNonArrowMultilineObjectLitFollowsTheCascadeWithReflowKnob(): Void {
		final src: String = 'class C {\n\tfunction test() {\n\t\tfinal entry = {\n\t\t\talpha: 1,\n\t\t\tbeta: 2\n\t\t};\n\t}\n}';
		Assert.equals('class C {\n\tfunction test() {\n\t\tfinal entry = { alpha: 1, beta: 2 };\n\t}\n}', triviaWriteReflow(src));
	}

	private inline function triviaWrite(src: String): String {
		return HxWriteFixture.triviaWrite(src, CONFIG);
	}

	private inline function triviaWriteKeepPad(src: String): String {
		return HxWriteFixture.triviaWrite(src, CONFIG_KEEP_PAD);
	}

	private inline function triviaWriteReflow(src: String): String {
		return HxWriteFixture.triviaWrite(src, CONFIG_REFLOW);
	}

}
