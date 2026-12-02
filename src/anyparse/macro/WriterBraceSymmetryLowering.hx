package anyparse.macro;

#if macro
import anyparse.core.LoweringCtx;
import anyparse.core.ShapeTree;
import haxe.macro.Context;
import haxe.macro.Expr;
import haxe.macro.MacroStringTools;

using Lambda;
using anyparse.macro.MetaInspect;

/**
 * The build state the brace-symmetry family reads, bundled once per
 * `WriterLowering` instance.
 *
 * Two data fields — `shape` for the rule lookups that resolve a block's element
 * type, `ctx` for the trivia gate every member opens with — and three shape-name
 * helpers that stayed in `WriterLowering` because most of their callers did.
 * The bundle IS the dependency surface: a member here that needs something else
 * has to widen this literal, which is one visible edit in that constructor.
 */
typedef BraceSymmetryCtx = {
	final shape: ShapeBuilder.ShapeResult;
	final ctx: LoweringCtx;
	final findCtorPattern: (bodyTypePath: String, ctorName: String) -> Null<Expr>;
	final isTriviaBearing: (refName: String) -> Bool;
	final ruleCtorPath: (typePath: String, ctor: String) -> Array<String>;
}

/**
 * Pass 3W — whether a branch must mirror its sibling's braces, and what the
 * mirror emits.
 *
 * `SingleStmtBraces` gate 7 says a de-braced branch keeps its braces when
 * its sibling kept them. Answering that at emit time needs two things the
 * grammar knows and the runtime does not: WHICH sibling is the counterpart
 * (`findThenSiblingAccess` finds the mandatory `dropSingleStmtBraces` field
 * of the same struct) and WHAT the symmetry test is for a VALUE-position
 * branch (`valueBraceSymmetryProbe` builds the
 * `SingleStmtBraces.symmetryNeedsValueWrap` call from the
 * `@:fmt(valueBraceSymmetry)` args). `fitGroupExpr` is the grouping the
 * mirrored branch renders under, and `foldSsbTrailingComment` folds the
 * de-braced statement's own trailing comment back into that group so it
 * enters the fit measurement rather than trailing the closing brace.
 *
 * Those four are pure functions of their arguments, and they were the whole of
 * this module to begin with. What joined them is the STATE-CARRYING half of the
 * same question — the twelve members that decide whether a body de-braces at all,
 * and
 * what the mirror wraps it back into:
 *
 *  - `deBraceBodyAccess`, the entry: it substitutes a `@:fmt(dropSingleStmtBraces)`
 *    body field's runtime value with the unwrapped statement and hands back the two
 *    side channels its gates feed;
 *  - `valueBraceSymmetry{Wrap,StmtPath,TrailDrop}`, the VALUE-position mirror;
 *  - `try{Brace,CatchesBrace}SymmetryWrap`, the `try` / `catch` mirror;
 *  - `build{ThenSiblingKeeps,ElseChainSuppress}Expr` and `wrapElseChainSuppress`,
 *    the if/else CHAIN symmetry;
 *  - `starElementTypePath`, `seqFieldRefTarget` and `blockElemLift`, the rule
 *    lookups that answer "what type does this block hold one of", reached from
 *    nowhere else.
 *
 * Those twelve read build state, so unlike the first four they are not free to
 * move: each takes a `BraceSymmetryCtx` bundle (below), built once in
 * `WriterLowering`'s constructor and passed as the first argument. The price is
 * the call sites there; why this family moved and its neighbours did not is in
 * `WriterLowering`'s own doc.
 *
 * `VALUE_BRACE_SYMMETRY_MIN_ARGS` came with them — both its readers are here now,
 * which is what let the class-level `@:access(anyparse.macro.WriterLowering)` go.
 */
final class WriterBraceSymmetryLowering {

	/** `@:fmt(valueBraceSymmetry)` required args (siblingField, blockCtor, stmtCtor); any further ones are skip-ctors. */
	private static inline final VALUE_BRACE_SYMMETRY_MIN_ARGS: Int = 3;

	/**
	 * The body-field flag that opts a construct into de-bracing, read at the four gates that
	 * must agree on ONE answer — the sibling probe, both chain-suppress halves, and the
	 * substitution itself. A site spelling it differently would de-brace a body whose sibling
	 * the chain never consulted.
	 */
	private static final DROP_SINGLE_STMT_BRACES: String = 'dropSingleStmtBraces';

	/** The value-branch flag that mirrors a sibling's braces; read through `valueMirrors` or its args. */
	private static final VALUE_BRACE_SYMMETRY: String = 'valueBraceSymmetry';

	/**
	 * Locate the mandatory bodyPolicy sibling carrying `dropSingleStmtBraces`
	 * (the then-body) and build its `value.<then>` field-access expr. Shared by
	 * both if/else-body brace-symmetry probes; `null` when there is no such
	 * sibling (a for / while / do body has none).
	 */
	private static function findThenSiblingAccess(node: ShapeNode): Null<{ sibling: ShapeNode, name: String, access: Expr }> {
		final thenSibling: Null<ShapeNode> = node.children.find(
			c -> c.annotations.get(AnnotationKeys.BASE_OPTIONAL) != true && c.fmtHasFlag(DROP_SINGLE_STMT_BRACES)
		);
		final thenName: Null<String> = thenSibling?.annotations.get(AnnotationKeys.BASE_FIELD_NAME);
		return thenSibling == null || thenName == null
			? null
			: { sibling: thenSibling, name: thenName, access: { expr: EField(macro value, thenName), pos: Context.currentPos() } };
	}

	/**
	 * The runtime `symmetryNeedsValueWrap(…)` test for `valueExpr`, built from ONE
	 * reading of the meta's args — the skip-ctor tail included. Both consumers (the
	 * wrap and the `@:trailOpt` drop) go through here, so the skip list cannot be
	 * taught to one of them alone.
	 */
	private static function valueBraceSymmetryProbe(args: Array<String>, valueExpr: Expr): Expr {
		final siblingAccess: Expr = { expr: EField(macro value, args[0]), pos: Context.currentPos() };
		// `$a{…}` in a call-argument position SPLICES its elements as separate arguments — build the
		// array literal itself, so the callee receives ONE `Array<String>`.
		final skipArray: Expr = {
			expr: EArrayDecl([ for (c in args.slice(VALUE_BRACE_SYMMETRY_MIN_ARGS)) macro $v{c} ]),
			pos: Context.currentPos()
		};
		final blockCtor: String = args[1];
		return macro anyparse.format.SingleStmtBraces.symmetryNeedsValueWrap(
			$valueExpr, $siblingAccess, opt.dropSingleStmtBraces || opt.singleStmtBraceSymmetry, $v{blockCtor}, $skipArray
		);
	}

	/**
	 * ω-single-stmt-braces trailing-comment hoist: fold a de-braced single
	 * statement's same-line trailing comment (`ssbTrailCommentExpr`, a runtime
	 * `Null<String>`) after the body's `;` via `foldTrailingIntoBodyGroup`, so it
	 * enters the body's fit/break measurement. Null off the dropSingleStmtBraces
	 * path -> the base writeCall is returned unchanged (byte-inert).
	 */
	private static function foldSsbTrailingComment(base: Expr, ssbTrailCommentExpr: Null<Expr>): Expr {
		return ssbTrailCommentExpr == null
			? base
			: macro {
				final _ssbBodyDoc: anyparse.core.Doc = $base;
				final _ssbTc: Null<String> = $ssbTrailCommentExpr;
				_ssbTc != null ? foldTrailingIntoBodyGroup(_ssbBodyDoc, trailingCommentDocVerbatim(_ssbTc, opt)) : _ssbBodyDoc;
			};
	}

	/**
	 * The construct-level cond-fit group for a body field carrying an optional `else` sibling --
	 * `BodyGroup` with no else, `Group` with one. On a node carrying `@:fmt(arrowValueIfReflow)` the
	 * `Group` arm is additionally suppressed while the value-if re-flow is active (see the call site);
	 * `_vifFit` exists only on such a node, and is false unless its knob is on, so every other struct
	 * is byte-identical. The body is bound to one local before the dispatch, so its generated code is
	 * spliced once rather than once per arm.
	 */
	private static function fitGroupExpr(node: ShapeNode, elseAcc: Expr, grpInner: Expr): Expr {
		final grouped: Expr = node.fmtReadStringArgs('arrowValueIfReflow') == null
			? macro _dg(_fgInner)
			: macro (_vifFit ? _fgInner : _dg(_fgInner));
		return macro {
			final _fgInner: anyparse.core.Doc = $grpInner;
			$elseAcc == null ? _dbg(_fgInner) : $grouped;
		};
	}

	/**
	 * The element type path of the `Star` branch of `typePath`'s `Alt` rule whose ctor is
	 * `ctor` — the type a `{ … }` block holds one of. `null` when the rule is not an `Alt`,
	 * carries no such branch, or the branch is not a single `Star`.
	 */
	private static function starElementTypePath(bs: BraceSymmetryCtx, typePath: String, ctor: String): Null<String> {
		final branch: Null<ShapeNode> = ctorBranch(bs, typePath, ctor);
		if (branch == null) return null;
		final star: Null<ShapeNode> = branch.children.length == 1 && branch.children[0].kind == Star ? branch.children[0] : null;
		return star == null || star.children.length == 0 ? null : star.children[0].annotations.get(AnnotationKeys.BASE_REF);
	}

	/** The branch of `typePath`'s `Alt` rule whose ctor is `ctor`; `null` when the rule is not an `Alt` or has none. */
	private static function ctorBranch(bs: BraceSymmetryCtx, typePath: String, ctor: String): Null<ShapeNode> {
		final rule: Null<ShapeNode> = bs.shape.rules[typePath];
		return rule == null || rule.kind != Alt
			? null
			: rule.children.find(branch -> branch.annotations.get(AnnotationKeys.BASE_CTOR) == ctor);
	}

	/**
	 * The `inner -> <StmtCtor>(inner, <trail>)` lift that raises a wrapped branch EXPRESSION into the
	 * block's statement type. The trail slot is cleared only where the ctor's `@:fmt(liftNoSemi(…))` predicate
	 * says the value ends on its own `}`: written with a `;` a `switch` reads back as the statement plus an empty
	 * one, while a `]`- or value-ended expression without one does not compile.
	 */
	private static function stmtLift(bs: BraceSymmetryCtx, stmtPath: String, stmtCtor: String): Expr {
		final stmtRef: Expr = MacroStringTools.toFieldExpr(bs.ruleCtorPath(stmtPath, stmtCtor));
		final gate: Null<Array<String>> = ctorBranch(bs, stmtPath, stmtCtor)?.fmtReadStringArgs('liftNoSemi');
		final trail: Expr = gate == null || gate.length != 1
			? macro true
			: macro !${AstPredLowering.predCallExpr(bs.shape.root, bs.ctx.trivia, bs.ctx.spans, gate[0], [macro cast _liftInner])};
		return macro (_liftInner -> $stmtRef(cast _liftInner, $trail));
	}

	/**
	 * The ref target of the `Seq` rule `typePath`'s field named `fieldName` — how a
	 * catches-Star element reaches its sibling body field's own type.
	 */
	private static function seqFieldRefTarget(bs: BraceSymmetryCtx, typePath: String, fieldName: String): Null<String> {
		final rule: Null<ShapeNode> = bs.shape.rules[typePath];
		if (rule == null || rule.kind != Seq) return null;
		for (child in rule.children) if (child.kind == Ref && child.annotations.get(AnnotationKeys.BASE_FIELD_NAME) == fieldName)
			return child.annotations.get(AnnotationKeys.BASE_REF);
		return null;
	}

	/**
	 * The `inner -> <StmtCtor>(inner, true)` lift the runtime symmetry helpers call to
	 * re-wrap a de-braced body. `null` when the grammar named no stmt ctor or the block
	 * element type cannot be resolved.
	 */
	private static function blockElemLift(bs: BraceSymmetryCtx, valuePath: Null<String>, blockCtor: String, stmtCtor: Null<String>): Expr {
		if (valuePath == null || stmtCtor == null) return macro null;
		final stmtPath: Null<String> = starElementTypePath(bs, valuePath, blockCtor);
		return stmtPath == null ? macro null : stmtLift(bs, stmtPath, stmtCtor);
	}

	/**
	 * The block-statement type path `@:fmt(valueBraceSymmetry)` wraps into on `child`,
	 * or `null` when the meta is absent, the build is plain, or the field carries no ref.
	 */
	private static function valueBraceSymmetryStmtPath(bs: BraceSymmetryCtx, child: ShapeNode, args: Null<Array<String>>): Null<String> {
		if (args == null || !bs.ctx.trivia) return null;
		if (args.length < VALUE_BRACE_SYMMETRY_MIN_ARGS)
			Context.fatalError(
				'WriterBraceSymmetryLowering: @:fmt(valueBraceSymmetry) expects at least 3 string args (siblingField, blockCtor'
				+ ', stmtCtor, [skipCtor…]), got ${args.length}',
				Context.currentPos()
			);
		final valuePath: Null<String> = child.annotations[AnnotationKeys.BASE_REF];
		return valuePath == null ? null : starElementTypePath(bs, valuePath, args[1]);
	}

	/**
	 * ω-value-brace-symmetry: wrap a VALUE-position branch back into a block when its
	 * sibling kept braces. Byte-inert for every field without `@:fmt(valueBraceSymmetry)`.
	 */
	private static function valueBraceSymmetryWrap(bs: BraceSymmetryCtx, child: ShapeNode, fieldAccess: Expr): Expr {
		final args: Null<Array<String>> = child.fmtReadStringArgs(VALUE_BRACE_SYMMETRY);
		final stmtPath: Null<String> = valueBraceSymmetryStmtPath(bs, child, args);
		if (args == null || stmtPath == null) return fieldAccess;
		final lift: Expr = stmtLift(bs, stmtPath, args[2]);
		final blockCtor: String = args[1];
		final needsWrap: Expr = valueBraceSymmetryProbe(args, macro _vbsVal);
		return macro {
			final _vbsVal = $fieldAccess;
			$needsWrap ? cast anyparse.format.SingleStmtBraces.wrapInBlock(cast _vbsVal, $v{blockCtor}, $lift) : _vbsVal;
		};
	}

	/**
	 * The `@:trailOpt` half of `valueBraceSymmetry`: a branch that the wrap above will
	 * re-block must not also emit its own trail, or the trail lands inside the new braces.
	 */
	private static function valueBraceSymmetryTrailDrop(bs: BraceSymmetryCtx, child: ShapeNode, fieldAccess: Expr, emit: Expr): Expr {
		final args: Null<Array<String>> = child.fmtReadStringArgs(VALUE_BRACE_SYMMETRY);
		if (args == null || valueBraceSymmetryStmtPath(bs, child, args) == null) return emit;
		final needsWrap: Expr = valueBraceSymmetryProbe(args, fieldAccess);
		return macro $needsWrap ? _de() : $emit;
	}

	/**
	 * ω-try-brace-symmetry: a `try` body mirrors its `catch` clauses' braces. Composed onto
	 * the value wrap above — a field carries at most ONE of the two symmetry metas.
	 */
	private static function tryBraceSymmetryWrap(bs: BraceSymmetryCtx, child: ShapeNode, fieldAccess: Expr): Expr {
		final args: Null<Array<String>> = child.fmtReadStringArgs('tryBraceSymmetry');
		if (args == null || !bs.ctx.trivia) return fieldAccess;
		if (args.length < 2)
			Context.fatalError(
				'WriterBraceSymmetryLowering: @:fmt(tryBraceSymmetry) expects at least 2 string args (catchesField, blockCtor'
				+ ', [stmtCtor]), got ${args.length}',
				Context.currentPos()
			);
		final catchesAccess: Expr = { expr: EField(macro value, args[0]), pos: Context.currentPos() };
		final blockCtor: String = args[1];
		final liftExpr: Expr = blockElemLift(bs, child.annotations[AnnotationKeys.BASE_REF], blockCtor, args[2]);
		final deBrace: Bool = child.fmtHasFlag('tryDeBrace');
		return macro {
			var _tbs = $fieldAccess;
			_tbs = cast anyparse.format.SingleStmtBraces.trySymmetryBody(
				_tbs, $catchesAccess, opt.dropSingleStmtBraces, opt.singleStmtBraceSymmetry, opt._ssbSuppress,
				opt.singleStmtLoopBeforeElseBraces, $v{blockCtor}, $v{deBrace}, $liftExpr
			);
			_tbs;
		};
	}

	/**
	 * The catches side of the same mirror — entered from the catches Star rather than from
	 * the body field, so the element type has to be resolved through the Star's own ref.
	 */
	private static function tryCatchesSymmetryWrap(
		bs: BraceSymmetryCtx, starNode: ShapeNode, fieldAccess: Expr, elemRefName: String
	): Expr {
		final args: Null<Array<String>> = starNode.fmtReadStringArgs('tryCatchBraceSymmetry');
		if (args == null || !bs.ctx.trivia) return fieldAccess;
		if (args.length < 2)
			Context.fatalError(
				'WriterBraceSymmetryLowering: @:fmt(tryCatchBraceSymmetry) expects at least 2 string args (bodyField, blockCtor'
				+ ', [stmtCtor]), got ${args.length}',
				Context.currentPos()
			);
		final bodyAccess: Expr = { expr: EField(macro value, args[0]), pos: Context.currentPos() };
		final blockCtor: String = args[1];
		final liftExpr: Expr = blockElemLift(bs, seqFieldRefTarget(bs, elemRefName, args[0]), blockCtor, args[2]);
		final deBrace: Bool = starNode.fmtHasFlag('tryDeBrace');
		final gap: { sameLine: Null<String>, ownLines: Null<String> } = clauseHeadGapSlots(bs, elemRefName, args[0]);
		return macro {
			var _tcs = $fieldAccess;
			_tcs = cast anyparse.format.SingleStmtBraces.trySymmetryCatches(
				_tcs, $bodyAccess, opt.dropSingleStmtBraces, opt.singleStmtBraceSymmetry, opt._ssbSuppress,
				opt.singleStmtLoopBeforeElseBraces, $v{blockCtor}, $v{deBrace}, $liftExpr, $v{gap.sameLine}, $v{gap.ownLines}
			);
			_tcs;
		};
	}

	/**
	 * The names of the head-gap comment slots a catch clause (`clausePath`) grows before its `bodyField`: the after-trail
	 * slot of the field just before it when that field closes on a `@:trail`, and the body's own before-leading run. Each
	 * is `null` when the grammar grows no such slot, so the runtime adoption never reads a field the clause lacks.
	 */
	private static function clauseHeadGapSlots(
		bs: BraceSymmetryCtx, clausePath: String, bodyField: String
	): { sameLine: Null<String>, ownLines: Null<String> } {
		final rule: Null<ShapeNode> = bs.shape.rules[clausePath];
		if (rule == null || rule.kind != Seq || !bs.isTriviaBearing(clausePath)) return { sameLine: null, ownLines: null };
		final i: Int = rule.children.findIndex(c -> c.annotations.get(AnnotationKeys.BASE_FIELD_NAME) == bodyField);
		if (i < 0) return { sameLine: null, ownLines: null };
		final prev: Null<ShapeNode> = i == 0 ? null : rule.children[i - 1];
		final prevName: Null<String> = prev?.annotations.get(AnnotationKeys.BASE_FIELD_NAME);
		return {
			sameLine: prev != null && prevName != null && TriviaPairSlots.isTrailRef(prev)
				? prevName + TriviaTypeSynth.AFTER_TRAIL_SUFFIX
				: null,
			ownLines: TriviaPairSlots.isBareNonFirstRef(rule.children[i], rule) ? bodyField + TriviaTypeSynth.BEFORE_LEADING_SUFFIX : null
		};
	}

	/**
	 * ω-single-stmt-braces gate 7, then-side: does the mandatory then-body sibling keep its
	 * braces? `false` for a struct with no such sibling (a for / while body).
	 */
	private static function buildThenSiblingKeepsProbe(bs: BraceSymmetryCtx, node: ShapeNode, typePath: String): Expr {
		final found: Null<{ sibling: ShapeNode, name: String, access: Expr }> = findThenSiblingAccess(node);
		if (found == null) return macro false;
		final thenAccess: Expr = found.access;
		final trailSlot: String = found.name + TriviaTypeSynth.TRAIL_PRESENT_SUFFIX;
		final thenTrailAccess: Expr = { expr: EField(macro value, trailSlot), pos: Context.currentPos() };
		final thenTrail: Expr = found.sibling.annotations.get(AnnotationKeys.LIT_TRAIL_OPTIONAL) == true && bs.isTriviaBearing(typePath)
			? macro ($thenTrailAccess == true)
			: macro false;
		// The probed sibling IS an if-then-body, so the omega-ssb-wrap arm applies
		// (a bare `if` there renders braced) - pass `isIfThenBody=true`.
		return macro anyparse.format.SingleStmtBraces.keepsBraces(
			$thenAccess, opt.dropSingleStmtBraces, opt.singleStmtBraceSymmetry, opt._ssbSuppress, opt.singleStmtLoopBeforeElseBraces, true,
			$thenTrail, true
		);
	}

	/**
	 * ω-single-stmt-braces CHAIN symmetry, else-side: the runtime expression that decides
	 * whether an `else` branch is mid-chain and must therefore keep its braces.
	 */
	private static function buildElseChainSuppressExpr(bs: BraceSymmetryCtx, node: ShapeNode, child: ShapeNode): Expr {
		if (!bs.ctx.trivia || !child.fmtHasFlag(DROP_SINGLE_STMT_BRACES)) return macro false;
		return findThenSiblingAccess(node) == null
			? macro opt._ssbChainSuppress
			: macro (
				opt._ssbChainSuppress
				|| anyparse.format.SingleStmtBraces.chainForcesBraces(
					value, opt.dropSingleStmtBraces, opt.singleStmtBraceSymmetry, opt._ssbSuppress, opt.singleStmtLoopBeforeElseBraces
				)
			);
	}

	/**
	 * Thread the chain-suppress verdict into the opt handed to a nested `if` — and CLEAR it
	 * for every other ctor, so an `else` holding anything but an `if` starts a fresh chain.
	 */
	private static function wrapElseChainSuppress(
		bs: BraceSymmetryCtx, e: Expr, child: ShapeNode, refName: String, chainSuppressExpr: Expr
	): Expr {
		if (!bs.ctx.trivia || !child.fmtHasFlag(DROP_SINGLE_STMT_BRACES)) return e;
		final ifPat: Null<Expr> = bs.findCtorPattern(refName, 'IfStmt');
		if (ifPat == null) return e;
		final setExpr: Expr = macro _setSsbChainSuppress($e, $chainSuppressExpr, opt);
		final clearExpr: Expr = macro _setSsbChainSuppress($e, false, opt);
		return { expr: ESwitch(macro _optVal, [{ values: [ifPat], expr: setExpr, guard: null }], clearExpr), pos: Context.currentPos() };
	}

	/**
	 * The generated step that moves a body's head-gap comments (`sameLine`, the one cuddled to the head;
	 * `ownLines`, the run on lines of their own) inside the braces the wrap direction gives it, as `_sv = …`
	 * on the substituted body `_sv`; `macro {}` for a field that grows neither slot.
	 */
	private static function adoptHeadGapComments(rawAccess: Expr, sameLine: Null<Expr>, ownLines: Null<Expr>): Expr {
		if (sameLine == null && ownLines == null) return macro {};
		final sameLineArg: Expr = sameLine ?? macro null;
		final ownLinesArg: Expr = ownLines ?? macro null;
		return macro _sv = cast anyparse.format.SingleStmtBraces.adoptHeadGapComments(_sv, $rawAccess, $sameLineArg, $ownLinesArg);
	}

	/**
	 * `adoptHeadGapComments` over a keyword-led body's two slots — the comment cuddled to the keyword and
	 * the run below it; `macro {}` for a field with no keyword, which grows neither. Both slots hold their
	 * comments verbatim, delimiters included.
	 */
	private static function adoptKwHeadGapComments(rawAccess: Expr, fieldName: String, kwLead: Null<String>): Expr {
		if (kwLead == null) return macro {};
		final pos: Position = Context.currentPos();
		final afterKw: Expr = { expr: EField(macro value, fieldName + TriviaTypeSynth.AFTER_KW_SUFFIX), pos: pos };
		return adoptHeadGapComments(
			rawAccess, afterKw,
			{ expr: EField(macro value, fieldName + TriviaTypeSynth.KW_LEADING_SUFFIX), pos: pos }
		);
	}

	/** May the writer brace `child`'s body itself — a de-braceable statement body, or a value branch mirroring its sibling? */
	private static function mayWrapBody(child: ShapeNode): Bool {
		return child.fmtHasFlag(DROP_SINGLE_STMT_BRACES) || valueMirrors(child);
	}

	/** Does `child` carry `@:fmt(valueBraceSymmetry(…))` — is it a value branch the mirror may brace? */
	private static function valueMirrors(child: ShapeNode): Bool {
		return child.fmtReadStringArgs(VALUE_BRACE_SYMMETRY) != null;
	}

	/**
	 * `valueBraceSymmetryWrap` followed by the head-gap adoption `adopt` (an `adoptHeadGapComments` step over `_sv`):
	 * the value twin of the statement splice, so a branch the value mirror braced takes its comments inside too.
	 */
	private static function valueWrapAdopting(bs: BraceSymmetryCtx, child: ShapeNode, fieldAccess: Expr, adopt: Expr): Expr {
		final wrapped: Expr = valueBraceSymmetryWrap(bs, child, fieldAccess);
		return wrapped == fieldAccess
			? wrapped
			: macro {
				var _sv = $wrapped;
				$adopt;
				_sv;
			};
	}

	/**
	 * A head-gap comment slot as the separator before a body writes it: on a brace-droppable field the
	 * wrap may have moved it inside the braces (`adoptHeadGapComments`), and then nothing is left outside.
	 * `sameLine` picks the slot's shape — one cuddled comment or an own-line run. An empty slot skips the
	 * probe, which re-derives the substituted body.
	 */
	private static function headGapCommentsOutside(
		bs: BraceSymmetryCtx, child: ShapeNode, slot: Expr, effAccess: Expr, rawAccess: Expr, sameLine: Bool
	): Expr {
		if (!bs.ctx.trivia || !mayWrapBody(child)) return slot;
		return sameLine
			? macro {
				final _hgs: Null<String> = $slot;
				_hgs == null ? null : anyparse.format.SingleStmtBraces.sameLineOutsideWrap(_hgs, $effAccess, $rawAccess);
			}
			: macro {
				final _hgc: Array<String> = $slot;
				_hgc.length == 0 ? _hgc : anyparse.format.SingleStmtBraces.commentsOutsideWrap(_hgc, $effAccess, $rawAccess);
			};
	}

	/**
	 * The runtime test that the `if` chain at `value`, read as written, holds a branch none of the braced ctors
	 * `@:fmt(ifElseLadder(...))` names (`SingleStmtBraces.chainHasBareBranch`), for a branch body field carrying
	 * `@:fmt(dropSingleStmtBraces)` (trivia mode only), where the writer de-braces a branch before it lays it out. Null
	 * elsewhere: the branches are written as parsed.
	 */
	private static function chainBareBranchTest(bs: BraceSymmetryCtx, child: ShapeNode, ladderArgs: Null<Array<String>>): Null<Expr> {
		if (ladderArgs == null || !bs.ctx.trivia || !child.fmtHasFlag(DROP_SINGLE_STMT_BRACES)) return null;
		final braced: Array<String> = ladderArgs.slice(WriterBodyPolicyLowering.LADDER_BRACED_ARG);
		return macro anyparse.format.SingleStmtBraces.chainHasBareBranch(
			value, opt.dropSingleStmtBraces, opt.singleStmtBraceSymmetry, opt._ssbSuppress, opt.singleStmtLoopBeforeElseBraces,
			opt._ssbChainSuppress, $v{braced}
		);
	}

	/**
	 * The de-braced substitute for a body field carrying `@:fmt(dropSingleStmtBraces)`, plus
	 * the two side channels its gates feed (the nested-unwrap suppress frame and the hoisted
	 * trailing comment). Off-path the access is byte-identical to the raw field access.
	 */
	private static function deBraceBodyAccess(
		bs: BraceSymmetryCtx, child: ShapeNode, fieldAccess: Expr, elseFieldName: Null<String>, typePath: String,
		headGap: { sameLine: Null<Expr>, ownLines: Null<Expr> }
	): { effAccess: Expr, ssbSuppressCond: Null<Expr>, ssbTrailCommentExpr: Null<Expr> } {
		// ω-single-stmt-braces: a body field carrying `@:fmt(dropSingleStmtBraces)`
		// (trivia mode only) substitutes its runtime value with
		// `SingleStmtBraces.unwrapStmt(value.<field>, …)` BEFORE any writeCall /
		// layout / shape dispatch, so a `{ single; }` block body is seen (and laid
		// out) as the bare inner statement everywhere downstream — incl. the next
		// sibling's shape-aware `else` separator and the `semicolonNextLineElse`
		// re-render (both consume the substituted access via `prevBareRefBody`).
		// `elseFollows` (an `else` sibling is present at runtime) arms the
		// dangling-else gate inside the helper; the same condition (narrowed to a
		// then-body that renders WITHOUT braces) wraps the writeCall's opt in
		// `_setSsbSuppress` so unwraps nested deeper in the then-body
		// (e.g. `if (a) while (c) { if (b) x; } else y`) are gated too.
		// `elseFieldName` is computed for every statement-`ifElseLadder` field, the
		// optional `HxIfStmt.elseBody` included, but only a MANDATORY body reaches this
		// function (`HxIfStmt.thenBody`; `HxIfExpr.thenBranch` via `noSiblingFallback`,
		// which carries no `dropSingleStmtBraces`), so `elseFollows` asks whether a
		// then-body has an `else` sibling; for / while bodies pass `false`. Off-path
		// (`dropSingleStmtBraces` absent or plain mode) the access is byte-identical.
		final dropBraces: Bool = bs.ctx.trivia && child.fmtHasFlag(DROP_SINGLE_STMT_BRACES);
		final elseAccess: Null<Expr> = dropBraces && elseFieldName != null
			? { expr: EField(macro value, elseFieldName), pos: Context.currentPos() }
			: null;
		// Gates 4/5 arming, and REDUNDANT with the chain probe below: `chainForcesBraces`
		// opens by asking `keepsBraces(thenBody, …, elseBody != null, …)`, which is this very
		// condition evaluated one layer down. Wherever `elseFollows` would turn a de-brace into
		// a keep, that call answers `true`, `siblingKeepsBraces` goes true and `unwrapStmt`
		// returns at its own gate-7 keep before `elseFollows` is ever read - so forcing this to
		// `false` is byte-identical over a whole tree.
		// Kept as the direct spelling of the condition; the chain probe is the one that
		// actually answers today.
		final elseFollowsExpr: Expr = elseAccess == null ? macro false : macro $elseAccess != null;
		// The body's own `@:trailOpt(';')` slot (`value.<field>TrailPresent`), which the writer
		// re-emits: a redundant trailing `;` (`for (…) { x; };`) would become `for (…) x;;` once
		// de-braced — invalid to the Haxe compiler — so it fails the unwrap closed (braces kept).
		final trailSemiExpr: Expr = switch fieldAccess.expr {
			case EField(_, name) if (
				dropBraces && child.annotations[AnnotationKeys.LIT_TRAIL_OPTIONAL] == true && bs.isTriviaBearing(typePath)
			):
				final slot: Expr = { expr: EField(macro value, name + TriviaTypeSynth.TRAIL_PRESENT_SUFFIX), pos: Context.currentPos() };
				macro ($slot == true);
			case _: macro false;
		};
		// ω-single-stmt-braces CHAIN symmetry: force this then-body to keep its
		// braces when we are mid-chain (`opt._ssbChainSuppress`, propagated from
		// the root) OR when THIS `if` is the chain root and the spine scan finds a
		// keeper. This IS `siblingKeepsBraces`: the immediate-pair probe that used to sit
		// beside it (gate 7, `keepsBraces(elseBody, …, false, false, false)`) was the
		// terminal line of `chainForcesBraces` spelled twice - for a non-`if` else the two
		// calls take byte-identical arguments, and for an `else if` the pair probe is
		// constant `false` (an `IfStmt` is not a `BlockStmt` under `isIfThenBody=false`).
		// For / while / do bodies (no `else` sibling) never force.
		final thenChainSuppressExpr: Expr = elseAccess == null
			? macro false
			: macro (
				opt._ssbChainSuppress
				|| anyparse.format.SingleStmtBraces.chainForcesBraces(
					value, opt.dropSingleStmtBraces, opt.singleStmtBraceSymmetry, opt._ssbSuppress, opt.singleStmtLoopBeforeElseBraces
				)
			);
		// omega-ssb-wrap: `isIfThenBody` is a MACRO-time discriminator - of the bodies
		// reaching this function `elseFieldName` is non-null only for a then-body
		// (`HxIfStmt.thenBody`, `HxIfExpr.thenBranch`), so for / while / do bodies pass
		// `false` and stay exempt from gate 8 and the wrap direction.
		final isThenBodyExpr: Expr = elseFieldName != null ? macro true : macro false;
		final adoptExpr: Expr = adoptHeadGapComments(fieldAccess, headGap.sameLine, headGap.ownLines);
		final effAccess: Expr = dropBraces
			? macro {
				var _sv = $fieldAccess;
				_sv = cast anyparse.format.SingleStmtBraces.unwrapStmt(
					_sv, opt.dropSingleStmtBraces, opt.singleStmtBraceSymmetry, opt._ssbSuppress, opt.singleStmtLoopBeforeElseBraces,
					$elseFollowsExpr, $trailSemiExpr, $thenChainSuppressExpr, $isThenBodyExpr
				);
				$adoptExpr;
				_sv;
			}
			: tryBraceSymmetryWrap(
				// omega-try-brace-symmetry composes here rather than in a branch of its own: a field
				// carries at most ONE of the two symmetry metas, so each wrap is inert for the other's
				// fields and the pair is byte-identical to the pre-slice access without either.
				bs,
				child,
				valueWrapAdopting(bs, child, fieldAccess, adoptExpr)
			);
		// The runtime gate includes `opt.dropSingleStmtBraces` so the default-off
		// path never allocates a suppress-frame opt copy (byte-inert AND
		// allocation-inert).
		// omega-ssb-span-precision: the frame is armed ONLY when the then-body renders
		// WITHOUT braces. A brace-bearing then-body ends on its own `}`, which seals the
		// whole subtree from the trailing `else` - nothing inside it can be on the
		// then-body's trailing spine, so suppressing there is pure over-keeping.
		// `keepsBraces` mirrors the then splice's own arguments; it answers `false` for a
		// branch the gate-7 repair direction would WRAP, which arms the frame needlessly but
		// never disarms it wrongly (fail closed).
		final ssbSuppressCond: Null<Expr> = elseAccess == null
			? null
			: macro (
				$elseAccess != null && opt.dropSingleStmtBraces
				&& !anyparse.format.SingleStmtBraces.keepsBraces(
					$fieldAccess, opt.dropSingleStmtBraces, opt.singleStmtBraceSymmetry, opt._ssbSuppress,
					opt.singleStmtLoopBeforeElseBraces, true, $trailSemiExpr, true
				)
			);
		// ω-single-stmt-braces trailing-comment hoist: when the de-brace fires AND the
		// single statement carries a same-line trailing comment, `hoistTrailingComment`
		// returns it (else null) so `buildBodyWriteCall` folds it after the bare
		// statement's own `;`. Same gate args as the `unwrapStmt` splice above.
		final ssbTrailCommentExpr: Null<Expr> = dropBraces
			? macro anyparse.format.SingleStmtBraces.hoistTrailingComment(
				$fieldAccess, opt.dropSingleStmtBraces, opt._ssbSuppress, opt.singleStmtLoopBeforeElseBraces, $elseFollowsExpr,
				$trailSemiExpr, $thenChainSuppressExpr, $isThenBodyExpr
			)
			: null;
		return { effAccess: effAccess, ssbSuppressCond: ssbSuppressCond, ssbTrailCommentExpr: ssbTrailCommentExpr };
	}

}
#end
