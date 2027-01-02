package unit.query;

import anyparse.check.Check;
import anyparse.check.Linter;
import anyparse.query.RemoveMember;

/** What stands above a lone `//` comment decides whose it is when the member under it is removed. */
class SectionHeadingBoundaryTest extends Test {

	/** A `{` that closes the comment on the previous member's line opens no body: the note under that member stays. */
	@:pin('control')
	@:killer('M-SECTION-HEADING-OPENER-IN-A-COMMENT')
	public function testNoteUnderALineEndingInACommentedBraceStays(): Void {
		final head: String =
			'class K {\n\tpublic static inline final A_USED:Int = 1; // was: if (a) {\n\t// keep A_USED in sync with C_USED\n\n';
		final tail: String = '\tpublic static inline final C_USED:Int = 3;\n}\n';
		assertRemoved(head + tail, '$head\tpublic static inline final B_UNUSED:Int = 2;\n\n$tail');
	}

	/** A comment that closes the body's brace line, a `{` at its end or not, is no member: the heading under it goes. */
	@:pin('control')
	@:killer('M-SECTION-HEADING-BRACE-LINE-COMMENT-IS-CODE')
	public function testHeadingUnderACommentedBraceLineGoes(): Void {
		final tail: String = '\t// Gamma\n\tpublic static inline final C_USED:Int = 3;\n}\n';
		for (intro in ['// intro', '// intro {'])
			assertRemoved(
				'class K { $intro\n$tail', 'class K { $intro\n\t// Beta\n\n\tpublic static inline final B_UNUSED:Int = 2;\n$tail'
			);
	}

	/** The lint fix deletes through the same answer: its tree holds the body's brace too. */
	@:pin('control')
	@:killer('M-SECTION-HEADING-ACROSS-BLANK-NEEDS-NO-OPENER')
	public function testLintFixTakesTheHeadingUnderTheBrace(): Void {
		final tail: String = '\t// Gamma\n\tpublic static function main():Void {\n\t\ttrace(1);\n\t}\n}\n';
		final check: Null<Check> = Linter.byId('unused-private');
		Assert.notNull(check);
		if (check == null) return;
		Assert.equals(
			'class K {\n$tail',
			CheckFixture.fixedSource(check, 'class K {\n\t// Beta\n\n\tprivate static inline final B_UNUSED:Int = 2;\n\n$tail')
		);
	}

	/** A conditional region has no `{` of its own: the brace of the type around it opens no section inside the region. */
	@:pin('guard')
	public function testNoteUnderAConditionalDirectiveStays(): Void {
		final tail: String = '\tpublic static inline final C_USED:Int = 3;\n\t#end\n}\n';
		assertRemoved(
			'class K {\n\t#if js\n\t// note\n\n$tail',
			'class K {\n\t#if js\n\t// note\n\n\tpublic static inline final B_UNUSED:Int = 2;\n\n$tail'
		);
	}

	/** `source` without `K.B_UNUSED` reads `expected`. */
	private function assertRemoved(expected: String, source: String): Void {
		switch RemoveMember.removeMember(source, 'K', 'B_UNUSED', true, new HaxeQueryPlugin()) {
			case Ok(text):
				Assert.equals(expected, text);
			case Err(message):
				Assert.fail('expected Ok, got Err: $message');
		}
	}

}
