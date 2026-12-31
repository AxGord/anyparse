package unit.check.common.loops;

import anyparse.check.Check;
import anyparse.check.common.control.PreferTernaryExpression;
import anyparse.check.common.expressions.JoinReturn;
import anyparse.check.common.loops.PreferComprehension;
import haxe.PosInfos;

/**
 * An empty array a `switch` or an `if` fills by one loop per arm: the branching becomes the array's value, each loop a
 * comprehension and each arm that does nothing `[]`. The refusals pin what the value form cannot say.
 */
class PreferComprehensionArmsTest extends Test {

	/** More passes than the chain of rules needs: one still writing after them is a loop. */
	private static inline final MAX_PASSES: Int = 6;

	@:pin('control')
	@:killer('M-ARMS-SWITCH-DECLINED')
	public function testASwitchWithALoopInOneArmIsTheArray(): Void {
		folds('switch e { case A(v): for (i in 0...v) out.push(i); case _: }', 'switch e { case A(v): [for (i in 0...v) i]; case _: []; }');
	}

	@:pin('control')
	@:killer('M-ARMS-IF-DECLINED')
	public function testAnIfAroundALoopIsTheArray(): Void {
		folds('if (n > 0) for (x in xs) out.push(x);', 'n > 0 ? [for (x in xs) x] : []');
	}

	@:pin('control')
	@:killer('M-ARMS-BRANCH-BRACES-BLIND')
	public function testABracedIfIsReadThroughItsBraces(): Void {
		folds('if (n > 0) { for (x in xs) out.push(x); }', 'n > 0 ? [for (x in xs) x] : []');
	}

	@:pin('control')
	@:killer('M-ARMS-ELSE-LOST')
	public function testBothBranchesOfAnIfFill(): Void {
		folds(
			'if (n > 0) for (x in xs) out.push(x); else for (x in xs) out.push(x + 1);', 'n > 0 ? [for (x in xs) x] : [for (x in xs) x + 1]'
		);
	}

	@:pin('control')
	@:killer('M-ARMS-BRANCH-BRACES-BLIND')
	public function testAnElseThatDoesNothingIsEmpty(): Void {
		folds('if (n > 0) for (x in xs) out.push(x); else {}', 'n > 0 ? [for (x in xs) x] : []');
	}

	@:pin('control')
	@:killer('M-ARMS-NESTED-DECLINED')
	public function testAnElseIfChainIsReadLinkByLink(): Void {
		folds('if (n > 9) {} else if (n > 0) for (x in xs) out.push(x);', 'n > 9 ? [] : n > 0 ? [for (x in xs) x] : []');
	}

	@:pin('control')
	@:killer('M-COMPR-WHILE-BLIND')
	public function testAWhileFillsAnArm(): Void {
		folds('if (n > 0) while (more()) out.push(n);', 'n > 0 ? [while (more()) n] : []');
	}

	@:pin('control')
	@:killer('M-SWBODY-BRACED-BLIND')
	public function testADefaultArmAndABracedArm(): Void {
		folds(
			'switch e { case A(v): { for (i in 0...v) out.push(i); } default: {} }',
			'switch e { case A(v): { [for (i in 0...v) i]; } default: []; }'
		);
	}

	@:pin('control')
	@:killer('M-SWBODY-GUARD-AS-BODY')
	public function testAGuardedPatternKeepsItsHeader(): Void {
		folds(
			'switch e { case A(v) if (v > n): for (i in 0...v) out.push(i); case _: }',
			'switch e { case A(v) if (v > n): [for (i in 0...v) i]; case _: []; }'
		);
	}

	@:pin('control')
	@:killer('M-ARMS-NESTED-DECLINED')
	public function testAnIfInsideAnArmIsItsValue(): Void {
		folds(
			'switch e { case A(v): if (v > n) for (i in 0...v) out.push(i); case _: }',
			'switch e { case A(v): v > n ? [for (i in 0...v) i] : []; case _: []; }'
		);
	}

	public function testCommentsBetweenTheArmsStay(): Void {
		folds(
			'switch e { /* a */ case A(v): /* b */ for (i in 0...v) out.push(i); /* c */ case _: /* d */ }',
			'switch e { /* a */ case A(v): /* b */ [for (i in 0...v) i]; /* c */ case _: /* d */ []; }'
		);
	}

	/** An index-value loop over a `switch` with a guarded pattern, a kept local and a trailing `if`: the shape of a site this folds. */
	@:pin('control')
	@:killer('M-ARMS-SWITCH-DECLINED')
	public function testTheCallbackParamsShape(): Void {
		folds(
			'switch e { case A(v): for (i => x in xs) switch x { case 1 if (v > 0): final y = x + v; if (y != n) '
			+ 'out.push(y + y + i); case _: } case _: }',
			'switch e { case A(v): [for (i => x in xs) switch x { case 1 if (v > 0): final y = x + v; if (y != n) '
			+ 'y + y + i; else continue; case _: continue; }]; case _: []; }'
		);
	}

	public function testAnUnannotatedArrayFilledByOneArmFolds(): Void {
		Assert.equals(
			canonical('final out = n > 0 ? [for (x in xs) x] : [];'), applyFix('final out = [];\n\t\tif (n > 0) for (x in xs) out.push(x);')
		);
	}

	/** The first push types the array and converts the later values to that type; the arms of a value get no such type. */
	@:pin('control')
	@:killer('M-ARMS-UNANNOTATED')
	public function testAnUnannotatedArrayFilledByTwoArmsIsDeclined(): Void {
		Assert.equals(
			0, violations('final out = [];\n\t\tif (n > 0) for (x in xs) out.push(x); else for (x in xs) out.push(x + 1);').length
		);
	}

	public function testTheDeclarationMovesOverAGap(): Void {
		Assert.equals(
			canonical('final m = n + 1;\n\t\tfinal out:Array<Int> = m > 0 ? [for (x in xs) x] : [];'),
			applyFix('final out:Array<Int> = [];\n\t\tfinal m = n + 1;\n\t\tif (m > 0) for (x in xs) out.push(x);')
		);
	}

	@:pin('control')
	@:killer('M-ARMS-NO-CATCH-ALL')
	public function testASwitchWithNoCatchAllIsDeclined(): Void {
		declines('switch e { case A(v): for (i in 0...v) out.push(i); case B: }');
		declines('switch e { case A(v): for (i in 0...v) out.push(i); case _ if (n > 0): }');
	}

	@:pin('control')
	@:killer('M-ARMS-NEVER-FILLS')
	public function testABranchingThatNeverFillsIsDeclined(): Void {
		declines('switch e { case A(v): case _: }');
		declines('if (n > 0) {}');
	}

	@:pin('control')
	@:killer('M-ARMS-ANY-STATEMENT')
	public function testAnotherStatementInAnArmIsDeclined(): Void {
		declines('switch e { case A(v): trace(v); for (i in 0...v) out.push(i); case _: }');
		declines('switch e { case A(v): for (i in 0...v) out.push(i); case _: trace(1); }');
		declines('if (n > 0) { for (x in xs) out.push(x); trace(1); }');
		declines('if (n > 0) for (x in xs) out.push(x); else trace(1);');
	}

	@:pin('guard')
	public function testAReturnInAnArmIsDeclined(): Void {
		declines('switch e { case A(v): for (i in 0...v) out.push(i); case _: return out; }');
		declines('if (n > 0) for (x in xs) { if (x > n) return out; out.push(x); }');
	}

	@:pin('control')
	@:killer('M-ARMS-ANY-STATEMENT')
	public function testTwoLoopsInAnArmAreDeclined(): Void {
		declines('if (n > 0) { for (x in xs) out.push(x); for (x in xs) out.push(x); }');
	}

	@:pin('control')
	@:killer('M-ARMS-BARE-PUSH')
	public function testABarePushInAnArmIsDeclined(): Void {
		declines('if (n > 0) for (x in xs) out.push(x); else out.push(1);');
	}

	@:pin('guard')
	public function testAConditionallyCompiledArmIsDeclined(): Void {
		declines('switch e { case A(v): for (i in 0...v) out.push(i); #if js case B: #end case _: }');
	}

	@:pin('control')
	@:killer('M-ARMS-SUBJECT-UNGATED')
	public function testASubjectReadingTheArrayIsDeclined(): Void {
		declines('switch out.length { case 1: for (x in xs) out.push(x); case _: }');
	}

	@:pin('control')
	@:killer('M-SWBODY-HEADER-UNGATED')
	public function testAPatternOrGuardReadingTheArrayIsDeclined(): Void {
		declines('switch e { case A(v) if (out.length == 0): for (i in 0...v) out.push(i); case _: }');
		declines('switch e { case A(v): for (i in 0...v) out.push(i); case var out: }');
	}

	@:pin('control')
	@:killer('M-ARMS-COND-UNGATED')
	public function testAConditionReadingTheArrayIsDeclined(): Void {
		declines('if (out.length == 0) for (x in xs) out.push(x);');
	}

	public function testALoopReadingTheArrayIsDeclined(): Void {
		declines('if (n > 0) for (x in xs) out.push(out.length);');
	}

	@:pin('control')
	@:killer('M-ARMS-IF-COMMENT')
	public function testACommentInsideAnIfIsDeclined(): Void {
		declines('if (n > 0) /* why */ for (x in xs) out.push(x);');
	}

	/** Lifted above the declaration, as a lone loop's is, the comment would no longer stand in the arm it explains. */
	@:pin('control')
	@:killer('M-ARMS-LOOP-COMMENT')
	public function testACommentInsideTheLoopOfAnArmIsDeclined(): Void {
		declines('switch e { case A(v): for (i in 0...v) { /* why */ out.push(i); } case _: }');
	}

	@:pin('control')
	@:killer('M-SWBODY-EMPTY-BLOCK-COMMENT')
	public function testACommentInAnEmptyBlockArmIsDeclined(): Void {
		declines('switch e { case A(v): for (i in 0...v) out.push(i); case _: { /* why */ } }');
	}

	@:pin('control')
	@:killer('M-ARMS-MAP-FILL')
	public function testAMapFillInAnArmIsDeclined(): Void {
		Assert.equals(0, violations('final out:Map<Int, Int> = [];\n\t\tif (n > 0) for (x in xs) out[x] = x;').length);
	}

	public function testAnArrayNobodyReadsIsDeclined(): Void {
		Assert.equals(
			0,
			CheckFixture.violations(
				new PreferComprehension(),
				'class C {\n\tfunction g(xs:Array<Int>, n:Int):Void {\n\t\tfinal out:Array<Int> = [];\n'
				+ '\t\tif (n > 0) for (x in xs) out.push(x);\n\t}\n}'
			)
				.length
		);
	}

	/** The rule writes the declaration alone; `join-return` makes it the returned value, and no rule rewrites that again. */
	@:pin('control')
	@:killer('M-ARMS-SWITCH-DECLINED')
	public function testWithTheReturnRulesItReachesAFixedPoint(): Void {
		settles(
			'switch e { case A(v): for (i in 0...v) out.push(i); case _: }',
			'return switch e { case A(v): [for (i in 0...v) i]; case _: []; };'
		);
		settles('if (n > 0) for (x in xs) out.push(x);', 'return n > 0 ? [for (x in xs) x] : [];');
	}

	/** Declared as a map, `out[i] = i` writes a pair; read with no declaration it would append. */
	@:pin('control')
	@:killer('M-ARMS-ANNOTATION-DROPPED')
	public function testAMapFilledByIndexInAnArmIsDeclined(): Void {
		Assert.equals(0, violations('final out:Map<Int, Int> = [];\n\t\tif (n > 0) for (i in 0...n) out[i] = i;').length);
	}

	@:pin('control')
	@:killer('M-ARMS-MESSAGE-LOOP')
	public function testTheFindingNamesTheBranches(): Void {
		final found: Array<Violation> = violations(filled('if (n > 0) for (x in xs) out.push(x);'));
		Assert.equals(1, found.length);
		Assert.stringContains('the branches filling it', found[0].message);
	}

	@:pin('control')
	@:killer('M-ARMS-NESTED-DECLINED')
	public function testASwitchInsideAnIfIsItsBranch(): Void {
		folds(
			'if (n > 0) switch e { case A(v): for (i in 0...v) out.push(i); case _: }',
			'n > 0 ? switch e { case A(v): [for (i in 0...v) i]; case _: []; } : []'
		);
	}

	/** The value of the inner `switch` would stand in the arm as a statement of its own. */
	@:pin('control')
	@:killer('M-ARMS-SWITCH-IN-ARM')
	public function testASwitchDirectlyInAnArmOfASwitchIsDeclined(): Void {
		final inner: String = 'switch e { case A(w): for (i in 0...w) out.push(i); case _: }';
		declines('switch e { case A(_): $inner case _: }');
		declines('switch e { case A(_): { $inner } case _: }');
	}

	private function settles(fill: String, returned: String, ?pos: PosInfos): Void {
		final rules: Array<Check> = [new PreferComprehension(), new JoinReturn(), new PreferTernaryExpression()];
		var text: String = host(filled(fill));
		var passes: Int = 0;
		var moved: Bool = true;
		while (moved && passes < MAX_PASSES) {
			final before: String = text;
			for (rule in rules) text = CheckFixture.fixedSource(rule, text);
			moved = text != before;
			passes++;
		}
		Assert.isFalse(moved, 'no fixed point in $MAX_PASSES passes: $text', pos);
		Assert.equals(laidOut(typed(returned)), laidOut(text), pos);
	}

	private function folds(fill: String, value: String, ?pos: PosInfos): Void {
		Assert.equals(canonical('final out:Array<Int> = $value;'), applyFix(filled(fill)), pos);
	}

	private function declines(fill: String, ?pos: PosInfos): Void {
		Assert.equals(0, violations(filled(fill)).length, pos);
	}

	private function filled(fill: String): String {
		return 'final out:Array<Int> = [];\n\t\t$fill';
	}

	private function host(stmts: String): String {
		return typed('$stmts\n\t\treturn out;');
	}

	private function typed(body: String): String {
		return 'class C {\n\tfunction g(e:E, xs:Array<Int>, n:Int):Array<Int> {\n\t\t$body\n\t}\n}';
	}

	private function violations(stmts: String): Array<Violation> {
		return CheckFixture.violations(new PreferComprehension(), host(stmts));
	}

	private function applyFix(stmts: String): String {
		return laidOut(CheckFixture.fixedSource(new PreferComprehension(), host(stmts)));
	}

	private function canonical(stmts: String): String {
		return laidOut(host(stmts));
	}

	/** The source as the writer lays it out, so an expectation says what the fold writes and not where it puts a space. */
	private function laidOut(source: String): String {
		return new HaxeQueryPlugin().writeRoundTrip(source) ?? source;
	}

}
