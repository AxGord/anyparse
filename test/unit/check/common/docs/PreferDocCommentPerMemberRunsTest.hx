package unit.check.common.docs;

import anyparse.check.common.docs.PreferDocComment;

/**
 * `prefer-doc-comment` gate 10: when EVERY sibling of a consecutive block has its own
 * whole-line `//` run directly above it, no run labels a span; each is that member's doc.
 */
class PreferDocCommentPerMemberRunsTest extends Test {

	/**
	 * Consecutive members each with a run directly above are documented one by one, the
	 * multi-line run included. Killed by arm `M-PREFER-DOC-BLOCK-ALWAYS-LABELS`.
	 */
	@:pin('control')
	@:killer('M-PREFER-DOC-BLOCK-ALWAYS-LABELS')
	public function testEverySiblingOwnRunIsItsMembersDoc(): Void {
		final src: String = 'class C {\n\t// The first.\n\tpublic var a:Bool = false;\n\t// The second,\n\t// over two lines.\n'
			+ '\tpublic var b:Bool = false;\n\t// The third.\n\tpublic var c:Bool = false;\n}';
		Assert.equals(3, violations(src).length);
		Assert.equals(
			'class C {\n\t/** The first. */\n\tpublic var a:Bool = false;\n\t/**\n\t * The second,\n\t * over two lines.\n\t */\n'
			+ '\tpublic var b:Bool = false;\n\t/** The third. */\n\tpublic var c:Bool = false;\n}',
			CheckFixture.fixedSource(new PreferDocComment(), src)
		);
	}

	/**
	 * A run above that heads several members keeps every later run in the block a label: the
	 * block is a stack of sections, not per-member docs. Killed by arm `M-PREFER-DOC-SECTION-BLIND-GROUP`.
	 */
	@:pin('control')
	@:killer('M-PREFER-DOC-SECTION-BLIND-GROUP')
	public function testOneBareSiblingKeepsTheRunsAsLabels(): Void {
		Assert.equals(
			0,
			violations('class C {\n\t// Button\n\tvar a:Int;\n\tvar b:Int;\n\t// Slider\n\tvar c:Int;\n\t// Popup\n\tvar d:Int;\n}').length
		);
		Assert.equals(0, violations('class C {\n\t// Button\n\tvar a:Int;\n\tvar b:Int;\n}').length);
	}

	/**
	 * Undocumented members above the first run do not make later per-member runs labels: the
	 * shape of a long options class that documents only some of its fields. Killed by arm
	 * `M-PREFER-DOC-BARE-SIBLINGS-COUNT`.
	 */
	@:pin('control')
	@:killer('M-PREFER-DOC-BARE-SIBLINGS-COUNT')
	public function testBareMembersAboveTheFirstRunAreNotLabelled(): Void {
		Assert.equals(
			2, violations('class C {\n\tvar a:Int;\n\tvar b:Int;\n\t// The c.\n\tvar c:Int;\n\t// The d.\n\tvar d:Int;\n}').length
		);
	}

	/**
	 * A heading further down the block does not turn the per-member runs above it into labels
	 * (the shape of an options class with one grouped section among its field docs). Killed by
	 * arm `M-PREFER-DOC-LATER-HEADING-BLOCKS`.
	 */
	@:pin('control')
	@:killer('M-PREFER-DOC-LATER-HEADING-BLOCKS')
	public function testALaterHeadingDoesNotBlockEarlierPerMemberRuns(): Void {
		Assert.equals(
			2,
			violations('class C {\n\t// The a.\n\tvar a:Int;\n\t// The b.\n\tvar b:Int;\n\t// Popup\n\tvar c:Int;\n\tvar d:Int;\n}').length
		);
	}

	/**
	 * A single-member run whose only fellow run heads several members is still the stack's
	 * label: one single-member run is no evidence of per-member docs. Killed by arm
	 * `M-PREFER-DOC-NO-PATTERN-EVIDENCE`.
	 */
	@:pin('control')
	@:killer('M-PREFER-DOC-NO-PATTERN-EVIDENCE')
	public function testASingleMemberRunBesideAHeadingStaysALabel(): Void {
		Assert.equals(0, violations('class C {\n\t// Slider\n\tvar d:Int;\n\t// Button\n\tvar a:Int;\n\tvar b:Int;\n}').length);
	}

	/**
	 * A single run over a stack of bare members is the stack's label, however many members sit
	 * above or below it. Killed by arm `M-PREFER-DOC-LONE-RUN-DOCUMENTS`.
	 */
	@:pin('control')
	@:killer('M-PREFER-DOC-LONE-RUN-DOCUMENTS')
	public function testALoneRunOverABareStackStaysALabel(): Void {
		Assert.equals(0, violations('class C {\n\tvar a:Int;\n\t// Slider\n\tvar b:Int;\n}').length);
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(new PreferDocComment(), src);
	}

}
