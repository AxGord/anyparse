package unit.grammar.haxe.query;

import anyparse.check.Check;
import anyparse.check.common.control.CollapsibleIf;
import anyparse.check.common.loops.LoopGuard;
import anyparse.check.haxe.loops.PreferExists;
import unit.CheckFixture;

/**
 * A condition whose last token does not close it (`if … else …`, `try … catch …`, a prefix keyword or annotation over a
 * whole expression), or that the compiler ends at its `}` and lets no operator follow (`switch`, a block), written as an
 * operand of the `&&` a fix joins: bare, the join lands inside it or does not compile, so it takes parentheses. The `!` a
 * fix writes over one takes them too: `!@:m p || q` negates `p` alone.
 */
class HxOpenOperandJoinTest extends Test {

	private static final CONDITIONS: Array<String> = [
		'if (p) q else r',
		'switch (p) { case true: q; case _: r; }',
		'switch p { case true: q; case _: r; }',
		'try p catch (e: Any) q',
		'untyped p || q',
		'@:m p || q',
		'inline g() || q',
		'{ p; }',
		'throw p'
	];

	@:pin('control')
	@:killer('M-OPEN-CONDITION-SWITCH-BARE')
	public function testCollapsedOuterConditionIsParenthesised(): Void {
		for (cond in CONDITIONS)
			fixes(new CollapsibleIf(), 'final r = [for (x in xs) if ($cond) if (c) x];', 'final r = [for (x in xs) if (($cond) && c) x];');
	}

	@:pin('control')
	@:killer('M-OPEN-CONDITION-SHAPE-UNSET')
	public function testKeptLoopHeaderIsParenthesised(): Void {
		for (cond in CONDITIONS)
			fixes(
				new LoopGuard(), 'for (x in xs) if ($cond) {\n\t\t\tif (c) continue;\n\t\t\th(x);\n\t\t}',
				'for (x in xs) if (($cond) && !c) {\n\t\t\th(x);\n\t\t}'
			);
	}

	@:pin('control')
	@:killer('M-OPEN-CONDITION-DEMORGAN-ATOM')
	public function testDeMorganOperandIsParenthesised(): Void {
		for (cond in CONDITIONS)
			fixes(
				new LoopGuard(), 'for (x in xs) {\n\t\t\tif (!($cond) || c) continue;\n\t\t\th(x);\n\t\t}',
				'for (x in xs) if (($cond) && !c) {\n\t\t\th(x);\n\t\t}'
			);
	}

	@:pin('control')
	@:killer('M-OPEN-CONDITION-DEMORGAN-ATOM')
	public function testNegatedGuardIsParenthesised(): Void {
		for (cond in CONDITIONS)
			fixes(
				new LoopGuard(), 'for (x in xs) {\n\t\t\tif ($cond) continue;\n\t\t\th(x);\n\t\t}',
				'for (x in xs) if (!($cond)) {\n\t\t\th(x);\n\t\t}'
			);
	}

	@:pin('control')
	@:killer('M-OPEN-CONDITION-SHAPE-UNSET')
	public function testFoldedGuardIsParenthesised(): Void {
		// The rule lays the value it writes out anew, so only conditions that keep their one line are spelled here.
		for (cond in ['if (p) q else r', 'untyped p || q', '@:m p || q', 'inline g() || q'])
			fixes(
				new PreferExists(), 'if ($cond) for (x in xs) if (x > 2) return true;\n\t\treturn false;',
				'return ($cond) && xs.exists(x -> x > 2);'
			);
	}

	private function fixes(check: Check, before: String, after: String): Void {
		final source: String = host(before);
		Assert.equals(1, CheckFixture.violations(check, source).length, before);
		Assert.equals(host(after), CheckFixture.fixedSource(check, source), before);
	}

	private static function host(body: String): String {
		return 'using Lambda;\n\nclass C {\n\tfunction f(xs: Array<Int>, p: Bool, q: Bool, r: Bool, c: Bool): Bool {\n\t\t$body\n\t}\n}';
	}

}
