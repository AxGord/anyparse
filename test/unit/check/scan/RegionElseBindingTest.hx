package unit.check.scan;

import anyparse.check.Check;
import anyparse.check.common.control.AsymmetricBranchBraces;
import anyparse.check.common.control.InvertNegatedIfElse;
import anyparse.check.common.control.PreferIfExpressionAssignment;
import anyparse.check.common.control.PreferIfExpressionReturn;
import anyparse.check.common.control.PreferSwitch;
import anyparse.check.common.control.PreferSwitchExpression;
import anyparse.check.common.control.PreferTernaryAssignment;
import anyparse.check.common.control.RedundantElse;
import anyparse.check.common.expressions.PreferLambdaExpressionBody;
import anyparse.check.common.loops.WhileTrueCondition;
import anyparse.check.common.unused.DeadStore;

/**
 * An `if` whose then-body ends in a conditional-compilation region with a branch that ends in an `if` without `else`:
 * in that branch's configuration the `else` written after the body is that inner `if`'s, so the source is not the
 * if / else the tree shows, and every rule that takes the two branches apart leaves it alone. The same shape over a
 * region no configuration of which is open keeps its rewrite, which is what shows the refusal is about the region.
 */
@:nullSafety(Strict) final class RegionElseBindingTest extends Test {

	/** The open branch is the region's last. */
	private static final OPEN_LAST: String = '#if q p(); #else if (c) r(); #end';

	/** The open branch is the region's first. */
	private static final OPEN_FIRST: String = '#if q if (c) r(); #else p(); #end';

	/** The value-position region with an open branch. */
	private static final OPEN_VALUE: String = '#if q if (c) 1 #else 5 #end';

	/** A region that closes in every configuration. */
	private static final CLOSED: String = '#if q p(); #else r(); #end';

	/** The value-position region that closes in every configuration. */
	private static final CLOSED_VALUE: String = '#if q 1 #else 5 #end';

	/** A region the parser keeps raw: an `if` header alone. */
	private static final RAW: String = '#if q if (c) #end r();';

	/** The same in value position. */
	private static final RAW_VALUE: String = '#if q if (c) #end 1';

	/** A region the parser keeps raw that holds no `if`. */
	private static final RAW_CLOSED: String = '#if q @:privateAccess #end r();';

	/** A region the parser keeps raw whose `if` has its `else`. */
	private static final RAW_PAIRED: String = '#if q if (c) p(); else #end r();';

	/** The same in value position. */
	private static final RAW_PAIRED_VALUE: String = '#if q if (c) 1 else #end 1';

	public function new(): Void {
		super();
	}

	@:pin('control')
	@:killer('M-SWITCH-CHAIN-ELSE-REBINDS')
	public function testPreferSwitchKeepsTheChain(): Void {
		kept(new PreferSwitch(), body -> 'if (x == 1) $body else if (x == 2) p(); else r();', CLOSED);
		kept(new PreferSwitch(), body -> 'if (x == 2) p(); else if (x == 1) $body else r();', CLOSED);
	}

	@:pin('control')
	@:killer('M-SWITCH-CHAIN-ELSE-REBINDS')
	public function testPreferSwitchExpressionKeepsTheChain(): Void {
		keptOver(
			new PreferSwitchExpression(), body -> 'final y:Int = if (x == 1) $body else if (x == 2) 2 else 3; trace(y);', [OPEN_VALUE],
			CLOSED_VALUE
		);
	}

	@:pin('control')
	@:killer('M-INVERT-ELSE-REBINDS')
	public function testInvertKeepsTheIf(): Void {
		kept(new InvertNegatedIfElse(), body -> 'if (!c) for (i in 0...x) $body else { p(); }', CLOSED);
	}

	@:pin('control')
	@:killer('M-INVERT-VALUE-ELSE-REBINDS')
	public function testInvertKeepsTheValueIf(): Void {
		keptOver(new InvertNegatedIfElse(), body -> 'trace(if (!c) $body else 3);', [OPEN_VALUE], CLOSED_VALUE);
	}

	/** The `else` is the outer one here; the swap would move the open branch in front of it, so the report stays without an edit. */
	@:pin('control')
	@:killer('M-INVERT-GIVES-ELSE-AWAY')
	public function testInvertDeclinesAnElseBranchThatWouldTakeTheElse(): Void {
		final check: InvertNegatedIfElse = new InvertNegatedIfElse();
		final site: (body: String) -> String = body -> 'if (!c) { p(); } else $body';
		kept(check, site, CLOSED);
		declined(
			check, site(OPEN_LAST),
			'the else branch holds an if without else, which would take the else once the branches swap - brace the branch first'
		);
		keptOver(check, body -> 'trace(if (!c) 3 else $body);', [OPEN_VALUE], CLOSED_VALUE);
	}

	/** A ternary separates its arms with a token no inner `if` can take. */
	@:pin('control')
	@:killer('M-INVERT-TERNARY-GIVES-ELSE-AWAY')
	public function testInvertRewritesATernary(): Void {
		rewritten(new InvertNegatedIfElse(), 'trace(!c ? 3 : $OPEN_VALUE);');
		rewritten(new InvertNegatedIfElse(), 'trace(!c ? $OPEN_VALUE : 3);');
	}

	@:pin('control')
	@:killer('M-REDUNDANT-ELSE-REBINDS')
	public function testRedundantElseKeepsTheElse(): Void {
		keptOver(new RedundantElse(), body -> 'if (c) throw $body; else p();', [OPEN_VALUE], CLOSED_VALUE);
	}

	@:pin('control')
	@:killer('M-BRACES-ELSE-REBINDS')
	public function testAsymmetricBracesAreDeclined(): Void {
		final check: AsymmetricBranchBraces = new AsymmetricBranchBraces();
		final site: (body: String) -> String = body -> 'if (c) if (x == 1) $body else p(); else { p(); r(); }';
		kept(check, site, CLOSED);
		declined(
			check, site(OPEN_LAST),
			'in some configuration the else after a bare branch belongs to an if inside that branch, and braces would take it away'
		);
	}

	@:pin('control')
	@:killer('M-WHILE-TRUE-ELSE-REBINDS')
	public function testWhileTrueKeepsTheBreak(): Void {
		kept(new WhileTrueCondition(), body -> 'while (true) { if (c) $body else break; }', CLOSED);
	}

	@:pin('control')
	@:killer('M-TERNARY-ASSIGNMENT-ELSE-REBINDS')
	public function testPreferTernaryAssignmentKeepsTheIf(): Void {
		keptOver(new PreferTernaryAssignment(), body -> 'var y:Int; if (c) y = $body; else y = 3; trace(y);', [OPEN_VALUE], CLOSED_VALUE);
	}

	/** Where the inner `if` takes the `else`, a false outer condition writes nothing, so the first value is read. */
	@:pin('control')
	@:killer('M-DEAD-STORE-ELSE-REBINDS')
	public function testDeadStoreKeepsTheInitialValue(): Void {
		final site: (body: String) -> String = body -> 'var y:Int = 0; if (c) y = $body; else y = 3; trace(y);';
		Assert.equals(0, CheckFixture.violations(new DeadStore(), wrap(site(OPEN_VALUE))).length);
		Assert.equals(1, CheckFixture.violations(new DeadStore(), wrap(site(CLOSED_VALUE))).length);
	}

	/** A region the parser kept raw may hold the header of an `if`, which no node shows. */
	@:pin('control')
	@:killer('M-RAW-REGION-TAKES-NO-ELSE')
	public function testRawRegionIsNotTrusted(): Void {
		keptOver(
			new PreferIfExpressionAssignment(), body -> 'var y:Int; if (c) y = $body; else if (x == 1) y = 2; else y = 4; trace(y);',
			[RAW_VALUE], CLOSED_VALUE
		);
		keptOver(
			new PreferSwitch(), body -> 'if (x == 1) $body else if (x == 2) p(); else r();',
			[RAW, '#if q if (c) if (x == 3) p(); else #end r();'], RAW_CLOSED
		);
	}

	/** A raw region is judged by its own text: the `if` of its directives is no `if`, and a brace after the region closes it. */
	@:pin('control')
	@:killer('M-RAW-REGION-ALWAYS-TAKES')
	public function testRawRegionWithoutAnIfIsRewritten(): Void {
		for (body in [RAW_CLOSED, "#if q @:note('if') #end r();", '{ $RAW }'])
			rewritten(new PreferSwitch(), 'if (x == 1) $body else if (x == 2) p(); else r();');
	}

	/** An `if` that has its `else` in the region takes no other, whatever stands behind the `#end`. */
	@:pin('control')
	@:killer('M-PAIRED-IF-NO-PAIR')
	public function testRawRegionWhoseIfHasItsElseIsRewritten(): Void {
		rewritten(new PreferSwitch(), 'if (x == 1) $RAW_PAIRED else if (x == 2) p(); else r();');
		rewritten(new InvertNegatedIfElse(), 'if (!c) { p(); } else $RAW_PAIRED');
		rewritten(new PreferTernaryAssignment(), 'var y:Int; if (c) y = $RAW_PAIRED_VALUE; else y = 3; trace(y);');
		rewritten(
			new PreferIfExpressionAssignment(), 'var y:Int; if (c) y = $RAW_PAIRED_VALUE; else if (x == 1) y = 2; else y = 4; trace(y);'
		);
		rewritten(new PreferIfExpressionReturn(), 'if (x == 1) return $RAW_PAIRED_VALUE; else if (x == 2) return 2; else return 3;');
	}

	/** The last rung of a chain has no `else` to lose. */
	@:pin('control')
	@:killer('M-ELSE-REBINDS-WITHOUT-ELSE')
	public function testALastRungWithoutElseIsRewritten(): Void {
		for (open in [OPEN_LAST, OPEN_FIRST]) rewritten(new PreferSwitch(), 'if (x == 1) p(); else if (x == 2) $open');
	}

	/** A written rung and a rung unrolled from the terminal ternary both end in front of an `else` the rule writes. */
	@:pin('control')
	@:killer('M-RETURN-FOLDED-RUNG-TAKES-ELSE')
	public function testReturnChainKeepsAnOpenRung(): Void {
		keptOver(
			new PreferIfExpressionReturn(),
			body -> 'if (x == 1) return 1; else if (x == 2) return 2; else if (x == 4) return $body; else return 3;', [OPEN_VALUE],
			CLOSED_VALUE
		);
		keptOver(
			new PreferIfExpressionReturn(), body -> 'if (x == 1) return 1; else if (x == 2) return 2; else return c ? $body : 3;',
			[OPEN_VALUE], CLOSED_VALUE
		);
	}

	/** A lambda body in front of an `else` keeps the braces that close its value; one inside a call is closed by the call. */
	@:pin('control')
	@:killer('M-LAMBDA-VALUE-TAKES-ELSE')
	public function testLambdaBodyInFrontOfElseKeepsItsBraces(): Void {
		keptOver(
			new PreferLambdaExpressionBody(), body -> 'var fn = null; if (x == 1) fn = () -> { return $body; } else p();', [OPEN_VALUE],
			CLOSED_VALUE
		);
		rewritten(new PreferLambdaExpressionBody(), 'if (x == 1) p(() -> { return $OPEN_VALUE; }); else p();');
	}

	/** Braces, and the closing brace of a `switch` after its `default:`, end the inner `if` before the `else`. */
	@:pin('control')
	@:killer('M-DEFAULT-BRANCH-NO-SHIELD')
	public function testAClosedBodyIsRewritten(): Void {
		for (open in [OPEN_LAST, OPEN_FIRST]) {
			rewritten(new PreferSwitch(), 'if (x == 1) { $open } else if (x == 2) p(); else r();');
			rewritten(new PreferSwitch(), 'if (x == 1) switch x { case 7: p(); default: $open } else if (x == 2) p(); else r();');
		}
	}

	/** `check` leaves `site` alone over both open regions and rewrites it over `closed`. */
	private static function kept(check: Check, site: (body: String) -> String, closed: String): Void {
		keptOver(check, site, [OPEN_LAST, OPEN_FIRST], closed);
	}

	private static function keptOver(check: Check, site: (body: String) -> String, open: Array<String>, closed: String): Void {
		for (body in open) {
			final src: String = wrap(site(body));
			Assert.equals(src, CheckFixture.fixedSource(check, src));
		}
		rewritten(check, site(closed));
	}

	private static function rewritten(check: Check, statement: String): Void {
		final src: String = wrap(statement);
		Assert.notEquals(src, CheckFixture.fixedSource(check, src));
	}

	/** `check` reports `statement` once and its `fix` gives `reason` for making no edit. */
	private static function declined(check: Check, statement: String, reason: String): Void {
		final src: String = wrap(statement);
		final found: Array<Violation> = CheckFixture.violations(check, src);
		Assert.equals(0, check.fix(src, found, new HaxeQueryPlugin()).length);
		Assert.same([reason], found.map(v -> v.declineReason));
	}

	private static function wrap(body: String): String {
		return 'class C {\n\tfunction f(x:Int, c:Bool):Void {\n\t\t$body\n\t}\n}';
	}

}
