package unit.check;

import anyparse.check.Severity;
import anyparse.check.Suppression;
import anyparse.runtime.Span;

/**
 * A `noqa` rule list followed by a reason still silences the listed rule: the reason is prose after the ids, never part of one.
 */
class NoqaTrailingReasonTest extends Test {

	/** An em dash, a hyphen, a colon and a parenthesised note after the id each leave the rule silenced. */
	@:killer('M-NOQA-REASON-READ-AS-ID')
	@:pin('control')
	public function testReasonAfterIdSuppresses(): Void {
		for (reason in [
			' — its fix declines',
			' - its fix declines',
			': its fix declines',
			' (its fix declines)'
		]) Assert.equals(0, applyOn('class C {\n\tvar a = 1; // noqa: demo-rule$reason\n}').length, reason);
	}

	/** The reason follows a comma-separated list too, and the other listed rule is still silenced. */
	@:killer('M-NOQA-REASON-READ-AS-ID')
	@:pin('control')
	public function testReasonAfterIdListSuppressesEach(): Void {
		Assert.equals(0, applyOn('class C {\n\tvar a = 1; // noqa: other-rule, demo-rule — why\n}').length);
	}

	/** A reason never widens a noqa: another rule's finding is kept. */
	@:pin('guard')
	public function testReasonKeepsOtherRule(): Void {
		Assert.equals(1, applyOn('class C {\n\tvar a = 1; // noqa: other-rule — why\n}').length);
	}

	/** Run `Suppression.apply` on one `demo-rule` finding at line 2 of `src`. */
	private function applyOn(src: String): Array<Violation> {
		final v: Violation = {
			file: 'p/C.hx',
			span: new Span(Span.offsetOf(src, 2, 2), Span.offsetOf(src, 2, 12)),
			rule: 'demo-rule',
			severity: Severity.Warning,
			message: 'demo'
		};
		return Suppression.apply([v], [{ file: 'p/C.hx', source: src }], new HaxeQueryPlugin().lexicalRegions);
	}

}
