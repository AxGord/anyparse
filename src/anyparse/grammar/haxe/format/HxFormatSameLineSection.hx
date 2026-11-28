package anyparse.grammar.haxe.format;

/**
 * `sameLine` section of `hxformat.json`. Each key maps onto the `HxModuleWriteOptions` knob of the same name
 * unless noted; a knob's value semantics live on the grammar field carrying the matching `@:fmt(...)`, and
 * every key's kind, compiled default and governed site is tabulated in `docs/haxe-format-config.md` §
 * `sameLine.*`. `ifElse` / `tryCatch` / `doWhile` are two-way same-line knobs for whether `else` / `catch` /
 * `while` sit on the same line as their preceding block. `ifBody` / `elseBody` / `forBody` / `whileBody` /
 * `doWhileBody` (→ `doBody`) / `returnBody` / `returnBodySingleLine` / `catchBody` / `tryBody` /
 * `functionBody` / `untypedBody` / `caseBody` / `expressionCase` are three-way body-placement knobs (`same` /
 * `next` / `fitLine`); `elseIf` and `elseSwitch` are keyword-placement knobs; `expressionTry` is
 * the same-line knob for an expression-position `try`. A `keep` value (the fork's "reproduce the source") is
 * reported by `HaxeFormatConfigDiagnostics` and leaves the knob at its default.
 *
 * `caseBody` and `expressionCase` feed the same Star body site, dispatched on `opt._inExprPosition` rather
 * than OR-ed. So setting `caseBody` alone and testing on a `return switch …` (an EXPRESSION-position switch,
 * governed by `expressionCase`) leaves that switch on `expressionCase`'s default.
 *
 * `expressionIf` fans `same` out into all three runtime knobs `expressionIfBody` /
 * `expressionElseBody` / `expressionForBody` and `next` / `fitLine` into the if/else pair only (absent, each
 * keeps its own compiled default — `Same` / `Same` / `FitLine`, NOT uniform), and also drives the per-`else` gap
 * `sameLineExpressionElse`: `same` → `Same`, `next` → `SameOnBlock` (the `else` cuddles to a
 * `}` close and keeps its forced break after every other shape), `fitLine` → `Same`. `expressionIfWithBlocks`
 * is a body-CONTENTS flattener for `BlockExpr` branches and nothing else: it never pulls `else` up to a `}`
 * (that is `expressionIf: next`) and never hugs a branch value to its head (that is
 * `expressionIfWithBrackets`, for `[` only).
 *
 * `fitLineIfWithElse`, `loopBodyIfElseNext`, `expressionIfArrowBodyReflow`, `elseIfCommentReflow` and
 * `conditionalExprFit` are `Bool` knobs documented on their `HxModuleWriteOptions` fields (`fitLineIfWithElse`
 * on `HxIfStmt`); the reflow knobs refuse as a WHOLE whenever a captured comment sits where the glued layout
 * would misplace it, and keep the fork's layout.
 */
@:peg
typedef HxFormatSameLineSection = {

	@:optional
	var ifElse: HxFormatSameLinePolicy;

	@:optional
	var tryCatch: HxFormatSameLinePolicy;

	@:optional
	var doWhile: HxFormatSameLinePolicy;

	@:optional
	var ifBody: HxFormatBodyPolicy;

	@:optional
	var elseBody: HxFormatBodyPolicy;

	@:optional
	var forBody: HxFormatBodyPolicy;

	@:optional
	var whileBody: HxFormatBodyPolicy;

	@:optional
	var doWhileBody: HxFormatBodyPolicy;

	@:optional
	var elseIf: HxFormatKeywordPlacement;

	@:optional
	var elseSwitch: HxFormatKeywordPlacement;

	@:optional
	var fitLineIfWithElse: Bool;

	@:optional
	var fitLineBodyGlue: Bool;

	@:optional
	var loopBodyIfElseNext: Bool;

	@:optional
	var conditionalExprFit: Bool;

	@:optional
	var ifElseSemicolonNextLine: Bool;

	@:optional
	var expressionTry: HxFormatSameLinePolicy;

	@:optional
	var expressionTryOverflow: HxFormatSameLinePolicy;

	@:optional
	var returnBody: HxFormatBodyPolicy;

	@:optional
	var returnBodySingleLine: HxFormatBodyPolicy;

	@:optional
	var catchBody: HxFormatBodyPolicy;

	@:optional
	var tryBody: HxFormatBodyPolicy;

	@:optional
	var caseBody: HxFormatBodyPolicy;

	@:optional
	var expressionCase: HxFormatBodyPolicy;

	@:optional
	var caseSiblings: HxFormatSiblingPolicy;

	@:optional
	var conditionalSiblings: HxFormatSiblingPolicy;

	@:optional
	var functionBody: HxFormatBodyPolicy;

	@:optional
	var anonFunctionBody: HxFormatBodyPolicy;

	@:optional
	var untypedBody: HxFormatBodyPolicy;

	@:optional
	var expressionIf: HxFormatBodyPolicy;

	@:optional
	var expressionIfWithBlocks: Bool;

	/**
	 * omega-bracket-body-glue: the `[` sibling of `expressionIfWithBlocks`.
	 * When `true`, an opening `[` — an array literal AND an array
	 * comprehension, which share one ctor — that is the value of an
	 * expression-`if` branch HUGS the branch head (`return if (c) [` … `] else
	 * [];`) exactly as a `{` block body already does, instead of dropping to
	 * its own line under the `expressionIf` policy. Default `false`; the fork
	 * has no such key, so an absent one is fork parity. A NEW key rather than a
	 * widening of `expressionIfWithBlocks`, whose job is to collapse a block
	 * body's CONTENTS: a config wanting the bracket hug would otherwise have to
	 * flatten every value-`if` block body it owns as well.
	 *
	 * The knob owns the CLOSE side too: a branch value it hugs also drops the
	 * optional `;` the source wrote before `else` and pulls the `else` up to the
	 * `]`, so `return if (c) [` closes as `] else [];` and not as `];` on a line
	 * of its own. Without that half the hug is half a shape -- the pre-`else` gap
	 * would otherwise follow the source. The `;` drop overrides
	 * `whitespace.semicolonBeforeElse` for this one shape. The curly twin (`};`)
	 * is deliberately NOT covered: `expressionIfWithBlocks` collapses a block
	 * body's CONTENTS and hugs nothing.
	 *
	 * All three seams read the flag ALONE, never the resolved layout. The
	 * substitution sits on the policy VALUE (the seam `loopBodyIfElseNext` uses),
	 * so `same` / `next` emit ONE byte-identical result under the knob while every
	 * knob-off cell keeps the bytes it had.
	 */
	@:optional
	var expressionIfWithBrackets: Bool;

	@:optional
	var expressionIfArrowBodyReflow: Bool;

	/**
	 * omega-value-if-fit: fit-decides EVERY value-`if`, not only an arrow body -- flat on one line
	 * when it fits, otherwise the exact layout `expressionIf` gives it. Sibling of
	 * `expressionIfArrowBodyReflow`, which wins in an arrow body. Default `false`.
	 */
	@:optional
	var expressionIfFit: Bool;

	/**
	 * Largest number of value branches an `expressionIfFit` chain may hold and still collapse onto
	 * one line -- `if (c) a else b` is 2, `if (c) a else if (d) b else e` is 3. `0` (default) is no
	 * cap. Inert while `expressionIfFit` is off.
	 */
	@:optional
	var expressionIfFitMaxBranches: Int;

	/**
	 * Widest a single value of an `expressionIfFit` chain may render on one line and still let the chain
	 * collapse; one wider value keeps the whole chain on the `expressionIf` layout. `0` (default) is no
	 * cap. Inert while `expressionIfFit` is off.
	 */
	@:optional
	var expressionIfFitMaxValueWidth: Int;

	/**
	 * Widest then branch that lets a ternary hug the block its else branch ends in
	 * (`cond ? [] : xs.map(x -> {`) instead of breaking at `?` and `:`; `0` (default) is off.
	 */
	@:optional
	var ternaryTailBlockMaxThenLength: Int;

	/**
	 * Widest `? a : b` that rides the closing line of a ternary condition broken only inside the construct it ends in
	 * (`ok && xs.exists(x ->` … `) ? v : null`), when each branch is a literal, an identifier or a one-step field; `0`
	 * (default) is off.
	 */
	@:optional
	var ternaryTailGlueMaxLength: Int;

	/**
	 * How a ternary whose two branches are both multi-line blocks or object literals joins them: `none` (default) keeps
	 * `?` and `:` each on a line of its own, `close` writes the seam as `} : {`, `full` also keeps `cond ? {` on the
	 * condition's line while it fits and falls back to `close` when it does not.
	 */
	@:optional
	var ternaryBlockBranches: HxFormatTernaryBlockBranchesPolicy;

	/**
	 * An `&&` / `||` chain whose last operand opens a multi-line construct and is too wide for its own continuation line
	 * keeps its earlier operands on the head line (`k != null && xs.exists(x ->`), in any host; `false` (default) is off.
	 */
	@:optional
	var chainHeadLift: Bool;

	@:optional
	var elseIfCommentReflow: Bool;

	/**
	 * Body placement for an expression-position `for` or `while` — the array-comprehension
	 * generators (`[for (x in xs) <body>]`, `[while (cond) <body>]`) and any value-position loop. Reaches
	 * `HxForExpr.body` / `HxForReif.body` / `HxWhileExpr.body` through
	 * `@:fmt(bodyPolicy('expressionForBody'))`, the knob `expressionIf` also fans
	 * out into; this key is read AFTER that fanout, so the specific value wins.
	 *
	 * `same` puts the body on the head's line, `next` on its own line one level
	 * in, `fitLine` glues a body whose first line fits the head line and breaks
	 * one whose does not — the engine's own `BodyPolicy` semantics, identical to
	 * `forBody` / `ifBody`.
	 *
	 * An ABSENT key leaves `expressionForBody` at its `FitLine` default, without
	 * the bracket padding a STATED `fitLine` adds (below).
	 *
	 * `fitLine` ALSO pads the comprehension brackets (`[ for … ]`) through
	 * `HaxeFormatConfigLoader.applyComprehensionForPadding`, mirroring the fork's
	 * `MarkSameLine.markArrayComprehension` FitLine arm, which forces that
	 * spacing whenever `whitespace.bracketConfig.comprehensionBrackets` has not
	 * already asked for it. State the padding through that key when the body
	 * policy you want is not `fitLine`.
	 *
	 * `fitLine` ALSO makes an object-literal body ignore its source lines, so one that fits collapses onto the line.
	 * Under `forBody: fitLine` an object-literal body stays on the `for` line unless this key says `next`
	 * (`HaxeFormatConfigLoader.applyComprehensionForPadding`).
	 */
	@:optional
	var comprehensionFor: HxFormatBodyPolicy;

};
