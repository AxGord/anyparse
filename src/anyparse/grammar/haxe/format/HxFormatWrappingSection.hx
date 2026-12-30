package anyparse.grammar.haxe.format;

/**
 * `wrapping` section of `hxformat.json`. `maxLineLength` → `lineWidth`. Every `WrapRules` cascade key feeds
 * the `HxModuleWriteOptions` knob of the same family — `arrayWrap` → `arrayLiteralWrap`, `mapWrap` →
 * `mapLiteralWrap`, `anonType`, `methodChain`, `opBoolChain`, `opAddSubChain`, `opNullCoalChain`, `callParameter`,
 * `objectLiteral`, `conditionWrapping` → `conditionWrap`, `ternaryExpression` → `ternaryWrap`,
 * `functionSignature`, `anonFunctionSignature`, `metadataCallParameter`, `typeParameter`, `multiVar`,
 * `casePattern`, `expressionWrapping`, `implementsExtends` — through
 * `HaxeFormatConfigLoader.wrapRulesFromConfig`, which ingests `rules` verbatim and drops a rule with an
 * unmodelled predicate so the cascade falls through; the defaults mirror the fork's rule sets and are stated
 * on `HaxeFormat.default*Wrap`, the site of each knob on `HxModuleWriteOptions`.
 *
 * Mappings that deserve a note. The DEFAULT `multiVar` cascade spells the fork's rule 1 `anyItemLength <= n`
 * as `AllItemLengthsLessThan` (max ≤ n) — the two coincide on every corpus target; a config that writes
 * `anyItemLength <= n` maps to `AnyItemLengthLessThan` as written. The `objectLiteral` cascade is consulted
 * only for a literal the SOURCE kept on ONE line, except under `ignore`, which drops the source newlines
 * first: a source-multiline literal is force-one-per-lined before the cascade runs (the Star carries no
 * `@:fmt(reflowSourceMultiline)`), mirroring the fork's `objectLiteralWrapping`, which returns early on
 * `!isOriginalSameLine`. A break-mode default therefore does not reach its own output in one pass — pass 1's
 * leading break makes the literal multiline, so pass 2 lands on OnePerLine; `apq fmt` absorbs that by writing
 * the FIXED POINT and reporting the extra rewrite (`FormatFixedPoint`). `anonType`, `callParameter`,
 * `arrayWrap`, `anonFunctionSignature` and `typeParameter` share the shape. `conditionWrapping` drives the
 * condition parens of `if` / value-`if` / `for` / `while` through `@:fmt(condWrap('conditionWrap'))` (`switch
 * (expr)` is not wired). `expressionWrapping` is consumed only as a fill-mode presence test
 * (`WrapList.effectiveExpressionWrapMode`); the full paren cascade waits on a Doc-level order that decides
 * paren wrap BEFORE the enclosing chain commits its break — `docs/decisions.md`.
 *
 * The keys that are not cascades: `arrayMatrixWrap` (string → `ArrayMatrixWrap.resolve`, default
 * `matrixWrapWithAlign`, whether a source-detected matrix grid is preserved and its columns right-aligned);
 * `trailingComma` (anyparse-only, `"keep"` / `"remove"` → `TrailingCommaPolicy`; absent = `Remove` — see
 * `HxFormatWrappingTrailingCommaPolicy`); `ternaryMultilineBranch` (the fork's key and spellings, `"inline"` / `"break"` →
 * `ternaryMultilineBranchInline`, hxq default `break`); `ternarySimpleBranches` / `ternarySimpleHead` (anyparse-only,
 * `"oneLine"` → `ternarySimple*OneLine`, default `break`); and the `Bool` layout policies defaulting to `false` (absent =
 * byte-inert), documented on their `WriteOptions` fields — `ternaryCuddledBraces`, `comprehensionCuddledOpen` (a sole
 * expression-bodied `for` comprehension keeps its head on the `[` line when it fits), `comprehensionFit` (anyparse-only;
 * a comprehension takes the fit cascade and a sole block body hugs its brackets; absent follows the bracket padding),
 * `methodChainCuddledLinks` (a link after a multi-line predecessor that ends in a dedented `})` starts on that
 * closing line) and `soleItemCuddledBrackets` (a `[…]` holding exactly ONE element that owns a wrap point of
 * its own keeps both brackets cuddled to it) and `soleObjectCuddledBrackets` (the same cuddle, only for a sole
 * object-literal element: `[{` … `}]`); `objectLiteralMaxWeight`, `ternary*MaxWeight`, `opNullCoalChain*MaxWeight` (Int).
 */
@:peg typedef HxFormatWrappingSection = {

	@:optional
	var maxLineLength: Int;

	@:optional
	var arrayMatrixWrap: String;

	@:optional
	var trailingComma: HxFormatWrappingTrailingCommaPolicy;

	@:optional
	var comprehensionCuddledOpen: Bool;

	@:optional
	var comprehensionFit: Bool;

	@:optional
	var methodChainCuddledLinks: Bool;

	@:optional
	var soleItemCuddledBrackets: Bool;

	@:optional
	var soleObjectCuddledBrackets: Bool;

	@:optional
	var ternaryCuddledBraces: Bool;

	@:optional
	var ternaryMultilineBranch: HxFormatTernaryMultilineBranchPolicy;

	@:optional
	var ternarySimpleBranches: HxFormatTernarySimplePolicy;

	@:optional
	var ternarySimpleBranchesMaxWeight: Int;

	@:optional
	var ternaryLightThenMaxWeight: Int;

	@:optional
	var opNullCoalChainMaxWeight: Int;

	@:optional
	var opNullCoalChainLightTailMaxWeight: Int;

	@:optional
	var objectLiteralMaxWeight: Int;

	@:optional
	var ternarySimpleHead: HxFormatTernarySimplePolicy;

	@:optional
	var arrayWrap: HxFormatWrapRules;

	@:optional
	var arrayMatrixCollapse: HxFormatWrapRules;

	@:optional
	var mapWrap: HxFormatWrapRules;

	@:optional
	var multiVar: HxFormatWrapRules;

	@:optional
	var casePattern: HxFormatWrapRules;

	@:optional
	var anonType: HxFormatWrapRules;

	@:optional
	var typedefBody: HxFormatWrapRules;

	@:optional
	var methodChain: HxFormatWrapRules;

	@:optional
	var opBoolChain: HxFormatWrapRules;

	@:optional
	var opAddSubChain: HxFormatWrapRules;

	@:optional
	var opNullCoalChain: HxFormatWrapRules;

	@:optional
	var callParameter: HxFormatWrapRules;

	@:optional
	var objectLiteral: HxFormatWrapRules;

	@:optional
	var conditionWrapping: HxFormatWrapRules;

	@:optional
	var ternaryExpression: HxFormatWrapRules;

	@:optional
	var functionSignature: HxFormatWrapRules;

	@:optional
	var anonFunctionSignature: HxFormatWrapRules;

	@:optional
	var metadataCallParameter: HxFormatWrapRules;

	@:optional
	var typeParameter: HxFormatWrapRules;

	@:optional
	var expressionWrapping: HxFormatWrapRules;

	@:optional
	var implementsExtends: HxFormatWrapRules;

};
