package unit.check.common.control;

import anyparse.check.Linter;
import anyparse.check.Severity;
import anyparse.check.common.control.PreferIfExpressionReturn;
import anyparse.check.common.control.PreferSwitch;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.CanonicalEdit;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.SymbolIndex;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

/**
 * The `prefer-switch` check: a STATEMENT-position `if` / `else if` chain testing one
 * or more expressions against constant values is flagged `Info` and rewritten to a
 * `switch` by `--fix`. A chain over different discriminants, a non-equality or `!=`
 * condition, a non-constant or interpolated operand, an extra conjunct that is not an
 * equality, a non-uniform discriminant tuple, a discriminant carrying a call / construction
 * / write (gate 5's `CheckScan.mutationKinds` set), or a lone `if`
 * is not flagged; neither is a qualified static the `SymbolIndex` cannot prove constant (a
 * plain `static var`, a `#if`-guarded declaration).
 *
 * A chain with NO trailing `else` closes with an EMPTY `case _:` (gate 7) when it stands in a
 * statement list and no conditional region follows it: `testNoTrailingElseClosesWithAnEmptyWildcard`
 * pins the subjects an earlier wildcard-less waiver miscompiled, and `testGuardedTrailingElseNotFlagged`
 * the `#if`-guarded `else`, which never reaches the `if`'s else-slot at all.
 *
 * Value-position chains belong to `prefer-switch-expression` and are not matched here.
 */
class PreferSwitchCheckTest extends Test {

	/** The trigger shape written INSIDE a `macro …` quotation, where the chain is AST the macro builds. */
	private static inline final QUOTED: String = 'class C {\n\tfunction f(x:Int):Void {\n\t\tfinal e = macro {\n\t\t\tif (x == 1) f();\n'
		+ '\t\t\telse if (x == 2) g();\n\t\t\telse if (x == 3) i();\n\t\t\telse h();\n\t\t};\n\t}\n}\n';

	/** The same shape quoted AND then written as real code — exactly one of the two is a finding. */
	private static inline final QUOTED_THEN_RUNTIME: String = 'class C {\n\tfunction f(x:Int):Void {\n\t\tfinal e = macro {\n'
		+ '\t\t\tif (x == 1) f();\n\t\t\telse if (x == 2) g();\n\t\t\telse if (x == 3) i();\n\t\t\telse h();\n\t\t};\n'
		+ '\t\tif (x == 1) f();\n\t\telse if (x == 2) g();\n\t\telse if (x == 3) i();\n\t\telse h();\n\t}\n}\n';

	/**
	 * An enum-abstract module: its values are exhaustiveness-checked by the compiler, and
	 * two fixtures below need the SAME module to differ only in the trailing `else`.
	 */
	private static final ENUM_ABSTRACT: String = 'enum abstract NodeMeta(Int) {\n\tfinal ALPHA = 0;\n\tvar BETA = 1;\n\tvar GAMMA = 2;\n}';

	/** Two values sharing one underlying value, beside a distinct one — gate 9's fixture. */
	private static final MODES: String = 'enum abstract Mode(Int) {\n\tfinal DEFAULT = 0;\n\tfinal AUTO = 0;\n\tfinal LINES = 1;\n}';

	/** An enum abstract overloading `==` — gate 10's fixture. */
	private static final OVERLOADING: String = 'enum abstract Mode(Int) from Int to Int {\n\tvar A = 1;\n\tvar B = 2;\n\n'
		+ '\t@:op(A == B) static function eq(a:Mode, b:Mode):Bool {\n\t\treturn true;\n\t}\n}';

	/** A plain enum: two argument-less constructors and one taking a value. */
	private static final PLAIN_ENUM: String = 'enum Kind {\n\tAlpha;\n\tBeta;\n\tHeld(n:Int);\n}';

	/** The chain over a plain enum's bare constructors every shadowing row varies. */
	private static final BARE_CONSTRUCTORS: String = 'if (k == Alpha) p(); else if (k == Beta) q(); else r();';

	/** Rewriting a chain inside a REIFICATION subtree changes the `EIf` tree the macro emits into an `ESwitch`. */
	public function testMacroQuotationNotFlagged(): Void {
		Assert.equals(0, linted(QUOTED).length);
	}

	/** …and the skip is the quotation's SUBTREE, not everything that follows it. */
	public function testChainAfterMacroQuotationStillFlagged(): Void {
		CheckFixture.assertOnlyAfterQuotation(linted(QUOTED_THEN_RUNTIME), QUOTED_THEN_RUNTIME, 'chain');
	}

	public function testStringChainFlagged(): Void {
		final vs: Array<Violation> = violations(wrap("if (x == 'a') a(); else if (x == 'b') b(); else c();"));
		Assert.equals(1, vs.length);
		Assert.equals('prefer-switch', vs[0].rule);
		Assert.equals(Severity.Info, vs[0].severity);
	}

	public function testIntChainFlagged(): Void {
		Assert.equals(1, violations(wrap('if (n == 1) a(); else if (n == 2) b(); else c();')).length);
	}

	public function testFieldAccessDiscriminantFlagged(): Void {
		Assert.equals(1, violations(wrap("if (child.nodeName == 'f') a(); else if (child.nodeName == 'g') b(); else c();")).length);
	}

	public function testLiteralLeftOperandFlagged(): Void {
		Assert.equals(1, violations(wrap('if (1 == n) a(); else if (2 == n) b(); else c();')).length);
	}

	public function testThreeRungChainSingleFinding(): Void {
		Assert.equals(1, violations(wrap("if (x == 'a') a(); else if (x == 'b') b(); else if (x == 'c') c(); else d();")).length);
	}

	public function testDifferentDiscriminantsNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (x == 1) a(); else if (y == 2) b(); else c();')).length);
	}

	public function testNonEqualityNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (x == 1) a(); else if (x > 2) b(); else c();')).length);
	}

	public function testNonLiteralOperandNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (x == y) a(); else if (x == z) b(); else c();')).length);
	}

	public function testInterpolatedStringNotFlagged(): Void {
		Assert.equals(0, violations(wrap("if (x == '$y') a(); else if (x == '$z') b(); else c();")).length);
	}

	public function testCallDiscriminantNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (get() == 1) a(); else if (get() == 2) b(); else c();')).length);
	}

	/**
	 * Gate 5 covers every `CheckScan.mutationKinds` node, not just a call. A chain reads its
	 * discriminant per rung and the switch reads it ONCE, so an increment there is the same
	 * behaviour change a call is: `arr[i++]` over `[9, 2]` answers the SECOND rung as an
	 * `if` chain and the catch-all as a `switch`. On the shipped binary before the gate was
	 * widened it converted, and the two programs printed `two` and `other`.
	 */
	public function testIncrementDiscriminantNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (arr[i++] == 1) a(); else if (arr[i++] == 2) b(); else c();')).length);
	}

	/** The assignment half of the same gate — `arr[i = i + 1]` is read once by the switch. */
	public function testAssignmentDiscriminantNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (arr[i = i + 1] == 1) a(); else if (arr[i = i + 1] == 2) b(); else c();')).length);
	}

	/** The construction half — `new B()` runs a constructor per rung, once after the rewrite. */
	public function testNewDiscriminantNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (new B().v == 1) a(); else if (new B().v == 2) b(); else c();')).length);
	}

	public function testLoneIfNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (x == 1) a();')).length);
	}

	public function testSingleIfElseNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (x == 1) a(); else b();')).length);
	}

	public function testNotEqChainNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (x != 1) a(); else if (x != 2) b(); else c();')).length);
	}

	public function testFixToSwitch(): Void {
		final fixed: String = fixedSource(wrap("if (x == 'a') a(); else if (x == 'b') b(); else c();"));
		Assert.isTrue(fixed.indexOf('switch (x)') >= 0);
		Assert.isTrue(fixed.indexOf("case 'a':") >= 0);
		Assert.isTrue(fixed.indexOf("case 'b':") >= 0);
		Assert.isTrue(fixed.indexOf('case _:') >= 0);
	}

	/**
	 * The `;` before an `else` is elided, so a then-branch arrives BARE (`return 1`, `throw 'b'`)
	 * and the `;` after the last branch belonged to the whole chain. Every `case` body must end
	 * terminated, or the switch does not compile (`Missing ;`).
	 */
	@:pin('control')
	@:killer('M-SWITCH-BARE-BODY-VERBATIM')
	public function testBareBranchBodiesGainATerminator(): Void {
		final fixed: String = fixedSource(wrap("if (x == 1) return 1 else if (x == 2) throw 'b' else trace(3);"));
		Assert.isTrue(fixed.indexOf('return 1;') >= 0, fixed);
		Assert.isTrue(fixed.indexOf("throw 'b';") >= 0, fixed);
		Assert.isTrue(fixed.indexOf('trace(3);') >= 0, fixed);
		Assert.equals(-1, fixed.indexOf(';;'), fixed);
	}

	/**
	 * The chain from a value-returning lambda block, `x -> { if (…) a else if (…) b else c; }`:
	 * every branch is a bare VALUE, and the switch stays the block's last expression, so each
	 * `case` yields its value with a `;` of its own.
	 */
	@:pin('control')
	@:killer('M-SWITCH-BARE-BODY-VERBATIM')
	public function testValueChainInALambdaBlockGainsTerminators(): Void {
		final fixed: String = fixedSource(
			wrap("final g = file -> {\n\t\t\tif (file == 'A') one else if (file == 'B') two else null;\n\t\t};")
		);
		Assert.isTrue(fixed.indexOf("case 'A': one;") >= 0, fixed);
		Assert.isTrue(fixed.indexOf("case 'B': two;") >= 0, fixed);
		Assert.isTrue(fixed.indexOf('case _: null;') >= 0, fixed);
	}

	/** A body that already ends in its own `;` or in a closing `}` is taken verbatim — never `;;`, never `};`. */
	@:pin('control')
	@:killer('M-SWITCH-TERMINATED-BODY-DOUBLED')
	public function testTerminatedBranchBodiesAreNotDoubled(): Void {
		final fixed: String = fixedSource(wrap('if (x == 1) { a(); } else if (x == 2) b(); else y << if (e) c();'));
		Assert.isTrue(fixed.indexOf('switch (x)') >= 0, fixed);
		Assert.equals(-1, fixed.indexOf(';;'), fixed);
		Assert.equals(-1, fixed.indexOf('};'), fixed);
	}

	/**
	 * Gate 7: a chain with no trailing `else` closes with an EMPTY `case _:` — the chain does nothing
	 * when no rung matches, and neither does that arm. The wildcard is what makes every such switch
	 * compile: without it a `Bool`, an enum-abstract or a tuple subject is exhaustiveness-checked and
	 * the switch fails (`Unmatched patterns`), which is why an earlier waiver that OMITTED it kept
	 * leaking non-compiling output. The fixtures are those shapes — an `Int` local, an `Int` parameter
	 * over cross-file constants, a `Bool`, an enum-abstract subject and a tuple — each now converted.
	 */
	@:pin('control')
	@:killer('M-SWITCH-ELSELESS-REFUSED')
	public function testNoTrailingElseClosesWithAnEmptyWildcard(): Void {
		final consts: String = 'class NodeMeta {\n\tpublic static inline final ALPHA:Int = 0;\n\tpublic static inline final BETA:Int = 1;\n'
			+ '\tpublic static inline final GAMMA:Int = 2;\n}';
		final params: String = wrapWithParams(
			'stripes:Int',
			'if (stripes == NodeMeta.ALPHA) p(); else if (stripes == NodeMeta.BETA) q(); else if (stripes == NodeMeta.GAMMA) r();'
		);
		final tuple: String = wrap('var a:Int = 1;\n\t\tvar b:Int = 2;\n\t\tif (a == 1 && b == 2) p(); else if (a == 3 && b == 4) q();');
		Assert.equals(1, violations(wrap('var r:Int = 1;\n\t\tif (r == 1) a(); else if (r == 2) b();')).length);
		Assert.equals(1, violations(params, consts).length);
		Assert.equals(1, violations(wrap('var b:Bool = true;\n\t\tif (b == true) p(); else if (b == null) q();')).length);
		Assert.equals(
			1, violations(wrap('var k:NodeMeta = NodeMeta.ALPHA;\n\t\tif (k == 1) p(); else if (k == 2) q();'), ENUM_ABSTRACT).length
		);
		Assert.equals(1, violations(tuple).length);
		final fixed: String = fixedSource(tuple);
		Assert.isTrue(fixed.indexOf('case [3, 4]: q();\n\tcase _:\n}') >= 0, fixed);
	}

	/**
	 * A `#if`-guarded trailing `else` does NOT reach the `if`'s else-slot: it projects as a SIBLING
	 * `Conditional` wrapping an `OrphanElseStmt` —
	 * `(IfStmt cond then (IfStmt …)) (Conditional (OrphanElseStmt …))` — so the chain reads as
	 * else-less. Closing it with `case _:` would strand the `#if` block, which no longer parses
	 * (`Expected }`), so gate 7 refuses an else-less chain whose next sibling is a conditional region.
	 */
	@:pin('control')
	@:killer('M-SWITCH-ELSELESS-GUARDED-ELSE')
	public function testGuardedTrailingElseNotFlagged(): Void {
		Assert.equals(0, violations(wrap('var n:Int = 1;\n\t\tif (n == 1) a(); else if (n == 2) b(); #if js else c(); #end')).length);
	}

	public function testRegisteredInBuiltins(): Void {
		CheckFixture.assertRegistered('prefer-switch');
	}

	public function testSkipParseNoCrash(): Void {
		Assert.equals(0, violations('class Bad { function f() { ').length);
	}

	/** A chain carrying a comment is still flagged but not auto-converted (the comment would be lost). */
	public function testCommentChainReportedNotFixed(): Void {
		final src: String = wrap('if (x == 1) a(); // one\n\t\telse if (x == 2) b(); else c();');
		Assert.equals(1, violations(src).length);
		Assert.equals(-1, fixedSource(src).indexOf('switch'));
	}

	/**
	 * Axis 2 on the statement path: a rung condition may be a `&&`-conjunction of
	 * equalities over a consistent tuple of discriminants.
	 */
	public function testTupleChainFlaggedAndFixed(): Void {
		final src: String = wrap('if (a == 1 && b == 2) p(); else if (a == 3 && b == 4) q(); else r();');
		Assert.equals(1, violations(src).length);
		final fixed: String = fixedSource(src);
		Assert.isTrue(fixed.indexOf('switch [a, b] {') >= 0);
		Assert.isTrue(fixed.indexOf('case [1, 2]: p();') >= 0);
		Assert.isTrue(fixed.indexOf('case [3, 4]: q();') >= 0);
		Assert.isTrue(fixed.indexOf('case _: r();') >= 0);
	}

	/**
	 * A rung testing a different second discriminant is not a uniform tuple. The
	 * trailing `else` keeps gate 7 out of the question, so only the uniform-tuple gate can refuse.
	 */
	public function testNonUniformTupleNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (a == 1 && b == 2) p(); else if (a == 3 && c == 4) q(); else r();')).length);
	}

	/**
	 * A conjunct that is not an EQUALITY rejects the whole chain. `n > 0` is a two-operand
	 * comparison with exactly one constant operand, so neither the operand-arity check nor
	 * the one-constant-per-equality gate can reject it first — the `eqKind` test is the one
	 * under test. The trailing `else` keeps gate 7 out of the question too.
	 */
	public function testExtraConjunctNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (a == 1 && n > 0) p(); else if (a == 2 && n > 0) q(); else r();')).length);
	}

	/**
	 * Axis 3 on the statement path: a `static inline final` constant declared in ANOTHER
	 * module is a valid case pattern, so the chain converts to a switch over it.
	 */
	public function testCrossFileConstantChainFlaggedAndFixed(): Void {
		final consts: String =
			'class NodeMeta {\n\tpublic static inline final ALPHA:String = \'a\';\n\tpublic static inline final BETA:String = \'b\';\n}';
		final src: String = wrap('if (k == NodeMeta.ALPHA) p(); else if (k == NodeMeta.BETA) q(); else r();');
		Assert.equals(1, violations(src, consts).length);
		final fixed: String = fixedSource(src, consts);
		Assert.isTrue(fixed.indexOf('switch (k)') >= 0);
		Assert.isTrue(fixed.indexOf('case NodeMeta.ALPHA: p();') >= 0);
		Assert.isTrue(fixed.indexOf('case NodeMeta.BETA: q();') >= 0);
	}

	/** A plain `static var` is a compile error in a pattern — the same chain must stay untouched. */
	public function testCrossFileStaticVarNotFlagged(): Void {
		final consts: String = "class NodeMeta {\n\tpublic static var ALPHA:String = 'a';\n\tpublic static var BETA:String = 'b';\n}";
		Assert.equals(0, violations(wrap('if (k == NodeMeta.ALPHA) p(); else if (k == NodeMeta.BETA) q(); else r();'), consts).length);
	}

	/** A constant declared inside `#if` is branch-dependent while the index is branch-blind. */
	public function testCrossFileGuardedConstantNotFlagged(): Void {
		final consts: String = 'class NodeMeta {\n\t#if js\n\tpublic static inline final ALPHA:String = \'a\';\n'
			+ '\tpublic static inline final BETA:String = \'b\';\n\t#end\n}';
		Assert.equals(0, violations(wrap('if (k == NodeMeta.ALPHA) p(); else if (k == NodeMeta.BETA) q(); else r();'), consts).length);
	}

	/**
	 * A `null` operand is a literal like any other and converts to `case null:` — which is
	 * also what keeps the `nullable-switch-missing-null` exposure the docs discuss visible
	 * on the result rather than silently dropped.
	 */
	public function testNullPatternChainFlaggedAndFixed(): Void {
		final src: String = wrap('if (x == null) a(); else if (x == 1) b(); else c();');
		Assert.equals(1, violations(src).length);
		final fixed: String = fixedSource(src);
		Assert.isTrue(fixed.indexOf('switch (x)') >= 0);
		Assert.isTrue(fixed.indexOf('case null: a();') >= 0);
		Assert.isTrue(fixed.indexOf('case 1: b();') >= 0);
		Assert.isTrue(fixed.indexOf('case _: c();') >= 0);
	}

	/**
	 * The two switch rules match DISJOINT node kinds, so a VALUE-position ternary chain —
	 * `prefer-switch-expression`'s subject — draws nothing here. The mirror assertion lives
	 * in `PreferSwitchExpressionCheckTest`.
	 */
	public function testTernaryChainNotFlagged(): Void {
		Assert.equals(0, violations(wrap("return x == 'a' ? p : x == 'b' ? q : r;")).length);
	}

	/**
	 * An enum-abstract chain WITH a trailing `else` converts — the qualified-static arm
	 * resolves the values and the wildcard makes the result compile. The negative twin in
	 * `testNoTrailingElseNotFlagged` uses the SAME module and chain, differing only in the
	 * `else`, so neither can pass on a dead qualified-static arm.
	 */
	public function testEnumAbstractChainWithElseFlagged(): Void {
		final src: String = wrap('if (k == NodeMeta.ALPHA) p(); else if (k == NodeMeta.BETA) q(); else r();');
		Assert.equals(1, violations(src, ENUM_ABSTRACT).length);
	}

	/**
	 * The bare-identifier constant arm reaches the STATEMENT rule too, and not by a second
	 * implementation: `prefer-switch` and `prefer-switch-expression` share ONE scanner
	 * (`SwitchChain`), so gate 6 is a single body of code and the two rules cannot drift apart
	 * on what counts as a `case` pattern. This is that shared gate seen from the statement side.
	 */
	public function testBareStaticInlineConstantChainFlagged(): Void {
		final src: String = "class C {\n\tstatic inline final alpha:String = 'a';\n\tstatic inline final beta:String = 'b';\n"
			+ '\tstatic function f(text:String):Void {\n\t\tif (text == alpha) p(); else if (text == beta) q(); else r();\n\t}\n}';
		final vs: Array<Violation> = violations(src);
		Assert.equals(1, vs.length);
		Assert.equals('prefer-switch', vs[0].rule);
		Assert.isTrue(fixedSource(src).indexOf('case alpha: p();') >= 0);
	}

	/**
	 * …and so does the refusal. A local operand is a CAPTURE in a pattern, which would make the
	 * first arm swallow every value; the statement rule inherits the binding proof unchanged.
	 */
	public function testBareLocalOperandChainNotFlagged(): Void {
		Assert.equals(
			0,
			violations(
				"class C {\n\tstatic function f(text:String):Void {\n\t\tfinal target = 'a';\n\t\tfinal other = 'b';\n"
				+ '\t\tif (text == target) p(); else if (text == other) q(); else r();\n\t}\n}'
			).length
		);
	}

	/**
	 * Gate 9: two enum-abstract values written with different NAMES can be one value
	 * (`DEFAULT = 0; AUTO = 0`). The chain is dead past its first match and so would the switch
	 * be, but the switch carries a `case` the compiler reports unused. The distinct twin over the
	 * SAME module converts, so the refusal cannot pass on a dead enum-abstract arm.
	 */
	@:pin('control')
	@:killer('M-SWITCH-VALUES-NOT-DISTINCT')
	public function testEnumAbstractDuplicateValueNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (k == Mode.DEFAULT) p(); else if (k == Mode.AUTO) q(); else r();'), MODES).length);
		Assert.equals(1, violations(wrap('if (k == Mode.DEFAULT) p(); else if (k == Mode.LINES) q(); else r();'), MODES).length);
	}

	/**
	 * The duplicate is decided by VALUE across spellings: a hexadecimal and a decimal literal, and
	 * a literal against the enum-abstract value it equals (`LINES = 1`).
	 */
	@:pin('control')
	@:killer('M-SWITCH-VALUES-NOT-DISTINCT')
	public function testDuplicateValueAcrossSpellingsNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (x == 16) a(); else if (x == 0x10) b(); else c();')).length);
		Assert.equals(0, violations(wrap('if (k == Mode.LINES) p(); else if (k == 1) q(); else r();'), MODES).length);
	}

	/**
	 * A constant whose value cannot be PROVED refuses the chain — here a `static inline` field
	 * initialized from another one. A rung against a known literal sits beside it, so the two
	 * value keys can only collide if the unknown one is wrongly given one.
	 */
	@:pin('control')
	@:killer('M-SWITCH-UNKNOWN-VALUE-ACCEPTED')
	public function testUnknownConstantValueNotFlagged(): Void {
		final consts: String =
			'class NodeMeta {\n\tpublic static inline final ALPHA:Int = 1;\n\tpublic static inline final BETA:Int = ALPHA;\n}';
		Assert.equals(0, violations(wrap('if (k == NodeMeta.BETA) p(); else if (k == 5) q(); else r();'), consts).length);
	}

	/**
	 * An enum-abstract value written WITHOUT an initializer has the value the language fills in:
	 * the previous value plus one over `Int` (`var I0; var I1 = 5; var I2;` counts 0, 5, 6),
	 * its own name over `String`. `I0` / `I2` are distinct and convert; `I2` against `6` is the
	 * same value and is refused, which pins the count to the previous value rather than to the
	 * member's position.
	 */
	@:pin('control')
	@:killer('M-CASEVALUE-IMPLICIT-NOT-COUNTED')
	@:killer('M-CASEVALUE-NAMING-UNKNOWN')
	public function testImplicitEnumAbstractValues(): Void {
		final counted: String = 'enum abstract Mode(Int) {\n\tvar I0;\n\tvar I1 = 5;\n\tvar I2;\n}';
		final named: String = "enum abstract Mode(String) {\n\tvar X;\n\tvar Y;\n\tvar Z = 'X';\n}";
		Assert.equals(1, violations(wrap('if (k == Mode.I0) p(); else if (k == Mode.I2) q(); else r();'), counted).length);
		Assert.equals(0, violations(wrap('if (k == Mode.I2) p(); else if (k == 6) q(); else r();'), counted).length);
		Assert.equals(1, violations(wrap('if (k == Mode.X) p(); else if (k == Mode.Y) q(); else r();'), named).length);
		Assert.equals(0, violations(wrap('if (k == Mode.X) p(); else if (k == Mode.Z) q(); else r();'), named).length);
	}

	/**
	 * Gate 10's PATTERN half: a switch compares by the built-in equality, so an abstract
	 * overloading `==` is bypassed — `m = Op.B` takes the `A` rung as a chain and the `B` case
	 * as a switch (`--interp` and `-js`). The discriminant is an `Int` parameter, so only the
	 * pattern's own declaration can refuse it.
	 */
	@:pin('control')
	@:killer('M-SWITCH-PATTERN-EQ-OVERLOAD-IGNORED')
	public function testOverloadedEqualityPatternNotFlagged(): Void {
		Assert.equals(
			0, violations(wrapWithParams('k:Int', 'if (k == Mode.A) p(); else if (k == Mode.B) q(); else r();'), OVERLOADING).length
		);
	}

	/**
	 * Gate 10's DISCRIMINANT half: literal patterns, a discriminant DECLARED as the overloading
	 * abstract — only its type can refuse the chain.
	 */
	@:pin('control')
	@:killer('M-SWITCH-DISC-EQ-OVERLOAD-IGNORED')
	public function testOverloadedEqualityDiscriminantNotFlagged(): Void {
		Assert.equals(0, violations(wrapWithParams('k:Mode', 'if (k == 1) p(); else if (k == 2) q(); else r();'), OVERLOADING).length);
	}

	/**
	 * An `==` overload ELSEWHERE in scope is not a reason to refuse: the pattern half is proved
	 * from the constant's own declaration, so an enum-abstract value of a type overloading
	 * nothing still converts beside an unrelated overloading type — the shape every scope holding
	 * the std `UInt` (which declares `@:op(A == B)`) is in.
	 */
	public function testUnrelatedOverloadDoesNotRefuse(): Void {
		final both: String = '$OVERLOADING\n\nenum abstract Plain(Int) {\n\tvar P = 1;\n\tvar Q = 2;\n}';
		Assert.equals(
			1, violations(wrapWithParams('k:Plain', 'if (k == Plain.P) p(); else if (k == Plain.Q) q(); else r();'), both).length
		);
	}

	/**
	 * Gate 7's host: an else-less chain that is the brace-less BODY of another `if` is refused —
	 * as a switch it would no longer hold the `else` a later reader could attach, and the parent is
	 * no statement list. The same chain in a block converts.
	 */
	@:pin('control')
	@:killer('M-SWITCH-ELSELESS-ANY-HOST')
	public function testElselessBracelessBodyNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (c) if (x == 1) a(); else if (x == 2) b();')).length);
		Assert.equals(1, violations(wrap('if (c) {\n\t\t\tif (x == 1) a(); else if (x == 2) b();\n\t\t\tg();\n\t\t}')).length);
	}

	/**
	 * Gate 7's position: the LAST statement of a nested block may be that block's value, which an
	 * else-less `if` and a switch with an empty arm do not type alike, so it is refused there; the same
	 * chain with a statement after it converts, and so does one ending a function's block body.
	 */
	@:pin('control')
	@:killer('M-SWITCH-ELSELESS-LAST-IN-VALUE-BLOCK')
	public function testElselessLastInNestedBlockNotFlagged(): Void {
		Assert.equals(0, violations(wrap('for (i in xs) {\n\t\t\tif (x == 1) a(); else if (x == 2) b();\n\t\t}')).length);
		Assert.equals(1, violations(wrap('for (i in xs) {\n\t\t\tif (x == 1) a(); else if (x == 2) b();\n\t\t\tg();\n\t\t}')).length);
		Assert.equals(1, violations(wrap('g();\n\t\tif (x == 1) a(); else if (x == 2) b();')).length);
	}

	/**
	 * The reported shape (a ScalerView chain): a property-typed enum-abstract subject, braced bodies,
	 * a statement after the chain — converted with an empty `case _:` closing it.
	 */
	@:pin('control')
	@:killer('M-SWITCH-ELSELESS-REFUSED')
	public function testElselessEnumAbstractChainFixed(): Void {
		final src: String = 'class C {\n\tpublic var mode(default, set):Mode;\n\n\tfunction f():Void {\n'
			+ '\t\tif (mode == Mode.LINES) {\n\t\t\tp();\n\t\t} else if (mode == Mode.POINTS) {\n\t\t\tq();\n\t\t}\n\t\tg();\n\t}\n}';
		final modes: String =
			'enum abstract Mode(UInt) {\n\tfinal DEFAULT = 0;\n\tfinal AUTO = 0;\n\tfinal LINES = 1;\n\tfinal POINTS = 2;\n}';
		Assert.equals(1, violations(src, modes).length);
		final fixed: String = fixedSource(src, modes);
		Assert.isTrue(fixed.indexOf('switch (mode) {') >= 0, fixed);
		Assert.isTrue(fixed.indexOf('case Mode.POINTS:') >= 0, fixed);
		Assert.isTrue(fixed.indexOf('\tcase _:\n}\n\t\tg();') >= 0, fixed);
	}

	/**
	 * The `index` a lint `--fix` hands a check is REPORT-scoped: a one-file `--fix` of the chain
	 * leaves the enum abstract's module out of it. The constant proof asks the plugin's resolution
	 * index first, as `run` does, so the finding `run` reported is also fixed.
	 */
	@:pin('control')
	@:killer('M-SWITCH-FIX-REPORT-INDEX-FIRST')
	public function testReportScopedFixIndexStillResolvesTheConstant(): Void {
		final src: String = wrapWithParams('k:Mode', 'if (k == Mode.LINES) p(); else if (k == Mode.POINTS) q(); else r();');
		final modes: String = 'enum abstract Mode(Int) {\n\tvar LINES = 1;\n\tvar POINTS = 2;\n}';
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		final files: Array<{ file: String, source: String }> = entries(src, modes);
		plugin.setResolutionScope({ declared: true, sources: () -> { report: files, projectRoots: [], library: new LibrarySources([]) } });
		final check: PreferSwitch = new PreferSwitch();
		final own: Array<Violation> = CheckFixture.violationsIn(check, files, plugin).filter(v -> v.file == 'C.hx');
		Assert.equals(1, own.length);
		final reportScoped: SymbolIndex = CheckFixture.index([{ file: 'C.hx', source: src }], plugin);
		Assert.equals(1, check.fix(src, own, plugin, reportScoped).length);
	}

	/** A grammar that cannot copy one body leaves the chain alone: an `else` it refused must not become an empty wildcard. */
	@:pin('control')
	@:killer('M-SWITCH-REFUSED-ELSE-DROPPED')
	public function testARefusedElseBodyKeepsTheChain(): Void {
		final src: String = wrap('if (x == 1) a(); else if (x == 2) b(); else c();');
		function editsWithout(text: String): Int {
			final plugin: RefusingConstructsPlugin = new RefusingConstructsPlugin(build -> RefusingConstructs.withoutCopyOf(build, text));
			return CheckFixture.fixOf(new PreferSwitch(), src, violations(src), plugin).length;
		}
		Assert.equals(1, editsWithout('d();'), 'nothing refused');
		Assert.equals(0, editsWithout('b();'), 'a rung');
		Assert.equals(0, editsWithout('c();'), 'the else');
	}

	/**
	 * Gate 6d: an argument-less constructor of the plain enum the discriminant is declared of is a pattern, written bare or
	 * behind its enum, on either side, alone or in a tuple — with an `==` overload elsewhere in the scope too (gate 10).
	 */
	@:pin('control')
	@:killer('M-SWITCH-CONSTRUCTOR-REFUSED')
	public function testPlainEnumConstructorChainFlaggedAndFixed(): Void {
		final bare: String = fixedSource(wrapWithParams('k:Kind', BARE_CONSTRUCTORS), PLAIN_ENUM);
		Assert.isTrue(bare.indexOf('switch (k)') >= 0);
		Assert.isTrue(bare.indexOf('case Alpha: p();') >= 0);
		Assert.isTrue(bare.indexOf('case Beta: q();') >= 0);
		Assert.isTrue(bare.indexOf('case null, _: r();') >= 0);
		final qualified: String = fixedSource(
			wrapWithParams('k:Kind', 'if (k == Kind.Alpha) p(); else if (Kind.Beta == k) q(); else r();'), '$OVERLOADING\n\n$PLAIN_ENUM'
		);
		Assert.isTrue(qualified.indexOf('case Kind.Alpha: p();') >= 0);
		Assert.isTrue(qualified.indexOf('case Kind.Beta: q();') >= 0);
		final tuple: String = fixedSource(
			wrapWithParams('k:Kind, n:Int', 'if (k == Alpha && n == 1) p(); else if (k == Alpha && n == 2) q(); else r();'), PLAIN_ENUM
		);
		Assert.isTrue(tuple.indexOf('switch [k, n]') >= 0);
		Assert.isTrue(tuple.indexOf('case [Alpha, 2]: q();') >= 0);
	}

	/** A constructor taking arguments is a function where it is named alone, never a value a pattern matches. */
	@:pin('control')
	@:killer('M-CTOR-VALUE-WITH-ARGUMENTS')
	public function testConstructorWithArgumentsNotFlagged(): Void {
		final src: String = wrapWithParams('k:Kind', 'if (k == Alpha) p(); else if (k == Held) q(); else r();');
		Assert.equals(0, violations(src, PLAIN_ENUM).length);
	}

	/** A bare name the file binds to a parameter, a local or a field is compared by the chain, where a pattern is the constructor. */
	@:pin('control')
	@:killer('M-CTOR-VALUE-BOUND-NAME')
	public function testShadowedConstructorNotFlagged(): Void {
		Assert.equals(0, violations(wrapWithParams('k:Kind, Alpha:Kind', BARE_CONSTRUCTORS), PLAIN_ENUM).length);
		Assert.equals(0, violations(wrapWithParams('k:Kind', 'final Beta:Kind = k; $BARE_CONSTRUCTORS'), PLAIN_ENUM).length);
	}

	/** …and so is a name an inherited field or a module-level value takes, which no binding of the file shows. */
	@:pin('control')
	@:killer('M-CTOR-VALUE-OUTRANKED-NAME')
	public function testConstructorOutrankedByAFieldNotFlagged(): Void {
		final chain: String = 'function f(k:Kind):Void {\n\t\t$BARE_CONSTRUCTORS\n\t}\n}';
		final base: String = '$PLAIN_ENUM\n\nclass Base {\n\tpublic var Alpha:Kind;\n}\n\nclass Plain {\n\tpublic var other:Kind;\n}';
		Assert.equals(0, violations('class C extends Base {\n\t$chain', base).length);
		Assert.equals(1, violations('class C extends Plain {\n\t$chain', base).length);
		Assert.equals(0, violations('final Alpha:Kind = Kind.Beta;\n\nclass C {\n\t$chain', PLAIN_ENUM).length);
	}

	/**
	 * The discriminant must be proved to hold the enum: an unannotated parameter proves nothing.
	 */
	@:pin('control')
	@:killer('M-SWITCH-CONSTRUCTOR-UNPROVED-TYPE')
	public function testConstructorOfUnprovedTypeNotFlagged(): Void {
		Assert.equals(0, violations(wrapWithParams('k', BARE_CONSTRUCTORS), PLAIN_ENUM).length);
	}

	/** A left operand is typed before the enum is expected, so a bare name another type hosts a value under may be that value. */
	@:pin('control')
	@:killer('M-CTOR-VALUE-UNEXPECTED-RIVAL')
	public function testLeftConstructorARivalHostsNotFlagged(): Void {
		final rival: String = '$PLAIN_ENUM\n\nenum abstract Rival(Kind) to Kind {\n\tvar Alpha = Kind.Beta;\n}';
		final left: String = wrapWithParams('k:Kind', 'if (Alpha == k) p(); else if (Beta == k) q(); else r();');
		Assert.equals(0, violations(left, rival).length);
		Assert.equals(1, violations(left, PLAIN_ENUM).length);
		Assert.equals(1, violations(wrapWithParams('k:Kind', BARE_CONSTRUCTORS), rival).length);
	}

	/** `Other.Alpha` is a static of `Other`, whatever constructor the enum declares under the name. */
	@:pin('control')
	@:killer('M-CTOR-VALUE-ANY-QUALIFIER')
	public function testConstructorNameBehindAnotherTypeNotFlagged(): Void {
		final other: String = '$PLAIN_ENUM\n\nclass Other {\n\tpublic static var Alpha:Kind;\n}';
		final src: String = wrapWithParams('k:Kind', 'if (k == Other.Alpha) p(); else if (k == Kind.Beta) q(); else r();');
		Assert.equals(0, violations(src, other).length);
	}

	/**
	 * `Kind.Alpha` over a parameter named as the enum reads that value's field, and so does it over a static of another type named so or a
	 * call's result.
	 */
	@:pin('control')
	@:killer('M-CTOR-VALUE-VALUE-QUALIFIER')
	public function testConstructorNameBehindAValueNotFlagged(): Void {
		final src: String = wrapWithParams('k:Kind, Kind:Holder', 'if (k == Kind.Alpha) p(); else if (k == Kind.Beta) q(); else r();');
		final holder: String = '$PLAIN_ENUM\n\nclass Holder {\n\tpublic var Alpha:Kind;\n\n\tpublic var Beta:Kind;\n}';
		Assert.equals(0, violations(src, holder).length);
		final nested: String = wrapWithParams('k:Kind', 'if (k == Host.Kind.Alpha) p(); else if (k == Kind.Beta) q(); else r();');
		Assert.equals(0, violations(nested, '$holder\n\nclass Host {\n\tpublic static var Kind:Holder;\n}').length);
		final returned: String = wrapWithParams('k:Kind', 'if (k == held().Alpha) p(); else if (k == Kind.Beta) q(); else r();');
		Assert.equals(0, violations(returned, holder).length);
	}

	/** Gate 9 keys a constructor by its name, so its bare and its qualified spelling are one value. */
	@:pin('control')
	@:killer('M-SWITCH-VALUES-NOT-DISTINCT')
	public function testRepeatedConstructorNotFlagged(): Void {
		final src: String = wrapWithParams('k:Kind', 'if (k == Alpha) p(); else if (k == Kind.Alpha) q(); else r();');
		Assert.equals(0, violations(src, PLAIN_ENUM).length);
	}

	/** `new Alpha(Kind)` names a class spelled as the constructor, and builds an object no pattern compares with. */
	@:pin('control')
	@:killer('M-CTOR-VALUE-ANY-NODE')
	public function testConstructionNamedAsAConstructorNotFlagged(): Void {
		final src: String = wrapWithParams('k:Kind', 'if (k == new Alpha(Kind)) p(); else if (k == Kind.Beta) q(); else r();');
		Assert.equals(0, violations(src, PLAIN_ENUM).length);
	}

	/** Two bare values of an enum abstract may be one value, so neither is taken for a constructor, distinct by its name. */
	@:pin('control')
	@:killer('M-CTOR-VALUE-OF-ANY-TYPE')
	public function testBareEnumAbstractValueIsNoConstructor(): Void {
		final src: String = wrapWithParams('m:Mode', 'if (m == DEFAULT) p(); else if (m == AUTO) q(); else r();');
		Assert.equals(0, violations(src, MODES).length);
	}

	/**
	 * What `Kind` names in a file the resolution index does not hold is
	 * unknown, so its constructors are not proved; a file it holds converts.
	 */
	@:pin('control')
	@:killer('M-CTOR-VALUE-UNINDEXED-FILE')
	public function testConstructorInAnUnindexedFileNotFlagged(): Void {
		final src: String = wrapWithParams('k:Kind', 'if (k == Kind.Alpha) p(); else if (k == Kind.Beta) q(); else r();');
		final all: Array<{ file: String, source: String }> = entries(src, PLAIN_ENUM);
		function found(indexed: Array<{ file: String, source: String }>): Int {
			final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
			plugin.setResolutionScope(
				{ declared: true, sources: () -> { report: indexed, projectRoots: [], library: new LibrarySources([]) } }
			);
			return CheckFixture.violationsIn(new PreferSwitch(), all, plugin).length;
		}
		Assert.equals(1, found(all));
		Assert.equals(0, found(all.slice(1)));
	}

	/**
	 * A constructor pattern reads the subject, so a null of one not declared nullable throws ahead of `case _`: the closing arm
	 * names null at each such position, but for a lone discriminant some rung already tests.
	 */
	@:pin('control')
	@:killer('M-SWITCH-CONSTRUCTOR-NULL-UNNAMED')
	@:killer('M-SWITCH-CONSTRUCTOR-NULL-DECLARED')
	@:killer('M-SWITCH-CONSTRUCTOR-NULL-TESTED')
	@:killer('M-SWITCH-CONSTRUCTOR-NULL-TESTED-TUPLE')
	public function testClosingArmNamesTheNullAConstructorPatternThrowsAt(): Void {
		function closes(expected: String, params: String, body: String): Void {
			final fixed: String = fixedSource(wrapWithParams(params, body), PLAIN_ENUM);
			Assert.isTrue(fixed.indexOf('\tcase $expected\n}') >= 0, fixed);
		}
		closes('null, _: r();', 'k:Kind', BARE_CONSTRUCTORS);
		closes('_: r();', 'k:Null<Kind>', BARE_CONSTRUCTORS);
		closes('null, _:', 'k:Kind', 'if (k == Alpha) p(); else if (k == Beta) q();');
		closes('_: r();', 'k:Kind', 'if (k == null) p(); else if (k == Beta) q(); else r();');
		closes('[null, _], _: r();', 'k:Kind, n:Int', 'if (k == Alpha && n == 1) p(); else if (k == Beta && n == 2) q(); else r();');
		closes('[null, _], _: r();', 'k:Kind, n:Int', 'if (k == null && n == 1) p(); else if (k == Beta && n == 2) q(); else r();');
		closes('_: r();', 'k:Null<Kind>, n:Int', 'if (k == Alpha && n == 1) p(); else if (k == Beta && n == 2) q(); else r();');
		closes(
			'[_, null, _], [_, _, null], _:', 'n:Int, k:Kind, m:Kind',
			'if (n == 1 && k == Alpha && m == Beta) p(); else if (n == 2 && k == Beta && m == Alpha) q();'
		);
	}

	/** A grammar that cannot spell a null pattern the closing arm needs leaves the chain alone: the switch would throw at that null. */
	@:pin('control')
	@:killer('M-SWITCH-REFUSED-NULL-DROPPED')
	public function testARefusedNullPatternKeepsTheChain(): Void {
		final lone: String = '${wrapWithParams('k:Kind', BARE_CONSTRUCTORS)}\n\n$PLAIN_ENUM';
		final chain: String = 'if (k == Alpha && n == 1) p(); else if (k == Beta && n == 2) q(); else r();';
		final tuple: String = '${wrapWithParams('k:Kind, n:Int', chain)}\n\n$PLAIN_ENUM';
		function editsWithout(src: String, text: String, ?shape: (RefShape) -> RefShape): Int {
			final plugin: RefusingConstructsPlugin = new RefusingConstructsPlugin(
				build -> RefusingConstructs.withoutCopyOf(build, text), shape
			);
			return CheckFixture.fixOf(new PreferSwitch(), src, violations(src), plugin).length;
		}
		Assert.equals(1, editsWithout(lone, '_'), 'a lone null needs no wildcard inside');
		Assert.equals(0, editsWithout(lone, 'null'), 'the null');
		Assert.equals(1, editsWithout(tuple, 'd();'), 'nothing refused');
		Assert.equals(0, editsWithout(tuple, '_'), 'the wildcard inside');
		Assert.equals(0, editsWithout(tuple, '[null, _]'), 'the tuple');
		final unnamed: Int = editsWithout(tuple, 'd();', shape -> {
			shape.wildcardPatternName = null;
			return shape;
		});
		Assert.equals(0, unnamed, 'a grammar naming no wildcard');
	}

	/** A static the file imports under the constructor's name is what a left operand reads, typed before the enum is expected. */
	@:pin('control')
	@:killer('M-CTOR-VALUE-IMPORTED-STATIC')
	public function testLeftConstructorAnImportedStaticTakesNotFlagged(): Void {
		final statics: String = '$PLAIN_ENUM\n\nclass Stat {\n\tpublic static var Alpha:Kind;\n}';
		final src: String = wrapWithParams('k:Kind', 'if (Alpha == k) p(); else if (k == Kind.Beta) q(); else r();');
		Assert.equals(0, violations('import Stat.Alpha;\n\n$src', statics).length);
		Assert.equals(1, violations(src, statics).length);
	}

	/** Consecutive early exits over one discriminant are one chain: the switch takes the place of them all and the tail stays behind it. */
	@:pin('control')
	@:killer('M-GUARD-RUN-UNREAD')
	@:killer('M-GUARD-RUN-HEAD-SPAN')
	public function testGuardRunFlaggedAndFixed(): Void {
		final src: String = wrap('if (x == 1) return a();\n\t\tif (x == 2) return b();\n\t\tif (3 == x) return c();\n\t\tg();');
		final found: Array<Violation> = violations(src);
		Assert.equals(1, found.length);
		Assert.isTrue(found[0].message.indexOf('run of early-exit guards testing `x`') == 0, found[0].message);
		final fixed: String = fixedSource(src);
		Assert.isTrue(fixed.indexOf('case 3: return c();\n\tcase _:\n}\n\t\tg();') >= 0, fixed);
		Assert.equals(-1, fixed.indexOf('if ('), fixed);
	}

	/** A throw leaves the function as a return does, and so does a bare `return;`. */
	@:pin('control')
	@:killer('M-LEAVE-THROW-UNREAD')
	public function testGuardRunWithAThrowFlagged(): Void {
		Assert.equals(1, violations(wrap('if (x == 1) throw e;\n\t\tif (x == 2) return;\n\t\tg();')).length);
	}

	/** A block body leaves when a statement of it does on every path: an exit of its own, or an `if` whose two branches both exit. */
	@:pin('control')
	@:killer('M-LEAVE-BLOCK-REFUSED')
	@:killer('M-LEAVE-ONE-BRANCH')
	@:killer('M-LEAVE-REGION-AS-IF')
	public function testGuardRunBlockBodyLeavingOnEveryPath(): Void {
		function runs(expected: Int, block: String): Void {
			final src: String = wrap('if (x == 1) {\n\t\t\t$block\n\t\t}\n\t\tif (x == 2) return b();\n\t\tg();');
			Assert.equals(expected, violations(src).length, block);
		}
		runs(1, 'a(); return b();');
		runs(1, 'if (c) return a(); else throw e;');
		runs(1, 'if (c) { a(); return; } else { return b(); }');
		runs(0, 'if (c) return a(); else b();');
		runs(0, 'if (c) a(); else return b();');
		runs(0, 'if (c) return a();');
		runs(0, '#if js a(); #elseif cpp return b(); #else return a(); #end');
	}

	/** A body that can fall through reaches the next guard, which may match what it changed; a `try` may keep the throw to itself. */
	@:pin('control')
	@:killer('M-LEAVE-FALL-THROUGH')
	public function testGuardBodyFallingThroughNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (x == 1) a();\n\t\tif (x == 2) return b();\n\t\tg();')).length);
		Assert.equals(0, violations(wrap('if (x == 1) x = 2;\n\t\tif (x == 2) b();\n\t\tg();')).length);
		Assert.equals(
			0, violations(wrap('if (x == 1) try { throw a(); } catch (e:String) {}\n\t\tif (x == 2) return b();\n\t\tg();')).length
		);
	}

	/** A `break` or a `continue` of the loop around the run leaves the body but not the function; one of a loop inside it does neither. */
	@:pin('control')
	@:killer('M-LEAVE-LOOP-JUMP')
	public function testGuardBodyBreakingOutOfALoopNotFlagged(): Void {
		function inLoop(block: String): Int {
			final run: String = 'if (x == 1) {\n\t\t\t\t$block\n\t\t\t\treturn a();\n\t\t\t}\n\t\t\tif (x == 2) return b();\n\t\t\tg();';
			return violations(wrap('for (i in xs) {\n\t\t\t$run\n\t\t}')).length;
		}
		Assert.equals(0, inLoop('if (c) break;'));
		Assert.equals(0, inLoop('if (c) continue;'));
		Assert.equals(1, inLoop('while (c) if (d) break;'));
	}

	/** A guard over another discriminant ends the run: alone on either side of it, the guards are no chain. */
	@:pin('control')
	@:killer('M-GUARD-RUN-OTHER-DISCRIMINANT')
	public function testGuardOverAnotherDiscriminantNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (x == 1) return a();\n\t\tif (y == 2) return b();\n\t\tg();')).length);
		Assert.equals(
			1, violations(wrap('if (x == 1) return a();\n\t\tif (x == 2) return b();\n\t\tif (y == 2) return c();\n\t\tg();')).length
		);
	}

	/** One guard is no chain, and a statement between two guards parts them. */
	@:pin('control')
	@:killer('M-SWITCH-ONE-RUNG')
	public function testSingleGuardNotFlagged(): Void {
		Assert.equals(0, violations(wrap('if (x == 1) return a();\n\t\tg();')).length);
		Assert.equals(0, violations(wrap('if (x == 1) return a();\n\t\th();\n\t\tif (x == 2) return b();\n\t\tg();')).length);
	}

	/** A conditional with an else is no guard: its else runs for every other value, the later guards' included. */
	@:pin('control')
	@:killer('M-GUARD-RUN-ELSE-LOST')
	public function testConditionalWithAnElseIsNoGuard(): Void {
		Assert.equals(0, violations(wrap('if (x == 1) return a(); else h();\n\t\tif (x == 2) return b();\n\t\tg();')).length);
	}

	/** A run is taken whole or not at all: one testing a value twice is refused, and no shorter run of its guards is tried. */
	@:pin('control')
	@:killer('M-GUARD-RUN-RETRIED')
	public function testGuardRunTestingAValueTwiceNotFlagged(): Void {
		Assert.equals(
			0, violations(wrap('if (x == 1) return a();\n\t\tif (x == 2) return b();\n\t\tif (x == 1) return c();\n\t\tg();')).length
		);
	}

	/** Gate 7 is read at the run's last guard: a run ending a nested block is refused there, as is one before a guarded else. */
	@:pin('control')
	@:killer('M-GUARD-RUN-WILDCARD-AT-HEAD')
	public function testGuardRunClosesWhereItsLastGuardStands(): Void {
		final run: String = 'if (x == 1) return a();\n\t\tif (x == 2) return b();';
		Assert.equals(0, violations(wrap('for (i in xs) {\n\t\t$run\n\t\t}')).length);
		Assert.equals(0, violations(wrap('$run\n\t\t#if js else c(); #end')).length);
		Assert.equals(1, violations(wrap('for (i in xs) {\n\t\t$run\n\t\tg();\n\t\t}')).length);
		Assert.equals(1, violations(wrap(run)).length);
	}

	/** A comment between two guards would be lost, so the run stays report-only; one after the run is no part of it. */
	@:pin('control')
	@:killer('M-SWITCH-COMMENT-DROPPED')
	public function testCommentedGuardRunReportedNotFixed(): Void {
		final between: String = wrap('if (x == 1) return a();\n\t\t// two\n\t\tif (x == 2) return b();\n\t\tg();');
		Assert.equals(1, violations(between).length);
		Assert.equals(-1, fixedSource(between).indexOf('switch'));
		final after: String = fixedSource(wrap('if (x == 1) return a();\n\t\tif (x == 2) return b();\n\t\t// tail\n\t\tg();'));
		Assert.isTrue(after.indexOf('switch') >= 0 && after.indexOf('// tail') >= 0, after);
	}

	/** A run of returned values closed by one final return is `prefer-if-expression-return`'s, which decides it whole. */
	@:pin('control')
	@:killer('M-GUARD-RUN-CLAIM-IGNORED')
	public function testReturnRunAnotherRuleOwnsNotFlagged(): Void {
		final run: String = 'if (x == 1) return 5;\n\t\tif (x == 2) return 7;\n\t\tif (x == 3) return 9;';
		Assert.equals(0, violations(wrap('$run\n\t\treturn x * 2;')).length, 'owned whole and left as statements');
		Assert.equals(0, violations(wrap('$run\n\t\treturn 11;')).length);
		Assert.equals(0, violations(wrap('if (x == 0) throw e;\n\t\t$run\n\t\treturn 11;')).length);
		Assert.equals(1, violations(wrap('$run\n\t\tg();\n\t\treturn 11;')).length);
	}

	/** A grammar that spells no tuple still has its one-discriminant chains; a chain over several is refused there. */
	@:pin('control')
	@:killer('M-SWITCH-TUPLELESS-GRAMMAR-REFUSED')
	public function testAGrammarWithoutTuplesKeepsItsLoneDiscriminantChains(): Void {
		final plugin: RefusingConstructsPlugin = new RefusingConstructsPlugin(build -> build, shape -> {
			shape.tuplePatternDelimiters = null;
			return shape;
		});
		function found(body: String): Int {
			return CheckFixture.violationsIn(new PreferSwitch(), entries(wrap(body)), plugin).length;
		}
		Assert.equals(1, found('if (x == 1) p(); else if (x == 2) q(); else r();'));
		Assert.equals(1, found('if (x == 1) return p();\n\t\tif (x == 2) return q();\n\t\tr();'));
		Assert.equals(0, found('if (x == 1 && y == 1) p(); else if (x == 2 && y == 2) q(); else r();'));
	}

	/** The fix rewrites the chains it is handed and no other: a finding a reader suppressed keeps its code. */
	@:pin('control')
	@:killer('M-SWITCH-FIX-UNFLAGGED')
	public function testFixRewritesTheFlaggedChainAlone(): Void {
		final src: String = wrap(
			'if (x == 1) p(); else if (x == 2) q(); else r();\n\t\tif (y == 1) return p();\n\t\tif (y == 2) return q();\n\t\tr();'
		);
		final both: Array<Violation> = violations(src);
		Assert.equals(2, both.length);
		for (one in both) {
			final edits: Array<{ span: Span, text: String }> = CheckFixture.fixOf(new PreferSwitch(), src, [one], new HaxeQueryPlugin());
			Assert.same([one.span?.from], edits.map(edit -> edit.span.from));
		}
	}

	/** The other rule owns the last two guards alone and keeps them as statements, so it decides nothing for the run. */
	@:pin('control')
	@:killer('M-GUARD-RUN-PART-OWNED-SILENT')
	public function testRunWhoseLastGuardsAnotherRuleKeepsIsFlagged(): Void {
		final src: String = wrap(
			'if (x == 1) {\n\t\t\ta();\n\t\t\treturn 1;\n\t\t}\n\t\tif (x == 2) {\n\t\t\tb();\n\t\t\treturn 2;\n\t\t}\n'
			+ '\t\tif (x == 3) return 3;\n\t\tif (x == 4) return 4;\n\t\treturn x * 2;'
		);
		Assert.equals(0, CheckFixture.violationsIn(new PreferIfExpressionReturn(), entries(src)).length);
		Assert.equals(1, violations(src).length);
		final fixed: String = fixedSource(src);
		Assert.isTrue(fixed.indexOf('case 4: return 4;') >= 0 && fixed.indexOf('if (') < 0, fixed);
	}

	/** Null safety narrows a field across guards and not across a switch, so a run code may read that narrowing past is not rewritten. */
	@:pin('control')
	@:killer('M-GUARD-RUN-NARROWING-DROPPED')
	@:killer('M-GUARD-RUN-NARROWING-NULL-UNREAD')
	@:killer('M-GUARD-RUN-NARROWING-BODY-UNREAD')
	public function testGuardRunNarrowingAFieldReportedNotFixed(): Void {
		function rewritten(expected: Bool, params: String, body: String): Void {
			final src: String = 'class C {\n\tfinal f:Null<String>;\n\tfunction g($params):Int {\n\t\t$body\n\t\treturn n();\n\t}\n}';
			Assert.equals(1, violations(src).length, body);
			Assert.equals(expected, fixedSource(src).indexOf('switch') >= 0, body);
		}
		final nullFirst: String = 'if (f == null) return 0;\n\t\tif (f == \'x\') return 1;\n\t\tn(f);';
		rewritten(false, '', nullFirst);
		rewritten(true, 'f:Null<String>', nullFirst);
		rewritten(true, 'f:Null<String>', 'if ((f) == null) return 0;\n\t\tif ((f) == \'x\') return 1;\n\t\tn();');
		final readBack: String = 'if (f == \'x\') return f.length;\n\t\tif (f == \'y\') return 1;\n\t\tn();';
		rewritten(false, '', readBack);
		rewritten(true, 'f:Null<String>', readBack);
		rewritten(false, 'y:Int', 'if (f == \'x\' && y == 1) return f.length;\n\t\tif (f == \'y\' && y == 2) return 1;\n\t\tn();');
		rewritten(true, 'y:Int', 'if (f == null && y == 1) return 0;\n\t\tif (f == \'x\' && y == 2) return 1;\n\t\tn();');
		rewritten(false, 'f:Null<String>', 'final clear = () -> f = null;\n\t\t$nullFirst');
		rewritten(true, '', 'if (f == \'x\') return 0;\n\t\tif (f == \'y\') return 1;\n\t\tn(f);');
	}

	/** In a grammar `prefer-if-expression-return` cannot read, that rule owns no guard, so the runs stay this rule's. */
	@:pin('control')
	@:killer('M-RETURN-RULE-UNREAD-GRAMMAR-OWNS')
	public function testGuardRunOfAGrammarTheReturnRuleCannotReadIsFlagged(): Void {
		final plugin: RefusingConstructsPlugin = new RefusingConstructsPlugin(build -> build, shape -> {
			shape.blockStmtKind = null;
			return shape;
		});
		final src: String = wrap('if (x == 1) return a();\n\t\tif (x == 2) return b();\n\t\tg();');
		Assert.equals(1, CheckFixture.violationsIn(new PreferSwitch(), entries(src), plugin).length);
	}

	/** Of a grammar naming no exit nothing is known of a branch leaving, so a null branch code reads the field past keeps the chain. */
	@:pin('control')
	@:killer('M-SWITCH-NARROWING-NO-EXITS')
	public function testAGrammarWithoutExitsKeepsAChainANullTestMayNarrowPast(): Void {
		final src: String = 'class C {\n\tfinal f:Null<String>;\n\tfunction g():Void {\n\t\tif (f == null) n(); else if (f == \'x\') n();\n'
			+ '\t\tn(f);\n\t}\n}';
		final exitless: RefusingConstructsPlugin = new RefusingConstructsPlugin(build -> build, shape -> {
			shape.returnStatementKind = null;
			shape.voidReturnKind = null;
			shape.throwKinds = null;
			return shape;
		});
		Assert.isTrue(fixedSource(src).indexOf('switch') >= 0, 'the null branch falls through');
		Assert.equals(1, CheckFixture.violationsIn(new PreferSwitch(), entries(src), exitless).length);
		Assert.equals(src, CheckFixture.fixedSource(new PreferSwitch(), src, exitless));
	}

	private inline function wrap(body: String): String {
		return wrapWithParams('', body);
	}

	/** The chain-bearing fixture with `params` on the enclosing function — the shape a PARAMETER subject needs. */
	private function wrapWithParams(params: String, body: String): String {
		return 'class C {\n\tfunction f($params):Void {\n\t\t$body\n\t}\n}';
	}

	/** The fixture file set: the chain-bearing module, plus a constants module when one is given. */
	private function entries(src: String, ?constants: String): Array<{ file: String, source: String }> {
		// Each constants type its own module's main type: a sub-type is invisible by its bare name.
		final types: Array<String> = constants == null ? [] : ~/\n\n(?=(enum|class|abstract|typedef|interface)\b)/g.split(constants);
		return [{ file: 'C.hx', source: src }].concat(QueryTestHelpers.rootModules(types));
	}

	private function violations(src: String, ?constants: String): Array<Violation> {
		return CheckFixture.violationsIn(new PreferSwitch(), entries(src, constants));
	}

	/**
	 * The same findings THROUGH THE LINTER — the altitude the central reification gate lives at
	 * (`Linter.run`), so a quoted finding is dropped here and not by the check itself.
	 */
	private function linted(src: String): Array<Violation> {
		return Linter.run([{ file: 'C.hx', source: src }], new HaxeQueryPlugin(), [new PreferSwitch()]);
	}

	private function fixedSource(src: String, ?constants: String): String {
		final check: PreferSwitch = new PreferSwitch();
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final files: Array<{ file: String, source: String }> = entries(src, constants);
		final own: Array<Violation> = CheckFixture.violationsIn(check, files, plugin).filter(v -> v.file == 'C.hx');
		final edits: Array<{ span: Span, text: String }> = check.fix(src, own, plugin, CheckFixture.index(files, plugin));
		return CanonicalEdit.applyEdits(src, edits);
	}

}
