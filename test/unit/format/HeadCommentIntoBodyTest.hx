package unit.format;

import anyparse.core.D;
import anyparse.core.Doc;
import anyparse.core.LeafTag;
import anyparse.format.HeadCommentIntoBody;

/** Which Docs offer the head's closing line comment a place after their opening brace, and which refuse it. */
@:nullSafety(Strict) final class HeadCommentIntoBodyTest extends Test {

	private static final COMMENT: Doc = Text(' // c', true, LeafTag.LineComment);
	private static final GUARDED: Doc = Concat([COMMENT, OptHardlineSkipBeforeHardline]);

	/** The comment goes between the brace and the hard break after it, through the containers around them. */
	@:pin('control')
	@:killer('M-HEADC-SLOT-TAKEN', 'M-HEADC-LINE-BEFORE-BRACE')
	public function testTheCommentStandsBetweenTheBraceAndItsBreak(): Void {
		Assert.same(Concat([
			Text(' '),
			Group(Concat([open(), Nest(4, Concat([Concat([COMMENT, D.hardline()]), Text('x')]))]))
		]), HeadCommentIntoBody.insert(COMMENT, Concat([Text(' '), Group(Concat([open(), Nest(4, Concat([D.hardline(), Text('x')]))]))])));
		Assert.isNull(HeadCommentIntoBody.insert(COMMENT, Concat([open(), Text(' // d', true, LeafTag.LineComment), D.hardline()])));
		Assert.isNull(HeadCommentIntoBody.insert(COMMENT, Concat([D.hardline(), open(), D.hardline()])));
	}

	/** A break the renderer may keep flat is no place: the comment would swallow what follows it on the line. */
	@:pin('control')
	@:killer('M-HEADC-SOFT-BREAK')
	public function testABreakThatMayStayFlatRefuses(): Void {
		Assert.isNull(HeadCommentIntoBody.insert(COMMENT, Concat([open(), D.line(), Text('x')])));
	}

	/** Only the first brace is the body's: an empty body nested right after it is not searched. */
	@:pin('control')
	@:killer('M-HEADC-SECOND-BRACE')
	public function testABodyNestedAfterTheBraceIsNotSearched(): Void {
		Assert.isNull(HeadCommentIntoBody.insert(COMMENT, Concat([open(), DelimiterLeaf.leaf('{}')])));
	}

	/** A square bracket opens a value, not a body. */
	@:pin('control')
	@:killer('M-HEADC-ANY-OPENER')
	public function testASquareBracketRefuses(): Void {
		Assert.isNull(HeadCommentIntoBody.insert(COMMENT, Concat([DelimiterLeaf.leaf('['), D.hardline()])));
		Assert.isNull(HeadCommentIntoBody.insert(COMMENT, DelimiterLeaf.leaf('[]')));
	}

	/** The comment moves only from the head's very end; code after it keeps it, and so does a refusing body. */
	@:pin('control')
	@:killer('M-HEADC-INNER-COMMENT')
	public function testOnlyTheCommentThatClosesTheHeadMoves(): Void {
		final body: Doc = Concat([open(), D.hardline()]);
		final moved: Doc = Concat([Concat([Text('f()'), Empty]), Concat([open(), Concat([COMMENT, D.hardline()])])]);
		Assert.same(moved, HeadCommentIntoBody.join(Concat([Text('f()'), GUARDED, Empty]), body));
		final inner: Doc = Concat([Text('f()'), GUARDED, Text(':Int')]);
		Assert.same(Concat([inner, body]), HeadCommentIntoBody.join(inner, body));
		final closed: Doc = Concat([Text('f()'), GUARDED]);
		Assert.same(Concat([closed, Text('x')]), HeadCommentIntoBody.join(closed, Text('x')));
	}

	private static function open(): Doc {
		return DelimiterLeaf.leaf('{');
	}

}
