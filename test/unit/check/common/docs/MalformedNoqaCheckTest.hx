package unit.check.common.docs;

import anyparse.check.Severity;
import anyparse.check.Suppression;
import anyparse.check.common.docs.MalformedNoqa;

/**
 * The `malformed-noqa` check: a `noqa` that names no known rule, follows its rule list with text that is not a
 * reason, or gives a reason and no rule is flagged `Warning`; every well-formed spelling is left alone. Also
 * `Suppression.readNoqa`, the reader the rule and the suppression share.
 */
class MalformedNoqaCheckTest extends Test {

	/** A rule id no check owns is flagged by name, even when it is one of a list. */
	@:killer('M-NOQA-UNKNOWN-RULE-UNREPORTED')
	@:pin('control')
	public function testUnknownRuleFlagged(): Void {
		final vs: Array<Violation> = violations('class C {\n\tvar a = 1; // noqa: no-such-rule\n}');
		Assert.equals(1, vs.length);
		Assert.equals('malformed-noqa', vs[0].rule);
		Assert.equals(Severity.Warning, vs[0].severity);
		Assert.equals('noqa names no known rule: no-such-rule', vs[0].message);
		Assert.equals(1, violations('class C {\n\tvar a = 1; // noqa: empty-comment, typo-rule — why\n}').length);
	}

	/** Text after the list with no separator, and a reason with no list, are flagged. */
	@:killer('M-NOQA-REASON-WITHOUT-RULE-WELL-FORMED')
	@:killer('M-NOQA-SEPARATORLESS-TAIL-WELL-FORMED')
	@:pin('control')
	public function testMalformedTextFlagged(): Void {
		Assert.equals(1, violations('class C {\n\tvar a = 1; // noqa: empty-comment because it is fine\n}').length);
		Assert.equals(1, violations('class C {\n\tvar a = 1; // noqa: — because\n}').length);
	}

	/** A bare `noqa`, an empty list, a known list and a known list with each reason form are well formed. */
	@:pin('guard')
	public function testWellFormedKept(): Void {
		for (comment in [
			'noqa',
			'noqa:',
			'noqa: empty-comment',
			'noqa: empty-comment, doc-coverage',
			'noqa: empty-comment — why',
			'noqa: empty-comment - why',
			'noqa: empty-comment: why',
			'noqa: empty-comment (why)',
			'NOQA: empty-comment — why'
		]) Assert.equals(0, violations('class C {\n\tvar a = 1; // $comment\n}').length, comment);
	}

	/** A `noqa` spelled inside a string literal is not a comment. */
	@:pin('guard')
	public function testNoqaInStringKept(): Void {
		Assert.equals(0, violations('class C {\n\tvar a = "// noqa: no-such-rule";\n}').length);
	}

	/** The reader lists the ids before a reason and notes a malformed tail; a non-directive reads as null. */
	@:killer('M-NOQA-REASON-READ-AS-ID')
	@:pin('control')
	public function testReadNoqa(): Void {
		Assert.same(['a', 'b'], Suppression.readNoqa('noqa: a, b — why')?.rules);
		Assert.isNull(Suppression.readNoqa('noqa: a (why)')?.malformed);
		Assert.notNull(Suppression.readNoqa('noqa: a why')?.malformed);
		Assert.isNull(Suppression.readNoqa('noqa')?.rules);
		Assert.isNull(Suppression.readNoqa('nothing to see'));
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(new MalformedNoqa(), src);
	}

}
