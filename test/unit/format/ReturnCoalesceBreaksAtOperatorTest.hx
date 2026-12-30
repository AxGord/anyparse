package unit.format;

import sys.io.File;
import unit.grammar.haxe.HxWriteFixture;

using StringTools;

/**
 * An over-long `return a ?? b` breaks at its top-level `??` first and keeps the head on the `return` line,
 * the shape `&&` and `+` already take under the project's own formatter options; it never leaves `return`
 * alone on its line nor sinks the break into a call's argument list while the `??` stays glued.
 */
@:nullSafety(Strict) final class ReturnCoalesceBreaksAtOperatorTest extends Test {

	private static final EXPECTED: String = 'class C {\n\n\tstatic function sinkThresholdAt(cfg: LintConfig): Int {\n'
		+ '\t\treturn cfg.intOption(RULE_ID, SINK_THRESHOLD_KEY)\n'
		+ '\t\t\t?? Std.int((cfg.intOption(RULE_ID, THRESHOLD_KEY) ?? DEFAULT_THRESHOLD) / SINK_DIVISOR);\n\t}\n\n}';

	public function new(): Void {
		super();
	}

	/** The `??` chain reads `wrapping.opNullCoalChain`, not a glued literal of its own. */
	@:pin('control')
	@:killer('M-NULLCOAL-CHAIN-NOWRAP-LITERAL')
	public function testOneLineSourceBreaksAtTheCoalesce(): Void {
		final src: String = 'class C {\n\tstatic function sinkThresholdAt(cfg: LintConfig): Int {\n'
			+ '\t\treturn cfg.intOption(RULE_ID, SINK_THRESHOLD_KEY) ?? Std.int((cfg.intOption(RULE_ID, THRESHOLD_KEY) '
			+ '?? DEFAULT_THRESHOLD) / SINK_DIVISOR);\n\t}\n}';
		Assert.equals(EXPECTED, write(src));
	}

	/** The loader applies `wrapping.opNullCoalChain`; the shape the default wrote is rewritten to the operator break. */
	@:pin('control')
	@:killer('M-NULLCOAL-CHAIN-KEY-UNREAD')
	public function testTheMisWrappedShapeIsRewritten(): Void {
		final src: String = 'class C {\n\n\tstatic function sinkThresholdAt(cfg: LintConfig): Int {\n\t\treturn\n'
			+ '\t\t\tcfg.intOption(RULE_ID, SINK_THRESHOLD_KEY) ?? Std.int(\n'
			+ '\t\t\t\t(cfg.intOption(RULE_ID, THRESHOLD_KEY) ?? DEFAULT_THRESHOLD) / SINK_DIVISOR\n\t\t\t);\n\t}\n\n}';
		Assert.equals(EXPECTED, write(src));
	}

	public function testTheExpectedShapeIsAFixedPoint(): Void {
		Assert.equals(EXPECTED, write(EXPECTED));
	}

	/**
	 * A declaration's initializer breaks before a `??` the way an `&&` chain does under the same cascade; the light last
	 * operand shares the line of the call before it under `wrapping.opNullCoalChainMaxWeight`.
	 */
	public function testDeclarationInitBreaksAtEachCoalesce(): Void {
		final src: String = 'class C {\n\tfunction f() {\n\t\tfinal v: Int = cfg.intOption(RULE_ID, SINK_THRESHOLD_KEY) '
			+ '?? cfg.intOption(RULE_ID, THRESHOLD_KEY) ?? cfg.intOption(RULE_ID, OTHER_KEY) ?? DEFAULT_THRESHOLD;\n\t}\n}';
		final expected: String = 'class C {\n\n\tfunction f() {\n\t\tfinal v: Int = cfg.intOption(RULE_ID, SINK_THRESHOLD_KEY)\n\t\t\t?? '
			+ 'cfg.intOption(RULE_ID, THRESHOLD_KEY)\n\t\t\t?? cfg.intOption(RULE_ID, OTHER_KEY) ?? DEFAULT_THRESHOLD;\n\t}\n\n}';
		Assert.equals(expected, write(src));
	}

	/** A string interpolation forces `NoWrap` on every chain inside it, the `??` chain included, whatever the cascade says. */
	public function testInterpolatedCoalesceStaysFlat(): Void {
		final interpolated: String = "'threshold of the sink: ${cfg.intOption(RULE_ID, SINK_THRESHOLD_KEY) ?? "
			+ "cfg.intOption(RULE_ID, THRESHOLD_KEY) ?? DEFAULT_THRESHOLD} in this run'";
		final src: String = 'class C {\n\tfunction f() {\n\t\ttrace($interpolated);\n\t}\n}';
		final out: String = write(src);
		Assert.isTrue(out.indexOf('\t\t\t$interpolated\n') >= 0, 'expected the interpolation on one line, got:\n<$out>');
	}

	/** A `??` whose last operand is the only one that breaks hugs it, the way an `&&` chain does: `a ?? [{` stays on one line. */
	@:pin('control')
	@:killer('M-NULLCOAL-NOT-A-CHAIN-OP')
	public function testLastOperandBreakingAloneIsHugged(): Void {
		final src: String = 'class C {\n\n\tfunction f() {\n\t\t_switches = switches ?? [{\n\t\t\trules: [ for (id => rc in rules) if ('
			+ 'rc.enabled != null) id => rc.enabled == true ],\n\t\t\tcategories: []\n\t\t}];\n\t}\n\n}';
		Assert.equals(src, write(src));
	}

	/**
	 * A last operand whose call is wider than its own continuation line
	 * lifts the head: `return a ?? f(` stays on one line, as `&&` does.
	 */
	@:pin('control')
	@:killer('M-NULLCOAL-HEAD-LIFT-UNMARKED')
	public function testWideLastCallKeepsTheReturnHead(): Void {
		final args: String = 'rules, items.length, maxLen, total, exceeds, anyHardline, t -> t == opt.lineWidth ? exceeds : '
			+ 'firing.contains(t), complexCount';
		final src: String = 'class C {\n\tfunction evalAt(exceeds: Bool, firing: Array<Int>): WrapMode {\n'
			+ '\t\treturn forceMode ?? decideWithLineLengthState($args, minLen);\n\t}\n}';
		final expected: String = 'class C {\n\n\tfunction evalAt(exceeds: Bool, firing: Array<Int>): WrapMode {\n'
			+ '\t\treturn forceMode ?? decideWithLineLengthState(\n\t\t\t$args,\n\t\t\tminLen\n\t\t);\n\t}\n\n}';
		Assert.equals(expected, write(src));
	}

	/** The lift holds on an assignment too: `blind = blind ?? Ctor(` keeps its head and the call's arguments take their own line. */
	@:pin('control')
	@:killer('M-NULLCOAL-GLUE-NOT-LIFTABLE')
	public function testWideLastCallKeepsTheAssignmentHead(): Void {
		final args: String =
			'receiverTypeName, memberName, callSitePosition, enclosingTypeName, candidateDeclarations, reason, fallbackOwner, extraNote';
		final src: String = 'class C {\n\tfunction f() {\n\t\tblind = blind ?? UnresolvedDispatch($args);\n\t}\n}';
		final expected: String = 'class C {\n\n\tfunction f() {\n\t\tblind = blind ?? UnresolvedDispatch(\n\t\t\t$args\n\t\t);\n\t}\n\n}';
		Assert.equals(expected, write(src));
	}

	/**
	 * A paren in a condition forces the fill mode of `wrapping.expressionWrapping` on its chains, but a `??` chain keeps its
	 * own cascade: under the default `opNullCoalChain` no line of the condition starts or ends at a `??`.
	 */
	@:pin('control')
	@:killer('M-NULLCOAL-FORCED-MODE-OVERRIDES')
	public function testForcedFillModeLeavesTheDefaultCoalesceGlued(): Void {
		final config: String = '{"wrapping": {"expressionWrapping": {"defaultWrap": "fillLineWithLeadingBreak", '
			+ '"rules": [{"conditions": [{"cond": "exceedsMaxLineLength", "value": 0}], "type": "noWrap"}]}}}';
		final chain: String = 'cfg.intOption(RULE_ID, SINK_THRESHOLD_KEY) ?? cfg.intOption(RULE_ID, THRESHOLD_KEY) '
			+ '?? cfg.intOption(RULE_ID, OTHER_KEY) ?? cfg.intOption(RULE_ID, FALLBACK_KEY) ?? DEFAULT_THRESHOLD';
		final src: String = 'class C {\n\tfunction f() {\n\t\tif (($chain) > limitOfTheSink) trace(x);\n\t}\n}';
		final out: String = HxWriteFixture.triviaWrite(src, config);
		Assert.isTrue(out.indexOf('\n\t\t) > limitOfTheSink)') >= 0, 'expected the paren to open, got:\n<$out>');
		for (line in out.split('\n')) {
			final trimmed: String = line.trim();
			Assert.isFalse(trimmed.startsWith('??') || trimmed.endsWith('??'), 'a line breaks at `??`:\n<$out>');
		}
	}

	/** A last operand that is a bare paren too wide for its continuation line opens after `?? (`, as `|| (` does. */
	@:pin('control')
	@:killer('M-NULLCOAL-NOT-INFIX-GLUE')
	public function testWideBareParenTailOpensOnTheHeadLine(): Void {
		final cond: String = 'headSpan != null && braced && bareBranches(links, seams).length > 0';
		final obj: String =
			"{ span: headSpan, node: head, message: 'the if/else-if chain braces some branches and not others - brace all or none' }";
		final src: String =
			'class C {\n\tfunction chainFinding() {\n\t\treturn pairFinding(tail, last, seams) ?? ($cond ? $obj : null);\n\t}\n}';
		final expected: String = 'class C {\n\n\tfunction chainFinding() {\n\t\treturn pairFinding(tail, last, seams) ?? (\n\t\t\t$cond\n'
			+ '\t\t\t\t? $obj\n\t\t\t\t: null\n\t\t);\n\t}\n\n}';
		Assert.equals(expected, write(src));
	}

	private static function write(src: String): String {
		return HxWriteFixture.triviaWrite(src, File.getContent('hxformat.json'));
	}

}
