package anyparse.grammar.haxe.decl;

/**
 * Payload of a `macro class` reification expression
 * (`HxExpr.MacroClassExpr`).
 *
 * The `macro` keyword is consumed at the enclosing `HxExpr.MacroClassExpr`
 * ctor via `@:kw('macro')` — this typedef describes the remainder:
 * the `class` keyword + optional name (delegated to `HxMacroClassHead`,
 * which owns the always-consume-`class` / optional-name disambiguation)
 * followed by a brace-delimited member list.
 *
 * `MacroClassExpr` must be declared on `HxExpr` BEFORE `MacroExpr`
 * (`@:kw('macro') MacroExpr(operand:HxExpr)`): with `macro class`
 * tried first, `MacroExpr` never gets to attempt parsing `class { … }`
 * as an expression operand (which would fail). It is declared AFTER
 * `MacroTypeExpr` (`macro :`) since that form is disjoint.
 *
 * `heritage` is the `extends` / `implements` clause list, the twin of
 * `HxClassDecl.heritage` (`macro class $name extends Base<$ct> { … }`); the
 * `@:tryparse` loop ends at the `{` of `members`, so a clause-less head adds
 * no output.
 *
 * `members` is a separator-less close-peek `Star`, byte-identical in
 * parse behaviour to `HxClassDecl.members` (`@:lead('{') @:trail('}')
 * @:trivia` with no `@:sep`) — each `HxMemberDecl` self-terminates
 * via its own `;` / `{}` tail and the loop ends on the closing `}`.
 * `members` carries `@:fmt(interMemberBlankLines(...))` — the same inter-member blank
 * cascade `HxClassDecl.members` uses, on its own `macroClassEmptyLines` knobs — so a `macro
 * class` body gets blank lines between its members (afterVars /
 * betweenFunctions) like a regular class body (emptylines/issue_377),
 * and `beginEndType` its own `macroClassEmptyLines` edge counts.
 * The remaining `@:fmt(…)` knobs `HxClassDecl.members` carries (leftCurly / beforeDocComment
 * / …) stay omitted: they only shape writer output, never parsing, and no corpus
 * fixture needs them on a macro-class body yet.
 *
 * `@:trivia` on `members` makes `HxMacroClass` transitively
 * trivia-bearing; the paired `HxMacroClassT` is synthesised
 * automatically by `TriviaTypeSynth` (no manual registration), the
 * same as `HxFnExpr` / `HxClassDecl`.
 */
@:peg
typedef HxMacroClass = {

	var head: HxMacroClassHead;

	@:trivia
	@:tryparse
	@:fmt(padLeading, lineLengthAwareSeps, listLayout('anyparse.format.wrap.ClauseWrap.layout', 'implementsExtendsWrap'))
	var heritage: Array<HxHeritageClause>;

	@:fmt(beginEndType('macroClassBeginType', 'macroClassEndType'), existingBetweenFields('macroClassExistingBetweenFields'),
		interMemberBlankLines(
			'member', 'VarMember|FinalMember', 'FnMember', 'macroClassBetweenVars', 'macroClassBetweenFunctions', 'macroClassAfterVars'
		), staticVarSubdivision('modifiers', 'Static', 'macroClassAfterStaticVars', 'macroClassBetweenStaticFunctions'),
		betweenSingleLineFunctions('macroClassBetweenSingleLineFunctions'),
		gapRule('anyparse.format.MemberGap.aroundMultiline', 'aroundMultilineFields'), relocateTrailingComments,
		glueToPrevious('member', 'EmptySemiMember'), regionGapKnobs('_regionGaps'))
	@:lead('{')
	@:trail('}')
	@:trivia
	var members: Array<HxMemberDecl>;

}
