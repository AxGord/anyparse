package anyparse.macro;

#if macro
import anyparse.core.LoweringCtx;
import anyparse.core.ShapeTree;
import anyparse.macro.WriterLoweringSupport.*;
import haxe.macro.Context;
import haxe.macro.Expr;
import haxe.macro.MacroStringTools;

using StringTools;
using Lambda;
using anyparse.macro.MetaInspect;

/**
 * The build state the body-policy family reads, bundled once per
 * `WriterLowering` instance.
 *
 * The four function fields are shape / comment helpers that stayed in
 * `WriterLowering` because most of their callers did; handing them over as
 * fields is what keeps every member here static.
 */
typedef BodyPolicyCtx = {
	final shape: ShapeBuilder.ShapeResult;
	final ctx: LoweringCtx;
	final branchCtorPattern: (bodyTypePath: String, branch: ShapeNode) -> Expr;
	final buildBracketBodyGlueTest: (args: Null<Array<String>>, bodyTypePath: Null<String>, bodyValueExpr: Expr) -> Null<Expr>;
	final findCtorPattern: (bodyTypePath: String, ctorName: String) -> Null<Expr>;
	final foldSsbTrailingComment: (base: Expr, ssbTrailCommentExpr: Null<Expr>) -> Expr;
}

/** One `@:fmt(elseSwitch)` test per `KeywordPlacement` value, each `null` on a field without the meta. */
typedef ElseSwitchTests = { final same: Null<Expr>; final next: Null<Expr>; };
/**
 * Pass 3W helpers - the body-policy wrap family.
 *
 * Everything behind ONE decision: given a field the grammar marked as a
 * construct's BODY (`@:fmt(bodyPolicy(...))`), where does that body go
 * relative to its head - same line, next line, its own block, or the first that fits - and what separator, indent, brace placement and
 * comment fold the choice implies. The four layout builders (`buildBodySameLayout` / `Next` / `Block`
 * / `Fit`) each emit one arm, `buildBodyCoreWrap` selects between them at runtime - substituting
 * `BodyPolicy.Next` for the config's placement on the one loop-body shape
 * `buildLoopBodyIfElseTest` names - and the `wrapBody*` members bolt on the
 * trailing-doc, Allman and meta-block-glue corrections.
 *
 * Split out of `WriterLowering` for size. Five members there enter through
 * `bodyPolicyWrap`, the family's single door.
 *
 * ⚠️ `buildBodyCoreWrap`'s outer switch is deliberately NOT the place to add
 * an arm - the last new behaviour was folded into the policy SELECTOR instead,
 * for the JVM method-size reason that switch documents. Moving the family
 * to its own module does not change that: the constraint is on the
 * GENERATED method, not on this one.
 *
 * Every member is static and the build state arrives as one `BodyPolicyCtx`
 * bundle, built once in `WriterLowering`'s constructor. The bundle IS the
 * dependency surface: two data fields and the four shape helpers whose
 * other callers stayed behind.
 *
 * The GENERATED-code surface is the real contract: the arms splice `value`,
 * `opt` and the `_d*` Doc wrappers `WriterCodegen` emits, and
 * `arrowValueIfPolicy` reads `_aifReflow`, a local DECLARED by
 * `WriterArrowValueIfLowering.arrowValueIfReflowWrap` one level out.
 */
@:access(anyparse.macro.WriterBlankLowering, anyparse.macro.WriterLoweringSupport, anyparse.macro.WriterPolicyLowering)
final class WriterBodyPolicyLowering {

	/** Where the braced ctors start in `@:fmt(ifElseLadder(...))`'s names, after the if ctor and the then field. */
	public static inline final LADDER_BRACED_ARG: Int = 2;

	/** The predicate argument of `@:fmt(plainValueIf(...))`, after its if ctor, two fields and wrapper ctor. */
	public static inline final PLAIN_VALUE_PRED_ARG: Int = 4;

	/** Where the braced ctors start in `@:fmt(statementIfBody(...))`'s names, after the wrapper ctor. */
	private static inline final STATEMENT_IF_BRACED_ARG: Int = 4;

	/** The prefix of a `@:fmt(statementIfBody(...))` name for a loop (`loop:ForExpr.body`) whose body is the statement asked about. */
	private static final STATEMENT_IF_LOOP_TAG: String = 'loop:';

	/**
	 * `@:fmt(plainValueIf('<ifCtor>', '<thenField>', '<elseField>', '<wrapperCtor>', '<predicate>'))` as a runtime test over
	 * the `if` struct `value`: in expression position (a block's value tail) its chain is a simple value, every branch a
	 * value the grammar's typed predicate accepts (`LoopBodyShape.isPlainValueChain`), which the ladder and the `else`
	 * separator leave to the expression knobs. An `else if` link the head marked (`_inElseIfBranch`) follows its laddered
	 * head instead. Null when the field names nothing.
	 */
	public static function plainValueChainProbe(shape: ShapeBuilder.ShapeResult, ctx: LoweringCtx, args: Null<Array<String>>): Null<Expr> {
		if (args == null) return null;
		if (args.length != PLAIN_VALUE_PRED_ARG + 1)
			Context.fatalError(
				'@:fmt(plainValueIf) takes (\'<ifCtor>\', \'<thenField>\', \'<elseField>\', \'<wrapperCtor>\', \'<predicate>\')',
				Context.currentPos()
			);
		final isPlain: Expr = AstPredLowering.predCallExpr(
			shape.root, ctx.trivia, ctx.spans, args[PLAIN_VALUE_PRED_ARG], [macro cast _plainValue]
		);
		return macro (
			opt._inExprPosition && !opt._inElseIfBranch
			&& anyparse.format.LoopBodyShape.isPlainValueChain(
				value, $v{args[0]}, $v{args[1]}, $v{args[2]}, $v{args[3]}, _plainValue -> $isPlain
			)
		);
	}

	/**
	 * The opt an `else if` link of a statement chain is written with: marked a chain link (`mark`), except under a head that
	 * is a simple value chain (`plainValueChainProbe`), whose links stay unmarked (`unmarked`) and so follow it inline.
	 */
	public static function plainChainLinkMark(bp: BodyPolicyCtx, plainArgs: Null<Array<String>>, unmarked: Expr, mark: Expr): Expr {
		final plain: Null<Expr> = plainValueChainProbe(bp.shape, bp.ctx, plainArgs);
		return plain == null ? mark : macro ($plain ? $unmarked : $mark);
	}

	/**
	 * The opt an `if` head hands the `else if` link `e` it marks (`_setElseIfBranch`), carrying the chain's verdict that a
	 * branch at or above the link is brace-less (`opt._ladderChainBare`), read through the sibling branch field naming the
	 * ladder's braced ctors (`@:fmt(ifElseLadder('<ifCtor>', '<thenField>', '<bracedCtor>'…))`) as its own `switch` reads it.
	 */
	@:access(anyparse.macro.WriterBraceSymmetryLowering)
	public static function elseIfLinkMark(
		bs: WriterBraceSymmetryLowering.BraceSymmetryCtx, node: ShapeNode, child: ShapeNode, e: Expr
	): Expr {
		final mark: Expr = macro _setElseIfBranch($e, opt);
		final elseField: Null<String> = child.annotations[AnnotationKeys.BASE_FIELD_NAME];
		for (sibling in node.children) {
			final args: Null<Array<String>> = sibling == child ? null : sibling.fmtReadStringArgs('ifElseLadder');
			final written: Null<Expr> = args == null ? null : WriterBraceSymmetryLowering.chainBareBranchTest(bs, sibling, args);
			final bare: Null<Expr> = ladderHeadBareTest(args, elseField, written);
			if (bare != null) return macro _setLadderChainBare($mark, opt._ladderChainBare || $bare, opt);
		}
		return mark;
	}

	/**
	 * Build a Doc expression that wraps a bare-Ref body field with a
	 * runtime-switched separator driven by `@:fmt(bodyPolicy("flagName"))`.
	 *
	 * Reads `opt.<flagName>:BodyPolicy` and dispatches:
	 *  - `Same`    → `_dc([_dt(' '), body])` — body on the same line,
	 *                separated by a single space (current behaviour).
	 *  - `Next`    → `_dn(cols, _dc([_dhl(), body]))` — body on the
	 *                next line at one indent level deeper.
	 *  - `FitLine` → `_dbg(_dn(cols, _dc([_dl(), body])))` — `BodyGroup`
	 *                lets the renderer pick flat (space + body) or break
	 *                (hardline + indent + body) based on `lineWidth`.
	 *                `BodyGroup` is layout-identical to `Group` but
	 *                acts as a semantic marker so the trivia writer's
	 *                `foldTrailingIntoBodyGroup` can splice a trailing
	 *                line comment into the body's measured content
	 *                without catching unrelated `Group`s in the tree
	 *                (e.g. `trailingCommaArgs` inside a call expression).
	 *
	 * `cols` is derived from the same `indentChar`/`indentSize`/
	 * `tabWidth` triple as `blockBody`, so one-level body indent matches
	 * a `{}` block's nesting depth.
	 *
	 * Block-bodied values bypass the policy: when `bodyTypePath` is an
	 * enum whose branches carry `@:lead(openText) @:trail(closeText)` on
	 * a single Star child (the characteristic of a `blockBody`-rendered
	 * constructor, e.g. `BlockStmt(@:lead('{') @:trail('}'))`), an outer
	 * runtime `switch` routes those ctors to a single-space layout —
	 * matching haxe-formatter's convention that `{ … }` stays on the
	 * same line as `do` / `if` / `while` / `for` regardless of the
	 * placement knob. This keeps policy targeted at the non-block
	 * expression-body case where the knob actually shifts layout.
	 *
	 * ω-issue-316-curly-both: block-ctor branches tagged with
	 * `@:fmt(leftCurly)` (e.g. `HxStatement.BlockStmt`) participate in
	 * the outer switch with a leftCurly-aware separator — the space
	 * between the preceding token and the body's `{` flips to a hardline
	 * at the outer indent when `opt.leftCurly:BracePlacement` is `Next`.
	 * Threaded through `kwGapDoc`'s `nextCurly` parameter on the
	 * kw-slot path so captured trivia still renders correctly (kwGapDoc
	 * already emits a trailing hardline when trivia is present — only
	 * the no-trivia path is affected by `nextCurly`). Untagged block
	 * ctors keep the pre-slice single-space layout.
	 *
	 * ψ₈: when `hasElseIf` is true, an additional outer-switch case is
	 * added for the `IfStmt` ctor of `bodyTypePath` that routes to
	 * `opt.elseIf:KeywordPlacement` — `Same` keeps `else if (...)`
	 * inline (single space + body) while `Next` moves the nested `if`
	 * to the next line (hardline + indent + body). This override runs
	 * regardless of the field's own `@:fmt(bodyPolicy(...))` flag value, so
	 * `elseBody=Next` with `elseIf=Same` still emits `} else if (...)`
	 * on one line for nested ifs and only pushes non-if else branches
	 * to the next line.
	 *
	 * ψ₁₂: when `elseFieldName` is non-null (derived from a sibling
	 * `@:optional` bodyPolicy field captured by `lowerStruct`), the
	 * `FitLine` branch degrades to the `Next` layout when
	 * `opt.fitLineIfWithElse` is `false` AND the sibling is non-null, and a
	 * field carrying `@:fmt(ifElseLadder)` substitutes `Next` for its whole
	 * placement inside a chain (`buildIfElseLadderTest`). On the sibling site
	 * itself (`elseBody`) the presence check is trivially true because the
	 * emission is already inside the `if (_optVal != null)` guard; on the peer
	 * site (`thenBody`) it is a real lookup on `value.<elseFieldName>`.
	 *
	 * The case patterns are built as raw `EField` expressions to avoid
	 * macro-time enum resolution against the `BodyPolicy` abstract.
	 */
	private static function bodyPolicyWrap(bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts): Expr {
		// The body's value and its rendering are each computed ONCE, into `_bpVal` and `_bpBody`, ahead
		// of the policy dispatch, and every arm reads the locals: a layout spliced into several arms then
		// carries a name instead of another copy of the value's de-brace or the body's write. The wrap owns
		// `opts` (each caller passes a fresh literal), so it retargets the value access in place — also
		// inside the caller-built write and head-gap reads that splice the same value expression.
		final bodyValue: Expr = opts.bodyValueExpr;
		opts.bodyValueExpr = macro _bpVal;
		opts.writeCall = readBodyValueLocal(opts.writeCall, bodyValue);
		final afterTrail: Null<Expr> = opts.afterTrailExpr;
		if (afterTrail != null) opts.afterTrailExpr = readBodyValueLocal(afterTrail, bodyValue);
		final beforeLeading: Null<Expr> = opts.beforeLeadingExpr;
		if (beforeLeading != null) opts.beforeLeadingExpr = readBodyValueLocal(beforeLeading, bodyValue);
		final bodyDoc: Expr = buildBodyWriteCall(bp, opts);
		final writeCall: Expr = macro _bpBody;
		final optFlag: Expr = resolveBodyOptFlag(bp, opts);
		final hasKwSlots: Bool = opts.afterKwExpr != null && opts.kwLeadingExpr != null;
		final blockSplit: { tagged: Array<Expr>, untagged: Array<Expr> } = collectBlockCtorPatternsByLeftCurly(bp, opts.bodyTypePath);
		final blockPatterns: Array<Expr> = blockSplit.tagged.concat(blockSplit.untagged);
		final isBlockBody: Expr = isOneOfCtors(opts.bodyValueExpr, blockPatterns);
		// Ahead of every layout: they read the after-keyword slot through `opts`, and a comment moved into the body leaves it.
		final kwSlot: Null<Expr> = blockPatterns.length == 0 || opts.kwLeadingExpr == null ? null : opts.afterKwExpr;
		if (kwSlot != null) opts.afterKwExpr = macro _bpAfterKw;
		final kwSep: { kwPolicyInlineSep: Null<Expr>, sameSepNb: Expr } = buildBodyKwSep(opts, hasKwSlots);
		final shared: WriterLowering.BodyWrapShared = {
			writeCall: writeCall,
			sameSepNb: kwSep.sameSepNb,
			kwPolicyInlineSep: kwSep.kwPolicyInlineSep,
			hasKwSlots: hasKwSlots,
			isBlockBody: isBlockBody
		};
		final sameLayoutExpr: Expr = buildBodySameLayout(bp, opts, shared);
		final nextLayoutExpr: Expr = buildBodyNextLayout(bp, opts, shared);
		final blockLayoutExpr: Expr = buildBodyBlockLayout(opts, shared);
		final fitExpr: Expr = fitYieldsToKwComments(opts, shared, buildBodyFitExpr(bp, opts, shared), nextLayoutExpr);
		final layouts: WriterLowering.BodyLayouts = {
			sameLayoutExpr: sameLayoutExpr,
			nextLayoutExpr: nextLayoutExpr,
			blockLayoutExpr: blockLayoutExpr,
			fitExpr: fitExpr,
			elseIfSameLayoutExpr: buildElseIfCommentReflowLayout(bp, opts, shared, sameLayoutExpr)
		};
		final ifStmtPattern: Null<Expr> = opts.hasElseIf
			? (bp.findCtorPattern(opts.bodyTypePath, 'IfStmt') ?? bp.findCtorPattern(opts.bodyTypePath, 'IfExpr'))
			: null;
		final coreWrapExpr: Expr = buildBodyCoreWrap(bp, opts, optFlag, layouts, blockSplit, ifStmtPattern);
		final wrapExpr: Expr = wrapBodyAfterTrail(opts, coreWrapExpr, writeCall, shared.isBlockBody);
		final glueLayoutExpr: Expr = wrapBodyAfterTrail(opts, sameLayoutExpr, writeCall, shared.isBlockBody);
		final finalWrapExpr: Expr = wrapBodyAllman(opts, wrapExpr, writeCall, glueLayoutExpr, optFlag);
		final mbgWrapExpr: Expr = wrapBodyMetaBlockGlue(opts, finalWrapExpr, sameLayoutExpr);
		final bound: Expr = kwSlot == null
			? macro {
				final _bpBody: anyparse.core.Doc = $bodyDoc;
				$mbgWrapExpr;
			}
			: bindHuggedKwComment(kwSlot, opts.kwLeadingExpr ?? macro [], bodyDoc, isBlockBody, mbgWrapExpr);
		return macro {
			final _cols: Int = opt.indentChar == anyparse.format.IndentChar.Space ? opt.indentSize : opt.tabWidth;
			final _bpVal = $bodyValue;
			$bound;
		};
	}

	/**
	 * Build the body's writeCall, optionally wrapping it in the
	 * `inlineBlockBodyIfFlag` runtime flatten (ω-expression-if-with-blocks).
	 *
	 */
	private static function buildBodyWriteCall(bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts): Expr {
		final inlineBlockBodyArgs: Null<Array<String>> = opts.inlineBlockBodyArgs;
		final bodyValueExpr: Expr = opts.bodyValueExpr;
		// ω-expression-if-with-blocks: when the field carries
		// `@:fmt(inlineBlockBodyIfFlag('<flagName>'))`, swap the body's
		// writeCall for a runtime-conditional Doc that flattens block
		// bodies inline when `opt.<flagName>` is true AND the body's
		// runtime ctor is `BlockExpr`. Done at the entry of bodyPolicyWrap
		// so the flattened body propagates through every downstream
		// policy / override layout (Same / Next / FitLine / etc.).
		// Non-BlockExpr bodies and flag-false invocations get the original
		// writeCall result unchanged.
		//
		// Note: ctor literal `'BlockExpr'` is hardcoded by-definition —
		// the meta's semantic IS "block-shaped body collapse" (mirrors
		// fork's `markBlockBody`). If a future grammar wants the same
		// override on a different block-shaped ctor, extend the meta to
		// `inlineBlockBodyIfFlag('<flag>', '<ctorName>')` and read both
		// args here.
		final base: Expr = if (inlineBlockBodyArgs == null) {
			opts.writeCall;
		} else {
			if (inlineBlockBodyArgs.length != 1)
				Context.fatalError(
					'WriterLowering: bodyPolicyWrap inlineBlockBodyArgs requires (flagName), got ${inlineBlockBodyArgs.length} args',
					Context.currentPos()
				);
			final inlineFlag: Expr = optFieldAccess(inlineBlockBodyArgs[0]);
			final origWriteCall: Expr = opts.writeCall;
			macro {
				final _bodyDoc: anyparse.core.Doc = $origWriteCall;
				$inlineFlag && Type.enumConstructor($bodyValueExpr) == 'BlockExpr' ? anyparse.core.D.flatten(_bodyDoc) : _bodyDoc;
			};
		}
		// ω-single-stmt-braces trailing-comment hoist: fold a de-braced statement's
		// same-line trailing comment after its `;` so it enters the body fit/break
		// measurement. Null off the dropSingleStmtBraces path -> base unchanged.
		return bp.foldSsbTrailingComment(base, opts.ssbTrailCommentExpr);
	}

	/**
	 * Resolve the runtime body-policy flag Expr — the four-stage chain:
	 * expr-position dual-flag (ω-issue-257), single-line-vs-multi (ω-return-
	 * body-single-line), per-ctor policy overrides (ω-untyped-body-stmt-
	 * override), and the no-sibling fallback (ω-expression-if-next).
	 */
	private static function resolveBodyOptFlag(bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts): Expr {
		final flagName: String = opts.flagName;
		final bodyValueExpr: Expr = opts.bodyValueExpr;
		final exprFlagName: Null<String> = opts.exprFlagName;
		final baseOptFlag: Expr = if (exprFlagName == null) {
			optFieldAccess(flagName);
		} else {
			final stmtAccess: Expr = optFieldAccess(flagName);
			final exprAccess: Expr = optFieldAccess(exprFlagName);
			macro (opt._inExprPosition ? $exprAccess : $stmtAccess);
		};
		final singleLineFlagName: Null<String> = opts.singleLineFlagName;
		final singleLineMultiCtors: Null<Array<String>> = opts.singleLineMultiCtors;
		final defaultOptFlag: Expr = if (singleLineFlagName == null) {
			baseOptFlag;
		} else {
			final singleLineAccess: Expr = optFieldAccess(singleLineFlagName);
			final ctors: Array<String> = singleLineMultiCtors ?? [];
			final ctorExpr: Expr = macro Type.enumConstructor($bodyValueExpr);
			var isMultiLine: Expr = macro false;
			for (ctorName in ctors) isMultiLine = macro $isMultiLine || $ctorExpr == $v{ctorName};
			macro ($isMultiLine ? $baseOptFlag : $singleLineAccess);
		};
		final policyOverrides: Null<Array<Array<String>>> = opts.policyOverrides;
		final ctorOverriddenOptFlag: Expr = if (policyOverrides == null || policyOverrides.length == 0) {
			defaultOptFlag;
		} else {
			final ctorExpr: Expr = macro Type.enumConstructor($bodyValueExpr);
			var chain: Expr = defaultOptFlag;
			var i: Int = policyOverrides.length - 1;
			while (i >= 0) {
				final pair: Array<String> = policyOverrides[i];
				if (pair.length != 2)
					Context.fatalError(
						'WriterLowering: bodyPolicyWrap policyOverrides entry requires (ctorName, flagName), got ${pair.length} args',
						Context.currentPos()
					);
				final ctorName: String = pair[0];
				final overrideFlag: String = pair[1];
				final overrideField: Expr = optFieldAccess(overrideFlag);
				chain = macro $ctorExpr == $v{ctorName} ? $overrideField : $chain;
				i--;
			}
			chain;
		};
		final fallbackFlagName: Null<String> = opts.fallbackFlagName;
		final elseFieldName: Null<String> = opts.elseFieldName;
		final bpPath: Array<String> = ['anyparse', 'format', 'BodyPolicy'];
		final samePat: Expr = MacroStringTools.toFieldExpr(bpPath.concat(['Same']));
		final baseResolved: Expr = if (fallbackFlagName == null || elseFieldName == null) {
			ctorOverriddenOptFlag;
		} else {
			final elseAccess: Expr = { expr: EField(macro value, elseFieldName), pos: Context.currentPos() };
			final fallbackAccess: Expr = optFieldAccess(fallbackFlagName);
			macro {
				final _resolvedBP: anyparse.format.BodyPolicy = $ctorOverriddenOptFlag;
				$elseAccess == null && _resolvedBP != $samePat ? $fallbackAccess : _resolvedBP;
			};
		};
		return arrowValueIfPolicy(opts, baseResolved, samePat);
	}

	/**
	 * omega-arrow-value-if-reflow - outermost arm of `resolveBodyOptFlag`.
	 *
	 * A body field carrying `@:fmt(arrowValueIfReflowSite)` reads `Same`
	 * instead of its own resolved policy whenever the struct-level gate local
	 * `_aifReflow` is set (the enclosing `HxIfExpr` is the direct body of an
	 * arrow lambda, the config knob is on, and the chain carries no captured
	 * comment). Glueing every branch value to its own condition is what leaves
	 * the chain with exactly ONE break axis - the soft `Line` before each
	 * `else` - so the `Group` that `lowerStruct` wraps the whole node in can
	 * decide flat-vs-one-arm-per-line for the chain as a unit.
	 *
	 * The override is additionally gated on the sibling `else` being PRESENT
	 * (`elseFieldName`, the same access `noSiblingFallback` reads): an
	 * else-less arrow-body `if` (`item -> if (c) body`) has no chain to
	 * re-flow and keeps the `noSiblingFallback` answer it has today.
	 *
	 * Returns `resolved` unchanged when the field does not carry the flag, so
	 * every other body site is byte-inert.
	 */
	private static function arrowValueIfPolicy(opts: WriterLowering.WrapBodyOpts, resolved: Expr, samePat: Expr): Expr {
		if (opts.arrowValueIfSite != true) return resolved;
		final elseFieldName: Null<String> = opts.elseFieldName;
		final gate: Expr = if (elseFieldName == null) {
			macro _aifReflow;
		} else {
			final elseAccess: Expr = { expr: EField(macro value, elseFieldName), pos: Context.currentPos() };
			macro _aifReflow && $elseAccess != null;
		};
		return macro ($gate ? $samePat : $resolved);
	}

	/**
	 * Build the `Same`-policy kw→body inline separator (ω-issue-316 / ω-tryBody
	 * kwOwnsInlineSpace). Returns the `kwPolicyInlineSep` (null when no
	 * `kwPolicy` knob) and `sameSepNb` (kwGapDoc with kw-trivia slots, the
	 * kw-policy switch, or the default `_dop(' ')`).
	 */
	private static function buildBodyKwSep(
		opts: WriterLowering.WrapBodyOpts, hasKwSlots: Bool
	): { kwPolicyInlineSep: Null<Expr>, sameSepNb: Expr } {
		final kwPolicyFlagName: Null<String> = opts.kwPolicyFlagName;
		final wpPath: Array<String> = ['anyparse', 'format', 'WhitespacePolicy'];
		final wpAfter: Expr = MacroStringTools.toFieldExpr(wpPath.concat(['After']));
		final wpBoth: Expr = MacroStringTools.toFieldExpr(wpPath.concat(['Both']));
		final kwPolicyInlineSep: Null<Expr> = kwPolicyFlagName == null ? null : {
			final kwOpt: Expr = optFieldAccess(kwPolicyFlagName);
			{
				expr: ESwitch(kwOpt, [{ values: [wpAfter, wpBoth], expr: macro _dt(' '), guard: null }], macro _de()),
				pos: Context.currentPos()
			};
		};
		// ω-keep-degraded-optspace: default kw→body separator is `_dop(' ')`
		// (OptSpace, drops before break-mode hardline) instead of `_dt(' ')`
		// (Text). When the body's own emission opens with a hardline
		// (e.g. ObjectLit + leftCurly=Next),
		// the OptSpace drops, yielding `return\n{...}` instead of the spurious
		// `return \n{...}`. For Same policy with non-hardline-opening body
		// (Ident, Call, block ctor `{...}`), OptSpace renders as `' '`,
		// preserving pre-slice byte output.
		final sameSepNb: Expr = hasKwSlots ? kwSlotSep(opts, macro false, kwPolicyInlineSep) : kwPolicyInlineSep ?? macro _dop(' ');
		return { kwPolicyInlineSep: kwPolicyInlineSep, sameSepNb: sameSepNb };
	}

	/**
	 * Build the `Same`-policy layout Expr (ω-returnbody-widthaware + the
	 * value-expr Nest wrap).
	 */
	private static function buildBodySameLayout(
		bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts, shared: WriterLowering.BodyWrapShared
	): Expr {
		final writeCall: Expr = shared.writeCall;

		final ifExprIndentArgs: Null<Array<String>> = opts.ifExprIndentArgs;
		final bodyValueExpr: Expr = opts.bodyValueExpr;
		if (opts.widthAware != true) return sameGlue(opts, shared, wrapIfExprNest(writeCall, ifExprIndentArgs, bodyValueExpr));
		// `same` keeps the value on the keyword line. Only a value whose NATURAL glued first line
		// still overflows, wrapped as it would render there, moves to the next line — a flat-width
		// probe would move every value that wraps after its head. A control-flow or block value
		// (the ctors `bodyPolicySingleLine` names) always stays: it is told apart by its ctor, not
		// by a Doc shape a kept source break can change.
		final flatBody: Expr = wrapIfExprNest(macro _bodyW, ifExprIndentArgs, bodyValueExpr);
		final ctorExpr: Expr = macro Type.enumConstructor($bodyValueExpr);
		var isBlockValue: Expr = macro false;
		for (ctorName in opts.singleLineMultiCtors ?? []) isBlockValue = macro $isBlockValue || $ctorExpr == $v{ctorName};
		return macro {
			final _bodyW: anyparse.core.Doc = $writeCall;
			final _gluedW: anyparse.core.Doc = ${sameGlue(opts, shared, flatBody)};
			$isBlockValue ? _gluedW : _dinfler(opt.lineWidth, _dn(_cols, _dc([_dhl(), _bodyW])), _gluedW);
		};
	}

	/**
	 * The `Same` layout's separator + `body`: at a kw-trivia site `kwSameLayoutDoc`, which indents a body that a
	 * captured comment pushed off the keyword line; elsewhere the plain `sameSepNb` glue.
	 */
	private static function sameGlue(opts: WriterLowering.WrapBodyOpts, shared: WriterLowering.BodyWrapShared, body: Expr): Expr {
		final sameSepNb: Expr = shared.sameSepNb;
		if (!shared.hasKwSlots) return macro _dc([$sameSepNb, $body]);
		final afterKwExpr: Null<Expr> = opts.afterKwExpr;
		final kwLeadingExpr: Null<Expr> = opts.kwLeadingExpr;
		final isBlockBody: Expr = shared.isBlockBody;
		return macro kwSameLayoutDoc($afterKwExpr, $kwLeadingExpr, _cols, $body, $isBlockBody, opt);
	}

	/**
	 * Build the `Next`-policy layout Expr — the `indentObjGuardedNext` outer-
	 * Nest-drop (ω-expr-body-indent-objectliteral), the kw-slot threaded
	 * `nextLayoutKwGapDoc`, or the default `Nest(_cols, [hardline, body])`.
	 *
	 */
	private static function buildBodyNextLayout(
		bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts, shared: WriterLowering.BodyWrapShared
	): Expr {
		final writeCall: Expr = shared.writeCall;
		final hasKwSlots: Bool = shared.hasKwSlots;
		final afterKwExpr: Null<Expr> = opts.afterKwExpr;
		final kwLeadingExpr: Null<Expr> = opts.kwLeadingExpr;
		final indentObjArgs: Null<Array<String>> = opts.indentObjArgs;
		final bodyValueExpr: Expr = opts.bodyValueExpr;
		if (indentObjArgs != null && indentObjArgs.length != 3)
			Context.fatalError(
				'WriterLowering: bodyPolicyWrap indentObjArgs requires (ctorName, optField, leftCurlyField), got ${indentObjArgs.length}'
				+ ' args',
				Context.currentPos()
			);
		// omega-value-if-fit: at an `arrowValueIfReflowSite` the gap before the body softens from
		// `Line('\n')` (a break the renderer can never flatten) to `Line(' ')`, so the `Group`
		// wrapping the chain decides it. Broken, the two render identically -- newline plus the
		// `Nest` indent -- which is why a NON-fitting chain keeps the layout it has today. Every
		// other body site keeps the bare `_dhl()` and stays byte-identical.
		final softGap: Bool = opts.arrowValueIfSite == true;
		final indentObjGuardedNext: Null<Expr> = if (indentObjArgs != null && !hasKwSlots) {
			final ctorName: String = indentObjArgs[0];
			final optAccess: Expr = optFieldAccess(indentObjArgs[1]);
			final lcAccess: Expr = optFieldAccess(indentObjArgs[2]);
			macro {
				final _body: anyparse.core.Doc = $writeCall;
				if (
					!$optAccess && $lcAccess == anyparse.format.BracePlacement.Next
					&& Type.enumConstructor($bodyValueExpr) == $v{ctorName}
					&& anyparse.format.wrap.WrapList.flatLength(_body) == -1
				)
					_dc([${valueIfGapExpr(softGap, macro _body)}, _body])
				else
					_dn(_cols, _dc([${valueIfGapExpr(softGap, macro _body)}, _body]));
			};
		} else {
			null;
		};
		return indentObjGuardedNext ?? (
			hasKwSlots
				? macro {
					final _vifBody: anyparse.core.Doc = $writeCall;
					nextLayoutKwGapDoc($afterKwExpr, $kwLeadingExpr, _cols, _vifBody, opt, ${valueIfGapExpr(softGap, macro _vifBody)});
				}
				: macro {
					final _vifBody: anyparse.core.Doc = $writeCall;
					_dn(_cols, _dc([${valueIfGapExpr(softGap, macro _vifBody)}, _vifBody]));
				}
		);
	}

	/**
	 * Build the block-ctor layout Expr — the `Same`/`Next` leftCurly switch on
	 * the separator before a `{`-opening body (ω-issue-316-curly-both),
	 * threaded through `kwGapDoc` for kw-slot sites.
	 */
	private static function buildBodyBlockLayout(opts: WriterLowering.WrapBodyOpts, shared: WriterLowering.BodyWrapShared): Expr {
		final writeCall: Expr = shared.writeCall;
		final hasKwSlots: Bool = shared.hasKwSlots;
		final kwPolicyInlineSep: Null<Expr> = shared.kwPolicyInlineSep;
		final bpPathLC: Array<String> = ['anyparse', 'format', 'BracePlacement'];
		final nextPatLC: Expr = MacroStringTools.toFieldExpr(bpPathLC.concat(['Next']));
		final isNextExpr: Expr = {
			expr: ESwitch(macro opt.leftCurly, [{ values: [nextPatLC], expr: macro true, guard: null }], macro false),
			pos: Context.currentPos()
		};
		final sameSepBlockSameLayout: Expr = kwPolicyInlineSep ?? macro _dt(' ');
		final slotlessSep: Expr = {
			expr: ESwitch(macro opt.leftCurly, [{ values: [nextPatLC], expr: macro _dhl(), guard: null }], sameSepBlockSameLayout),
			pos: Context.currentPos()
		};
		final sameSepBlock: Expr = hasKwSlots ? kwSlotSep(opts, isNextExpr, kwPolicyInlineSep == null ? null : slotlessSep) : slotlessSep;
		return macro _dc([$sameSepBlock, $writeCall]);
	}

	/**
	 * Build the `FitLine`-policy layout Expr — the return-style natural-first-
	 * line glue (ω-return-fitline-natural-glue), the keep-chain head-break
	 * (ω-keep-chain), and the if/for/while wholesale `BodyGroup` break.
	 *
	 */
	private static function buildBodyFitExpr(
		bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts, shared: WriterLowering.BodyWrapShared
	): Expr {
		final writeCall: Expr = shared.writeCall;
		final singleLineFlagName: Null<String> = opts.singleLineFlagName;

		final elseFieldName: Null<String> = opts.elseFieldName;
		final ifExprIndentArgs: Null<Array<String>> = opts.ifExprIndentArgs;
		final bodyValueExpr: Expr = opts.bodyValueExpr;
		final gluedBody: Expr = wrapIfExprNest(macro _body, ifExprIndentArgs, bodyValueExpr);
		// ω-glue-width: every glue this builder emits is width-gated at the ONE
		// policy owner (`BodyFit.glueLayout`) — a body that cannot render flat
		// still puts its FIRST line on the header line, and that line has to fit.
		// The two arms below reach the glue by the same `flatLength == -1` test
		// the shared `fitLineLayout` uses, so all three inherit one answer.
		final gluedLayout: Expr = macro anyparse.format.BodyFit.glueLayout(_cols, _body, _dc([_dop(' '), $gluedBody]), opt.lineWidth);
		final multilineGlue: Expr = gluedLayout;
		// ω-condwrap-fitline-construct-group: under a construct-level BodyGroup
		// (see WrapBodyOpts.condFitGroup) the flat-body FitLine layout is the
		// soft line — the group's whole-construct fitsFlat owns the same-vs-next
		// decision, so a wrapped condition (hardlines in its committed shape)
		// forces the body onto the next line. Multiline non-block bodies keep
		// the glue branch (the group is already broken; OptSpace flushes).
		final strictCtors: Null<Array<String>> = opts.strictFitLineArgs;
		final fitInnerExpr: Expr = if (strictCtors != null)
			// omega-strict-fitline-body: the glue survives only a keyword-led body whose
			// head line ends at an open delimiter, so no part of it reaches the container
			// indent. The ctor names come from the grammar flag, never from this macro.
			macro anyparse.format.BodyFit.strictFitLineLayout(
				_cols, _body, opt.lineWidth, anyparse.format.LoopBodyShape.isOneOfCtors($bodyValueExpr, $v{strictCtors})
			);
		else if (opts.constructFitBody == true)
			// One soft line, no group of its own — see WrapBodyOpts.constructFitBody.
			macro _dn(_cols, _dc([_dl(), _body]));
		else if (opts.condFitGroup == true)
			offeringLiteralBreaks(
				macro anyparse.format.wrap.WrapList.flatLength(_body) == -1
					? $multilineGlue
					: opt.fitLineBodyGlue
						? _dib(
							anyparse.format.BodyFit.continuationRescuesBody(
								_cols, _body, _dc([_dop(' '), $gluedBody]), anyparse.format.wrap.WrapList.flatLength(_body), opt.lineWidth
							),
							_dn(_cols, _dc([_dl(), _body]))
						)
						: anyparse.format.BodyFit.chainStaircase(_cols, _body, _dn(_cols, _dc([_dl(), _body])), opt.lineWidth)
			);
		else if (singleLineFlagName != null)
			offeringLiteralBreaks(
				macro anyparse.format.wrap.WrapList.flatLength(_body) == -1
					? $multilineGlue : _dinfler(opt.lineWidth, _dn(_cols, _dc([_dhl(), _body])), _dc([_dop(' '), $gluedBody]))
			);
		else
			// ω-case-body-fitline-shared: the plain FitLine shape now has ONE
			// owner (`anyparse.format.BodyFit`), shared with the case-body Star
			// path. `nestGluedBody = false` keeps this site byte-identical.
			offeringLiteralBreaks(macro anyparse.format.BodyFit.fitLineLayout(_cols, _body, false, opt.lineWidth));
		// ω-loop-body-if-else-next is NOT here: it is a substitution on the policy
		// value in `buildBodyCoreWrap`, upstream of every layout.
		if (elseFieldName == null) return macro {
			final _body: anyparse.core.Doc = $writeCall;
			$fitInnerExpr;
		};
		final elseAccess: Expr = { expr: EField(macro value, elseFieldName), pos: Context.currentPos() };
		return macro {
			final _body: anyparse.core.Doc = $writeCall;
			// ω-elseif-body-break: `_inElseIfBranch` (set by an enclosing `else if`
			// via propagateElseIfBranch) is an extra break trigger even when this
			// `if` has no `else` of its own — mirrors fork's `isPartOfIfElse`
			// "if inside else" clause. A statement `if` never reaches here inside a chain: `ifElseLadder` puts its
			// branch bodies on `Next` upstream (`buildBodyCoreWrap`), so this gate is a value-`if`'s.
			opt.fitLineIfWithElse || ($elseAccess == null && !opt._inElseIfBranch) ? $fitInnerExpr : _dn(_cols, _dc([_dhl(), _body]));
		};
	}

	/**
	 * omega-elseif-comment-reflow: build the `Same` layout the `elseIf`-ctor arm uses.
	 *
	 * Off-path (no `@:fmt(elseIfCommentReflow)` on the field, plain mode, or a site
	 * without the kw-trivia slots) it IS `sameLayoutExpr`, so every other grammar and
	 * the knob's own `false` default stay byte-identical.
	 *
	 * On-path it prepends one runtime gate. The knob must be on, the `else` itself
	 * must carry no same-line comment (`AfterKw`), and the kw-leading slot must hold
	 * EXACTLY one `//` comment - anything else is a shape whose relocation is not
	 * modelled. The splice then anchors that comment at the nested `if`'s head line
	 * inside the ALREADY-BUILT body Doc; when the body offers no anchor the splice
	 * returns `null` and the untouched `sameLayoutExpr` runs, comment still in its
	 * `kwGapDoc` position. The separator drops to a plain space because the comment no
	 * longer travels through `kwGapDoc` - the same byte that helper emits for empty
	 * trivia slots.
	 */
	private static function buildElseIfCommentReflowLayout(
		bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts, shared: WriterLowering.BodyWrapShared, sameLayoutExpr: Expr
	): Expr {
		final afterKwExpr: Null<Expr> = opts.afterKwExpr;
		final kwLeadingExpr: Null<Expr> = opts.kwLeadingExpr;
		if (opts.elseIfCommentReflow != true || !bp.ctx.trivia || afterKwExpr == null || kwLeadingExpr == null) return sameLayoutExpr;
		// The refusal arm RE-STATES the `Same` layout over the body local rather
		// than re-splicing `sameLayoutExpr`. That
		// re-statement is only equivalent for the plain shape, so a field pairing
		// this knob with either opt that makes `buildBodySameLayout` emit something
		// else is a COMPILE error rather than a silently inert knob. No grammar
		// pairs them today; the check exists so the day one does is loud.
		if (opts.widthAware == true || opts.ifExprIndentArgs != null)
			Context.fatalError(
				'WriterLowering: @:fmt(elseIfCommentReflow) cannot be combined with @:fmt('
				+ (opts.widthAware == true ? 'widthAware' : 'indentValueIfCtor')
				+ ') — the reflow arm re-states the Same layout and would drop that opt\'s shape',
				Context.currentPos()
			);
		final writeCall: Expr = shared.writeCall;

		return macro {
			final _eicrBody: anyparse.core.Doc = $writeCall;
			final _eicrLead: Array<String> = $kwLeadingExpr;
			final _eicrDoc: Null<anyparse.core.Doc> = opt.elseIfCommentReflow && $afterKwExpr == null && _eicrLead.length == 1
				&& StringTools.startsWith(_eicrLead[0], '//')
				? anyparse.format.ElseIfCommentReflow.insertHeadTrail(_eicrBody, trailingCommentDocGuarded(_eicrLead[0], opt)) : null;
			_eicrDoc != null ? _dc([_dt(' '), _eicrDoc]) : ${sameGlue(opts, shared, macro _eicrBody)};
		};
	}

	/**
	 * The same decision as `buildElseSwitchCases`, but as BOOL tests instead of switch arms —
	 * one per placement, each `null` when the field declares no `@:fmt(elseSwitch)`.
	 *
	 * Why it exists: an arm carries a whole LAYOUT expression, and the layouts of the `if`
	 * writer are large. Extra arms added more copies of them to ONE generated function, and `HaxeModuleTriviaWriter` — a
	 * single generated class that is already the largest in the tree — grew past what a JVM
	 * class file holds: `tools/jvm-portability.hxml` failed with `IO.Overflow("write_ui16")`,
	 * the 16-bit constant-pool counter. Reverting this ONE field's meta made it pass again,
	 * which is how the cause was pinned. As a condition folded into the layout choice, the
	 * same decision adds no layout copy at all.
	 */
	private static function buildElseSwitchTests(bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts): ElseSwitchTests {
		final cases: Array<Case> = buildElseSwitchCases(bp, opts);
		if (cases.length == 0) return { same: null, next: null };
		final bodyValueExpr: Expr = opts.bodyValueExpr;
		inline function test(arm: Case): Expr {
			return {
				expr: ESwitch(bodyValueExpr, [{ values: arm.values, expr: macro true, guard: arm.guard }], macro false),
				pos: Context.currentPos()
			};
		}
		return { same: test(cases[0]), next: test(cases[1]) };
	}

	/**
	 * omega-else-switch: the two GUARDED arms a
	 * `@:fmt(elseSwitch('<knobField>', '<ctor>'…))` field contributes, in
	 * `KeywordPlacement` order - `Same` (the `switch` glues to its keyword's line,
	 * `else` or `if (cond)` alike) and `Next` (it moves to the next line at the outer
	 * indent). Each arm's expression is `true`; `buildElseSwitchTests` turns them into tests.
	 *
	 * Unlike the `elseIf` flag beside it, the ctor names come from the GRAMMAR: the
	 * meta's tail lists them (`'SwitchStmt', 'SwitchStmtBare'` in statement
	 * position, `'SwitchExpr', 'SwitchExprBare'` in value position), so the core
	 * macro spells none. A named ctor the body type does not declare is a compile
	 * error - a typo cannot degrade into a silently dead arm.
	 *
	 * Empty array for every field without the meta.
	 */
	private static function buildElseSwitchCases(bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts): Array<Case> {
		final args: Null<Array<String>> = opts.elseSwitchArgs;
		if (args == null) return [];
		if (args.length < 2)
			Context.fatalError(
				'WriterLowering: @:fmt(elseSwitch) expects a knob field name and at least one ctor name, got ${args.length} arg(s)',
				Context.currentPos()
			);
		final patterns: Array<Expr> = [];
		for (i in 1...args.length) {
			final pat: Null<Expr> = bp.findCtorPattern(opts.bodyTypePath, args[i]);
			if (pat == null)
				Context.fatalError(
					'WriterLowering: @:fmt(elseSwitch) names ctor "${args[i]}", which "${opts.bodyTypePath}" does not declare',
					Context.currentPos()
				);
			else
				patterns.push(pat);
		}
		final knob: Expr = { expr: EField(macro opt, args[0]), pos: Context.currentPos() };
		final kpPath: Array<String> = ['anyparse', 'format', 'KeywordPlacement'];
		final samePat: Expr = MacroStringTools.toFieldExpr(kpPath.concat(['Same']));
		final nextPat: Expr = MacroStringTools.toFieldExpr(kpPath.concat(['Next']));

		// A comment the source wrote between `else` and the `switch` needs no guard here: the
		// `Same` layout carries kw-slot comments (`kwSameLayoutDoc`), which push the body onto its
		// own line one step in - the source's own two-line shape.
		return [
			{ values: patterns, expr: macro true, guard: macro $knob == $samePat },
			{ values: patterns.copy(), expr: macro true, guard: macro $knob == $nextPat }
		];
	}

	/**
	 * Build the core body-wrap Expr — the policy switch (Same/Next/FitLine)
	 * under the block-ctor + elseIf outer overrides (bodySwitch).
	 */
	private static function buildBodyCoreWrap(
		bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts, optFlag: Expr, layouts: WriterLowering.BodyLayouts,
		blockSplit: { tagged: Array<Expr>, untagged: Array<Expr> }, ifStmtPattern: Null<Expr>
	): Expr {
		final bodyValueExpr: Expr = opts.bodyValueExpr;
		final sameLayoutExpr: Expr = layouts.sameLayoutExpr;
		final nextLayoutExpr: Expr = layouts.nextLayoutExpr;
		final blockLayoutExpr: Expr = layouts.blockLayoutExpr;
		final bpPath: Array<String> = ['anyparse', 'format', 'BodyPolicy'];
		final samePat: Expr = MacroStringTools.toFieldExpr(bpPath.concat(['Same']));
		final nextPat: Expr = MacroStringTools.toFieldExpr(bpPath.concat(['Next']));
		final fitPat: Expr = MacroStringTools.toFieldExpr(bpPath.concat(['FitLine']));
		// ω-loop-body-if-else-next: the key is a POLICY SUBSTITUTION, not a layout
		// arm. On a LOOP body field whose runtime body is an `if` that owns an
		// `else`, the placement `forBody` / `whileBody` / `doWhileBody` chose is
		// replaced by `Next` before ANY reader sees it — the policy switch reads
		// the selector `policyFlag` this one feeds. Gating `buildBodyFitExpr`
		// instead leaves `same` carrying the defect the key is documented to
		// withdraw, with no way to decline it. Folded into the
		// selector rather than added as arms, for the JVM method-size reason the
		// `omega-else-switch` comment below records.
		final loopIfElseTest: Null<Expr> = buildLoopBodyIfElseTest(opts);
		final loopPolicy: Expr = loopIfElseTest == null ? optFlag : macro ($loopIfElseTest ? $nextPat : $optFlag);
		final statementIfTest: Null<Expr> = buildStatementIfBodyNextTest(opts);
		final fnBodyPolicy: Expr = statementIfTest == null ? loopPolicy : macro ($statementIfTest ? $nextPat : $loopPolicy);
		// omega-bracket-body-glue: a `[` body the knob hugs to its branch head IS the `Same`
		// layout, so the knob is a policy SUBSTITUTION on the selector — one ternary over two
		// enum constants instead of a whole extra outer arm, the same shape `loopIfElseTest`
		// above and `elseSwitchPolicy` below take: its two CLOSE seams
		// (`semicolonBeforeSiblingWrap`, `beforeKwSeparator`) read the flag alone, so the
		// OPEN seam must not depend on which policy arm the body reaches.
		final bracketTest: Null<Expr> = bp.buildBracketBodyGlueTest(opts.bracketBodyGlueArgs, opts.bodyTypePath, opts.bodyValueExpr);
		final bracketPolicy: Expr = bracketTest == null ? fnBodyPolicy : macro ($bracketTest ? $samePat : $fnBodyPolicy);
		// The if/else ladder: a branch body of a statement `if` chain that reaches this selector has no braces of its own
		// (a block takes an outer arm, a `switch` the `elseSwitch` substitution below), so it goes on its own line
		// whatever the placement says. Brace-delimited branches keep their glue, and an `if` without an `else` is no chain.
		final ladderTest: Null<Expr> = buildIfElseLadderTest(bp, opts);
		final policyFlag: Expr = ladderTest == null ? bracketPolicy : macro ($ladderTest ? $nextPat : $bracketPolicy);
		final policyCases: Array<Case> = [
			{ values: [samePat], expr: sameLayoutExpr, guard: null },
			{ values: [nextPat], expr: nextLayoutExpr, guard: null },
			{ values: [fitPat], expr: layouts.fitExpr, guard: null }
		];
		// omega-else-switch: folded into the policy SELECTOR rather than added as two more
		// outer arms. An arm carries a whole layout expression, and `writeHxIfStmtT` is the
		// largest method the writer emits: extra arms there pushed it past the JVM's
		// 16-bit branch offsets, and `jvm-portability` refused the
		// class with `Expecting a stackmap frame at branch target -1728`. As a substitution
		// on the policy value the same decision costs one ternary over two enum constants.
		// A `switch` body matches neither the block-ctor arms nor the `IfStmt` one, so it
		// still reaches this switch exactly as the prepended arms intended.
		// A `switch` branch glues to its keyword only while every branch of its chain is brace-delimited; one brace-less
		// branch ladders it like any other body, through `policyFlag`, which the ladder test has already made `Next`.
		final tests: ElseSwitchTests = buildElseSwitchTests(bp, opts);
		final esSame: Null<Expr> = tests.same;
		final esNext: Null<Expr> = tests.next;
		final switchLadderTest: Null<Expr> = buildSwitchBranchLadderTest(bp, opts);
		final sameGlue: Null<Expr> = esSame == null || switchLadderTest == null ? esSame : macro ($esSame && !$switchLadderTest);
		final elseSwitchPolicy: Expr = sameGlue == null
			? policyFlag
			: macro (if ($sameGlue)
				$samePat
			else if ($esNext)
				$nextPat
			else
				$policyFlag);
		final policySwitch: Expr = { expr: ESwitch(elseSwitchPolicy, policyCases, sameLayoutExpr), pos: Context.currentPos() };
		final outerCases: Array<Case> = [];
		if (ifStmtPattern != null) {
			final kpPath: Array<String> = ['anyparse', 'format', 'KeywordPlacement'];
			final kpNextPat: Expr = MacroStringTools.toFieldExpr(kpPath.concat(['Next']));
			final elseIfCases: Array<Case> = [{ values: [kpNextPat], expr: nextLayoutExpr, guard: null }];
			// omega-elseif-comment-reflow: the glued arm is the ONE place the knob
			// acts - `layouts.elseIfSameLayoutExpr` is `sameLayoutExpr` itself
			// off-path, and the gated variant on it.
			final elseIfSwitch: Expr = {
				expr: ESwitch(macro opt.elseIf, elseIfCases, layouts.elseIfSameLayoutExpr),
				pos: Context.currentPos()
			};
			outerCases.push({ values: [ifStmtPattern], expr: elseIfSwitch, guard: null });
		}
		if (blockSplit.untagged.length > 0) outerCases.push({ values: blockSplit.untagged, expr: sameLayoutExpr, guard: null });
		if (blockSplit.tagged.length > 0) outerCases.push({ values: blockSplit.tagged, expr: blockLayoutExpr, guard: null });
		if (outerCases.length == 0) return policySwitch;
		outerCases.push({ values: [macro _], expr: policySwitch, guard: null });
		return { expr: ESwitch(bodyValueExpr, outerCases, null), pos: Context.currentPos() };
	}

	/** The runtime test "is `value` built by one of `patterns`" — constant `false` for an empty list. */
	private static function isOneOfCtors(value: Expr, patterns: Array<Expr>): Expr {
		return patterns.length == 0
			? macro false
			: { expr: ESwitch(value, [{ values: patterns, expr: macro true, guard: null }], macro false), pos: Context.currentPos() };
	}

	/**
	 * Wrap the core body Expr with the after-trail / before-leading comment
	 * forced-Next-layout (ω-issue-316-then-trail / ω-556-then-body-leading-
	 * comment). Returns `coreWrapExpr` unchanged when neither slot was
	 * forwarded.
	 *
	 * The forced-Next layout nests the body one level in - right for a BARE
	 * body (`if (c) // n` + newline + `resize(1);`), wrong for a BLOCK body,
	 * which already owns its interior indent through its own `{ }` Nest and
	 * so would be pushed a whole level right. `blockSplit` carries the body
	 * enum's block-ctor patterns (the same ones `bodyPolicyWrap` routes to
	 * `blockLayoutExpr`), which selects the un-nested arm - the shape the
	 * fork emits for `} else // comment` + newline `{`.
	 */
	private static function wrapBodyAfterTrail(
		opts: WriterLowering.WrapBodyOpts, coreWrapExpr: Expr, writeCall: Expr, isBlockBodyExpr: Expr
	): Expr {
		final afterTrailExpr: Null<Expr> = opts.afterTrailExpr;
		final beforeLeadingExpr: Null<Expr> = opts.beforeLeadingExpr;
		if (afterTrailExpr == null && beforeLeadingExpr == null) return coreWrapExpr;
		// Runtime guard: fire the forced Next-layout iff there is an
		// after-trail comment OR at least one own-line leading comment.
		final afterTrailRt: Expr = afterTrailExpr ?? macro null;
		final beforeLeadingRt: Expr = beforeLeadingExpr ?? macro ([]: Array<String>);
		return headGapCommentsWrap(afterTrailRt, beforeLeadingRt, isBlockBodyExpr, coreWrapExpr, writeCall);
	}

	/**
	 * The head→body gap with its captured comments — the one cuddled to the head (`afterTrail`, verbatim) and the
	 * own-line run (`beforeLeading`). With both empty it is `core`, the field's own layout; a comment forces the body
	 * onto a line of its own, one indent step in unless it opens with `{` (`isBlockBody`), which keeps the head's column.
	 * Under `opt.leftCurlyBeforeHeadComment` a line comment cuddled to the head of a block body goes into `core` after the
	 * brace instead, where `HeadCommentIntoBody` finds a place for it. Needs a `_cols` binding in scope.
	 */
	private static function headGapCommentsWrap(
		afterTrail: Expr, beforeLeading: Expr, isBlockBody: Expr, core: Expr, writeCall: Expr
	): Expr {
		return macro {
			final _at556: Null<String> = $afterTrail;
			final _bl556: Array<String> = $beforeLeading;
			final _core556: Null<anyparse.core.Doc> = _bl556.length == 0
				&& (_at556 == null || opt.leftCurlyBeforeHeadComment && $isBlockBody)
				? $core : null;
			final _glued556: Null<anyparse.core.Doc> = _core556 == null || _at556 == null
				? _core556 : anyparse.format.HeadCommentIntoBody.insert(trailingCommentDocVerbatim(_at556, opt), _core556);
			if (_glued556 != null) {
				_glued556;
			} else {
				final _outer556: Array<anyparse.core.Doc> = [];
				if (_at556 != null) _outer556.push(trailingCommentDocVerbatim(_at556, opt));
				final _inner556: Array<anyparse.core.Doc> = [_dhl()];
				for (_ci556 in 0..._bl556.length) {
					_inner556.push(leadingCommentDocRun(_bl556, _ci556, opt));
					_inner556.push(_dhl());
				}
				_inner556.push($writeCall);
				final _body556: anyparse.core.Doc = _dc(_inner556);
				_outer556.push($isBlockBody ? _body556 : _dn(_cols, _body556));
				_dc(_outer556);
			}
		};
	}

	/**
	 * Wrap the body Expr with the ω-issue-168 Allman-indent-for-ctor override
	 * (`@:fmt(bodyAllmanIndentForCtor(...))`). Returns `wrapExpr` unchanged
	 * when no args.
	 */
	private static function wrapBodyAllman(
		opts: WriterLowering.WrapBodyOpts, wrapExpr: Expr, writeCall: Expr, glueLayoutExpr: Expr, optFlag: Expr
	): Expr {
		final bodyAllmanIndentArgs: Null<Array<String>> = opts.bodyAllmanIndentArgs;
		final bodyValueExpr: Expr = opts.bodyValueExpr;
		if (bodyAllmanIndentArgs == null) return wrapExpr;
		if (bodyAllmanIndentArgs.length != 2 && bodyAllmanIndentArgs.length != 3)
			Context.fatalError(
				'WriterLowering: bodyPolicyWrap bodyAllmanIndentArgs requires (ctorName, optField[, glueField]), got '
				+ '${bodyAllmanIndentArgs.length} args',
				Context.currentPos()
			);
		final ctorName: String = bodyAllmanIndentArgs[0];
		final optAccess: Expr = optFieldAccess(bodyAllmanIndentArgs[1]);
		// The probe reads the body `bodyPolicyWrap` already bound, so it costs no second write;
		// it is taken only for the ctor it applies to, since a non-null probe is what routes
		// the layout through `BodyAllman.gluedLayout`.
		// A matching body with no forced hardline may still break by width where the policy
		// glued it; `BodyAllman.gluedLayout` makes that break and the Allman move one verdict.
		final allmanExpr: Expr = macro {
			final _bodyForAllman: Null<anyparse.core.Doc> = $optAccess && Type.enumConstructor($bodyValueExpr) == $v{ctorName}
				? $writeCall : null;
			if (_bodyForAllman != null && anyparse.format.wrap.WrapList.flatLength(_bodyForAllman) == -1) {
				_dn(_cols, _dc([_dhl(), _bodyForAllman]));
			} else {
				final _layoutForAllman: anyparse.core.Doc = $wrapExpr;
				_bodyForAllman == null ? _layoutForAllman : anyparse.format.BodyAllman.gluedLayout(_cols, _layoutForAllman);
			}
		};
		if (bodyAllmanIndentArgs.length == 2) return allmanExpr;
		// The optional third argument names a Bool knob under which a matching body takes the glued placement, so `{` stays on
		// the header line and the literal breaks in place, unless the body's policy is `FitLine` and it renders flat on the
		// line below the head: there the measured placement moves it before the head's own call wraps. `glueLayoutExpr` already
		// yields to a head-gap comment, which forces the next-line layout there as on every other placement.
		final glueAccess: Expr = optFieldAccess(bodyAllmanIndentArgs[2]);
		return macro if ($glueAccess && Type.enumConstructor($bodyValueExpr) == $v{ctorName}) {
			final _glueFlatWidth: Int = anyparse.format.wrap.WrapList.flatLength($writeCall);
			_glueFlatWidth == -1 || opt.lineWidth <= 0 || $optFlag != anyparse.format.BodyPolicy.FitLine
				? $glueLayoutExpr
				: anyparse.core.Doc.IfArrowContinuationFits(_cols, _glueFlatWidth, opt.lineWidth + 1, $glueLayoutExpr, $allmanExpr);
		} else $allmanExpr;
	}

	/**
	 * Wrap the body Expr with the ω-fnbody-meta-block-glue override — a
	 * meta-wrapped block body (`@:meta { … }`) routes to the glued
	 * `sameLayoutExpr`. Returns `finalWrapExpr` unchanged when no args.
	 *
	 */
	private static function wrapBodyMetaBlockGlue(opts: WriterLowering.WrapBodyOpts, finalWrapExpr: Expr, sameLayoutExpr: Expr): Expr {
		final metaBlockGlueArgs: Null<Array<String>> = opts.metaBlockGlueArgs;
		final bodyValueExpr: Expr = opts.bodyValueExpr;
		if (metaBlockGlueArgs == null) return finalWrapExpr;
		if (metaBlockGlueArgs.length != 3)
			Context.fatalError(
				'WriterLowering: bodyPolicyWrap metaBlockGlueArgs requires (exprBodyCtor, metaCtor, blockCtor), got '
				+ '${metaBlockGlueArgs.length} args',
				Context.currentPos()
			);
		final exprBodyCtor: String = metaBlockGlueArgs[0];
		final metaCtor: String = metaBlockGlueArgs[1];
		final blockCtor: String = metaBlockGlueArgs[2];
		return macro {
			final _mbgIsMetaBlock: Bool = if (Type.enumConstructor($bodyValueExpr) != $v{exprBodyCtor}) {
				false;
			} else {
				var _mbgInner: Dynamic = Type.enumParameters($bodyValueExpr)[0];
				var _mbgSawMeta: Bool = false;
				while (Type.enumConstructor(_mbgInner) == $v{metaCtor}) {
					_mbgSawMeta = true;
					_mbgInner = Reflect.field(Type.enumParameters(_mbgInner)[0], 'expr');
				}
				_mbgSawMeta && Type.enumConstructor(_mbgInner) == $v{blockCtor};
			};
			_mbgIsMetaBlock ? $sameLayoutExpr : $finalWrapExpr;
		};
	}

	/**
	 * Build the ω-loop-body-if-else-next TEST — `opt.<flag> && <shape probe>` — for
	 * `buildBodyCoreWrap` to substitute `BodyPolicy.Next` with: a loop body that is
	 * an `if` carrying an `else` takes the `Next` placement whatever `forBody` /
	 * `whileBody` / `doWhileBody` said.
	 *
	 * The names arrive declaratively from `@:fmt(loopBodyIfElseNext('<optField>',
	 * '<ifCtor>', '<elseField>'[, '<wrapperCtor>']))` so the macro stays
	 * format-neutral, and the shape question itself is asked at runtime by
	 * `anyparse.format.LoopBodyShape.isIfWithElse` — the body value is a
	 * trivia-synthesised enum, which no non-macro module may name.
	 *
	 * The gate looks at the CHILD's shape, not at a sibling field, and that is
	 * the whole difference from `fitLineIfWithElse`: an `if` WITHOUT an `else`
	 * keeps gluing to the loop header, because `for (x in xs) if (c) f(x);` is a
	 * deliberate idiom. A body policy cannot express that distinction —
	 * `forBody: next` moves the guard idiom under the header too, which is why
	 * this is a knob and not a config value.
	 *
	 * Returns `null` when no args (every non-loop body field), which leaves
	 * every placement reading the raw config value.
	 */
	private static function buildLoopBodyIfElseTest(opts: WriterLowering.WrapBodyOpts): Null<Expr> {
		final args: Null<Array<String>> = opts.loopBodyIfElseArgs;
		if (args == null) return null;
		// The substitution is read by `buildBodyCoreWrap`'s policy switch, which an
		// `elseIf` field never reaches - its `ifStmtPattern` arm intercepts an `IfStmt`
		// body first. No grammar pairs the two tags today (`elseIf` sits on
		// `HxIfStmt.elseBody` / `HxIfExpr.elseBranch`, neither a loop body); refuse the
		// pairing at compile time rather than let a later one go silently inert.
		if (opts.hasElseIf)
			Context.fatalError(
				'WriterLowering: bodyPolicyWrap loopBodyIfElseNext is not composable with elseIf on one field - the elseIf arm'
				+ ' intercepts the body before the policy switch reads the substitution',
				Context.currentPos()
			);
		if (args.length != 3 && args.length != 4)
			Context.fatalError(
				'WriterLowering: bodyPolicyWrap loopBodyIfElseArgs requires (optField, ifCtor, elseField[, wrapperCtor]), got '
				+ '${args.length} args',
				Context.currentPos()
			);
		final flagAccess: Expr = { expr: EField(macro opt, args[0]), pos: Context.currentPos() };
		final shapeProbe: Expr = ifWithElseProbe(opts.bodyValueExpr, args[1], args[2], args.length == 4 ? args[3] : null);
		return macro $flagAccess && $shapeProbe;
	}

	/**
	 * Wrap a body Expr in the conditional value-expr `Nest(_cols, body)` per
	 * `@:fmt(indentValueIfCtor('<ctor>', '<optField>'))` — the ω-issue-257
	 * return-same-indent-value-expr / ω-value-if-block-body-no-indent rule.
	 * Returns `bodyExpr` unchanged when `ifExprIndentArgs` is null.
	 */
	private static function wrapIfExprNest(bodyExpr: Expr, ifExprIndentArgs: Null<Array<String>>, bodyValueExpr: Expr): Expr {
		if (ifExprIndentArgs == null) return bodyExpr;
		final ifCtorName: String = ifExprIndentArgs[0];
		final ifOptAccess: Expr = optFieldAccess(ifExprIndentArgs[1]);
		// ω-value-if-block-body-no-indent: a value-position `if (…) { … }`
		// whose then-branch is a real `BlockExpr` already owns its body indent
		// via the block's `{ }` Nest. Mirror the fork `Indenter`
		// `case Kwd(KwdIf): … case Block: continue;` arm — a block-typed if-body
		// makes the indenter SKIP the value-expr indent step (before the
		// knob/field-level check). The then-branch lives at
		// `Reflect.field(enumParameters(value)[0], 'thenBranch')` (same
		// `enumParameters[0]` + `Reflect.field` descent as the `metaBlockGlue`
		// precedent); Trivia mode wraps it in `Trivial<HxExpr>` (unwrap via
		// `node`), Plain mode holds the raw enum. Gated on `ifCtorName ==
		// 'IfExpr'` so non-if entries stay byte-identical.
		return macro {
			final _bIfn: anyparse.core.Doc = $bodyExpr;
			var _ifBlockBody: Bool = false;
			if ($v{ifCtorName} == 'IfExpr' && Type.enumConstructor($bodyValueExpr) == 'IfExpr') {
				var _then: Dynamic = Reflect.field(Type.enumParameters($bodyValueExpr)[0], 'thenBranch');
				if (Reflect.hasField(_then, 'node')) _then = Reflect.field(_then, 'node');
				_ifBlockBody = Type.enumConstructor(_then) == 'BlockExpr';
			}
			$ifOptAccess && Type.enumConstructor($bodyValueExpr) == $v{ifCtorName} && !_ifBlockBody ? _dn(_cols, _bIfn) : _bIfn;
		};
	}

	/**
	 * The gap before a body at an `arrowValueIfReflowSite`: a soft `Line(" ")` the enclosing `Group`
	 * may flatten, or the bare `Line("\n")` every other site keeps.
	 *
	 * The soft form is additionally refused at RUNTIME for a body that already breaks
	 * (`WrapList.flatLength(body) < 0`) -- a block, a `switch`, a multi-line literal. Such a chain can
	 * never be one line, so softening buys nothing and costs the layout the policy gives it: the
	 * construct would glue to the `if` / `else` head and the author"s vertical shape would be gone.
	 * The predicate is the one `measureItems` and `arrowBodyIsBrokenIfElse` already ask, and it reads
	 * the BUILT doc, so it covers every construct without enumerating ctor names.
	 */
	private static function valueIfGapExpr(softGap: Bool, bodyRef: Expr): Expr {
		return softGap ? macro (_vifFit && anyparse.format.wrap.WrapList.flatLength($bodyRef) >= 0 ? _dl() : _dhl()) : macro _dhl();
	}

	/**
	 * ω-issue-316-curly-both — parallel to `collectBlockCtorPatterns`, but
	 * partitions the block-ctor branches by whether the branch carries a
	 * `@:fmt(leftCurly)` flag. Consumed by `bodyPolicyWrap` so block-ctor
	 * bodies (`BlockStmt(_)`) can honour `opt.leftCurly:BracePlacement`
	 * at the body-placement override — tagged patterns emit a
	 * leftCurly-aware separator, untagged patterns fall back to the
	 * pre-slice single-space layout.
	 *
	 * ω-issue-303-array-comprehension — only genuine curly-brace block
	 * bodies (`{ … }`, lead `{`) are partitioned here. Bracket-delimited
	 * list ctors (`[ … ]`, lead `[` — `HxExpr.ArrayExpr`, incl. array
	 * comprehensions `[for (x in xs) …]`) match `isBlockCtorBranch`'s
	 * shape (lead + trail + single `Star`) but are VALUE expressions, not
	 * block bodies: they must obey the resolved body policy
	 * (`returnBody` / `returnBodySingleLine`), not the unconditional
	 * keyword-glue the block-split override forces. Excluding them here
	 * lets `bodyPolicyWrap`'s `bodySwitch` fall through to the policy
	 * switch — mirroring fork `MarkSameLine.shouldReturnBeSameLine`, which
	 * routes a single-line `return [for …];` value to
	 * `sameLine.returnBodySingleLine` instead of force-gluing it. The
	 * single-vs-multi-line distinction is handled downstream by the
	 * policy's own layout (`Same` width-probe / `Next` break / `FitLine` fit test), so no source-line probe is needed at this point.
	 */
	private static function collectBlockCtorPatternsByLeftCurly(
		bp: BodyPolicyCtx, bodyTypePath: String
	): { tagged: Array<Expr>, untagged: Array<Expr> } {
		final rule: Null<ShapeNode> = bp.shape.rules[bodyTypePath];
		if (rule == null || rule.kind != Alt) return { tagged: [], untagged: [] };
		final tagged: Array<Expr> = [];
		final untagged: Array<Expr> = [];
		for (branch in rule.children) if (isCurlyBlockCtorBranch(branch)) {
			final pattern: Expr = bp.branchCtorPattern(bodyTypePath, branch);
			if (branch.fmtHasFlag('leftCurly'))
				tagged.push(pattern);
			else
				untagged.push(pattern);
		}
		return { tagged: tagged, untagged: untagged };
	}

	/**
	 * `e` with every occurrence of the body value's expression OBJECT replaced by a read of `_bpVal`.
	 * A caller splices the one value expression it built into the write and the head-gap reads, so
	 * identity finds exactly those splices; each reads the same `value` and `opt` the hoisted local
	 * was computed from.
	 */
	private static function readBodyValueLocal(e: Expr, bodyValue: Expr): Expr {
		return e == bodyValue ? macro _bpVal : haxe.macro.ExprTools.map(e, sub -> readBodyValueLocal(sub, bodyValue));
	}

	/**
	 * The layout Expr `inner` over the local `_body`, offered once per object-literal break in that body (`BodyFit.offerLiteralBreaks`).
	 */
	private static function offeringLiteralBreaks(inner: Expr): Expr {
		return macro anyparse.format.BodyFit.offerLiteralBreaks(_body, _body -> $inner);
	}

	/**
	 * A comment captured after the body's keyword cannot share a line with a glued body, so the
	 * `FitLine` layout yields to the `Next` one whenever a kw-trivia slot holds one — the same
	 * answer `kwSameLayoutDoc` gives under `Same`. Without it the fit layout never reads the slots
	 * and the comment is lost.
	 */
	private static function fitYieldsToKwComments(
		opts: WriterLowering.WrapBodyOpts, shared: WriterLowering.BodyWrapShared, fitExpr: Expr, nextLayoutExpr: Expr
	): Expr {
		final afterKwExpr: Null<Expr> = opts.afterKwExpr;
		final kwLeadingExpr: Null<Expr> = opts.kwLeadingExpr;
		return !shared.hasKwSlots || afterKwExpr == null || kwLeadingExpr == null
			? fitExpr : macro $afterKwExpr == null && $kwLeadingExpr.length == 0 ? $fitExpr : $nextLayoutExpr;
	}

	/**
	 * The kw→body separator of a site carrying kw-trivia slots. Empty slots take `emptySep`, the
	 * separator the site writes without slots, so a `kwPolicy` knob is still consulted there; a
	 * captured comment goes through `kwGapDoc`. A null `emptySep` sends both through `kwGapDoc`.
	 */
	private static function kwSlotSep(opts: WriterLowering.WrapBodyOpts, nextCurly: Expr, emptySep: Null<Expr>): Expr {
		final afterKwExpr: Null<Expr> = opts.afterKwExpr;
		final kwLeadingExpr: Null<Expr> = opts.kwLeadingExpr;
		final gap: Expr = macro kwGapDoc($afterKwExpr, $kwLeadingExpr, _cols, $nextCurly, opt);
		return emptySep == null ? gap : macro ($afterKwExpr == null && $kwLeadingExpr.length == 0 ? $emptySep : $gap);
	}

	/**
	 * The runtime test that a body of `@:fmt(ifElseLadder)` belongs to an `if` / `else` chain of statements: its own `if` has
	 * an `else` (`ladderElseFieldName`), or it is an `else if` link (`opt._inElseIfBranch`), or, under
	 * `@:fmt(nestedIfElseLadder('<ifCtor>'))`, the body is itself an `if` with an `else`, whose `else` would otherwise sit in
	 * the enclosing head's column and read as its branch. A field with an expression-position
	 * knob (`exprFlagName`) also asks `ifElseLadderStatementTest` whether the `if` stands as a statement here; where it
	 * yields a value the expression knob places it. Null on any other body field.
	 */
	private static function buildIfElseLadderTest(bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts): Null<Expr> {
		final elseFieldName: Null<String> = opts.ladderElseFieldName;
		if (opts.ifElseLadder != true || elseFieldName == null) return null;
		final elseAccess: Expr = { expr: EField(macro value, elseFieldName), pos: Context.currentPos() };
		final ownChain: Expr = macro ($elseAccess != null || opt._inElseIfBranch);
		final nestedIfCtor: Null<String> = opts.nestedIfCtor;
		final inChain: Expr = if (nestedIfCtor == null) {
			ownChain;
		} else {
			final nestedChain: Expr = ifWithElseProbe(opts.bodyValueExpr, nestedIfCtor, elseFieldName, null);
			macro ($ownChain || $nestedChain);
		};
		if (opts.exprFlagName == null) return inChain;
		final statement: Expr = ifElseLadderStatementTest(opts.exprIfElseLadder == true);
		final plain: Null<Expr> = plainValueChainProbe(bp.shape, bp.ctx, opts.plainValueIfArgs);
		return plain == null ? macro ($statement && $inChain) : macro ($statement && $inChain && !$plain);
	}

	/**
	 * The runtime test that a `switch` branch of a ladder chain must leave its keyword's line: the body's `if` is a ladder
	 * (`buildIfElseLadderTest`) and a branch of its whole chain is none of `@:fmt(ifElseLadder('<ifCtor>', '<thenField>',
	 * '<bracedCtor>'…))`'s braced ctors — from this head down (`ladderHeadBareTest`) or above it, as the head that marked
	 * this `else if` link recorded (`opt._ladderChainBare`). The body selector and the then-branch close both read it, so
	 * the `else` after a laddered `switch` never cuddles its `}`. Null on a field whose `ifElseLadder` names nothing.
	 */
	private static function buildSwitchBranchLadderTest(bp: BodyPolicyCtx, opts: WriterLowering.WrapBodyOpts): Null<Expr> {
		final ladderTest: Null<Expr> = buildIfElseLadderTest(bp, opts);
		final bare: Null<Expr> = ladderHeadBareTest(opts.ladderBranchArgs, opts.ladderElseFieldName, opts.ladderWrittenBareExpr);
		return ladderTest == null || bare == null ? null : macro ($ladderTest && (opt._ladderChainBare || $bare));
	}

	/**
	 * The one answer to "does the `if` chain from this head down hold a brace-less branch" for the ladder, as a runtime
	 * test over the `if` struct `value`: a branch none of `@:fmt(ifElseLadder('<ifCtor>', '<thenField>', '<bracedCtor>'…))`'s
	 * braced ctors names, read as written when the writer de-braces branches (`writtenBare`). Null when the field's
	 * `ifElseLadder` names no braced ctor or the `if` has no else field.
	 */
	private static function ladderHeadBareTest(
		args: Null<Array<String>>, elseFieldName: Null<String>, writtenBare: Null<Expr>
	): Null<Expr> {
		if (args == null || args.length <= LADDER_BRACED_ARG || elseFieldName == null) return null;
		final braced: Array<String> = args.slice(LADDER_BRACED_ARG);
		return writtenBare
			?? macro anyparse.format.LoopBodyShape.headHasBareBranch(value, $v{args[0]}, $v{args[1]}, $v{elseFieldName}, $v{braced});
	}

	/**
	 * The one answer to "does this `if` stand as a statement" for the if/else ladder. A statement `if` does outside
	 * expression position and wherever `opt._statementFrame` overrides a force-propagated frame. An expression `if`
	 * (`@:fmt(exprIfElseLadder)`) does only where `_statementFrame` says so outside expression position: an unset frame
	 * is no evidence for it, since a condition or an operand leaves the frame unset too.
	 */
	private static function ifElseLadderStatementTest(expressionIf: Bool): Expr {
		return expressionIf ? macro (!opt._inExprPosition && opt._statementFrame) : macro (!opt._inExprPosition || opt._statementFrame);
	}

	/**
	 * The `@:fmt(statementIfBody(ifCtor, thenField, elseField, wrapperCtor, bracedCtor…, loop:<Ctor>.<field>…))`
	 * placement TEST: a function body
	 * that is an `if` owning an `else` with a brace-less branch is a statement ladder, so `buildBodyCoreWrap`
	 * substitutes `Next` for whatever placement the body knob chose, as the loop-body substitution does. A chain whose
	 * every branch is braced keeps the knob's placement. Null when the field carries no such names.
	 */
	private static function buildStatementIfBodyNextTest(opts: WriterLowering.WrapBodyOpts): Null<Expr> {
		final args: Null<Array<String>> = opts.statementIfBodyArgs;
		if (args == null) return null;
		final tail: Expr = statementIfBodyTail(opts.bodyValueExpr, args);
		final withElse: Expr = ifWithElseProbe(tail, args[0], args[2], null);
		final braced: Array<String> = statementIfBodyNames(args, false);
		final bare: Expr = macro anyparse.format.LoopBodyShape.hasBareBranch($tail, $v{args[0]}, $v{args[1]}, $v{args[2]}, $v{braced});
		return macro $withElse && $bare;
	}

	/**
	 * The statement `@:fmt(statementIfBody(...))` asks about, as a runtime expression over the body `value`: the body
	 * unwrapped by `wrapperCtor`, then looked through every `loop:<Ctor>.<field>` loop it names, so `function() for (…) if
	 * (c) a(); else b();` is asked about its `if`.
	 */
	private static function statementIfBodyTail(value: Expr, args: Array<String>): Expr {
		final wrapperCtor: Null<String> = statementIfBodyWrapper(args);
		final loops: Array<String> = statementIfBodyNames(args, true);
		return macro anyparse.format.LoopBodyShape.statementTail($value, $v{wrapperCtor}, $v{loops});
	}

	/**
	 * The names of `@:fmt(statementIfBody(...))` after the wrapper ctor: the `loop:<Ctor>.<field>` ones, the tag stripped,
	 * when `loops` is set, else the untagged braced ctors.
	 */
	private static function statementIfBodyNames(args: Array<String>, loops: Bool): Array<String> {
		final names: Array<String> = [];
		for (arg in args.slice(STATEMENT_IF_BRACED_ARG)) {
			final isLoop: Bool = arg.substr(0, STATEMENT_IF_LOOP_TAG.length) == STATEMENT_IF_LOOP_TAG;
			if (isLoop == loops) names.push(isLoop ? arg.substr(STATEMENT_IF_LOOP_TAG.length) : arg);
		}
		return names;
	}

	/** The `wrapperCtor` of `@:fmt(statementIfBody(...))` names, null when it is empty (the body is the `if` itself). */
	private static function statementIfBodyWrapper(args: Array<String>): Null<String> {
		return args[3] == '' ? null : args[3];
	}

	/** The runtime `LoopBodyShape.isIfWithElse` probe of `value`, with the one-level `wrapperCtor` unwrap when given. */
	private static function ifWithElseProbe(value: Expr, ifCtor: String, elseField: String, wrapperCtor: Null<String>): Expr {
		return wrapperCtor == null
			? macro anyparse.format.LoopBodyShape.isIfWithElse($value, $v{ifCtor}, $v{elseField})
			: macro anyparse.format.LoopBodyShape.isIfWithElse($value, $v{ifCtor}, $v{elseField}, $v{wrapperCtor});
	}

	/**
	 * `layout` with `_bpBody` and `_bpAfterKw` bound for it at a kw-trivia site whose body can be a block: the line comment
	 * the after-keyword slot `kwSlot` holds is written inside the body where `HeadCommentIntoBody` finds a place for it, and
	 * `_bpAfterKw` then no longer holds it, so every layout writes the body as if the source had put the comment there.
	 */
	private static function bindHuggedKwComment(kwSlot: Expr, kwLeading: Expr, writtenBody: Expr, isBlockBody: Expr, layout: Expr): Expr {
		return macro {
			final _bpWritten: anyparse.core.Doc = $writtenBody;
			final _bpKwSlot: Null<String> = $kwSlot;
			final _bpHugged: Null<anyparse.core.Doc> = opt.leftCurlyBeforeHeadComment
				&& opt.leftCurly != anyparse.format.BracePlacement.Next && $kwLeading.length == 0 && $isBlockBody && _bpKwSlot != null
				? anyparse.format.HeadCommentIntoBody.insert(trailingCommentDocVerbatim(_bpKwSlot, opt), _bpWritten) : null;
			final _bpBody: anyparse.core.Doc = _bpHugged ?? _bpWritten;
			final _bpAfterKw: Null<String> = _bpHugged == null ? _bpKwSlot : null;
			$layout;
		};
	}

}
#end
