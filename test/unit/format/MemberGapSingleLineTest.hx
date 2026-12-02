package unit.format;

import anyparse.core.Doc;
import anyparse.format.MemberGap;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;

/** `MemberGap.singleLine`: a member Doc renders on one line when the `multiline` measure says it does not break; no member is not one. */
@:nullSafety(Strict)
class MemberGapSingleLineTest extends Test {

	public function new(): Void {
		super();
	}

	@:pin('control')
	@:killer('M-MEMBER-GAP-SINGLE-LINE-UNMEASURED')
	public function testAMemberWiderThanTheLineIsNotOneLine(): Void {
		final opt: HxModuleWriteOptions = HaxeFormatConfigLoader.loadHxFormatJson('{"wrapping":{"maxLineLength":40}}');
		Assert.isTrue(MemberGap.singleLine(Doc.Text('function a() return 1;'), opt));
		Assert.isFalse(MemberGap.singleLine(Doc.Text('function b() return aaaaaaaaaa + bbbbbbbbbb;'), opt));
		Assert.isFalse(MemberGap.singleLine(null, opt));
	}

}
