package anyparse.check.scan;

import anyparse.query.ShapeVocab;

/** One value a function returns: `guarded` where a conditional region holds it. */
typedef ReturnedValue = { final value: QueryNode; final guarded: Bool; }

/**
 * The one answer to "which parts of a value or a function give it its type": the operands of an expression, the last value of a
 * block or an arm, the values a function returns; none where the expression has one type of its own.
 */
@:nullSafety(Strict) final class ValueParts {

	private final _shape: RefShape;
	private final _sites: BranchSites;

	/** The constructs whose value is their last child's: a block, an arm of a `switch`, a `catch`, a loop. */
	private final _lastValueKinds: Array<String>;

	public function new(plugin: GrammarPlugin, sites: BranchSites) {
		_shape = plugin.refShape();
		_sites = sites;
		final catches: Null<String> = _shape.catchClauseKind;
		_lastValueKinds = ShapeVocab.loopKinds(_shape)
			.concat(ShapeVocab.switchArmKinds(_shape))
			.concat(plugin.controlFlowSupport()?.blockKinds() ?? [])
			.concat(catches == null ? [] : [catches]);
	}

	/**
	 * The children of `node` its type is taken from: no condition, subject, iterable or index, of a block or an arm the last
	 * value alone, no region beside a plain element, and none at all of a value with a type of its own.
	 */
	public function operands(node: QueryNode): Array<QueryNode> {
		final children: Array<QueryNode> = node.children;
		return if (writesItsType(node))
			[]
		else if (node.kind == _shape.indexAccessKind || (_shape.doWhileLoopKinds ?? []).contains(node.kind))
			children.slice(0, 1)
		else if (_lastValueKinds.contains(node.kind))
			lastOf(children)
		else if (ShapeVocab.conditionalKinds(_shape).concat(_shape.switchKinds ?? []).contains(node.kind))
			children.slice(1)
		else if (node.kind == _shape.arrayLiteralKind && children.exists(c -> !_sites.isRegion(c)))
			children.filter(c -> !_sites.isRegion(c))
		else
			children;
	}

	/** The type of the literal `node` is, or ends in as a block or an arm of a `switch`; null for any other value. */
	public function literalType(node: QueryNode): Null<String> {
		if (node.kind != _shape.exprStatementKind && !_lastValueKinds.contains(node.kind)) return _shape.literalTypeNames?.get(node.kind);
		final last: Null<QueryNode> = lastOf(node.children)[0];
		return last == null ? null : literalType(last);
	}

	/** The values the function `fn` returns; the body of an arrow lambda with no `return` is its value. */
	public function returnedBy(fn: QueryNode): Array<ReturnedValue> {
		final body: QueryNode = fn.children[fn.children.length - 1];
		final returned: Array<ReturnedValue> = returnedIn(body, false);
		return returned.length == 0 && ShapeVocab.arrowLambdaKinds(_shape).contains(fn.kind) ? [{ value: body, guarded: false }] : returned;
	}

	/** The values `node` returns; a function nested in it returns its own. */
	private function returnedIn(node: QueryNode, guarded: Bool): Array<ReturnedValue> {
		return if (ShapeVocab.nestedFunctionKinds(_shape).contains(node.kind))
			[]
		else if ((_shape.valueReturnKinds ?? []).contains(node.kind))
			[{ value: node.children[0], guarded: guarded }]
		else
			[ for (child in node.children) for (returned in returnedIn(child, guarded || _sites.isRegion(node))) returned ];
	}

	/** Whether the value `node` has the same type whatever its operands have. */
	private function writesItsType(node: QueryNode): Bool {
		return (_shape.comparisonKinds ?? []).contains(node.kind)
			|| node.kind == _shape.notKind || node.kind == _shape.isExprKind
			|| (_shape.typedCastKinds ?? []).contains(node.kind)
			|| isText(node);
	}

	/** Whether `node` is text whatever its operands are: a string literal, or a concatenation one takes part in. */
	private function isText(node: QueryNode): Bool {
		return (_shape.stringLiteralKinds ?? []).contains(node.kind)
			|| ((_shape.execution?.concatenationKinds ?? []).contains(node.kind) && node.children.exists(isText));
	}

	/** The last of the statements `nodes` that is one: a stray `;` gives no value. */
	private function lastOf(nodes: Array<QueryNode>): Array<QueryNode> {
		return nodes.filter(n -> n.kind != _shape.emptyStmtKind).slice(-1);
	}

}
