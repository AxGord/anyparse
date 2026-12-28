package anyparse.query;

import anyparse.query.GrammarPlugin.NamedCallee;
import anyparse.query.GrammarPlugin.RefShape;

using Lambda;

/**
 * The storage a call hands to code the engine cannot read: the one answer to "which arguments of this call can code
 * outside the language write, and may that code keep their address". Two calls hand it over, both named by the grammar:
 * a target-code splice (`ExecutionShape.targetCodeCalls`, Haxe `untyped __cpp__('{0} = 5', n)`), whose text may use every
 * argument after it as an assignment target, and a call that takes the address of its argument
 * (`ExecutionShape.addressTakingCalls`, Haxe `cpp.Pointer.addressOf(n)`), after which any later code may write it.
 *
 * Handed is storage only: a name, a member or an element, through parentheses and casts. An argument that is a value of its
 * own — a literal, a call, an operator — names nothing that could be written. `WriteSites.targets` joins this answer to the
 * writes the language spells.
 */
@:nullSafety(Strict) final class UnseenCode {

	/** Whether `node` is a call that pastes its first argument into the output as target code. */
	public static inline function isSplice(node: QueryNode, shape: RefShape): Bool {
		return callsOneOf(node, shape.execution?.targetCodeCalls, shape);
	}

	/** Whether `node` is a call that takes the address of its argument, so code running later may read and write it. */
	public static inline function keepsAddress(node: QueryNode, shape: RefShape): Bool {
		return callsOneOf(node, shape.execution?.addressTakingCalls, shape);
	}

	/** The index of the first child of `node` it hands to unseen code, every later one following it; null when it hands none. */
	public static function firstHanded(node: QueryNode, shape: RefShape): Null<Int> {
		// the callee is child 0, and the first argument of a splice is its text
		return if (node.kind != shape.callKind)
			null
		else if (isSplice(node, shape))
			2
		else if (keepsAddress(node, shape))
			1
		else
			null;
	}

	/** The storage `node` hands to unseen code: the name, member or index access under each argument that has one. */
	public static function handed(node: QueryNode, shape: RefShape): Array<QueryNode> {
		final first: Null<Int> = firstHanded(node, shape);
		return first == null ? [] : [ for (argument in node.children.slice(first)) {
			final storage: Null<QueryNode> = storageOf(argument, shape);
			if (storage != null) storage;
		} ];
	}

	/** Whether `node` is the value it holds under another spelling or type: parentheses, or a cast in either form. */
	public static function isTransparent(node: QueryNode, shape: RefShape): Bool {
		return node.kind == shape.parenKind || node.kind == shape.uncheckedCastKind || (shape.typedCastKinds ?? []).contains(node.kind);
	}

	/**
	 * Whether a call around `offset` of `tree` hands storage named `name` to unseen code: a variable, or the member an access
	 * path ends in. For a scan that finds names by their text and asks the tree about one of them.
	 */
	public static function handsNameAt(tree: QueryNode, offset: Int, name: String, shape: RefShape): Bool {
		return TreePath.ancestorsAt(tree, offset).exists(node -> handed(node, shape).exists(storage -> storage.name == name));
	}

	/** The name, member or index access `node` is, through what `isTransparent`; null for a value that is no storage. */
	private static function storageOf(node: QueryNode, shape: RefShape): Null<QueryNode> {
		// a typed cast leads with its type, so the operand is the last child
		return if (isTransparent(node, shape) && node.children.length > 0)
			storageOf(node.children[node.children.length - 1], shape)
		else if (
			node.kind == shape.identKind || node.kind == shape.indexAccessKind || ShapeVocab.memberAccessKinds(shape).contains(node.kind)
		)
			node
		else
			null;
	}

	/** Whether `node` is a call of one of `callees`. */
	private static function callsOneOf(node: QueryNode, callees: Null<Array<NamedCallee>>, shape: RefShape): Bool {
		if (callees == null || node.kind != shape.callKind || node.children.length == 0) return false;
		final callee: QueryNode = node.children[0];
		final bare: Bool = callee.kind == shape.identKind;
		if (!bare && (callee.kind != shape.fieldAccessKind || callee.children.length == 0)) return false;
		final host: Null<String> = bare ? null : callee.children[0].name;
		return (bare || host != null) && callees.exists(c -> c.member == callee.name && c.host == host);
	}

}
