package anyparse.grammar.haxe.cond;

import anyparse.grammar.haxe.stmt.HxStatement;

/**
 * Case-scope token-splice conditional: `#if <cond> <case labels> #end <shared body>`, a `#if` region that wraps ENTIRE
 * `case` labels (pattern list AND the terminating `:`) whose body lives OUTSIDE the region, shared by every variant:
 *
 *     return switch ext(asset) {
 *         #if hxbitmini
 *         case ATLAS, BINATLAS:
 *         #else
 *         case ATLAS:
 *         #end
 *             if (name == null) throw ERROR_NAME_NOT_SET;
 *             p.b.get(name);
 *     };
 *
 * The `case #if A "x" #else "y" #end:` form is another shape: its region sits INSIDE the pattern list and stays structured.
 *
 * `raw` keeps the condition and every label through the closing `#end` byte-verbatim (see `HxCondSpliceRaw`). `body` is
 * laid out as `HxCaseBranch.body` is, one level below the markers, with one difference: `padLeading` keeps a first
 * statement the source wrote on the `#end` line there, so no body policy reads it.
 *
 * `@:nonEmpty` is the DISPATCH DISCRIMINATOR. `HxSwitchCase.Conditional` parses this region too, as clauses with empty
 * bodies, and strands the shared body afterwards, where nothing can re-dispatch the region; so this ctor is tried
 * first and has to refuse a region of whole clauses (`#if false case B: b(); #end case D: d();`). What follows such a
 * region is `case`, `default`, another region of clauses or `}`, none of which parses as a statement.
 */
@:peg typedef HxCondSpliceCase = {

	var raw: HxCondSpliceRaw;

	@:nonEmpty
	@:trivia
	@:tryparse
	@:fmt(padLeading, nestBody, propagateExprPosition, clearExprPositionNonTail, glueToPrevious('EmptyStmt'),
		siblingLead('anyparse.format.SiblingShare.placedSlot', 'caseSiblings'))
	var body: Array<HxStatement>;

}
