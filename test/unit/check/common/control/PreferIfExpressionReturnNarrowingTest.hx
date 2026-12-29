package unit.check.common.control;

import anyparse.check.common.control.PreferIfExpressionReturn;

/**
 * `prefer-if-expression-return` against null narrowing: two leading returns of one value join as
 * `c1 || c2 ? v : w`, and under `@:nullSafety(Strict)` Haxe carries a null fact into a later `||`
 * operand from the chain's first operand only. A guard whose other operands narrow what `c2` reads
 * keeps its own statement; every other guard still joins.
 */
class PreferIfExpressionReturnNarrowingTest extends Test {

	/** The guard of three null tests before a ternary, whose condition reads the names the later two narrow. */
	@:pin('control')
	@:killer('M-PIER-MERGE-STRANDS')
	public function testGuardNarrowingTheTernaryConditionStays(): Void {
		assertStays(
			'if (base == null || from == null || to == null) return null;\n\t\treturn from < base || to < from ? null : cut(from - base);'
		);
	}

	/** The same loss with a call as the reader: the second condition is itself an `||` chain of calls. */
	@:pin('control')
	@:killer('M-PIER-MERGE-STRANDS')
	public function testGuardNarrowingACallArgumentStays(): Void {
		assertStays('if (a == null || b == null) return null;\n\t\treturn c(b.from) || d(a.from) ? null : v;');
	}

	/** The join comes from two statements as well as from a ternary; the run then takes the if-expression chain, which narrows. */
	@:pin('control')
	@:killer('M-PIER-MERGE-STRANDS')
	public function testRefusedJoinOfStatementsBecomesTheChain(): Void {
		final src: String = wrap('if (a == null || b == null) return null;\n\t\tif (a < b) return null;\n\t\treturn x;');
		Assert.same(['return if (a == null || b == null) null else if (a < b) null else x;'], texts(src));
	}

	/** A longer run joins its last three values, so the question is about the two conditions before the last value, not the first two. */
	@:pin('control')
	@:killer('M-PIER-STRANDS-FIRST-RUNGS')
	public function testRefusedJoinInALongerRunStays(): Void {
		assertStays("if (z) return 'z';\n\t\tif (a == null || b == null) return null;\n\t\treturn a < b ? null : v;");
	}

	/** Every spelling of a null fact past the first operand: a test after a flag, a nested group, a negated conjunction, a field. */
	@:pin('control')
	@:killer('M-BES-JOIN-NEGATION')
	public function testEverySpellingOfALaterFactStays(): Void {
		assertStays('if (ok || a == null) return null;\n\t\treturn a < 1 ? null : v;');
		assertStays('if (ok || (null == a || b == null)) return null;\n\t\treturn a < 1 ? null : v;');
		assertStays('if (!(a != null && b != null)) return null;\n\t\treturn b < 1 ? null : v;');
		assertStays('if (a == null || o.f == null) return null;\n\t\treturn o.f.length > 1 ? null : v;');
		assertStays('if (a == null || h == null) return null;\n\t\treturn this.h.length > 1 ? null : v;');
	}

	/**
	 * The first operand's fact reaches the whole chain, and a fact the second condition does not read is no loss. A second
	 * condition that is a chain of its own keeps its parentheses, and with them the fact of its own first operand.
	 */
	@:pin('control')
	@:killer('M-BES-JOIN-FIRST-OPERAND')
	@:killer('M-BES-JOIN-ANY-FACT')
	@:killer('M-BES-JOIN-POLARITY')
	public function testGuardNarrowingNothingTheConditionReadsJoins(): Void {
		assertJoins('if (a == null) return null;\n\t\treturn a < 1 ? null : v;', 'return a == null || a < 1 ? null : v;');
		assertJoins(
			'if (a == null || b == null) return null;\n\t\treturn a < 1 ? null : v;', 'return a == null || b == null || a < 1 ? null : v;'
		);
		assertJoins(
			'if (a == null || b == null) return null;\n\t\treturn ok ? null : sum(a, b);',
			'return a == null || b == null || ok ? null : sum(a, b);'
		);
		assertJoins(
			'if (a == null) return null;\n\t\treturn b == null || b < 1 ? null : v;', 'return a == null || (b == null || b < 1) ? null : v;'
		);
		assertJoins('if (ok || a != null) return null;\n\t\treturn a == b ? null : v;', 'return ok || a != null || a == b ? null : v;');
	}

	/** The `&&` join carries every fact, so the guard's operands do not matter there. */
	@:pin('control')
	@:killer('M-PIER-STRANDS-ANY-SHAPE')
	public function testConjunctionJoinCarriesEveryFact(): Void {
		assertJoins(
			'if (a == null || b == null) return null;\n\t\treturn b > 1 ? v : null;', 'return a != null && b != null && b > 1 ? v : null;'
		);
	}

	private function assertStays(body: String): Void {
		Assert.same([], texts(wrap(body)), body);
	}

	private function assertJoins(body: String, expected: String): Void {
		Assert.same([expected], texts(wrap(body)), body);
	}

	/** The replacement text of each edit the rule's own fix makes for its findings in `src`. */
	private function texts(src: String): Array<String> {
		return CheckFixture.edits(new PreferIfExpressionReturn(), src).map(e -> e.text);
	}

	private function wrap(body: String): String {
		return 'class C {\n\tfunction f() {\n\t\t$body\n\t}\n}';
	}

}
