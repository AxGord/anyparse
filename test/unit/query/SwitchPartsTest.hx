package unit.query;

import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;
import anyparse.query.SwitchParts;

using anyparse.util.Arrays;

/** `SwitchParts` over the Haxe grammar: which nodes are the arms of a `switch`, and what stands before and after them. */
@:nullSafety(Strict) class SwitchPartsTest extends Test {

	/** Arms of nested regions stand flat among the arms of the `switch`, each known to be missing from some build. */
	@:pin('control')
	@:killer('M-SWITCHPARTS-REGION-ARMS-LOST')
	@:killer('M-SWITCHPARTS-REGION-ARM-EVERY-BUILD')
	@:killer('M-SWITCHPARTS-NO-PARTS')
	public function testArmsOfNestedRegions(): Void {
		final parts: SwitchParts = partsOf(
			'switch a { case 1: #if x #if y case 2: #end case 3: #else default: #end case _: }', 'SwitchStmtBare'
		);
		Assert.same(['IdentExpr'], parts.head.map(node -> node.kind));
		Assert.same([
			'CaseBranch true',
			'CaseBranch false',
			'CaseBranch false',
			'DefaultBranch false',
			'CaseBranch true'
		], parts.arms.map(arm -> '${arm.node.kind} ${arm.everyBuild}'));
		Assert.same([], parts.rest);
	}

	/** A region that opens the `switch` once per branch has its arms, then the statements after the `switch`, and no subject. */
	@:pin('control')
	@:killer('M-SWITCHPARTS-REST-IS-HEAD')
	@:killer('M-SWITCHPARTS-OPENED-NOT-A-SWITCH')
	public function testAnOpenedSwitch(): Void {
		final node: QueryNode = nodeOf(
			'#if x\nfor (c in it) {\nswitch (c) {\n#else\nfor (i in 0...3) {\nswitch (i) {\n#end\ncase 1: g(); #if y case 2: #end } g(); }',
			'CondSpliceSwitchOpen'
		);
		final parts: SwitchParts = new SwitchParts(node, shape());
		Assert.isTrue(SwitchParts.opensInRegion(node, shape()));
		Assert.isTrue(SwitchParts.hasRawText(node, shape()));
		Assert.same([], parts.head);
		Assert.same([true, false], parts.arms.map(arm -> arm.everyBuild));
		Assert.same(['ExprStmt'], parts.rest.map(rest -> rest.kind));
	}

	/** After the arms, a region of statements and a region that opens another `switch` stand whole: neither holds an arm of this one. */
	public function testRegionsAfterAnOpenedSwitch(): Void {
		final opening: String = '#if x\nfor (c in it) {\nswitch (c) {\n#else\nfor (i in 0...3) {\nswitch (i) {\n#end\n';
		final node: QueryNode = nodeOf('$opening case 1: } #if y g(); #end $opening case 2: } } }', 'CondSpliceSwitchOpen');
		final parts: SwitchParts = new SwitchParts(node, shape());
		Assert.equals(1, parts.arms.length);
		Assert.same(['Conditional', 'CondSpliceSwitchOpen'], parts.rest.map(rest -> rest.kind));
	}

	/** Another raw region opens no `switch`, and the raw label of an arm is text of one without opening it. */
	@:pin('control')
	@:killer('M-SWITCHPARTS-ANY-RAW-REGION-OPENS')
	public function testOtherRawRegions(): Void {
		final block: QueryNode = nodeOf('#if x if (a) { #else if (b) { #end #if y g(); #end switch a { case 1: } }', 'CondSpliceBlockOpen');
		Assert.isFalse(SwitchParts.opensInRegion(block, shape()));
		Assert.isFalse(SwitchParts.hasRawText(block, shape()));
		final label: QueryNode = nodeOf('switch a { #if x case 1, 2: #else case 1: #end g(); case _: }', 'CondSpliceCase');
		Assert.isFalse(SwitchParts.opensInRegion(label, shape()));
		Assert.isTrue(SwitchParts.hasRawText(label, shape()));
	}

	/** A `switch` in one spelling opens in no region, whatever arms it holds. */
	public function testAPlainSwitchIsNoRegion(): Void {
		final node: QueryNode = nodeOf('switch a { #if x case 1: #end case _: }', 'SwitchStmtBare');
		Assert.isFalse(SwitchParts.opensInRegion(node, shape()));
		Assert.isFalse(SwitchParts.hasRawText(node, shape()));
	}

	private function partsOf(body: String, kind: String): SwitchParts {
		return new SwitchParts(nodeOf(body, kind), shape());
	}

	private function shape(): RefShape {
		return new HaxeQueryPlugin().refShape();
	}

	/** The first node of `kind` in a function of the statements `body`. */
	private function nodeOf(body: String, kind: String): QueryNode {
		final tree: Null<QueryNode> = ParseGate.parseOrNull(new HaxeQueryPlugin(), 'class C { function f() { $body } }');
		final found: Null<QueryNode> = tree == null ? null : find(tree, kind);
		if (found == null) throw 'no $kind in: $body';
		return found;
	}

	private function find(node: QueryNode, kind: String): Null<QueryNode> {
		return node.kind == kind ? node : node.children.findMap(c -> find(c, kind));
	}

}
