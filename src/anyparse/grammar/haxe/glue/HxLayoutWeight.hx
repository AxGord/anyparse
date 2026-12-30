package anyparse.grammar.haxe.glue;

/**
 * The scale of "how heavy is a part of a line": the layout weight of an expression, a metadata and of what a declaration
 * carries after its signature, which a writer sums over the parts one line would join and holds against a threshold.
 *
 * The weights are declared as `@:weight` / `@:weightTail` tags on the grammar's constructors and computed by the macro
 * (`WeightLowering`), one walk per AST family, reached through the `AstPreds` table (`exprLayoutWeight`,
 * `metadataWeight`, `memberTailWeight`, `topLevelTailWeight`). This class names the values those tags and readers share.
 *
 * An expression has a second, additive weight (`exprAdditiveWeight`, which `wrapping.ternarySimpleBranchesMaxWeight` and
 * `wrapping.opNullCoalChain*MaxWeight` read): there a binary operator weighs 1 plus its operands, a non-empty array or
 * object literal 1 plus its values,
 * and an index access its operand plus an index heavier than an atom (`@:weightSum`); every other part weighs as above.
 * The field of an anonymous type weighs its type on the same additive scale (`anonMemberLayoutWeight`).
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

	/**
	 * What a nested ternary or a non-empty block weighs as the weighed node itself (`@:weightAtRoot`): more than any branch
	 * sum `wrapping.ternarySimpleBranchesMaxWeight` is meant to admit, so no such sum joins `? a : b`.
	 * `wrapping.ternaryLightThenMaxWeight` does not weigh the else branch: it reads a nested ternary by its kind.
	 */
	public static inline final UNJOINABLE: Int = 9;

}
