package anyparse.query;

import anyparse.query.GrammarPlugin.RefShape;
import anyparse.runtime.Span;

/** The pieces a `receiver.method(…)` call spells: the field-access callee, its one receiver child and the method name. */
typedef MethodCall = { final callee: QueryNode; final receiver: QueryNode; final method: String; };

/** An `x = e` binary whose next statement is `return x;`: the written identifier, its name and the returned identifier. */
typedef ReturnedAssignment = { final lhs: QueryNode; final name: String; final retIdent: QueryNode; };

/**
 * The child shapes a statement or a call projects, read off the kinds a caller names: the assignment an
 * expression statement wraps, the receiver and method a call spells, the identifier an assignment writes and
 * the next statement returns. Every answer is null when the shape is not there, and a seam the grammar
 * leaves unset matches nothing.
 */
@:nullSafety(Strict) final class NodeShape {

	/** An expression statement wraps exactly one expression. */
	private static inline final EXPR_STMT_CHILD_COUNT: Int = 1;

	/** A binary assignment has exactly [target, value] children. */
	private static inline final ASSIGN_CHILD_COUNT: Int = 2;

	/** A `return x;` carries exactly its value. */
	private static inline final RETURN_VALUE_CHILD_COUNT: Int = 1;

	/** A single-variable declaration with an initializer projects as exactly one child: the initializer. */
	private static inline final INIT_CHILD_COUNT: Int = 1;

	/** A comparison has exactly [left, right] operands. */
	private static inline final COMPARISON_CHILD_COUNT: Int = 2;

	/**
	 * A binary operator node, a comparison and an interval have exactly [left, right] children.
	 */
	private static inline final BINARY_CHILD_COUNT: Int = 2;

	/**
	 * A field access has exactly [receiver] as its children - the member name lives on the node.
	 */
	private static inline final FIELD_ACCESS_CHILD_COUNT: Int = 1;

	/**
	 * A no-argument call has exactly [callee] children, and a local declaration with an initializer exactly [initializer].
	 */
	private static inline final SOLE_CHILD_COUNT: Int = 1;

	/**
	 * A call with one argument has exactly [callee, argument] children.
	 */
	private static inline final ONE_ARG_CALL_CHILD_COUNT: Int = 2;

	/** Whether `node` has exactly the [target, value] children of a binary assignment. */
	public static inline function hasAssignShape(node: QueryNode): Bool {
		return node.children.length == ASSIGN_CHILD_COUNT;
	}

	/**
	 * Whether `node` has exactly the [left, right] children of a binary operator, a comparison or an interval.
	 */
	public static inline function hasBinaryShape(node: QueryNode): Bool {
		return node.children.length == BINARY_CHILD_COUNT;
	}

	/** Whether `node` has exactly the [left, right] operands of a comparison. */
	public static inline function hasComparisonShape(node: QueryNode): Bool {
		return node.children.length == COMPARISON_CHILD_COUNT;
	}

	/** Whether `node` has exactly the one receiver child of a field access. */
	public static inline function hasFieldAccessShape(node: QueryNode): Bool {
		return node.children.length == FIELD_ACCESS_CHILD_COUNT;
	}

	/** Whether `node` has exactly one child: a no-argument call's callee, a declaration's initializer. */
	public static inline function hasSoleChild(node: QueryNode): Bool {
		return node.children.length == SOLE_CHILD_COUNT;
	}

	/** Whether `node` has exactly the [callee, argument] children of a call with one argument. */
	public static inline function hasOneArgCallShape(node: QueryNode): Bool {
		return node.children.length == ONE_ARG_CALL_CHILD_COUNT;
	}

	/**
	 * The operand the two-operand node `node` holds against the null literal — the other side when EXACTLY ONE side is
	 * `nullLitKind` (each side read through `parenKind` parentheses when given), null when neither or both are, when
	 * `node` has another arity, or when the grammar names no null literal. Which comparison `node` is (`==`, `!=`, any
	 * equality) stays the caller's to check: the questions differ per caller, the shape does not.
	 */
	public static function nullComparedSide(node: QueryNode, nullLitKind: Null<String>, ?parenKind: String): Null<QueryNode> {
		if (nullLitKind == null || !hasComparisonShape(node)) return null;
		final left: QueryNode = BoolExprShape.unwrapParens(node.children[0], parenKind);
		final right: QueryNode = BoolExprShape.unwrapParens(node.children[1], parenKind);
		final leftIsNull: Bool = left.kind == nullLitKind;
		return if (leftIsNull == (right.kind == nullLitKind)) null else if (leftIsNull) right else left;
	}

	/** `nullComparedSide` when the operand it answers is an identifier of `identKind`, else null. */
	public static function nullComparedIdent(
		node: QueryNode, identKind: String, nullLitKind: Null<String>, ?parenKind: String
	): Null<QueryNode> {
		final operand: Null<QueryNode> = nullComparedSide(node, nullLitKind, parenKind);
		return operand != null && operand.kind == identKind ? operand : null;
	}

	/**
	 * The `x = e` binary an expression statement wraps, or null when `stmt` is not an expression statement
	 * holding exactly one two-operand assignment.
	 */
	public static function assignmentOf(stmt: QueryNode, exprStmtKind: Null<String>, assignKind: Null<String>): Null<QueryNode> {
		if (exprStmtKind == null || assignKind == null) return null;
		if (stmt.kind != exprStmtKind || stmt.children.length != EXPR_STMT_CHILD_COUNT) return null;
		final assign: QueryNode = stmt.children[0];
		return assign.kind == assignKind && hasAssignShape(assign) ? assign : null;
	}

	/**
	 * The callee of `call` read as a `receiver.method` access — one receiver child and a name — or null when
	 * `call` has no callee or its callee is another shape. The call kind and the argument count stay with the
	 * caller: the count it accepts differs per question.
	 */
	public static function methodCall(call: QueryNode, fieldAccessKind: Null<String>): Null<MethodCall> {
		if (fieldAccessKind == null || call.children.length == 0) return null;
		final callee: QueryNode = call.children[0];
		final method: Null<String> = callee.name;
		return callee.kind != fieldAccessKind || method == null || callee.children.length != 1
			? null : { callee: callee, receiver: callee.children[0], method: method };
	}

	/**
	 * `assign` (an `x = e` binary) read together with the statement after it: the written identifier, its
	 * name and the identifier `ret` returns, or null unless `ret` is a `return x;` of the very name written.
	 */
	public static function returnedAssignment(
		assign: QueryNode, ret: QueryNode, identKind: String, returnKind: String
	): Null<ReturnedAssignment> {
		final lhs: QueryNode = assign.children[0];
		final name: Null<String> = lhs.name;
		if (lhs.kind != identKind || name == null) return null;
		final retIdent: Null<QueryNode> = returnValueOf(ret, returnKind);
		return retIdent != null && (retIdent.kind == identKind && retIdent.name == name)
			? { lhs: lhs, name: name, retIdent: retIdent } : null;
	}

	/**
	 * The dotted path a call's `callee` is WRITTEN as, root first: `a.b.f` -> `[a, b, f]`, bare `f` -> `[f]`.
	 * A receiver that is not a path (a call, an index, a literal) ends the path there, so `x().f` -> `[f]`
	 * and the answer holds the trailing named segments only; a callee that is no path at all -> `[]`.
	 */
	public static function calleePath(callee: QueryNode, fieldAccessKind: String, identKind: String): Array<String> {
		if (callee.kind == fieldAccessKind) {
			final base: Array<String> = callee.children.length > 0 ? calleePath(callee.children[0], fieldAccessKind, identKind) : [];
			final nm: Null<String> = callee.name;
			if (nm != null) base.push(nm);
			return base;
		}
		if (callee.kind != identKind) return [];
		final nm: Null<String> = callee.name;
		return nm != null ? [nm] : [];
	}

	/** The value a `return v;` statement carries — its one child — or null when `stmt` is not a `returnKind` node or returns nothing. */
	public static function returnValueOf(stmt: QueryNode, returnKind: Null<String>): Null<QueryNode> {
		return returnKind != null && stmt.kind == returnKind && stmt.children.length == RETURN_VALUE_CHILD_COUNT ? stmt.children[0] : null;
	}

	/** The initializer of a single-variable local declaration — its one child — or null when `decl` has none. */
	public static function initOf(decl: QueryNode): Null<QueryNode> {
		return decl.children.length == INIT_CHILD_COUNT ? decl.children[0] : null;
	}

	/**
	 * Whether `node` carries no code: a node of one of `fillerKinds` (an empty statement, an empty member), or a CHILDLESS node
	 * of `containerKinds` (a block, an object literal) with nothing but blanks between its delimiters. A comment between the
	 * delimiters is source a fix must not silently discard, so it makes the container non-empty.
	 */
	public static function isEmptyFiller(node: QueryNode, source: String, fillerKinds: Array<String>, containerKinds: Array<String>): Bool {
		if (fillerKinds.contains(node.kind)) return true;
		final span: Null<Span> = node.span;
		return span != null && containerKinds.contains(node.kind) && node.children.length == 0 && SourceText.isBlankSpan(span, source);
	}

	/**
	 * The name `node` spells when it is a bare identifier, the self reference among them, or a member of the self reference (`h`,
	 * `this`, `this.h`), or null: the one answer to "which own name does this node read", whether a local, a parameter or a
	 * member holds it.
	 */
	public static function ownName(node: QueryNode, shape: RefShape): Null<String> {
		if (node.kind == shape.identKind) return node.name;
		if (node.kind != shape.fieldAccessKind || !hasFieldAccessShape(node)) return null;
		final receiver: QueryNode = node.children[0];
		return receiver.kind == shape.identKind && receiver.name == shape.selfReferenceText ? node.name : null;
	}

}
