package unit.check.common.control;

import anyparse.check.common.control.PreferTernaryReturn;
import anyparse.check.common.nullsafety.PreferNullCoalescing;

/**
 * A null guard followed by a statement-like return — `if (x != null) return x; return switch …;` —
 * is `x ?? switch …`, so `prefer-ternary-return` does not leave it to the statement-like refusal:
 * the pair becomes the ternary `prefer-null-coalescing` then folds.
 */
class PreferTernaryReturnNullGuardTest extends Test {

	@:pin('control')
	@:killer('M-PTR-NULL-GUARD-NEVER')
	public function testNullGuardBeforeSwitchReturnIsFlagged(): Void {
		Assert.equals(1, CheckFixture.violations(new PreferTernaryReturn(), guarded('!= null', 'return leaf;', switchTail())).length);
	}

	@:pin('control')
	@:killer('M-PTR-NULL-GUARD-NEVER')
	public function testNullGuardBeforeSwitchReturnFoldsToCoalescing(): Void {
		final ternary: String = CheckFixture.fixedSource(new PreferTernaryReturn(), guarded('!= null', 'return leaf;', switchTail()));
		Assert.equals(expected(), CheckFixture.fixedSource(new PreferNullCoalescing(), ternary));
	}

	/** Under null safety `??` over this switch does not compile, so the pair would stay a ternary around the switch: refused. */
	@:pin('control')
	@:killer('M-PNC-STRICT-SWITCH-ALLOWED')
	public function testNullGuardBeforeMultiPatternSwitchUnderNullSafetyStaysRefused(): Void {
		Assert.equals(
			0, CheckFixture.violations(new PreferTernaryReturn(), '@:nullSafety ' + guarded('!= null', 'return leaf;', switchTail())).length
		);
	}

	public function testPlainGuardBeforeSwitchReturnStaysRefused(): Void {
		Assert.equals(0, CheckFixture.violations(new PreferTernaryReturn(), guarded('!= null', 'return true;', switchTail())).length);
	}

	private function guarded(op: String, thenReturn: String, tail: String): String {
		return 'class C {\n\tfunction f(d:D):Bool {\n\t\tfinal leaf:Null<Bool> = g(d);\n\t\tif (leaf $op) $thenReturn\n\t\t$tail\n\t}\n}';
	}

	private function switchTail(): String {
		return 'return switch d {\n\t\t\tcase A: false;\n\t\t\tcase B(x): f(x);\n\t\t};';
	}

	private function expected(): String {
		return 'class C {\n\tfunction f(d:D):Bool {\n\t\tfinal leaf:Null<Bool> = g(d);\n\t\treturn leaf ?? switch d {\n'
			+ '\t\t\tcase A: false;\n\t\t\tcase B(x): f(x);\n\t\t};\n\t}\n}';
	}

}
