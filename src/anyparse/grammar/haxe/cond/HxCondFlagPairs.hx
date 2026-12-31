package anyparse.grammar.haxe.cond;

import anyparse.query.CondFlagPair;
import anyparse.query.QueryNode;
import anyparse.query.SourceText;
import anyparse.runtime.Span;
import haxe.Exception;

using anyparse.util.Strings;

/**
 * The Haxe plugin's `RefShape.conditionFlagPairs`: the one answer to "which parentheses of a preprocessor condition hold one
 * flag and can go". A flag's pair goes as the whole condition and as an operand of any operator; a negated flag's pair goes
 * only as an operand of `&&` / `||`, since `!a == b` and `!!a` read worse than the pair. A pair right inside another pair and
 * a dotted define's pair are left.
 */
@:nullSafety(Strict) final class HxCondFlagPairs {

	/** `HxCondValue.Group`. */
	private static final GROUP: String = 'Group';

	/** `HxCondValue.Not`. */
	private static final NOT: String = 'Not';

	/** `HxCondValue.And` and `HxCondValue.Or`, which bind looser than a negation. */
	private static final JOINS: Array<String> = ['And', 'Or'];

	/** The pairs of `condition`, in source order; none when it does not parse whole. */
	public static function read(condition: String): Array<CondFlagPair> {
		final roots: Array<QueryNode> = try HxCondValueWalker.walk(condition, false) catch (_: Exception) [];
		return [ for (root in roots) for (pair in pairsAt(root, false, condition)) pair ];
	}

	/** The pairs of `node`, itself included, where it is the whole condition or an operand; `joined`: an operand of `&&` / `||`. */
	private static function pairsAt(node: QueryNode, joined: Bool, condition: String): Array<CondFlagPair> {
		final own: Null<CondFlagPair> = flagPair(node, joined, condition);
		return own == null ? pairsWithin(node, condition) : [own];
	}

	/** The pairs of the operands under `node`, never `node` itself. */
	private static function pairsWithin(node: QueryNode, condition: String): Array<CondFlagPair> {
		return node.kind == GROUP
			? pairsWithin(node.children[0], condition)
			: [ for (operand in node.children) for (pair in pairsAt(operand, JOINS.contains(node.kind), condition)) pair ];
	}

	/**
	 * `node` as a pair around one flag, or around one negated flag when `joined`; null when it is no such pair. Of every operand
	 * the grammar declares only an undotted flag is spelled as an identifier.
	 */
	private static function flagPair(node: QueryNode, joined: Bool, condition: String): Null<CondFlagPair> {
		if (node.kind != GROUP) return null;
		final held: QueryNode = node.children[0];
		final flag: QueryNode = joined && held.kind == NOT ? held.children[0] : held;
		final pair: Null<Span> = node.span;
		final operand: Null<Span> = held.span;
		final name: String = SourceText.nodeText(flag, condition) ?? '';
		return pair == null || operand == null || !name.isIdentifier() ? null : { pair: pair, operand: operand };
	}

}
