package unit.query;

import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.MemberKinds;
import anyparse.query.QueryNode;

/** `MemberKinds.fieldExposed` reads as exposed whatever it cannot judge, so no fix narrows a member on a missing answer. */
@:nullSafety(Strict) class MemberKindsExposureTest extends Test {

	@:pin('control')
	@:killer('M-EXPOSED-FAILS-OPEN')
	public function testAMemberThatCannotBeJudgedIsExposed(): Void {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final member: QueryNode = new QueryNode('FnMember', 'f', []);
		final type: QueryNode = new QueryNode('ClassDecl', 'C', [new QueryNode('Private', null, []), member]);
		final module: QueryNode = new QueryNode('Module', null, [type]);
		Assert.isFalse(MemberKinds.fieldExposed(module, member, type, plugin, plugin.refShape()), 'a private member');
		final stranger: QueryNode = new QueryNode('FnMember', 'g', []);
		Assert.isTrue(MemberKinds.fieldExposed(module, stranger, type, plugin, plugin.refShape()), 'a member the tree does not hold');
		final mute: RefShape = plugin.refShape();
		mute.publicModifierKind = null;
		Assert.isTrue(MemberKinds.fieldExposed(module, member, type, plugin, mute), 'a grammar without a public modifier');
	}

}
