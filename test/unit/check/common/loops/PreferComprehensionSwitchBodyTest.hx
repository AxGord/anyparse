package unit.check.common.loops;

import anyparse.check.common.loops.PreferComprehension;
import haxe.PosInfos;

/**
 * A loop body that is, or after kept statements ends in, a `switch`: each arm's push becomes the arm's value and an arm that
 * pushes nothing goes on to the next element. The refusals pin what the value form cannot say, or cannot be shown to say.
 */
class PreferComprehensionSwitchBodyTest extends Test {

	@:pin('control')
	@:killer('M-SWBODY-DECLINED')
	public function testAPushIsTheValueAndAnEmptyArmContinues(): Void {
		folds('case A(v): out.push(v); case _:', 'case A(v): v; case _: continue;');
	}

	@:pin('control')
	@:killer('M-SWBODY-DEFAULT-DECLINED')
	public function testAnEmptyDefaultArmContinues(): Void {
		folds('case A(v): out.push(v); default:', 'case A(v): v; default: continue;');
	}

	@:pin('control')
	@:killer('M-SWBODY-EDITS-FORWARD')
	public function testAnEmptyArmAheadOfAPushingCatchAllContinues(): Void {
		folds('case A(_): case _: out.push(1);', 'case A(_): continue; case _: 1;');
	}

	@:pin('control')
	@:killer('M-SWBODY-BRACED-BLIND')
	public function testABracedArmIsReadThroughItsBraces(): Void {
		folds('case A(v): { out.push(v); } case _: {}', 'case A(v): { v; } case _: continue;');
	}

	@:pin('control')
	@:killer('M-SWBODY-KEPT-ARM-DECLINED')
	public function testAnArmKeepsItsLocalsAndGuardsAheadOfItsValue(): Void {
		folds(
			'case A(v): final y = f(v); if (y == 0) continue; out.push(y + y); case _:',
			'case A(v): final y = f(v); if (y == 0) continue; y + y; case _: continue;'
		);
	}

	@:pin('control')
	@:killer('M-SWBODY-COND-PUSH-DECLINED')
	public function testAConditionalPushEndsInAContinue(): Void {
		folds('case A(v): if (v > 2) out.push(v); case _:', 'case A(v): if (v > 2) v; else continue; case _: continue;');
	}

	@:pin('control')
	@:killer('M-SWBODY-COND-PUSH-BRACED-BLIND')
	public function testABracedConditionalPushEndsInAContinue(): Void {
		folds('case A(v): if (v > 2) { out.push(v); } case _:', 'case A(v): if (v > 2) v; else continue; case _: continue;');
	}

	@:pin('control')
	@:killer('M-SWBODY-GUARD-AS-BODY')
	public function testAGuardedArmKeepsItsHeader(): Void {
		folds('case A(v) if (v > 2): out.push(v); case _:', 'case A(v) if (v > 2): v; case _: continue;');
	}

	@:pin('control')
	@:killer('M-SWBODY-NESTED-DECLINED')
	public function testASwitchEndingAnArmIsReadTheSameWay(): Void {
		folds(
			'case A(v): switch v { case 1: out.push(v); case _: } case _:',
			'case A(v): switch v { case 1: v; case _: continue; } case _: continue;'
		);
	}

	public function testCommentsBesideThePushesStay(): Void {
		folds(
			'/* a */ case A(v): /* b */ out.push(v /* v */ + 1); /* c */ case _: /* d */',
			'/* a */ case A(v): /* b */ v /* v */ + 1; /* c */ case _: /* d */ continue;'
		);
	}

	public function testAnEmptyArmContinuesAfterItsLineComment(): Void {
		folds('case A(v): out.push(v); case _: // nothing\n', 'case A(v): v; case _: // nothing\ncontinue;');
	}

	public function testAStructureIsAnArmValue(): Void {
		folds('case A(v): out.push({ n: v }); case _:', 'case A(v): { n: v }; case _: continue;');
	}

	/** Alone in an arm `{}` reads as an empty block, not as the structure that was pushed. */
	@:pin('control')
	@:killer('M-SWBODY-BLOCK-VALUE')
	public function testAnEmptyStructureIsDeclined(): Void {
		declines('case A(v): out.push({}); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-BLOCK-VALUE')
	public function testAPushedSwitchIsDeclined(): Void {
		declines('case A(v): out.push(switch v { case 1: 2; case _: 3; }); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-BLOCK-VALUE')
	public function testAPushedBlockIsDeclined(): Void {
		declines('case A(v): out.push({ final y = v; y; }); case _:');
	}

	/** The first push types the array and converts the later values to that type; the arms of a value switch get no such type. */
	@:pin('control')
	@:killer('M-SWBODY-UNANNOTATED-ARMS')
	public function testAnUnannotatedArrayWithTwoPushingArmsIsDeclined(): Void {
		Assert.equals(
			0, violations('final out = [];\n\t\tfor (x in xs) switch x { case A(v): out.push(v); case B: out.push(3); case _: }').length
		);
	}

	/** The declared element type reaches every arm, so each value converts as its push did. */
	public function testAnAnnotatedArrayWithTwoPushingArmsFolds(): Void {
		folds('case A(v): out.push(v); case B: out.push(3); case _:', 'case A(v): v; case B: 3; case _: continue;');
	}

	public function testAnUnannotatedArrayWithOnePushingArmFolds(): Void {
		Assert.equals(
			canonical('final out = [for (x in xs) switch x { case A(v): v; case _: continue; }];'),
			applyFix('final out = [];\n\t\tfor (x in xs) switch x { case A(v): out.push(v); case _: }')
		);
	}

	public function testASwitchUnderAFilterFolds(): Void {
		Assert.equals(
			canonical('final out:Array<Int> = [for (x in xs) if (x != B) switch x { case A(v): v; case _: continue; }];'),
			applyFix('final out:Array<Int> = [];\n\t\tfor (x in xs) if (x != B) switch x { case A(v): out.push(v); case _: }')
		);
	}

	@:pin('control')
	@:killer('M-SWBODY-AFTER-KEPT-DECLINED')
	public function testASwitchAfterAKeptLocalFolds(): Void {
		Assert.equals(
			canonical('final out:Array<Int> = [for (x in xs) { final y = f(x); switch y { case A(v): v + y; case _: continue; }; }];'),
			applyFix(
				'final out:Array<Int> = [];\n\t\tfor (x in xs) {\n\t\t\tfinal y = f(x);\n'
				+ '\t\t\tswitch y { case A(v): out.push(v + y); case _: }\n\t\t}'
			)
		);
	}

	@:pin('control')
	@:killer('M-SWBODY-NO-CATCH-ALL')
	public function testASwitchWithNoCatchAllIsDeclined(): Void {
		declines('case A(v): out.push(v); case B:');
	}

	@:pin('control')
	@:killer('M-SWBODY-NO-CATCH-ALL')
	public function testAGuardedCatchAllIsDeclined(): Void {
		declines('case A(v): out.push(v); case _ if (n > 0):');
	}

	@:pin('control')
	@:killer('M-SWBODY-NO-CATCH-ALL')
	public function testANestedSwitchWithNoCatchAllIsDeclined(): Void {
		declines('case A(v): switch v { case 1: out.push(v); case 2: } case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-NEVER-PUSHES')
	public function testASwitchThatNeverPushesIsDeclined(): Void {
		declines('case A(v): case _:');
	}

	@:pin('guard')
	public function testAConditionallyCompiledArmIsDeclined(): Void {
		declines('case A(v): out.push(v); #if js case B: out.push(1); #end case _:');
		declines('case A(v): out.push(v); #if js case B: #end case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-ANY-ARM-KIND')
	public function testAnEmptyConditionalRegionAmongTheArmsIsDeclined(): Void {
		declines('#if js #end case A(v): out.push(v); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-ANY-STATEMENT')
	public function testAnotherStatementAheadOfThePushIsDeclined(): Void {
		declines('case A(v): trace(v); out.push(v); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-ANY-STATEMENT')
	public function testASecondPushIsDeclined(): Void {
		declines('case A(v): out.push(v); out.push(v); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-ANY-STATEMENT')
	public function testAMutableLocalInAnArmIsDeclined(): Void {
		declines('case A(v): var y = v; out.push(y); case _:');
	}

	@:pin('guard')
	public function testAnArmEndingInAnotherStatementIsDeclined(): Void {
		declines('case A(v): out.push(v); case _: trace(1);');
		declines('case A(v): out.push(v); case _: break;');
	}

	@:pin('guard')
	public function testALoopAsAnArmIsDeclined(): Void {
		declines('case A(v): for (i in 0...v) out.push(i); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-ELSE-LOST')
	public function testAnElseInAnArmIsDeclined(): Void {
		declines('case A(v): if (v > 0) out.push(v); else out.push(0); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-VALUE-UNGATED')
	public function testAValueReadingTheArrayIsDeclined(): Void {
		declines('case A(v): out.push(out.length); case _:');
	}

	@:pin('control')
	@:killer('M-KEPT-INIT-UNGATED')
	public function testAnArmLocalReadingTheArrayIsDeclined(): Void {
		declines('case A(v): final y = out.length; out.push(y + y); case _:');
	}

	@:pin('control')
	@:killer('M-KEPT-GUARD-UNGATED')
	public function testAnArmGuardReadingTheArrayIsDeclined(): Void {
		declines('case A(v): if (out.length < v) continue; out.push(v); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-COND-UNGATED')
	public function testAConditionReadingTheArrayIsDeclined(): Void {
		declines('case A(v): if (out.length < v) out.push(v); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-HEADER-UNGATED')
	public function testACaseGuardReadingTheArrayIsDeclined(): Void {
		declines('case A(v) if (out.length == 0): out.push(v); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-HEADER-UNGATED')
	public function testAPatternBindingTheArrayNameIsDeclined(): Void {
		declines('case A(v): out.push(v); case var out: out.push(1); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-SUBJECT-UNGATED')
	public function testASubjectReadingTheArrayIsDeclined(): Void {
		Assert.equals(
			0, violations('final out:Array<Int> = [];\n\t\tfor (x in xs) switch out.length { case 1: out.push(x); case _: }').length
		);
	}

	@:pin('control')
	@:killer('M-SWBODY-COMMENT-BEFORE-VALUE')
	public function testACommentBetweenThePushAndItsValueIsDeclined(): Void {
		declines('case A(v): out.push(/* c */ v); case _:');
		declines('case A(v): if (v > 0 /* c */) out.push(v); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-COMMENT-AFTER-VALUE')
	public function testACommentAfterTheValueInsideThePushIsDeclined(): Void {
		declines('case A(v): out.push(v /* c */); case _:');
	}

	@:pin('control')
	@:killer('M-SWBODY-EMPTY-BLOCK-COMMENT')
	public function testACommentInAnEmptyBlockArmIsDeclined(): Void {
		declines('case A(v): out.push(v); case _: { /* c */ }');
	}

	@:pin('guard')
	public function testAMapFillIsDeclined(): Void {
		Assert.equals(0, violations('final out:Map<Int, Int> = [];\n\t\tfor (x in 0...3) switch x { case 1: out[x] = x; case _: }').length);
	}

	private function folds(arms: String, folded: String, ?pos: PosInfos): Void {
		Assert.equals(canonical('final out:Array<Int> = [for (x in xs) switch x { $folded }];'), applyFix(loop(arms)), pos);
	}

	private function declines(arms: String, ?pos: PosInfos): Void {
		Assert.equals(0, violations(loop(arms)).length, pos);
	}

	private function loop(arms: String): String {
		return 'final out:Array<Int> = [];\n\t\tfor (x in xs) switch x { $arms }';
	}

	private function host(stmts: String): String {
		return 'class C {\n\tfunction g(xs:Array<E>, n:Int):Array<Int> {\n\t\t$stmts\n\t\treturn out;\n\t}\n}';
	}

	private function violations(stmts: String): Array<Violation> {
		return CheckFixture.violations(new PreferComprehension(), host(stmts));
	}

	/** The fixed file as the writer lays it out, so an expectation says what the fold writes and not where it puts a space. */
	private function applyFix(stmts: String): String {
		return laidOut(CheckFixture.fixedSource(new PreferComprehension(), host(stmts)));
	}

	private function canonical(stmts: String): String {
		return laidOut(host(stmts));
	}

	private function laidOut(source: String): String {
		return new HaxeQueryPlugin().writeRoundTrip(source) ?? source;
	}

}
