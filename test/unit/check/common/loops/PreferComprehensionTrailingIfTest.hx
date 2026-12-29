package unit.check.common.loops;

import anyparse.check.common.loops.PreferComprehension;

/**
 * The trailing-condition ending of a kept-statement body: `final` locals and `if (c) continue;` guards ahead of an
 * else-less `if (c) a.push(e);` fold to a block-bodied comprehension ending in `if (c) e`. The refusals pin what that
 * ending must not admit: an `else`, a second statement in the branch, the array read by the condition, a comment inside
 * the `if`.
 */
class PreferComprehensionTrailingIfTest extends Test {

	@:pin('control')
	@:killer('M-KEPT-COND-PUSH-DECLINED')
	public function testALocalAheadOfAConditionalPushFolds(): Void {
		Assert.equals(
			fnRet('final out:Array<Int> = [for (x in xs) { final y = f(x); if (y != null) y; }];'),
			applyFix(fnRet(body('final y = f(x);\n\t\t\tif (y != null) out.push(y);')))
		);
	}

	@:pin('control')
	@:killer('M-KEPT-COND-PUSH-BRACED-BLIND')
	public function testABracedConditionalPushFolds(): Void {
		Assert.equals(
			fnRet('final out:Array<Int> = [for (x in xs) { final y = f(x); if (y != null) y; }];'),
			applyFix(fnRet(body('final y = f(x);\n\t\t\tif (y != null) {\n\t\t\t\tout.push(y);\n\t\t\t}')))
		);
	}

	public function testAGuardAheadOfAConditionalPushNests(): Void {
		Assert.equals(
			fnRet('final out:Array<Int> = [for (x in xs) if (!(x < 0)) if (x > 3) x];'),
			applyFix(fnRet(body('if (x < 0) continue;\n\t\t\tif (x > 3) out.push(x);')))
		);
	}

	@:pin('control')
	@:killer('M-COMPR-GUARD-COND-UNGATED')
	public function testAConditionReadingTheArrayIsDeclined(): Void {
		Assert.equals(0, violations(fnRet(body('final y = f(x);\n\t\t\tif (out.length < y) out.push(y);'))).length);
	}

	@:pin('control')
	@:killer('M-COMPR-IF-ELSE-ADMITTED')
	public function testAnElseIsDeclined(): Void {
		Assert.equals(0, violations(fnRet(body('final y = f(x);\n\t\t\tif (y > 0) out.push(y); else out.push(0);'))).length);
	}

	@:pin('guard')
	public function testASecondPushInTheBranchIsDeclined(): Void {
		Assert.equals(
			0, violations(fnRet(body('final y = f(x);\n\t\t\tif (y > 0) {\n\t\t\t\tout.push(y);\n\t\t\t\tout.push(x);\n\t\t\t}'))).length
		);
	}

	@:pin('control')
	@:killer('M-KEPT-COND-PUSH-ANY-BRANCH')
	public function testANestedConditionIsDeclined(): Void {
		Assert.equals(0, violations(fnRet(body('final y = f(x);\n\t\t\tif (y > 0) if (y < 9) out.push(y);'))).length);
	}

	@:pin('control')
	@:killer('M-KEPT-COND-PUSH-COMMENT')
	public function testACommentInsideTheConditionalPushIsDeclined(): Void {
		Assert.equals(0, violations(fnRet(body('final y = f(x);\n\t\t\tif (y > 0) out.push(/* c */ y);'))).length);
	}

	/** Only the `if` refuses a comment inside it: one inside an unconditional push is still lifted above the declaration. */
	public function testACommentInsideAnUnconditionalPushIsLifted(): Void {
		Assert.equals(
			fnRet('/* c */\n\t\tfinal out:Array<Int> = [for (x in xs) { final y = f(x); y + y; }];'),
			applyFix(fnRet(body('final y = f(x);\n\t\t\tout.push(/* c */ y + y);')))
		);
	}

	private function body(stmts: String): String {
		return 'final out:Array<Int> = [];\n\t\tfor (x in xs) {\n\t\t\t$stmts\n\t\t}';
	}

	private function fnRet(stmts: String): String {
		return 'class C {\n\tfunction f(xs:Array<Int>):Array<Int> {\n\t\t$stmts\n\t\treturn out;\n\t}\n}';
	}

	private function violations(source: String): Array<Violation> {
		return CheckFixture.violations(new PreferComprehension(), source);
	}

	private function applyFix(source: String): String {
		return CheckFixture.fixedSource(new PreferComprehension(), source);
	}

}
