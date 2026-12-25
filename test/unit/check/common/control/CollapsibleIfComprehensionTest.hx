package unit.check.common.control;

import anyparse.check.common.control.CollapsibleIf;

/**
 * `collapsible-if` on a VALUE-position `if`: the filter of an array or map comprehension, over a `for` or a `while`,
 * whose whole body is another `if`. An `else` on either one keeps both.
 */
class CollapsibleIfComprehensionTest extends Test {

	@:pin('control')
	@:killer('M-COLLAPSIBLE-IF-STATEMENT-ONLY')
	public function testArrayForFilterMerges(): Void {
		merges('[for (x in xs) if (a) if (b) x]', '[for (x in xs) if (a && b) x]');
	}

	public function testMapForFilterMerges(): Void {
		merges('[for (k => v in m) if (a) if (b) k => v]', '[for (k => v in m) if (a && b) k => v]');
	}

	public function testArrayWhileFilterMerges(): Void {
		merges('[while (it.hasNext()) if (a) if (b) it.next()]', '[while (it.hasNext()) if (a && b) it.next()]');
	}

	public function testMapWhileFilterMerges(): Void {
		merges('[while (it.hasNext()) if (a) if (b) it.next() => 1]', '[while (it.hasNext()) if (a && b) it.next() => 1]');
	}

	public function testNestedForFilterMerges(): Void {
		merges('[for (x in xs) for (y in x) if (a) if (b) y]', '[for (x in xs) for (y in x) if (a && b) y]');
	}

	/** The reported shape: two compound conditions, already `&&` chains, join without a paren pair. */
	public function testCompoundConditionsJoinBare(): Void {
		merges(
			'[for (line => o in m) if (!(line < from) && o.from != s) if (!enc(o, s) && !enc(s, o)) o]',
			'[for (line => o in m) if (!(line < from) && o.from != s && !enc(o, s) && !enc(s, o)) o]'
		);
	}

	@:pin('control')
	@:killer('M-COLLAPSIBLE-IF-NO-PARENS')
	public function testLowerPrecedenceConditionsAreParenthesized(): Void {
		merges('[for (x in xs) if (a || c) if (b || d) x]', '[for (x in xs) if ((a || c) && (b || d)) x]');
	}

	public function testInnerElseIsKept(): Void {
		Assert.equals(0, CheckFixture.violations(new CollapsibleIf(), host('[for (x in xs) if (a) if (b) x else y]')).length);
	}

	public function testLambdaBodyMerges(): Void {
		merges('xs.iter(x -> if (a) if (b) p(x))', 'xs.iter(x -> if (a && b) p(x))');
	}

	/** An `if` ending its statement holds the statement's `;` after its body, and the merge keeps it. */
	@:pin('control')
	@:killer('M-COLLAPSIBLE-IF-TERMINATOR-DROPPED')
	public function testStatementTerminatorIsKept(): Void {
		merges('x -> if (a) if (b) p(x)', 'x -> if (a && b) p(x)');
		merges('function(x) if (a) if (b) p(x)', 'function(x) if (a && b) p(x)');
		merges('macro if (a) if (b) p()', 'macro if (a && b) p()');
	}

	public function testReturnedLambdaKeepsItsTerminator(): Void {
		mergesSource(
			'class C {\n\tfunction f() {\n\t\treturn x -> if (a) if (b) p(x);\n\t}\n}',
			'class C {\n\tfunction f() {\n\t\treturn x -> if (a && b) p(x);\n\t}\n}'
		);
	}

	public function testBracedFilterBodyIsKept(): Void {
		Assert.equals(0, CheckFixture.violations(new CollapsibleIf(), host('[for (x in xs) if (a) { if (b) x; }]')).length);
	}

	/** A filter between two `for`s has no `if` as its body. */
	public function testFilterOverAForIsKept(): Void {
		Assert.equals(0, CheckFixture.violations(new CollapsibleIf(), host('[for (x in xs) if (a) for (y in x) if (b) y]')).length);
	}

	/** The merge drops the text around the inner condition and body, so a comment there leaves the finding to a reader. */
	@:pin('control')
	@:killer('M-COLLAPSIBLE-IF-COMMENT-BLIND')
	public function testCommentInTheDroppedTextIsReportOnly(): Void {
		reportOnly(host('[for (x in xs) if (a) if (b) /* why */ x]'));
		reportOnly('class C {\n\tfunction f():Void {\n\t\tif (a) {\n\t\t\t// why\n\t\t\tif (b) p();\n\t\t}\n\t}\n}');
	}

	/** A comment ahead of the inner `if` is outside the dropped text and stays. */
	public function testCommentAheadOfTheInnerIfIsKept(): Void {
		merges('[for (x in xs) if (a) /* why */ if (b) x]', '[for (x in xs) if (a && b) /* why */ x]');
	}

	private function reportOnly(source: String): Void {
		final check: CollapsibleIf = new CollapsibleIf();
		Assert.equals(1, CheckFixture.violations(check, source).length);
		Assert.equals(0, CheckFixture.edits(check, source).length);
	}

	private function merges(before: String, after: String): Void {
		mergesSource(host(before), host(after));
	}

	private function mergesSource(before: String, after: String): Void {
		final check: CollapsibleIf = new CollapsibleIf();
		Assert.equals(1, CheckFixture.violations(check, before).length);
		Assert.equals(after, CheckFixture.fixedSource(check, before));
	}

	private function host(expr: String): String {
		return 'class C {\n\tfunction f():Void {\n\t\tfinal r = $expr;\n\t}\n}';
	}

}
