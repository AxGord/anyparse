package unit.query;

import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.NodeShape;
import anyparse.query.QueryNode;
import anyparse.runtime.Span;

/**
 * `NodeShape` — the statement and call shapes the checks read off node kinds, on hand-built
 * nodes so every branch of the gate is reached: the wrapped assignment, the `receiver.method`
 * callee, the assignment a `return` echoes. Green at base by construction: each helper restates
 * a gate its adopters already ran.
 */
@:nullSafety(Strict) class NodeShapeTest extends Test {

	private static final EXPR_STMT: String = 'ExprStmt';
	private static final ASSIGN: String = 'Assign';
	private static final IDENT: String = 'IdentExpr';
	private static final RETURN: String = 'ReturnStmt';
	private static final FIELD_ACCESS: String = 'FieldAccess';

	public function testAssignmentOfAnswersTheWrappedBinary(): Void {
		final assign: QueryNode = new QueryNode(ASSIGN, null, [ident('x'), ident('e')]);
		final stmt: QueryNode = new QueryNode(EXPR_STMT, null, [assign]);
		Assert.equals(assign, NodeShape.assignmentOf(stmt, EXPR_STMT, ASSIGN));
	}

	public function testAssignmentOfRefusesEveryOtherShape(): Void {
		final assign: QueryNode = new QueryNode(ASSIGN, null, [ident('x'), ident('e')]);
		final stmt: QueryNode = new QueryNode(EXPR_STMT, null, [assign]);
		Assert.isNull(NodeShape.assignmentOf(stmt, null, ASSIGN));
		Assert.isNull(NodeShape.assignmentOf(stmt, EXPR_STMT, null));
		Assert.isNull(NodeShape.assignmentOf(assign, EXPR_STMT, ASSIGN));
		Assert.isNull(NodeShape.assignmentOf(new QueryNode(EXPR_STMT, null, [assign, assign]), EXPR_STMT, ASSIGN));
		Assert.isNull(NodeShape.assignmentOf(new QueryNode(EXPR_STMT, null, [ident('x')]), EXPR_STMT, ASSIGN));
		final unary: QueryNode = new QueryNode(ASSIGN, null, [ident('x')]);
		Assert.isNull(NodeShape.assignmentOf(new QueryNode(EXPR_STMT, null, [unary]), EXPR_STMT, ASSIGN));
	}

	public function testMethodCallTakesTheCalleeApart(): Void {
		final receiver: QueryNode = ident('obj');
		final callee: QueryNode = new QueryNode(FIELD_ACCESS, 'run', [receiver]);
		final call: QueryNode = new QueryNode('Call', null, [callee, ident('arg')]);
		final parts: Null<MethodCall> = NodeShape.methodCall(call, FIELD_ACCESS);
		Assert.notNull(parts);
		if (parts == null) return;
		Assert.equals(callee, parts.callee);
		Assert.equals(receiver, parts.receiver);
		Assert.equals('run', parts.method);
	}

	public function testMethodCallRefusesABareCalleeAndAnUnsetSeam(): Void {
		final bare: QueryNode = new QueryNode('Call', null, [ident('run')]);
		Assert.isNull(NodeShape.methodCall(bare, FIELD_ACCESS));
		final callee: QueryNode = new QueryNode(FIELD_ACCESS, 'run', [ident('obj')]);
		final call: QueryNode = new QueryNode('Call', null, [callee]);
		Assert.isNull(NodeShape.methodCall(call, null));
		Assert.isNull(NodeShape.methodCall(new QueryNode('Call', null, []), FIELD_ACCESS));
		final twoReceivers: QueryNode = new QueryNode(FIELD_ACCESS, 'run', [ident('a'), ident('b')]);
		Assert.isNull(NodeShape.methodCall(new QueryNode('Call', null, [twoReceivers]), FIELD_ACCESS));
		final nameless: QueryNode = new QueryNode(FIELD_ACCESS, null, [ident('obj')]);
		Assert.isNull(NodeShape.methodCall(new QueryNode('Call', null, [nameless]), FIELD_ACCESS));
	}

	public function testReturnedAssignmentPairsTheWriteWithItsReturn(): Void {
		final lhs: QueryNode = ident('x');
		final assign: QueryNode = new QueryNode(ASSIGN, null, [lhs, ident('e')]);
		final retIdent: QueryNode = ident('x');
		final ret: QueryNode = new QueryNode(RETURN, null, [retIdent]);
		final pair: Null<ReturnedAssignment> = NodeShape.returnedAssignment(assign, ret, IDENT, RETURN);
		Assert.notNull(pair);
		if (pair == null) return;
		Assert.equals(lhs, pair.lhs);
		Assert.equals('x', pair.name);
		Assert.equals(retIdent, pair.retIdent);
	}

	public function testReturnedAssignmentRefusesAnotherNameOrShape(): Void {
		final assign: QueryNode = new QueryNode(ASSIGN, null, [ident('x'), ident('e')]);
		Assert.isNull(NodeShape.returnedAssignment(assign, new QueryNode(RETURN, null, [ident('y')]), IDENT, RETURN));
		Assert.isNull(NodeShape.returnedAssignment(assign, new QueryNode(RETURN, null, []), IDENT, RETURN));
		Assert.isNull(NodeShape.returnedAssignment(assign, new QueryNode('Other', null, [ident('x')]), IDENT, RETURN));
		final fieldWrite: QueryNode = new QueryNode(ASSIGN, null, [new QueryNode(FIELD_ACCESS, 'x', [ident('this')]), ident('e')]);
		Assert.isNull(NodeShape.returnedAssignment(fieldWrite, new QueryNode(RETURN, null, [ident('x')]), IDENT, RETURN));
	}

	public function testReturnValueOfAnswersTheReturnedExpression(): Void {
		final value: QueryNode = ident('x');
		Assert.equals(value, NodeShape.returnValueOf(new QueryNode(RETURN, null, [value]), RETURN));
	}

	public function testReturnValueOfRefusesBareReturnOtherKindAndUnsetSeam(): Void {
		final value: QueryNode = ident('x');
		Assert.isNull(NodeShape.returnValueOf(new QueryNode(RETURN, null, []), RETURN));
		Assert.isNull(NodeShape.returnValueOf(new QueryNode(RETURN, null, [value, value]), RETURN));
		Assert.isNull(NodeShape.returnValueOf(new QueryNode('Other', null, [value]), RETURN));
		Assert.isNull(NodeShape.returnValueOf(new QueryNode(RETURN, null, [value]), null));
	}

	public function testInitOfAnswersTheSoleInitializerChild(): Void {
		final init: QueryNode = ident('e');
		Assert.equals(init, NodeShape.initOf(new QueryNode('VarStmt', 'x', [init])));
		Assert.isNull(NodeShape.initOf(new QueryNode('VarStmt', 'x', [])));
		Assert.isNull(NodeShape.initOf(new QueryNode('VarStmt', 'x', [init, init])));
	}

	@:pin('guard')
	public function testChildCountPredicatesAnswerOnTheirOwnArity(): Void {
		final none: QueryNode = new QueryNode(ASSIGN, null, []);
		final one: QueryNode = new QueryNode(ASSIGN, null, [ident('a')]);
		final two: QueryNode = new QueryNode(ASSIGN, null, [ident('a'), ident('b')]);
		final three: QueryNode = new QueryNode(ASSIGN, null, [ident('a'), ident('b'), ident('c')]);
		for (node in [none, one, three]) {
			Assert.isFalse(NodeShape.hasAssignShape(node));
			Assert.isFalse(NodeShape.hasBinaryShape(node));
			Assert.isFalse(NodeShape.hasComparisonShape(node));
			Assert.isFalse(NodeShape.hasOneArgCallShape(node));
		}
		Assert.isTrue(NodeShape.hasAssignShape(two));
		Assert.isTrue(NodeShape.hasBinaryShape(two));
		Assert.isTrue(NodeShape.hasComparisonShape(two));
		Assert.isTrue(NodeShape.hasOneArgCallShape(two));
		for (node in [none, two, three]) {
			Assert.isFalse(NodeShape.hasFieldAccessShape(node));
			Assert.isFalse(NodeShape.hasSoleChild(node));
		}
		Assert.isTrue(NodeShape.hasFieldAccessShape(one));
		Assert.isTrue(NodeShape.hasSoleChild(one));
	}

	@:pin('control')
	@:killer('M-NS-OWN-NAME-SELF')
	@:killer('M-NS-OWN-NAME-ANY-RECEIVER')
	@:killer('M-NS-OWN-NAME-SELF-ALONE')
	public function testOwnNameReadsABareNameAndAMemberOfTheSelfReference(): Void {
		final shape: RefShape = new HaxeQueryPlugin().refShape();
		Assert.equals('h', NodeShape.ownName(ident('h'), shape));
		Assert.equals('this', NodeShape.ownName(ident('this'), shape));
		Assert.equals('h', NodeShape.ownName(new QueryNode(FIELD_ACCESS, 'h', [ident('this')]), shape));
		Assert.isNull(NodeShape.ownName(new QueryNode(FIELD_ACCESS, 'h', [ident('o')]), shape));
		Assert.isNull(NodeShape.ownName(new QueryNode(FIELD_ACCESS, 'h', [new QueryNode('Other', 'this', [])]), shape));
		Assert.isNull(NodeShape.ownName(new QueryNode(FIELD_ACCESS, 'h', [ident('this'), ident('o')]), shape));
		Assert.isNull(NodeShape.ownName(new QueryNode('SafeFieldAccess', 'h', [ident('this')]), shape));
	}

	private static function ident(name: String): QueryNode {
		return new QueryNode(IDENT, name, [], new Span(0, name.length));
	}

}
