package unit.query;

import anyparse.query.CondExpr;
import anyparse.query.CondRegionLiveness;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.runtime.Span;

/**
 * `CondRegionLiveness` — whether a byte offset sits in code a compile with a given define
 * set actually TYPECHECKED, which is the half of the oracle-coverage question a file's
 * `Parsed` line cannot answer.
 *
 * The property every one of these tests is really about: the define list is
 * POSITIVE-ONLY. A listed flag is proved, an unlisted one is UNKNOWN, and unknown costs a
 * decline rather than a permission. `testUnlistedFlagIsUnknownNotFalse` and
 * `testNegatedUnlistedFlagIsNotProvablyTrue` are that property stated directly; without
 * them every other answer here would still hold under the unsound reading "absent means
 * undefined", which would let `#if !whatever` claim a region no compile ever produced.
 */
@:nullSafety(Strict) final class CondRegionLivenessTest extends Test {

	/** The Haxe grammar's directive vocabulary, which is where every keyword spelling here comes from. */
	private static final SHAPE: RefShape = new HaxeQueryPlugin().refShape();

	/** `#if nodejs` / `#else`, the shape that motivated the class. */
	private static final BRANCHED: String =
		'class C {\n\n\tpublic function new() {}\n\n\t#if nodejs\n\tvar live:Int = 1;\n\t#else\n\tvar dead:Int = 2;\n\t#end\n\n}\n';

	/** The one hypothesis no compile output can state: `X` asserted ABSENT, every other flag unknown. */
	private static final UNDEFINED_X: DefineFacts = { defined: [], undefined: ['X'] };

	// --- values: comparisons decided as the compiler decides them ---

	/**
	 * The defines of one build with the values it proved, as `-D v=4.307 -D lime=10.0.0 -D semv=1.2.0 -D flag -D num=4.50`
	 * gave them to `haxe --interp`, and `undefinedx` never defined: every answer below is what that compile printed.
	 */
	private static final VALUED: DefineFacts = {
		defined: ['v', 'lime', 'semv', 'flag', 'num', 'true'],
		undefined: ['undefinedx'],
		values: [
			'v' => '4.307',
			'lime' => '10.0.0',
			'semv' => '1.2.0',
			'flag' => '1',
			'num' => '4.50',
			'true' => '1'
		]
	};

	// --- evaluate: the three-valued condition reader ---

	public function testListedFlagIsTrue(): Void {
		Assert.equals(true, CondRegionLiveness.evaluate('nodejs', SHAPE, ['nodejs']));
	}

	/** The soundness property: absence of a flag is NOT evidence it is undefined. */
	public function testUnlistedFlagIsUnknownNotFalse(): Void {
		Assert.isNull(CondRegionLiveness.evaluate('sys', SHAPE, ['nodejs']));
	}

	public function testNegatedListedFlagIsFalse(): Void {
		Assert.equals(false, CondRegionLiveness.evaluate('!nodejs', SHAPE, ['nodejs']));
	}

	/** The same property one operator down — `!unlisted` must never come out TRUE. */
	public function testNegatedUnlistedFlagIsNotProvablyTrue(): Void {
		Assert.isNull(CondRegionLiveness.evaluate('!sys', SHAPE, ['nodejs']));
	}

	/** `||` needs only one proved operand, which is what keeps `#if (sys || nodejs)` covered on a js build. */
	public function testDisjunctionNeedsOneProvedOperand(): Void {
		Assert.equals(true, CondRegionLiveness.evaluate('(sys || nodejs)', SHAPE, ['nodejs']));
	}

	public function testConjunctionNeedsBothProved(): Void {
		Assert.isNull(CondRegionLiveness.evaluate('(sys && nodejs)', SHAPE, ['nodejs']));
		Assert.equals(true, CondRegionLiveness.evaluate('(js && nodejs)', SHAPE, ['js', 'nodejs']));
	}

	/** A proved-false operand refutes the whole conjunction even when the other is unknown. */
	public function testConjunctionIsFalseFromOneRefutedOperand(): Void {
		Assert.equals(false, CondRegionLiveness.evaluate('(!nodejs && whatever)', SHAPE, ['nodejs']));
	}

	/** A comparison parses — so the condition around it is not refused as malformed — and answers unknown. */
	public function testComparisonIsUnknown(): Void {
		Assert.isNull(CondRegionLiveness.evaluate('haxe_ver >= 4.0', SHAPE, ['haxe_ver']));
		Assert.isNull(CondRegionLiveness.evaluate('(haxe_ver >= "4.0.0" && nodejs)', SHAPE, ['haxe_ver', 'nodejs']));
	}

	/** A dotted define is ONE flag — cutting it at the dot would compare against a name no compiler prints. */
	public function testDottedFlagIsOneName(): Void {
		Assert.equals(true, CondRegionLiveness.evaluate('target.unicode', SHAPE, ['target.unicode']));
		Assert.isNull(CondRegionLiveness.evaluate('target.unicode', SHAPE, ['target']));
	}

	/**
	 * A condition this cannot parse answers unknown — never the value of the part it did read.
	 *
	 * Both cases have a PROVED prefix, which is what makes them discriminate: drop the parser's
	 * end-of-input check and each returns the prefix's `true`, granting a region on a condition
	 * that was never read to the end.
	 */
	public function testTrailingGarbageIsUnknown(): Void {
		Assert.isNull(CondRegionLiveness.evaluate('nodejs @@', SHAPE, ['nodejs']));
		Assert.isNull(CondRegionLiveness.evaluate('nodejs )', SHAPE, ['nodejs']));
	}

	// --- evaluateFacts: the same reader over a set stated in BOTH directions ---

	/**
	 * A flag the CALLER asserts undefined is provably FALSE, so `!X` finally comes out TRUE — the
	 * one answer `evaluate` must never give, and the whole reason the negative list is a separate
	 * entry point instead of a wider reading of the positive one.
	 */
	public function testAssertedUndefinedFlagIsFalseAndItsNegationTrue(): Void {
		Assert.equals(true, CondRegionLiveness.evaluateFacts('!X', SHAPE, UNDEFINED_X));
		Assert.equals(false, CondRegionLiveness.evaluateFacts('(X)', SHAPE, UNDEFINED_X));
	}

	/** A refuted operand refutes the whole conjunction, even beside a flag nothing decided. */
	public function testAssertedUndefinedFlagRefutesAConjunction(): Void {
		Assert.equals(false, CondRegionLiveness.evaluateFacts('X && other', SHAPE, UNDEFINED_X));
	}

	/** A refuted operand leaves a DISJUNCTION unknown — the other operand still decides it. */
	public function testAssertedUndefinedFlagLeavesADisjunctionUnknown(): Void {
		Assert.isNull(CondRegionLiveness.evaluateFacts('X || other', SHAPE, UNDEFINED_X));
	}

	/**
	 * `evaluate` is untouched by the new entry point: it is a wrapper passing an EMPTY `undefined`
	 * list, so absence stays UNKNOWN. This is the pair that proves the polarity is opt-in — the
	 * same three conditions answer `false` / `true` / `false` above and `null` here.
	 */
	public function testEvaluateStaysPositiveOnly(): Void {
		Assert.isNull(CondRegionLiveness.evaluate('(X)', SHAPE, []));
		Assert.isNull(CondRegionLiveness.evaluate('!X', SHAPE, []));
		Assert.isNull(CondRegionLiveness.evaluate('X && other', SHAPE, []));
	}

	@:pin('control')
	@:killer('M-COND-VALUES-NUMBER')
	@:killer('M-COND-VALUES-READ')
	public function testAVersionDefineComparesAsANumber(): Void {
		// `haxe_ver` is a number the compiler compares with a number literal: the string is read as one first
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(v >= 4.2)', SHAPE, VALUED));
		Assert.equals(false, CondRegionLiveness.evaluateFacts('(v < 4.2)', SHAPE, VALUED));
		Assert.equals(true, CondRegionLiveness.evaluateFacts('!(v < 4.2)', SHAPE, VALUED));
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(num == 4.5)', SHAPE, VALUED));
		Assert.equals(false, CondRegionLiveness.evaluateFacts('0', SHAPE, VALUED));
	}

	@:pin('control')
	@:killer('M-COND-VALUES-TEXT')
	public function testTwoStringsCompareByTheirCharacters(): Void {
		// `lime >= "8.0.0"` is a string comparison, so 10.0.0 sorts before 8.0.0 — what the compiler does, not what a reader means
		Assert.equals(false, CondRegionLiveness.evaluateFacts('(lime >= "8.0.0")', SHAPE, VALUED));
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(flag == "1")', SHAPE, VALUED));
		Assert.equals(true, CondRegionLiveness.evaluateFacts('("")', SHAPE, VALUED));
	}

	@:pin('control')
	@:killer('M-COND-VALUES-UNDEFINED')
	public function testAnUndefinedDefineMakesAComparisonFalseAndItsNegationTrue(): Void {
		Assert.equals(false, CondRegionLiveness.evaluateFacts('(undefinedx == "a")', SHAPE, VALUED));
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(undefinedx != "a")', SHAPE, VALUED));
		Assert.equals(false, CondRegionLiveness.evaluateFacts('((v >= 4.2) == true)', SHAPE, VALUED));
	}

	@:pin('control')
	@:killer('M-COND-VALUES-SEMVER')
	public function testVersionsCompareBySemVerPrecedence(): Void {
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(version("1.2.3") > version("1.2.3-rc.1"))', SHAPE, VALUED));
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(semv > version("1.0.0"))', SHAPE, VALUED));
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(version("1.10.0") > version("1.9.0"))', SHAPE, VALUED));
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(version("1.0.0-alpha") < version("1.0.0-alpha.1"))', SHAPE, VALUED));
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(version("1.0.0-beta") > version("1.0.0-alpha.1"))', SHAPE, VALUED));
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(version("1.0.0-2") < version("1.0.0-alpha"))', SHAPE, VALUED));
	}

	public function testAComparisonTheCompilerRefusesOrCannotBeReadStaysUnknown(): Void {
		// `Cannot compare string "8.2.3" and float 8` — no build compiles it; a value nobody proved; a number spelled in hex
		final facts: DefineFacts = { defined: ['bad', 'set'], undefined: [], values: ['bad' => '8.2.3'] };
		Assert.isNull(CondRegionLiveness.evaluateFacts('(bad >= 8)', SHAPE, facts));
		Assert.isNull(CondRegionLiveness.evaluateFacts('(set >= 8)', SHAPE, facts));
		Assert.isNull(CondRegionLiveness.evaluateFacts('(bad == 0x8)', SHAPE, facts));
		Assert.isNull(CondRegionLiveness.evaluateFacts('(version("1.2") > version("1.0.0"))', SHAPE, facts));
		// unknown as before: a define the set does not mention, and one it names without a value
		Assert.isNull(CondRegionLiveness.evaluate('haxe_ver >= 4.0', SHAPE, ['haxe_ver']));
		Assert.isNull(CondRegionLiveness.evaluateFacts('(other >= 4.0)', SHAPE, facts));
	}

	/**
	 * The condition is read by the shape it is handed, never by a grammar this class names: a reader that maps `yes` to
	 * the flag `a` decides `yes` under `a`, which the Haxe reader leaves unknown, and a shape with no reader decides nothing.
	 */
	@:pin('control')
	@:killer('M-COND-EXPR-SHAPE')
	public function testTheConditionIsReadByTheShapesReader(): Void {
		final shape: RefShape = new RefShape('Ident', [], [], [], [], []);
		Assert.isNull(CondRegionLiveness.evaluate('a', shape, ['a']));
		shape.conditionExpr = condition -> condition == 'yes' ? CondExpr.Flag('a') : null;
		Assert.equals(true, CondRegionLiveness.evaluate('yes', shape, ['a']));
		Assert.isNull(CondRegionLiveness.evaluate('a', shape, ['a']));
		Assert.isNull(CondRegionLiveness.evaluate('yes', SHAPE, ['a']));
	}

	// --- unproven: the region walk ---

	/** No conditional region at all: every offset is live, and the walk says so without a define set. */
	public function testUnconditionalSourceIsLive(): Void {
		final source: String = 'class C {\n\n\tvar n:Int = 1;\n\n}\n';
		Assert.isNull(CondRegionLiveness.unproven(source, SHAPE, [at(source, 'var n')], [], new HaxeQueryPlugin().lexicalRegions(source)));
	}

	/** The motivating pair: the taken branch is live, the `#else` beside it is provably dead. */
	public function testTakenBranchIsLiveAndItsElseIsNot(): Void {
		Assert.isNull(CondRegionLiveness.unproven(
			BRANCHED, SHAPE, [at(BRANCHED, 'var live')], ['nodejs'],
			new HaxeQueryPlugin().lexicalRegions(BRANCHED)
		));
		Assert.equals(
			'`#else` of `#if nodejs`',
			CondRegionLiveness.unproven(
				BRANCHED, SHAPE, [at(BRANCHED, 'var dead')], ['nodejs'],
				new HaxeQueryPlugin().lexicalRegions(BRANCHED)
			)
		);
	}

	/** With the flag unlisted NEITHER branch is provable — the conservative answer, not the inverted one. */
	public function testUnknownConditionRefusesBothBranches(): Void {
		Assert.equals(
			'`#if nodejs`',
			CondRegionLiveness.unproven(BRANCHED, SHAPE, [at(BRANCHED, 'var live')], [], new HaxeQueryPlugin().lexicalRegions(BRANCHED))
		);
		Assert.notNull(
			CondRegionLiveness.unproven(BRANCHED, SHAPE, [at(BRANCHED, 'var dead')], [], new HaxeQueryPlugin().lexicalRegions(BRANCHED))
		);
	}

	/** ONE span in a dead branch condemns the whole set — the caller writes them as one candidate. */
	public function testOneDeadOffsetCondemnsTheSet(): Void {
		Assert.notNull(CondRegionLiveness.unproven(
			BRANCHED, SHAPE, [at(BRANCHED, 'var live'), at(BRANCHED, 'var dead')], ['nodejs'],
			new HaxeQueryPlugin().lexicalRegions(BRANCHED)
		));
	}

	/**
	 * A span that STRADDLES a region is condemned by its interior, though both its ends are in
	 * live code.
	 *
	 * The shape a two-point sample cannot see, and the one a risky rewrite of a whole member or
	 * loop containing a `#if` actually produces: the endpoints prove nothing about the bytes
	 * between them, and the whole range is what gets rewritten.
	 */
	public function testASpanStraddlingADeadBranchIsCondemned(): Void {
		final head: Int = BRANCHED.indexOf('public function new');
		final tail: Int = BRANCHED.indexOf('}\n', BRANCHED.indexOf('#end'));
		Assert.isNull(
			CondRegionLiveness.unproven(
				BRANCHED, SHAPE, [new Span(head, head), new Span(tail, tail)], ['nodejs'],
				new HaxeQueryPlugin().lexicalRegions(BRANCHED)
			),
			'both ENDS of the straddle are in live code, which is what makes the interior invisible to a two-point check'
		);
		Assert.equals(
			'`#else` of `#if nodejs`',
			CondRegionLiveness.unproven(BRANCHED, SHAPE, [new Span(head, tail)], ['nodejs'], new HaxeQueryPlugin().lexicalRegions(BRANCHED))
		);
	}

	/** An `#elseif` is live only when its own flag holds AND every earlier branch is refuted. */
	public function testElseIfNeedsItsPredecessorsRefuted(): Void {
		final source: String =
			'class C {\n\n\t#if js\n\tvar a:Int = 1;\n\t#elseif nodejs\n\tvar b:Int = 2;\n\t#else\n\tvar c:Int = 3;\n\t#end\n\n}\n';
		Assert.isNull(CondRegionLiveness.unproven(
			source, SHAPE, [at(source, 'var a')], ['js', 'nodejs'],
			new HaxeQueryPlugin().lexicalRegions(source)
		));
		Assert.equals(
			'`#elseif nodejs` of `#if js`',
			CondRegionLiveness.unproven(
				source, SHAPE, [at(source, 'var b')], ['js', 'nodejs'],
				new HaxeQueryPlugin().lexicalRegions(source)
			)
		);
		Assert.equals(
			'`#else` of `#if js`',
			CondRegionLiveness.unproven(
				source, SHAPE, [at(source, 'var c')], ['js', 'nodejs'],
				new HaxeQueryPlugin().lexicalRegions(source)
			)
		);
	}

	/**
	 * A branch keyword whose condition the reader could NOT delimit is unknown, not an `#else`.
	 *
	 * `CondDirective.condition` is null for two different facts — a keyword that takes none, and
	 * a condition-bearing keyword whose tail was undelimitable — and reading the second as the
	 * first declares the branch live whenever the opener is refuted, granting a region the
	 * compiler compiles only under a condition nobody read. An unbalanced group is the undelimitable
	 * shape: a group broken across lines is delimited like any other.
	 */
	public function testUndelimitableBranchConditionIsUnknownNotAnElse(): Void {
		final undelimitable: String = 'class C {\n\n\t#if !nodejs\n\tvar a:Int = 1;\n\t#elseif (js || sys\n\tvar b:Int = 2;\n\t#end\n\n}\n';
		Assert.notNull(
			CondRegionLiveness.unproven(
				undelimitable, SHAPE, [at(undelimitable, 'var b')], ['nodejs', 'js'],
				new HaxeQueryPlugin().lexicalRegions(undelimitable)
			),
			'the opener is provably false, so an `#else` reading would call this branch live'
		);
		// The one variable: the same region with a condition the reader CAN delimit is granted,
		// so the refusal above is about the undelimitable tail and not about the shape.
		final delimitable: String = 'class C {\n\n\t#if !nodejs\n\tvar a:Int = 1;\n\t#elseif (js || sys)\n\tvar b:Int = 2;\n\t#end\n\n}\n';
		Assert.isNull(
			CondRegionLiveness.unproven(
				delimitable, SHAPE, [at(delimitable, 'var b')], ['nodejs', 'js'],
				new HaxeQueryPlugin().lexicalRegions(delimitable)
			),
			'a delimitable `#elseif` after a refuted opener IS live'
		);
	}

	/** A dead OUTER region is reported, not the inner one it makes moot. */
	public function testOutermostUnprovenRegionIsReported(): Void {
		final source: String = 'class C {\n\n\t#if nodejs\n\t#else\n\t#if sys\n\tvar deep:Int = 1;\n\t#end\n\t#end\n\n}\n';
		// BOTH frames are unproven here, and they carry different text — so the assertion fails
		// if the innermost were reported instead, which a same-text fixture could not discriminate.
		Assert.equals(
			'`#else` of `#if nodejs`',
			CondRegionLiveness.unproven(source, SHAPE, [at(source, 'var deep')], ['nodejs'], new HaxeQueryPlugin().lexicalRegions(source))
		);
	}

	/** Code after `#end` is outside the region again — a walk that forgot to pop would condemn the rest of the file. */
	public function testRegionEndsAtItsCloser(): Void {
		final source: String = 'class C {\n\n\t#if nodejs\n\t#else\n\tvar dead:Int = 1;\n\t#end\n\tvar after:Int = 2;\n\n}\n';
		Assert.isNull(
			CondRegionLiveness.unproven(source, SHAPE, [at(source, 'var after')], ['nodejs'], new HaxeQueryPlugin().lexicalRegions(source))
		);
	}

	/**
	 * A stray branch or closer with no open region is IGNORED, and the code beside it stays
	 * live rather than becoming a branch of nothing.
	 *
	 * The permissive direction of the two ignore paths in `apply`: a stray `#else` that pushed a
	 * frame would make everything after it a branch whose guard nothing constrains.
	 */
	public function testStrayDirectivesDoNotOpenARegion(): Void {
		final source: String = 'class C {\n\n\t#end\n\tvar loose:Int = 1;\n\t#else\n\tvar after:Int = 2;\n\n}\n';
		Assert.isNull(
			CondRegionLiveness.unproven(source, SHAPE, [at(source, 'var loose')], [], new HaxeQueryPlugin().lexicalRegions(source))
		);
		Assert.isNull(
			CondRegionLiveness.unproven(source, SHAPE, [at(source, 'var after')], [], new HaxeQueryPlugin().lexicalRegions(source))
		);
	}

	/**
	 * An empty span list has nothing to refuse.
	 *
	 * It also guards the walk's own last sweep, which reads `sorted[sorted.length - 1]`: on js
	 * that index is `undefined` and the answer stays null by accident, but on a static target it
	 * throws — so the early return is load-bearing where this assertion cannot see it.
	 */
	public function testNoOffsetsIsLive(): Void {
		Assert.isNull(CondRegionLiveness.unproven(BRANCHED, SHAPE, [], [], new HaxeQueryPlugin().lexicalRegions(BRANCHED)));
	}

	@:pin('control')
	@:killer('M-LIVENESS-DEAD')
	public function testDeadSpansAreWhatNoConfigurationCompiles(): Void {
		// Under a build that defines `nodejs`, the `#else` is dead and the `#if` branch live; a second build defining
		// nothing it can decide keeps both live, since `nodejs` is unknown there. A build that provably leaves `nodejs`
		// undefined kills the `#if` branch.
		final regions: Array<LexRegion> = new HaxeQueryPlugin().lexicalRegions(BRANCHED);
		final nodejs: DefineFacts = { defined: ['nodejs'], undefined: [] };
		final dead: Array<Span> = CondRegionLiveness.deadSpans(BRANCHED, SHAPE, [nodejs], regions);
		final deadText: String = dead.map(d -> BRANCHED.substring(d.from, d.to)).join('|');
		Assert.isTrue(deadText.indexOf('var dead') >= 0 && deadText.indexOf('var live') < 0, deadText);
		Assert.equals(0, CondRegionLiveness.deadSpans(BRANCHED, SHAPE, [nodejs, { defined: [], undefined: [] }], regions).length);
		final none: Array<Span> = CondRegionLiveness.deadSpans(BRANCHED, SHAPE, [{ defined: [], undefined: ['nodejs'] }], regions);
		final noneText: String = none.map(d -> BRANCHED.substring(d.from, d.to)).join('|');
		Assert.isTrue(noneText.indexOf('var live') >= 0 && noneText.indexOf('var dead') < 0, noneText);
		Assert.equals(0, CondRegionLiveness.deadSpans(BRANCHED, SHAPE, [], regions).length);
	}

	@:pin('control')
	@:killer('M-COND-QUOTED-ESCAPE-OFF')
	public function testAnEscapedQuoteDoesNotEndAConditionLiteral(): Void {
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(flag == "\\"" || flag == "1")', SHAPE, VALUED));
		Assert.equals(true, CondRegionLiveness.evaluateFacts('(flag == \'\\\'\' || flag == "1")', SHAPE, VALUED));
	}

	@:pin('control')
	@:killer('M-COND-QUOTED-UNTERMINATED')
	public function testAnUnterminatedConditionLiteralStaysUnknown(): Void {
		Assert.isNull(CondRegionLiveness.evaluateFacts('flag == "1', SHAPE, VALUED));
		Assert.isNull(CondRegionLiveness.evaluateFacts('flag == "1\n"', SHAPE, VALUED));
		Assert.isNull(CondRegionLiveness.evaluateFacts('flag == "1\\', SHAPE, VALUED));
		Assert.isNull(CondRegionLiveness.evaluateFacts('(semv > version("1.0.0))', SHAPE, VALUED));
	}

	/** Each enclosing branch proves its own condition and refutes the ones before it, taken apart where that decides a flag. */
	@:pin('control')
	@:killer('M-PROVEN-AT-OFF')
	public function testWhatTheRegionsAroundAPositionProve(): Void {
		final source: String = '#if (a && !b)\nfirst\n#if e\nnested\n#end\ntail\n#elseif (c || d)\nsecond\n#else\nthird\n#end\noutside';
		final regions: Array<LexRegion> = new HaxeQueryPlugin().lexicalRegions(source);
		function proven(needle: String): String {
			final facts: DefineFacts = CondRegionLiveness.provenAt(source, SHAPE, source.indexOf(needle), regions);
			return '${facts.defined.join(',')}|${facts.undefined.join(',')}';
		}
		Assert.equals('a|b', proven('first'));
		Assert.equals('|', proven('second'));
		Assert.equals('a,e|b', proven('nested'));
		Assert.equals('a|b', proven('tail'));
		Assert.equals('|c,d', proven('third'));
		Assert.equals('|', proven('outside'));
		final undefinedX: Array<Span> = [at('#if X\nx\n#else\ny\n#end', 'y')];
		final other: String = '#if X\nx\n#else\ny\n#end';
		Assert.isNull(CondRegionLiveness.unprovenUnder(other, SHAPE, undefinedX, UNDEFINED_X, []));
		Assert.notNull(CondRegionLiveness.unproven(other, SHAPE, undefinedX, [], []));
	}

	/** A zero-length span at `needle`'s first occurrence — the shape an insertion has. */
	private static function at(source: String, needle: String): Span {
		final from: Int = source.indexOf(needle);
		return new Span(from, from);
	}

}
