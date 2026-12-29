package unit.format;

import anyparse.core.Doc;
import anyparse.format.MemberGap;
import anyparse.format.WriteOptions;
import anyparse.grammar.haxe.HaxeFormat;

using StringTools;

/** `MemberGap.multiline` over finished Docs: which widths of a member count against the line. */
@:nullSafety(Strict) final class MemberGapMultilineTest extends Test {

	@:pin('control')
	@:killer('M-MEMBER-BODY-GROUP-WIDTH-OFF')
	public function testABodyGroupCountsAgainstTheLineUpToItsLastColumn(): Void {
		final opt: WriteOptions = HaxeFormat.instance.defaultWriteOptions;
		final room: Int = opt.lineWidth - opt.tabWidth;
		Assert.isTrue(MemberGap.singleLine(withBody(room), opt));
		Assert.isFalse(MemberGap.singleLine(withBody(room + 1), opt));
	}

	@:pin('control')
	@:killer('M-MEMBER-TOKEN-WIDTH-OFF')
	public function testTheWidthPastAnOptionalBreakStillCounts(): Void {
		final opt: WriteOptions = HaxeFormat.instance.defaultWriteOptions;
		final full: Doc = Doc.Text(''.rpad('x', opt.lineWidth - opt.tabWidth));
		Assert.isTrue(MemberGap.singleLine(full, opt), 'a member ending on the last column fits');
		Assert.isTrue(MemberGap.multiline(Doc.Concat([full, Doc.OptHardline, full]), opt));
	}

	/** `f()` followed by a body group, `width` columns in all when flat. */
	private static function withBody(width: Int): Doc {
		final head: String = 'f()';
		return Doc.Concat([
			Doc.Text(head),
			Doc.BodyGroup(Doc.Nest(1, Doc.Concat([Doc.Line(' '), Doc.Text(''.rpad('x', width - head.length - 1))])))
		]);
	}

}
