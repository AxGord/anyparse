package anyparse.grammar.haxe;

using anyparse.util.Arrays;

/**
 * The one answer to "does this expression END in a bare `$ident` splice": the question `switchSubjectParens:
 * remove` asks of a subject before it drops the parens, because `switch a + $x {` reads as the reification
 * `$x{...}` inside a `macro` quote and so builds no more.
 *
 * Reached from the writer lowering (`WriterRefLeadLowering.switchParensStripCond`) as a runtime call: the
 * lowering is grammar-agnostic and holds the subject untyped, as a bare node or a trivia-synth `{node: …}` wrapper.
 *
 * The walk follows the rightmost operand: the last node argument of a constructor (binary right side, prefix
 * operand, ternary else branch, expression body) and, for a constructor holding a record, the record's tail field
 * (the else or then branch of an `if`, the body of a loop, a lambda or a function, the expression a metadata
 * prefixes). It stops at a constructor whose last token is its own: a parenthesis, an index bracket, a call, a
 * field name, a `$e{x}` or `${e}` splice, a postfix `++` / `--`.
 */
@:nullSafety(Strict)
final class SubjectSpliceTail {

	/** Cost bound of the walk: the AST has no cycles, a node deeper than this answers "no splice". */
	private static inline final MAX_DEPTH: Int = 64;

	private static final SPLICE: String = 'DollarIdentExpr';

	/** Constructors whose last token is their own (a bracket, a field name, `++`), so no operand before it ends them. */
	private static final CLOSED_CTORS: Array<String> = [
		'ParenExpr',
		'IndexAccess',
		'Call',
		'FieldAccess',
		'SafeFieldAccess',
		'ForceFieldAccess',
		'DollarBlockExpr',
		'DollarReifExpr',
		'PostIncr',
		'PostDecr'
	];

	/** Constructors holding a record, with the record fields that carry its tail, the first one present winning. */
	private static final RECORD_TAILS: Map<String, Array<String>> = [
		'IfExpr' => ['elseBranch', 'thenBranch'],
		'ForExpr' => ['body'],
		'WhileExpr' => ['body'],
		'ParenLambdaExpr' => ['body'],
		'ThinParenLambdaExpr' => ['body'],
		'FnExpr' => ['body'],
		'MetaExpr' => ['expr']
	];

	/** True iff the last token of `expr` is a bare `$ident` splice. */
	public static function endsInSplice(expr: Null<Any>): Bool {
		var node: Null<Any> = unwrap(expr);
		for (_ in 0...MAX_DEPTH) {
			if (node == null || !Reflect.isEnumValue(node)) return false;
			final ctor: String = Type.enumConstructor(node);
			if (ctor == SPLICE) return true;
			if (CLOSED_CTORS.contains(ctor)) return false;
			node = lastOperand(ctor, Type.enumParameters(node));
		}
		return false;
	}

	/**
	 * The operand `ctor` prints last: the record's tail for a record constructor, else the last argument that is a
	 * node itself. The trivia family appends captured flags and comments to a constructor's arguments, so the
	 * last argument is not always the operand.
	 */
	private static function lastOperand(ctor: String, params: Array<Any>): Null<Any> {
		if (RECORD_TAILS.exists(ctor)) return recordTail(ctor, params[0]);
		for (i in 0...params.length) {
			final param: Null<Any> = unwrap(params[params.length - 1 - i]);
			if (Reflect.isEnumValue(param)) return param;
		}
		return null;
	}

	private static function recordTail(ctor: String, record: Null<Any>): Null<Any> {
		final fields: Null<Array<String>> = RECORD_TAILS[ctor];
		return fields == null || record == null ? null : fields.findMap(name -> unwrap(Reflect.field(record, name)));
	}

	/** A trivia-synth `{node: …}` wrapper's node, or `v` itself. */
	private static function unwrap(v: Null<Any>): Null<Any> {
		return v != null && !Reflect.isEnumValue(v) && !Std.isOfType(v, String) && Reflect.isObject(v) && Reflect.hasField(v, 'node')
			? Reflect.field(v, 'node')
			: v;
	}

}
