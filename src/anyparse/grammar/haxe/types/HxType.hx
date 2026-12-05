package anyparse.grammar.haxe.types;

import anyparse.grammar.haxe.cond.HxConditionalType;
import anyparse.grammar.haxe.decl.HxAnonMember;
import anyparse.grammar.haxe.expr.HxExpr;
import anyparse.grammar.haxe.lit.HxDoubleStringLit;
import anyparse.grammar.haxe.lit.HxWordLit;

/**
 * Type-position carrier in the Haxe grammar — the outer Alt enum that fronts every
 * type-position field. `HxTypeRef.params` carries `Array<HxType>`, not `Array<HxTypeRef>`,
 * so type parameters can themselves be arrows or anon structs.
 *
 * `Named(ref:HxTypeRef)` — the named-and-optionally-parameterised type reference (`Int`,
 * `Map<String, Int>`, `haxe.io.Bytes`). `DollarType(name:HxIdentLit)` — a macro-reification
 * escape (`$ident`) in type position, the twin of `HxExpr.DollarIdentExpr`, dispatched by the
 * `$` lead (the `HxTypeRef` name terminal excludes `$`, so `Named` never competes).
 * `ConditionalType(c:HxConditionalType)` — a preprocessor-guarded region `#if cond T1;
 * [#else T2;] #end`, the `@:kw('#if')` + `@:trail('#end')` host twin of
 * `HxExpr.ConditionalExpr`, dispatched by the unique, word-boundary-checked `#if` lead.
 *
 * `Arrow(left:HxType, right:HxType)` — the old (curried) function-arrow type `Int->String->
 * Void`, an `@:infix('->')` branch with `Right` associativity at precedence `0` — the Pratt
 * pattern that powers `HxExpr`; the macro auto-detects the Pratt branch in `Lowering` and
 * emits a precedence-climbing loop around the atom dispatcher, so `Int->Bool->Void` parses
 * as `Arrow(Int, Arrow(Bool, Void))`. Carries `@:fmt(functionTypeHaxe3)` so the writer gates
 * the `->` spacing on `opt.functionTypeHaxe3` (default `None`: `Int->Void`).
 *
 * `Anon(fields:Array<HxAnonMember>)` — anonymous structure type `{x:Int, y:String}` or `{
 * var x:Int; }`, reusing the Case 4 sep-peek Star pattern. `HxAnonMember` wraps `HxAnonField`
 * with a leading metadata Star so `{ @:optional x:Int }` parses. `@:sepAlt(';')` makes the
 * separator tolerant in the non-trivia build: a close-driven loop consumes an OPTIONAL `,`
 * OR `;` between fields, so `;`-terminated class-notation fields, `;`-separated short
 * fields, classic `,`, mixed, and an optional trailing separator all parse. Dispatched by the
 * `{` lead — type position is always after `:`, so no Alt-level ambiguity with
 * `HxStatement.BlockStmt` or `HxExpr.ObjectLit` exists.
 *
 * `ArrowFn(fn:HxArrowFnType)` — the new-form arrow function type `(args) -> ret`, placed
 * BEFORE `Parens` so the parser tries the arrow-fn shape first; when the trailing `->` is
 * absent the branch rolls back and `Parens` takes over. The single-arg `(T) -> R` shape ALSO
 * routes through `ArrowFn` — there is no parser-level disambiguation between "old-form arrow
 * with parens around one positional arg" and "new-form arrow with one positional arg"; the
 * new form is canonical and the writer emits ` -> ` per `functionTypeHaxe4Policy`, so
 * `(Int->Bool) -> Void` parses as `ArrowFn([Positional(Arrow(Int,Bool))], Void)`.
 *
 * `Parens(inner:HxType)` — parenthesised type atom `(T)`, a Case 3 single-Ref `@:wrap('(',
 * ')')` like `HxExpr.ParenExpr`; reached only when `ArrowFn` rolls back.
 *
 * `@:memo`: that rollback re-parses the parenthesised type, so without the per-position memo on
 * the atom a nest of `(` costs `2^depth` (see `HxExpr`).
 */
@:peg @:memo
@:fmt(preWrite(anyparse.grammar.haxe.query.HaxeTypeRewrites.arrowFnOldStyleRewrite))
enum HxType {

	/**
	 * The weight that sums the type family (an anonymous-type field's) adds to 1 each type parameter of a named type, and
	 * each part or field of a function, intersection or anonymous type, so a parameter adds weight and nesting adds more;
	 * every other weight passes a type's parts through, so a type inside an expression weighs nothing of its own.
	 */
	@:weightSum(1)
	Named(ref: HxTypeRef);

	@:lead("$")
	DollarType(name: HxWordLit);

	/**
	 * Optional-argument marker in a curried (Haxe-3) function type:
	 * the `?` before a type in `Int->?Int->Void`. Single-Ref
	 * `@:lead('?')` atom branch — identical generic parse / writer /
	 * synth path to `DollarType` (`@:lead("$")`); zero core/writer/synth
	 * ripple, no `HaxeQueryPlugin` change (the plugin's nominal-name
	 * walker recurses `inner` through its generic `case _:` operand
	 * descent, exactly as it does for `Arrow` / `Parens`).
	 *
	 * AST-shape note (deferred precision, not a round-trip defect):
	 * because `inner:HxType` re-enters the full rule, `Int->?Int->Void`
	 * groups as `Arrow(Int, OptionalArg(Arrow(Int, Void)))` rather than
	 * the semantically tidier "optional first arg of the tail". The
	 * writer re-emits structurally (`?` + rendered `inner`) so every
	 * `?`-form round-trips byte-identically regardless of grouping —
	 * the skip-parse / byte-round-trip corpus metric is fully met. A
	 * precise optional-arg model (attaching `?` to a single `Arrow`
	 * operand) is a non-compounding follow-up if a later analysis pass
	 * needs the exact arity.
	 *
	 * This branch also carries the POSITIONAL optional arg of a new-form
	 * parenthesised arrow: `(?Int) -> Void` parses as
	 * `ArrowFn([Positional(OptionalArg(Named(Int)))], Void)`, because
	 * `HxArrowParam.OptionalNamedParam` needs a `:` after the name and rolls back on a bare type. Same when the optional's type is itself a
	 * function type — `(?Int -> Void) -> Void` is
	 * `Positional(OptionalArg(Arrow(Int, Void)))`, which is what keeps
	 * `HaxeTypeRewrites.arrowFnOldStyleRewrite`'s
	 * `[Positional(Arrow(_, _))]` old-style pattern from firing on it. The NAMED optional
	 * `(?x:Int) -> Void` is the one that lives on `HxArrowParam.OptionalNamedParam`.
	 */
	@:lead('?')
	OptionalArg(inner: HxType);

	/**
	 * Constant string literal in a type-parameter slot —
	 * `hl.Abstract<"hl_tls">`, `flixel.util.FlxSignal<"foo">`. Single-Ref
	 * leaf wrapping the existing `HxDoubleStringLit` terminal; dispatch
	 * is by the terminal's `@:re '"..."'` regex (same path
	 * `HxExpr.DoubleStringExpr` uses, no `@:lead` needed — `"` is not a
	 * legal start for any other `HxType` atom). Writer emits the raw
	 * source slice verbatim via `HxDoubleStringLit`'s `@:rawString`
	 * carrier, so the construct round-trips byte-identically with zero
	 * writer fork. Only the string-literal const form is added — `Int`,
	 * `Float`, identifier consts as type-param values appear in no
	 * current skip-parse fixture and stay deferred to a follow-up slice
	 * if they ever land in the corpus.
	 */
	ConstStringType(v: HxDoubleStringLit);

	/**
	 * Macro-expression bracket list in a type-parameter slot —
	 * `haxe.macro.MacroType<[…]>`. The `[…]` body is a comma-separated
	 * list of expressions (typically build-macro calls like
	 * `cdb.Module.build("data.cdb")`) that `haxe.macro.MacroType<T>`
	 * wires through at compile time to inject a macro-built type.
	 *
	 * Verbatim byte-twin of `HxExpr.ArrayExpr`'s `@:lead('[')
	 * @:trail(']') @:sep(',')` Star-of-HxExpr pattern, applied to a
	 * type-position host. Cross-enum recursion (`HxType` → `HxExpr`)
	 * is the same direction `HxExpr.MacroTypeExpr(t:HxType)` already
	 * relies on. Generic Star writer emits `[elem1, elem2, …]`
	 * byte-identically; no fmt directives wired — the corpus driver
	 * (`whitespace/issue_622_bracket`) uses a single-element body,
	 * multi-element trailing-comma and wrap policies are deferred to
	 * a follow-up if a multi-element fixture ever lands in the corpus.
	 *
	 * Dispatched by the `[` lead — no other `HxType` atom begins with
	 * `[`, so Alt-level ambiguity is impossible. The Star is unbounded
	 * by the `@:sep+@:trail` mechanism, so empty `<[]>` parses as well
	 * (no corpus fixture exercises the empty form; structural
	 * completeness leftover).
	 */
	@:trivia
	@:lead('[')
	@:trail(']')
	@:sep(',')
	BracketExprListType(elems: Array<HxExpr>);

	@:kw('#if')
	@:trail('#end')
	@:fmt(spaceBeforeTrail, propagateNestedType)
	ConditionalType(c: HxConditionalType);

	@:infix('->', 0, 'Right')
	@:fmt(functionTypeHaxe3, clearTypedefContext)
	@:weightSum(1)
	Arrow(left: HxType, right: HxType);

	/**
	 * Intersection `A & B`, at every type position: the level and right associativity of `->`, as the compiler
	 * reads `A -> B & C` as `A -> (B & C)`. The not-followed-by guard leaves the first `&` of an expression `&&`
	 * alone, so the type operand of `x is T && y` ends at `T`. The `operandChain` flag writes the whole right spine
	 * as one chain: one space before each `&`, the named knob after it, and, only in the chain a typedef holds as its
	 * whole right-hand side (the named option), an operand after a multi-line brace-closed one on its own line
	 * (`} &` then the operand one indent deeper). The chain capture keeps the comments around each `&`.
	 */
	@:infix('&', 0, 'Right')
	@:notFollowedBy('&')
	@:fmt(operandChain('typedefIntersection', '_operandChainBreak'), captureChainNewline)
	@:weightSum(1)
	Intersection(left: HxType, right: HxType);

	/**
	 * `@:fmt(typedefBodyBlanks)` opts this
	 * sep-Star into typedef-scoped blank-line injection. Active only when
	 * the descendant anon body sees `opt._inTypedefBody == true` (set by
	 * `HxTypedefDecl.type`'s `propagateTypedefContext`), so the
	 * `emptyLines.typedefEmptyLines.beginType` / `betweenFields` knobs
	 * insert blank lines after the opening `{` and between adjacent fields
	 * in the `@:sep`-Star force-multi branch — without touching inline
	 * anon-type uses (`var x:{a:Int}`), which never carry the flag.
	 *
	 * A typedef RHS body (an intersection operand included) follows the
	 * `anonType` cascade like an inline anon type hint, a structure extension
	 * counting as one element like a field: its source line breaks are not a
	 * layout signal, so a simple body that fits goes on one line and a complex
	 * or too wide one wraps by rule. `@:fmt(forceMultiInTypedef)` only clears
	 * the typedef context per field, drops the cascade indent and forces one
	 * field per line under a `Next` left curly.
	 */
	@:trivia
	@:lead('{')
	@:trail('}')
	@:sep(',')
	@:sepAlt(';', selfEnded('anonMemberNoSep'))
	@:fmt(anonTypeBracesOpen, anonTypeBracesClose, wrapRules('anonTypeWrap'), typedefWrapRules('typedefBodyWrap'),
		leftCurly('anonTypeLeftCurly'), rightCurly('anonTypeRightCurly'), beforeDocCommentEmptyLines,
		metadataCountsAsDoc('meta', '', '_inTypedefBody', 'typedefMetadataCountsAsDocComment'),
		beforeCommentedFields('', '_inTypedefBody', 'typedefBeforeCommentedFields'),
		afterFieldsWithDocComments('', '_inTypedefBody', 'typedefAfterFieldsWithDocComments'), forceMultiInTypedef, keepCurlyBlanks,
		typedefBodyBlanks, groupRestProbe, trailingComma('trailingCommaAnonTypes'), typeParamItems, longFormItems, moduleOnlyTypedefs,
		itemWeights)
	@:weightSum(1)
	Anon(fields: Array<HxAnonMember>);

	@:fmt(clearTypedefContext)
	@:weightSum(1)
	ArrowFn(fn: HxArrowFnType);

	@:wrap('(', ')')
	@:fmt(propagateNestedType)
	Parens(inner: HxType);

}
