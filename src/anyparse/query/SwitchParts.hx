package anyparse.query;

import anyparse.query.GrammarPlugin.RefShape;

using Lambda;

/** One arm of a `switch`; `everyBuild` is false for an arm a `#if` region holds, which some build may lack. */
typedef SwitchArm = { final node: QueryNode; final everyBuild: Bool; }

/**
 * The children of a `switch` by the part they play: the one answer to "which nodes are the arms of this switch".
 *
 * An arm is a child of one of `ShapeVocab.switchArmKinds`, at any depth of the `#if` regions that hold whole arms; the
 * branches of a region are not told apart, so its arms are only known to be arms some build may lack. A region that opens
 * the `switch` once per branch, its arms shared after the `#end`, is a `switch` too (`opensInRegion`).
 */
@:nullSafety(Strict) final class SwitchParts {

	/** What stands before the first arm: the subject, none when a region opens the `switch`, whose subjects are raw text. */
	public final head: Array<QueryNode> = [];

	/** Every arm, in source order. */
	public final arms: Array<SwitchArm> = [];

	/** What stands after the last arm: the statements that follow the `switch` in the block a region opened around it. */
	public final rest: Array<QueryNode> = [];

	public function new(node: QueryNode, shape: RefShape) {
		final armKinds: Array<String> = ShapeVocab.switchArmKinds(shape);
		for (c in node.children) place(c, true, armKinds, shape);
	}

	private function place(node: QueryNode, everyBuild: Bool, armKinds: Array<String>, shape: RefShape): Void {
		if (armKinds.contains(node.kind))
			arms.push({ node: node, everyBuild: everyBuild });
		else if (holdsArm(node, armKinds, shape))
			for (c in node.children) place(c, false, armKinds, shape);
		else
			(arms.length == 0 ? head : rest).push(node);
	}

	/**
	 * Whether `node` is a region that opens a block and a `switch` in it once per `#if` branch. The block may be a loop, and
	 * the subjects are raw text.
	 */
	public static function opensInRegion(node: QueryNode, shape: RefShape): Bool {
		if (!CondRegionScan.isOpaqueCondRegionKind(node.kind, shape)) return false;
		final armKinds: Array<String> = ShapeVocab.switchArmKinds(shape);
		return node.children.exists(c -> holdsArm(c, armKinds, shape));
	}

	/** Whether raw text of `node` itself is code of a `switch`: the label of an arm, or the opening `opensInRegion` names. */
	public static function hasRawText(node: QueryNode, shape: RefShape): Bool {
		return node.kind == shape.rawLabelCaseKind || opensInRegion(node, shape);
	}

	/** Whether `node` is an arm or a region of whole arms. A region the tree does not model holds no arm of the `switch` around it. */
	private static function holdsArm(node: QueryNode, armKinds: Array<String>, shape: RefShape): Bool {
		return armKinds.contains(node.kind) || (
			CondRegionScan.isConditionalKind(node.kind, shape)
			&& !CondRegionScan.isOpaqueCondRegionKind(node.kind, shape)
			&& node.children.exists(c -> holdsArm(c, armKinds, shape))
		);
	}

}
