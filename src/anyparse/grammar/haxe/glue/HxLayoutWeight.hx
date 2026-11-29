package anyparse.grammar.haxe.glue;

/**
 * The one answer to "how heavy is a part of a line": the layout weight of a metadata and of what a declaration carries
 * after its signature, which a writer sums over the parts one line would join and holds against a threshold.
 *
 * Reached from the writer lowering through the `AstPreds` table (`metadataWeight`, `memberTailWeight`), never by name,
 * as `HxComplexItems` is. Untyped for the same reason: both the bare node and the trivia-synth `{node: …}` wrapper
 * arrive here. An atom is what `HxTernaryBranchBlocks.isPlainOperand` accepts; a call is what `HxComplexItems.holdsCall`
 * finds.
 */
final class HxLayoutWeight {

	/** A part with no argument, or one that is a literal, a name or a dotted path. */
	public static inline final ATOM: Int = 1;

	/** A part whose argument is an expression over atoms with no call (`keys - 1`). */
	public static inline final EXPRESSION: Int = 2;

	/** A part whose argument holds a call or `new`, and a metadata the writer copies raw or reads as a region. */
	public static inline final CALL: Int = 3;

	/** What a function whose body is one expression after its signature adds to its line. */
	public static inline final EXPRESSION_BODY: Int = 2;

	/** The weight of a metadata: its heaviest argument's, `ATOM` with none. */
	public static function metaWeight(meta: Null<Any>): Int {
		final node: Null<Any> = HxComplexItems.nodeOf(meta);
		if (node == null) return CALL;
		return switch Type.enumConstructor(node) {
			case 'Meta': ATOM;
			case 'MetaCall':
				final args: Null<Array<Any>> = Reflect.field(Type.enumParameters(node)[0], 'args');
				var weight: Int = ATOM;
				if (args != null) for (arg in args) weight = Std.int(Math.max(weight, exprWeight(arg)));
				weight;
			case _: CALL;
		};
	}

	/** The weight of an expression: `ATOM` for a plain operand, `CALL` when it holds a call or `new`, else `EXPRESSION`. */
	public static function exprWeight(expr: Null<Any>): Int {
		return if (HxTernaryBranchBlocks.isPlainOperand(expr))
			ATOM
		else if (HxComplexItems.holdsCall(expr))
			CALL
		else
			EXPRESSION;
	}

	/** What a member declaration carries after its signature: `EXPRESSION_BODY` for a function with an expression body, else `0`. */
	public static function memberTailWeight(decl: Null<Any>): Int {
		final member: Null<Any> = decl == null ? null : HxComplexItems.nodeOf(Reflect.field(decl, 'member'));
		if (member == null) return 0;
		return switch Type.enumConstructor(member) {
			case 'FnMember': bodyWeight(Type.enumParameters(member)[0]);
			case 'FinalModifiedMember': bodyWeight(Reflect.field(Type.enumParameters(member)[0], 'fn'));
			case _: 0;
		};
	}

	/** What a module-level declaration carries after its signature: `EXPRESSION_BODY` for a function with an expression body, else `0`. */
	public static function topLevelTailWeight(decl: Null<Any>): Int {
		final node: Null<Any> = decl == null ? null : HxComplexItems.nodeOf(Reflect.field(decl, 'decl'));
		return node != null && Type.enumConstructor(node) == 'FnDecl' ? bodyWeight(Type.enumParameters(node)[0]) : 0;
	}

	/** `EXPRESSION_BODY` for a function whose body is one expression, `0` for a block body or none. */
	private static function bodyWeight(fn: Null<Any>): Int {
		final body: Null<Any> = fn == null ? null : HxComplexItems.nodeOf(Reflect.field(fn, 'body'));
		return body != null && Type.enumConstructor(body) == 'ExprBody' ? EXPRESSION_BODY : 0;
	}

}
