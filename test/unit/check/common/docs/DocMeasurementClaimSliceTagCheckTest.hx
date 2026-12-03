package unit.check.common.docs;

import anyparse.check.Check;
import anyparse.check.common.docs.DocMeasurementClaim;

/**
 * The `doc-measurement-claim` check reads the slice tags a comment opens with — `ω-<slug>:`,
 * `omega-<slug>:` and `(E<n>)` — as slice ids; a bare word, a backticked tag or a plain
 * parenthesised letter and digit is not one.
 */
class DocMeasurementClaimSliceTagCheckTest extends Test {

	@:pin('control')
	@:killer('M-DOC-CLAIM-SLICE-TAG-BLIND')
	public function testAnOmegaSlugTagIsFlagged(): Void {
		Assert.equals(1, violations('class C {\n\t// ω-single-stmt-braces: the knob\n}').length);
		Assert.equals(1, violations('class C {\n\t/** ω-foo-bar: the knob. */\n\tvar x = 1;\n}').length);
	}

	@:pin('control')
	@:killer('M-DOC-CLAIM-SLICE-TAG-BLIND')
	public function testAnOmegaWordSlugTagIsFlagged(): Void {
		Assert.equals(1, violations('class C {\n\t// omega-cond-directive-binop: the knob\n}').length);
		Assert.equals(1, violations('class C {\n\t/** omega-brace-symmetry: the knob. */\n\tvar x = 1;\n}').length);
	}

	@:pin('control')
	@:killer('M-DOC-CLAIM-SLICE-TAG-BLIND')
	public function testAnEpicTagIsFlagged(): Void {
		Assert.equals(1, violations('class C {\n\t// the semicolon (E11) shape\n}').length);
		Assert.equals(1, violations('class C {\n\t/** The semicolon (E11) shape. */\n\tvar x = 1;\n}').length);
	}

	@:pin('control')
	@:killer('M-DOC-CLAIM-SLICE-TAG-CODE-BLIND')
	public function testAQuotedOrBareFormIsNotATag(): Void {
		Assert.equals(0, violations('class C {\n\t// the `ω-foo-bar` tag is data\n}').length);
		Assert.equals(0, violations('class C {\n\t// the omega of the series\n}').length);
		Assert.equals(0, violations('class C {\n\t// the ω symbol\n}').length);
		Assert.equals(0, violations('class C {\n\t// the (E) and (E1x) and (A1) forms\n}').length);
	}

	@:pin('control')
	@:killer('M-DOC-CLAIM-SLICE-TAG-SLUG-CASE-BLIND')
	public function testASlugNotOpeningWithALowerCaseLetterIsNotATag(): Void {
		Assert.equals(0, violations('class C {\n\t// omega-3 fatty acids\n}').length);
		Assert.equals(0, violations('class C {\n\t// the ω-Foo symbol\n}').length);
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(new DocMeasurementClaim(), src);
	}

}
