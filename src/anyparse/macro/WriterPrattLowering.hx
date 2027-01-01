package anyparse.macro;

#if macro
import anyparse.core.LoweringCtx;
import anyparse.core.ShapeTree;
import anyparse.macro.MacroNames.*;
import anyparse.macro.PrattMeta.*;
import anyparse.macro.WriterBlankLowering.*;
import anyparse.macro.WriterChainLowering.*;
import anyparse.macro.WriterLoweringSupport.*;
import anyparse.macro.WriterPolicyLowering.*;
import haxe.macro.Context;
import haxe.macro.Expr;
import haxe.macro.MacroStringTools;

using StringTools;
using Lambda;
using anyparse.macro.MetaInspect;

/**
 * The build state the Pratt branch family reads, bundled once per
 * `WriterLowering` instance.
 *
 * `shape` and `ctx` are the two of the three build inputs this family
 * touches; `ruleValueCT` and `writeFnFor` are the shape-name helpers that
 * stayed in `WriterLowering` because most of their callers did. Handing
 * them over as fields rather than reaching back through the instance is
 * what keeps every member here static and the dependency surface written
 * down.
 */
typedef PrattLoweringCtx = {
	final shape: ShapeBuilder.ShapeResult;
	final ctx: LoweringCtx;
	final ruleValueCT: (refName: String) -> ComplexType;
	final writeFnFor: (refName: String) -> String;
	final ruleCtorPath: (typePath: String, ctor: String) -> Array<String>;
	final branchExtraArgs: (branch: ShapeNode) -> Int;
}

/**
 * Pass 3W helpers - the Pratt branch emit family.
 *
 * Builds the generated writer body for every OPERATOR branch of an `@:peg`
 * enum: `@:ternary`, `@:infix` (flat, tight-assign and the runtime chain
 * dispatch), `@:prefix` and `@:postfix` - including the postfix Star that
 * carries a call / index / cascade argument list, its inside-delimiter
 * policy spacing and its `WrapList` emit.
 *
 * Split out of `WriterLowering` for size. The family is a LEAF of that
 * module's call graph: four entries from `lowerEnumBranch` (one per operator class), plus `lowerRule`
 * asking `openRightField` for the `<writeFn>OpenRight` helper a Pratt rule's left operands are
 * guarded with (`guardOpenLeft`), and nothing else reaches in, which is why it could leave whole.
 *
 * Every member is static and the build state arrives as one
 * `PrattLoweringCtx` bundle, built once in `WriterLowering`'s constructor.
 * That bundle IS the boundary: two data fields (`shape`, `ctx`) and the four shape-name helpers this family asks for
 * (`ruleValueCT`, `writeFnFor`, `ruleCtorPath`, `branchExtraArgs`). Nothing else here reads a `WriterLowering` instance, so
 * the whole module is a pure function of its arguments - and adding a
 * dependency means adding a bundle field, which is the point.
 *
 * The two parameter typedefs (`WriterLowering.LowerBranchCtx`,
 * `WriterLowering.PostfixStarCtx`) stay qualified: the extraction moved
 * the functions, not the typedefs, and `LowerBranchCtx` is shared with the
 * enum branch shapes that stayed behind.
 *
 * `WriterLowering.COMPLEX_ITEM_KINDS_PRED` also stays behind - it is the
 * shared spelling of one `@:fmt` flag read at TWO emit sites (the plain
 * postfix Star here, the trivia sep-Star in `TriviaSepLowering`), and a
 * name two modules reach for belongs to neither of them.
 *
 * The GENERATED-code surface is the real contract: every helper splices
 * identifiers declared elsewhere in the branch body (`_args`, `_docs`,
 * `_sepBeforeFlags`, the `_d*` Doc wrappers `WriterCodegen` emits on the
 * generated class) and none of that is visible to a type.
 */
@:access(anyparse.macro.WriterBlankLowering, anyparse.macro.WriterCascadeLowering, anyparse.macro.WriterChainLowering,
	anyparse.macro.WriterLoweringSupport, anyparse.macro.WriterPolicyLowering)
final class WriterPrattLowering {

	/** `<writeFn>OpenRight`'s answer for a value nothing written after it can join — see `openRightField`. */
	public static inline final OPEN_NONE: Int = 0x3FFFFFFF;

	private static final OPT_INT_FIELD: String = 'optIntField';
	private static final OPT_BOOL_FIELD: String = 'optBoolField';

	/** The generated `<writeFn>OpenRight` helper's name for the Pratt rule written by `writeFnName`. */
	public static inline function openRightFnName(writeFnName: String): String {
		return '${writeFnName}OpenRight';
	}

	/**
	 * `<writeFn>OpenRight(value, ctx): Int` — the lowest operator precedence that, written straight
	 * after `value` (itself written at `ctx`), would be read as part of `value` rather than applied to
	 * it: `WriterPrattLowering.OPEN_NONE` when nothing can be, because `value` ends in a token or in a
	 * pair of its own.
	 *
	 * Only the right spine is walked. An infix node that `ctx` parenthesises is closed; otherwise its
	 * right operand is parsed at `pratt.rightPrec`, so anything binding at least that tightly would join
	 * it, and the operand itself may be open further down. A ternary's `else` takes a whole expression, so a
	 * bare one is open at 0, and so is a keyword atom over a whole expression (`untyped e`, `cast e`, `return
	 * e` — `keywordAtomOverWholeExpr`). For every symmetric operator this never says more than its own
	 * precedence already did; it is the ASYMMETRIC ones (`x -> b`, `a in b`, `@:infix(op, prec, assoc,
	 * rightPrec)`) and the ternary that bind tight on the left and run on to the right, and a left
	 * operand ending in one needs a pair however tightly its root binds (`(x -> b) + c`, `(cast a) + b`).
	 */
	public static function openRightField(
		pc: PrattLoweringCtx, node: ShapeNode, typePath: String, fnName: String, valueCT: ComplexType
	): Field {
		final helperName: String = WriterPrattLowering.openRightFnName(fnName);
		final none: Int = WriterPrattLowering.OPEN_NONE;
		final pos: Position = Context.currentPos();
		final cases: Array<Case> = [];
		for (branch in node.children) {
			final branchCase: Null<Case> = openRightCase(pc, branch, typePath, helperName, pos);
			if (branchCase != null) cases.push(branchCase);
		}
		final dispatch: Expr = { expr: ESwitch(macro value, cases, macro $v{none}), pos: pos };
		return {
			name: helperName,
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'value', type: valueCT }, { name: 'ctx', type: macro : Int }],
				ret: macro : Int,
				expr: macro return $dispatch
			}),
			pos: pos
		};
	}

	/**
	 * `leftDoc` — the written LEFT operand `leftValue` of an operator binding at `followPrec` —
	 * parenthesised when that operator would otherwise join its right spine: `(x -> b) + c` written
	 * bare is `x -> (b + c)`, `(a ? b : c) = d` is `a ? b : (c = d)`. A pair the operand's own
	 * precedence already asked for at `leftCtx` makes it closed, so it is never doubled. Parsed source
	 * never reaches the pair: the parser would have read such an operand into the spine.
	 */
	private static function guardOpenLeft(writeFnName: String, leftValue: Expr, leftCtx: Int, followPrec: Int, leftDoc: Expr): Expr {
		final openFn: String = openRightFnName(writeFnName);
		return macro {
			final _ld: anyparse.core.Doc = $leftDoc;
			$i{openFn}($leftValue, $v{leftCtx}) <= $v{followPrec} ? _dc([_dt('('), _ld, _dt(')')]) : _ld;
		};
	}

	/**
	 * Assignment-class emit (right operand at precedence 0, non-tight): the flat per-level
	 * `left = right` shape, plus — for a plain `=` — the runtime dispatch that
	 * routes a genuine CHAIN through `BinaryChainEmit.emitAssignChain`.
	 *
	 * ω-assign-chain-fill: `=` is right-assoc, so `a = b = c = v` nests as
	 * `Assign(a, Assign(b, Assign(c, v)))` and the per-level `Concat` hands the
	 * whole chain NO break opportunity -- an overflowing chain rendered on one
	 * over-long line and the writer still reported the file canonical.
	 *
	 * The gate is the operator TEXT, not the class: the class also carries `in` / `->` / `=>` / `+=` / `??=` and friends, none of which may
	 * change shape here. `isAsymmetric` is excluded because the flatten is not
	 * merely pointless there but ill-typed: a `case Assign(_, _)` pattern does
	 * not match a right operand of a DIFFERENT rule type, and the tail write
	 * would have to go through `writeFnFor(rightRef)` rather than
	 * `c.writeFnName`. (Inert for every grammar in the repo -- Haxe's `Assign`
	 * is self-symmetric.)
	 *
	 * A NON-chain assignment falls back to `plainExpr`, the verbatim per-level
	 * emit. That fallback is the whole blast-radius argument: `a = b` produces
	 * the exact expression it produced before the slice, with no array, no
	 * closure and no probe; only chains, which had no wrap point at all, take
	 * the new path.
	 *
	 * Only the RIGHT spine recurses, and every left operand is written as a
	 * LEAF at `leftCtx` (`prec + 1`) while only the terminal right operand uses
	 * `rightCtx` (`prec`) -- which is what reproduces the nested emit's
	 * precedence-parenthesisation exactly. (Descending into `_l` could not
	 * match anyway: an explicit `(a = b) = c` keeps its own `ParenExpr` node,
	 * and a right-assoc parse never nests an `Assign` on the left.)
	 *
	 * `_optR` is the SAME opt expression the plain path threads into its right
	 * operand (`rightOptExpr`, derived from the branch's `propagateExprPosition`
	 * meta), bound ONCE and reused for every right-spine operand. It is
	 * `_setExprPosition(opt)`, which returns its argument unchanged once the
	 * expression-position flag is set and the narrow flags are clear
	 * (`WriterCodegen.setExprPositionField`), so a single binding is equivalent
	 * to the per-level application the nested emit performed. `_items[0]` --
	 * the OUTERMOST left operand -- keeps the unmodified `opt`, exactly as the
	 * plain path does.
	 *
	 * The hardcoded `Assign` ctor name follows `infixChainGatherSwitch`,
	 * which hardcodes `Or` / `And` / `Add` / `Sub` / `NullCoal` the same way;
	 * the switch subject's type (`ruleValueCT(typePath)`) resolves it against
	 * the plain enum or its trivia twin. `Assign` carries no capture metas,
	 * so its arity is 2 in BOTH modes -- unlike the chain ctors, which grow
	 * three trivia synth slots and need a `_ctx.trivia` fork here.
	 */
	private static function assignEmitExpr(
		pc: PrattLoweringCtx, c: WriterLowering.LowerBranchCtx, opText: String, isAsymmetric: Bool, leftCtx: Int, rightCtx: Int,
		leftCall: Expr, rightOptExpr: Null<Expr>, rightEmit: Expr, afterRun: Null<Expr>
	): Expr {
		// The comments after the operator are an element of their own between it and the operand, so a probe that
		// splits an arrow into head and body keeps them on the head's line.
		final afterDoc: Expr = WriterLoweringSupport.afterLeadDoc(macro _run);
		final plainExpr: Expr = afterRun == null
			? macro _dc([$leftCall, _dt(' '), _dt($v{opText}), _dop(' '), $rightEmit])
			: macro {
				final _al: anyparse.core.Doc = $leftCall;
				final _run: Array<String> = $afterRun;
				final _ar: anyparse.core.Doc = $rightEmit;
				_run.length == 0
					? _dc([_al, _dt(' '), _dt($v{opText}), _dop(' '), _ar])
					: _dc([_al, _dt(' '), _dt($v{opText}), _dop(' '), $afterDoc, _ar]);
			};
		if (opText != '=' || isAsymmetric) return plainExpr;
		final argTypeCT: ComplexType = pc.ruleValueCT(c.typePath);
		final rightArg: Expr = macro $i{c.argNames[1]};
		final rightOpt: Expr = rightOptExpr ?? macro opt;
		final leftItemCall: Expr = guardOpenLeft(
			c.writeFnName, macro _l, leftCtx, (c.branch.annotations[AnnotationKeys.PRATT_PREC]: Int),
			makeWriteCall(c.writeFnName, macro _l, c.hasPratt, leftCtx, macro _optR)
		);
		final tailItemCall: Expr = makeWriteCall(c.writeFnName, macro _e, c.hasPratt, rightCtx, macro _optR);
		// The subject needs parens: bare `switch $rightArg {` parses the
		// following block as a `$name{...}` reification form, not as the
		// switch body.
		return macro switch ($rightArg) {
			case Assign(_, _):
				final _items: Array<anyparse.core.Doc> = [$leftCall];
				final _optR = $rightOpt;
				function _gatherAssign(_e: $argTypeCT): Void switch _e {
					case Assign(_l, _r):
						_items.push($leftItemCall);
						_gatherAssign(_r);
					case _: _items.push($tailItemCall);
				}
				_gatherAssign($rightArg);
				anyparse.format.wrap.BinaryChainEmit.emitAssignChain(_items, opt);
			case _: $plainExpr;
		};
	}

	/**
	 * Builds the `_gather` switch body for `lowerInfixChain`: walks the
	 * same-class chain ctors (Or/And or Add/Sub), pushing operators (and
	 * per-operand source-newline breaks in Trivia mode) and recursing on
	 * operands. Leaf operands fall through to `$leafCall`. Inlined as a
	 * macro Expr so its `case Or(...)` patterns resolve against the
	 * current writer's value type.
	 */
	private static function infixChainGatherSwitch(isChainBool: Bool, isChainNullCoal: Bool, threadBreaks: Bool, leafCall: Expr): Expr {
		// `??` is left-assoc like the other chains (`NullCoal(NullCoal(a, b), c)`);
		// the recurse-left / push-op / recurse-right gather yields items in infix
		// order with per-gap comment entries, so the flat chain-emit
		// preserves the post-`??` line comments the plain infix path used to drop.
		final ctors: Array<{ ctor: String, op: String }> = if (isChainNullCoal)
			[{ ctor: 'NullCoal', op: '??' }]
		else if (isChainBool)
			[{ ctor: 'Or', op: '||' }, { ctor: 'And', op: '&&' }]
		else
			[{ ctor: 'Add', op: '+' }, { ctor: 'Sub', op: '-' }];
		final cases: Array<Case> = [
			for (c in ctors) threadBreaks ? triviaChainGatherCase(c.ctor, c.op) : plainChainGatherCase(c.ctor, c.op)
		];
		cases.push({ values: [macro _], expr: macro _items.push($leafCall) });
		return { expr: ESwitch(macro _e, cases, null), pos: Context.currentPos() };
	}

	/** One plain-mode gather arm: recurse left, push the operator, recurse right. */
	private static function plainChainGatherCase(ctor: String, op: String): Case {
		return {
			values: [macro $i{ctor}(_l, _r)],
			expr: macro {
				_gather(_l);
				_ops.push($v{op});
				_gather(_r);
			}
		};
	}

	/**
	 * One trivia-mode gather arm: the left operand's trailing comment rides its item, the operator's source break and
	 * comments go onto the per-gap channels (`pushChainOpComments`), and any comment commits the chain to its Keep shape.
	 */
	private static function triviaChainGatherCase(ctor: String, op: String): Case {
		return {
			values: [macro $i{ctor}(_l, _r, _nl, _lc, _ac, _oc)],
			expr: macro {
				_gather(_l);
				if (_lc != null) {
					_items[_items.length - 1] = _dc([_items[_items.length - 1], trailingCommentDocVerbatim(_lc, opt)]);
					_hasLeadComment = true;
				}
				_ops.push($v{op});
				_breaks.push(_nl);
				if (pushChainOpComments(_ac, _oc, _relocateAbove, _afterComments, _ownComments, _aboveComments, opt))
					_hasLeadComment = true;
				_gather(_r);
			}
		};
	}

	/**
	 * The chain's per-gap comment channels, declared in ONE `EVars` so they share the generated body's scope: the three
	 * Doc arrays `pushChainOpComments` fills and whether an after-operator comment may move above its operand.
	 */
	private static function chainCommentChannelsDecl(relocateAboveExpr: Expr): Expr {
		final docsCT: ComplexType = macro : Array<Null<anyparse.core.Doc>>;
		final vars: Array<Var> = [ for (name in ['_afterComments', '_ownComments', '_aboveComments']) {
			name: name,
			type: docsCT,
			expr: macro [],
			isFinal: true
		} ];
		vars.push({
			name: '_relocateAbove',
			type: macro : Bool,
			expr: relocateAboveExpr,
			isFinal: true
		});
		return { expr: EVars(vars), pos: Context.currentPos() };
	}

	/**
	 * Infix branch (`pratt.prec`): binary operator emit. Resolves the
	 * operator shape (tight / assign / chain / group-wrap) and dispatches
	 * to the matching sub-builder; the group/line/nest fallback stays
	 * inline.
	 */
	private static function lowerInfixBranch(pc: PrattLoweringCtx, c: WriterLowering.LowerBranchCtx): Expr {
		// noqa: complexity
		final branch: ShapeNode = c.branch;
		final typePath: String = c.typePath;
		final writeFnName: String = c.writeFnName;
		final hasPratt: Bool = c.hasPratt;
		final argNames: Array<String> = c.argNames;
		final children: Array<ShapeNode> = branch.children;
		final prec: Int = (branch.annotations[AnnotationKeys.PRATT_PREC]: Int);
		final assoc: String = (branch.annotations[AnnotationKeys.PRATT_ASSOC]: Null<String>) ?? 'Left';
		final opText: String = getOperatorText(branch);
		final leftCtx: Int = assoc == 'Right' ? prec + 1 : prec;
		final rightCtx: Int = branch.annotations[AnnotationKeys.PRATT_RIGHT_PREC];
		final infixPolicyFlag: Null<String> = firstFmtFlag(branch, ['functionTypeHaxe3', 'intervalPolicy']);
		final isTight: Bool = branch.fmtHasFlag('tight') || infixPolicyFlag != null;
		// Assignment-CLASS emit: the right operand takes a whole expression. Every assignment, `=>`, and
		// the two asymmetric operators that bind tight on the left and greedy on the right (`->`, `in`).
		final isAssign: Bool = rightCtx == 0;
		final opWithSpaces: String = isTight ? opText : ' $opText ';
		final isChainBool: Bool = opText == '||' || opText == '&&';
		final isChainAddSub: Bool = opText == '+' || opText == '-';
		final isChainNullCoal: Bool = opText == '??';
		if (branch.fmtHasFlag(OPERAND_CHAIN)) return lowerInfixOperandChain(pc, c);
		if (isTight || isAssign) return lowerInfixTightAssign(pc, c);
		if (isChainBool || isChainAddSub || isChainNullCoal) return lowerInfixChain(pc, c);
		// Asymmetric infix mirror of PrattPostfixLowering.lowerPrattLoop: when the
		// right child references a different enum (e.g. `Is(left:HxExpr,
		// right:HxType)`), the right operand uses that type's own writer
		// at its default ctxPrec (no precedence parenthesisation cross-
		// type). Self-symmetric branches keep the existing same-fn path.
		final rightChild: ShapeNode = children[1];
		final rightRef: Null<String> = rightChild.kind == Ref ? rightChild.annotations[AnnotationKeys.BASE_REF] : null;
		final isAsymmetric: Bool = rightRef != null && simpleName(rightRef) != simpleName(typePath);
		final rightOptExpr: Null<Expr> = typedefClearedOperandOpt(
			branch, branch.fmtHasFlag('propagateExprPosition') ? macro _setExprPosition(opt) : macro _clearArrowBodyLead(opt, opt)
		);
		final leftCall: Expr = guardOpenLeft(
			writeFnName, macro $i{argNames[0]}, leftCtx, prec,
			makeWriteCall(writeFnName, macro $i{argNames[0]}, hasPratt, leftCtx, typedefClearedOperandOpt(branch, null))
		);
		final rightCall: Expr = isAsymmetric
			? makeWriteCall(pc.writeFnFor(rightRef), macro $i{argNames[1]}, false, -1, rightOptExpr)
			: makeWriteCall(writeFnName, macro $i{argNames[1]}, hasPratt, rightCtx, rightOptExpr);
		// Group/Line/Nest wrap for non-tight non-assign non-chain
		// infix (compare, shift, bitwise, `is`, `*`/`/`/`%`): lets
		// the renderer pick flat (Line(' ') → space) when the chain's
		// full flat width fits in the remaining columns, else break.
		// Per-binary Group cascading from G.1 (ω-binop-group-wrap).
		//
		// ω-binop-open-delim-glue (opadd_chain* B1-remainder): these
		// operators are NOT wrap-points in the fork — `MarkWrapping`
		// wrap-marks ONLY `Binop(OpAdd)` / `Binop(OpLt)` (type param) /
		// `Binop(OpArrow)`; `*`/`/`/`%`/`>`/`<<`/`&`/`is`/compare
		// never break at the operator, only their bracketed operands
		// break. The legacy `Group(Concat([left, Nest(cols, [Line, op,
		// right])]))` breaks the soft `Line` whenever the content carries
		// a committed hardline — which happens when the RIGHT operand is
		// a paren-wrapped chain that wraps one-per-line (e.g.
		// `return 1 * (a + b + c + …)`). The enclosing `Mul` Group then
		// over-breaks `1\n\t* (…` where the fork keeps `1 * (` glued and
		// lets ONLY the inner paren's chain wrap. When the right operand
		// STARTS WITH an open delimiter (`(`/`[`/`{` — a paren-expr /
		// call / array / object whose bracket absorbs the break),
		// emit the operator GLUED (flat `left op right`, no Group/Line):
		// the bracketed operand carries the wrap inside its own delims.
		// `startsWithOpenDelim` is an O(left-spine) structural check
		// (NO render-time re-measure) so it is exponential-safe even on
		// deeply nested same-class binary trees (`(a * (b * (c …)))`) —
		// each level just glues, no probe nesting. Non-delim right
		// operands (leaf idents, prefix-op exprs) keep the legacy Group
		// break unchanged. Byte-inert when the bracketed operand does
		// not wrap (no hardline → the legacy Group never broke → glued
		// shape is byte-identical to the flat Group resolution).
		final opAfterText: String = '$opText ';
		// ω-compare-operand-linewrap: fork parity for the glued compare arm.
		// The fork's breakLongOpBoolOperandAtCompare +
		// preferCompareBreakOverInnerCallParamWrap break a `==` / `!=` (ONLY
		// those two ops) before the operator when the physical line genuinely
		// overflows (strict `>` -- exactly-on-limit stays glued), preferring
		// `call(args)\n\t== X` over wrapping the call's own args. The
		// unconditional glue below (open/close-delim operand carries the wrap)
		// is stale for Eq/NotEq: a bracketed operand whose own Group fits flat
		// leaves the trailing `== CONST` invisible to any probe and the line
		// lands >max (client StoreBase.hx 170-col `|| call(...) == CONST)`).
		// Gate with IfLineExceeds(lineWidth + 1) -- same probe + `+1` strict-`>`
		// restoration as WrapList.emitCondition -- byte-inert unless the
		// rendered line overflows. The probe sits AFTER `_left` in the Concat
		// (wrapping only the `op right` tail) so its render-time col is the end
		// of `_left`'s LAST rendered line: a left operand that wrapped its own
		// call args (`call(\n\targs\n) != null`) leaves a short `)` line and the
		// op stays glued. Where `_left` renders flat, col_afterLeft +
		// flatWidth(op right) equals the whole-expr col_beforeLeft +
		// flatWidth(left op right) (flat width is additive) so the decision is
		// byte-identical to measuring the full compare.
		final isCompareBreakOp: Bool = opText == '==' || opText == '!=';
		// ω-keep-infix-rhs-comment: append a captured right-operand trailing
		// comment (position #3) after the binop, inside any precedence parens.
		final rhsTrailAccess: Null<Expr> = pc.ctx.trivia ? altSlotAccess(branch, children.length, argNames, ChainRhsTrail) : null;
		final rhsTrailExpr: Expr = rhsTrailAccess ?? macro (null: Null<String>);
		return macro {
			final _cols: Int = opt.indentChar == anyparse.format.IndentChar.Space ? opt.indentSize : opt.tabWidth;
			final _left: anyparse.core.Doc = $leftCall;
			final _right: anyparse.core.Doc = $rightCall;
			// ω-binop-close-delim-glue (cond-paren-OPEN sibling): when the
			// LEFT operand ENDS with a close delim (`[…].indexOf(x)`,
			// `(chain)`), the bracketed operand wraps inside its own brackets
			// and the never-wrap-marked operator (`<`/`>`/`*`/`/`/compare)
			// must RIDE the close-delim line (`].indexOf(x) < 0`), not break
			// onto its own line. The right-spine mirror of the existing
			// `startsWithOpenDelim(_right)` head-glue; both keep the operator
			// glued so only the bracketed operand carries the break. Byte-
			// inert when the left operand does not wrap (no committed hardline
			// → the legacy Group never broke → glued shape is byte-identical).
			final _glued: anyparse.core.Doc = _dc([_left, _dt($v{opWithSpaces}), _right]);
			// ω-compare-operand-linewrap gate: the fork breaks `==`/`!=` before
			// the op on a genuine line overflow in EVERY context -- a statement
			// condition (`if (a == b)`), an assignment (`final x = call() == C`),
			// and a `||`/`&&` operand -- via `breakLongOpBoolOperandAtCompare`
			// plus the operand-overflow pass. The ONE exception is a ternary
			// CONDITION (`x = call() == true ? a : b`): outside a condition-wrap
			// the fork breaks the ternary (`?`/`:`) and leaves the compare glued,
			// so `opt._inTernaryCond` (set only on the ternary cond's opt in
			// `lowerTernaryBranch`) suppresses the break. But INSIDE a condition
			// wrap (`if (call() == C ? a : b)`) the fork's
			// `breakLongOpBoolOperandAtCompare` fires on the compare regardless of
			// the enclosing ternary -- so the suppression is lifted when
			// `opt._chainModeOverride == FillLineWithLeadingBreak` (the
			// condition-wrap signal, set at the `@:fmt(condWrap)` site and NOT
			// cleared through the ternary's `_copyOpt` override). The `_dile`
			// probe below keeps a call-args-wrapping left operand glued
			// (`call(\n\targs\n) != null`) because its short `)` last line does
			// not overflow. Field reads are safe: only Haxe declares infix, so
			// `lowerInfixBranch` is generated for Haxe alone.
			final _compareBreakOnOverflow: Bool = $v{isCompareBreakOp}
				&& (!opt._inTernaryCond || opt._chainModeOverride == anyparse.format.wrap.WrapMode.FillLineWithLeadingBreak);
			final _inner: anyparse.core.Doc = if (
				!anyparse.format.wrap.WrapList.startsWithOpenDelim(_right) && !anyparse.format.wrap.WrapList.endsWithCloseDelim(_left)
			)
				_dg(_dc([_left, _dn(_cols, _dc([_dl(), _dt($v{opAfterText}), _right]))]))
			else if (_compareBreakOnOverflow)
				_dc([
					_left,
					_dile(opt.lineWidth + 1, _dn(_cols, _dc([_dhl(), _dt($v{opAfterText}), _right])), _dc([_dt($v{opWithSpaces}), _right]))
				])
			else
				_glued;
			final _rhsTrail: Null<String> = $rhsTrailExpr;
			final _innerT: anyparse.core.Doc = _rhsTrail != null ? _dc([_inner, trailingCommentDocVerbatim(_rhsTrail, opt)]) : _inner;
			if ($v{prec} < ctxPrec)
				_dc([_dt('('), _innerT, _dt(')')])
			else
				_innerT;
		};
	}

	/**
	 * Infix chain sub-builder (ω-binop-wraprules): `||`/`&&`
	 * (opBoolChain) and `+`/`-` (opAddSubChain) gather the full
	 * same-class subtree into a flat `(items, ops)` pair, run the cascade
	 * once, and emit one `BinaryChainEmit` shape. The `_gather` switch is
	 * built inline (vs an external helper) so its `case Or(...)` /
	 * `case Add(...)` patterns resolve against the current writer's value
	 * type (`HxExpr` plain / `HxExprT` trivia).
	 */
	private static function lowerInfixChain(pc: PrattLoweringCtx, c: WriterLowering.LowerBranchCtx): Expr {
		// noqa: complexity
		final branch: ShapeNode = c.branch;
		final typePath: String = c.typePath;
		final writeFnName: String = c.writeFnName;
		final hasPratt: Bool = c.hasPratt;
		final argNames: Array<String> = c.argNames;
		final children: Array<ShapeNode> = branch.children;
		final prec: Int = (branch.annotations[AnnotationKeys.PRATT_PREC]: Int);
		final opText: String = getOperatorText(branch);
		final isChainBool: Bool = opText == '||' || opText == '&&';
		final isChainNullCoal: Bool = opText == '??';
		final isChainAddSub: Bool = opText == '+' || opText == '-';
		// `??` reads a cascade of its own: its default keeps the chain glued, the fork's layout, while a config may break
		// it at the operator like the other chains.
		final chainRulesField: String = if (isChainAddSub)
			'opAddSubChainWrap'
		else if (isChainNullCoal)
			'opNullCoalChainWrap'
		else
			'opBoolChainWrap';
		final chainRulesExpr: Expr = optFieldAccess(chainRulesField);
		final argTypeCT: ComplexType = pc.ruleValueCT(typePath);
		// Leaf operands render at the chain's own precedence. A
		// sub-expression with strictly lower prec (ternary inside
		// `||`, assign inside `+`) gets the parens it needs;
		// same-class operators are consumed by the extractor.
		// omega-call-grouprestprobe-subposition: a `Call` operand carries
		// `@:fmt(groupRestProbe)`; its rest-of-line fit bias would otherwise
		// count the whole chain tail (`+ x + (...)`) against the operand's own
		// args and split a call that fits on its own (the chain head
		// `f(a, b) + ...`). Suppress it so a chain operand wraps on its OWN
		// overflow (plain Group); the chain absorbs the rest via its operator
		// break / paren-open. Applies to every chain operand, `??` included.
		// Every leaf but the first follows a chain operator, so only the first can be the arrow-body lead.
		final leafWrite: Expr = makeWriteCall(
			writeFnName, macro _e, hasPratt, prec,
			macro _setSuppressCallRestProbe(_items.length == 0 ? opt : _clearArrowBodyLead(opt, opt), true)
		);
		// Every leaf but the last is followed by a chain operator; `_leafOpen` records which of them
		// would run on into it bare (see `guardOpenLeft`), for the pass after the gather.
		final openFn: String = openRightFnName(writeFnName);
		final weights: { init: Expr, weigh: Expr } = chainWeightsExpr(pc, branch);
		final weighLeaf: Expr = weights.weigh;
		final leafCall: Expr = macro {
			_leafOpen.push($i{openFn}(_e, $v{prec}) <= $v{prec});
			$weighLeaf;
			$leafWrite;
		};
		// ω-keep-chain (increment 2): in Trivia mode the chain ctors
		// Add/Sub/And/Or carry a 3rd `chainNewline:Bool` synth arg (the
		// per-operand source-newline). Bind it (`_nl`) and push into the
		// `_breaks` array parallel to `_ops`: when an operand carries a comment,
		// `BinaryChainEmit.emit`'s comment-forced `shapeKeep` lays the chain out
		// along those source line breaks so the comment round-trips. In
		// Plain mode the ctors keep 2-operand arity and no `_breaks` is
		// threaded (chain stays glued via shapeNoWrap) → byte-inert.
		// Outer-ctor chainNewline (read via altSlotAccess; null in Plain)
		// — the gap before THIS branch's right operand (`argNames[1]`),
		// pushed between the two top-level gathers to stay parallel to
		// the outer `_ops.push(opText)`.
		final outerChainNl: Null<Expr> = pc.ctx.trivia ? altSlotAccess(branch, children.length, argNames, ChainNewline) : null;
		// All four chain ctors (Or/And/Add/Sub) carry `captureChainNewline`,
		// so `outerChainNl` is non-null in Trivia mode; the `!= null` guard
		// keeps `_breaks` declaration and the gatherSwitch's `_breaks.push`
		// strictly in lockstep (no half-wired state).
		final threadBreaks: Bool = pc.ctx.trivia && outerChainNl != null;
		final gatherSwitch: Expr = infixChainGatherSwitch(isChainBool, isChainNullCoal, threadBreaks, leafCall);
		// `_breaks` (parallel to `_ops`) only exists in Trivia mode. The re-bind clears
		// `_keepChainInParen` so only the outermost chain reads the enclosing paren.
		final clearOptExpr: Expr = threadBreaks
			? macro _clearKeepChainInParen(_clearCallArgChainNest(opt))
			: macro _clearCallArgChainNest(opt);
		final breaksDecl: Expr = threadBreaks ? macro final _breaks: Array<Bool> = [] : macro {};
		// ω-keep-infix-operand-comment: trivia-only flag set by the gather when
		// an operand carried a captured trailing comment; forces the chain's comment-forced
		// `shapeKeep` so the comment round-trips (line comment → operator on the
		// continuation line; block comment → inline).
		final hasLeadDecl: Expr = threadBreaks ? macro var _hasLeadComment: Bool = false : macro {};
		// ω-keep-infix-postop-comment: per-op comment trailing the operator
		// (parallel to _ops); null entries when no comment. Threaded to
		// BinaryChainEmit so shapeKeep appends `OP // c` and forces a break.
		// ω-keep-infix-postop-comment: per-gap channels parallel to `_ops` (`pushChainOpComments`) — the comment after
		// the operator, the own-line run before the right operand and, under `@:fmt(relocateTrailingComments)`, the
		// after-comment as the line `trailingCommentOverflow: "above"` may move it to.
		final relocateAboveExpr: Expr = branch.fmtHasFlag('relocateTrailingComments') ? macro opt.trailingCommentAbove : macro false;
		final afterCommentsDecl: Expr = threadBreaks ? chainCommentChannelsDecl(relocateAboveExpr) : macro {};
		final outerAfterComment: Null<Expr> = pc.ctx.trivia ? altSlotAccess(branch, children.length, argNames, ChainAfterComment) : null;
		final outerOwnComments: Null<Expr> = pc.ctx.trivia ? altSlotAccess(branch, children.length, argNames, ChainOwnComments) : null;
		final outerAfterPush: Expr = if (threadBreaks && outerAfterComment != null && outerOwnComments != null) {
			final pushed: Expr = macro pushChainOpComments(
				$outerAfterComment, $outerOwnComments, _relocateAbove, _afterComments, _ownComments, _aboveComments, opt
			);
			macro if ($pushed) _hasLeadComment = true;
		} else {
			macro {};
		};
		// Top-level gather: head operand, the outer operator, the outer
		// ctor's source-newline (parallel to that operator), tail operand.
		final outerBreakPush: Expr = threadBreaks ? macro _breaks.push(${outerChainNl}) : macro {};
		// ω-keep-infix-operand-comment: the OUTER ctor's own operand-trailing
		// comment (this branch's left operand, captured before the operator)
		// attaches to the last gathered head item — the gather switch only sees
		// NESTED chain ctors, so the top-level comment is threaded here.
		final outerLeadComment: Null<Expr> = pc.ctx.trivia ? altSlotAccess(branch, children.length, argNames, ChainLeadComment) : null;
		final outerLeadAttach: Expr = threadBreaks && outerLeadComment != null
			? macro {
				final _olc: Null<String> = ${outerLeadComment};
				if (_olc != null) {
					_items[_items.length - 1] = _dc([_items[_items.length - 1], trailingCommentDocVerbatim(_olc, opt)]);
					_hasLeadComment = true;
				}
			}
			: macro {};
		final gatherInvoke: Expr = macro {
			_gather($i{argNames[0]});
			$outerLeadAttach;
			_ops.push($v{opText});
			$outerBreakPush;
			$outerAfterPush;
			_gather($i{argNames[1]});
		};
		// Thread `_breaks` (sourceBreakBefore) only in Trivia mode.
		final headLiftExpr: Expr = chainHeadLiftExpr(branch);
		final weightsInit: Expr = weights.init;
		final emitCall: Expr = threadBreaks
			? macro anyparse.format.wrap.BinaryChainEmit.emit(
				_items, _ops, opt, $chainRulesExpr, _chainNestSuppress, _condWrapForced, _breaks, _hasLeadComment, _afterComments,
				_restAware, null, false, _ownComments, _aboveComments, null, 0, 0, _infix
			)
			: macro anyparse.format.wrap.BinaryChainEmit.emit(
				_items, _ops, opt, $chainRulesExpr, _chainNestSuppress, _condWrapForced, null, false, null, _restAware, null, false, null,
				null, null, 0, 0, _infix
			);
		return macro {
			final _items: Array<anyparse.core.Doc> = [];
			final _ops: Array<String> = [];
			$breaksDecl;
			$hasLeadDecl;
			$afterCommentsDecl;
			// ω-condwrap-call-arg-nest + ω-callarg-chain-nest: suppress
			// the chain's OWN continuation `Nest(cols, …)` when an outer
			// context already supplied the `+cols` indent — either a
			// condWrap `FillLineWithLeadingBreak` brkShape
			// (`_chainModeOverride`, set at the `@:fmt(condWrap)` site via
			// `_setChainModeOverride`; only that mode expands
			// `WrapList.emitCondition` to `Nest(cols, [Line('\n'),
			// condDoc])`), or a leading-break call argument
			// (`_callArgChainNest`, set at the call's per-arg writer call
			// when `callParameterWrap.defaultMode == FLWLB`, whose
			// `shapeFillLineWithLeadingBreak` Nests the arg at +cols).
			// Read the flag from the inbound opt, then CLEAR
			// `_callArgChainNest` so only the OUTERMOST chain consumes it
			// — leaf operands / nested chains (written via `makeWriteCall`,
			// which threads this same `opt`) keep their own Nest.
			// `_chainModeOverride` is deliberately NOT cleared: it marks
			// every chain in the condition. Safe to read both
			// fields directly: only Haxe declares `||`/`&&`/`+`/`-` chain
			// infix (HxModuleWriteOptions carries the fields).
			// `_condWrapForced` distinguishes the cond-wrap collapse
			// (`_chainModeOverride == FLWLB`, set at the `@:fmt(condWrap)`
			// site) from a leading-break CALL-ARG (`_callArgChainNest`):
			// both suppress the chain's own Nest, but only the cond-wrap
			// case is a chain-UNWRAP candidate (ω-chain-keep-flat). A
			// call-arg chain must keep its configured break shape (fork
			// `unwrapBoolOps` fires inside `applyArrowWrapping`, never for
			// a chain that is itself a call argument — `opbool_in_call_
			// leading_break_preserved`, `opsub_chain_in_single_param_call`).
			final _condWrapForced: Bool = opt._chainModeOverride == anyparse.format.wrap.WrapMode.FillLineWithLeadingBreak;
			final _chainNestSuppress: Bool = _condWrapForced || opt._callArgChainNest;
			// omega-chain-rest-width: the chain pivot and its fill group count the
			// whole physical line (the trailing `;` / `)` and the space after `=`),
			// except inside a paren that owns the wrap — an expression paren, or a
			// condition wrap, whose own probe decides whether its `(` breaks; a
			// glued condition's tail (`) { // note`) is not the chain's to answer.
			// A string interpolation needs no gate: it collapses the chain to a
			// groupless NoWrap shape. Read before the re-bind below clears
			// `_keepChainInParen`.
			final _restAware: Bool = !opt._keepChainInParen && !_condWrapForced;
			final _operandWeights: Array<Int> = [];
			final _infix: anyparse.format.wrap.BinaryChainEmit.InfixChainLayout = { headLift: $headLiftExpr, weights: $weightsInit };
			final opt = $clearOptExpr;
			final _leafOpen: Array<Bool> = [];
			function _gather(_e: $argTypeCT): Void $gatherSwitch;
			$gatherInvoke;
			for (_i in 0..._items.length - 1) if (_leafOpen[_i]) _items[_i] = _dc([_dt('('), _items[_i], _dt(')')]);
			final _inner: anyparse.core.Doc = $emitCall;
			if ($v{prec} < ctxPrec)
				_dc([_dt('('), _inner, _dt(')')])
			else
				_inner;
		};
	}

	/**
	 * The run captured between an `@:fmt(captureAfterOp)` operator and its right operand (the same-line comment, then
	 * the own-line ones), empty at runtime when the gap held none; null at macro time for an unflagged ctor. Only the
	 * assignment-class emit (`assign`) has this seat; a flagged ctor written by another one is refused.
	 */
	private static function afterOpRunExpr(branch: ShapeNode, argNames: Array<String>, assign: Bool): Null<Expr> {
		if (!branch.fmtHasFlag('captureAfterOp')) return null;
		if (!assign) Context.fatalError('@:fmt(captureAfterOp) is written only by the assignment-class infix emit', Context.currentPos());
		final arity: Int = branch.children.length;
		final after: Expr = altSlotAccess(branch, arity, argNames, ChainAfterComment) ?? macro null;
		final own: Expr = altSlotAccess(branch, arity, argNames, ChainOwnComments) ?? macro [];
		return macro {
			final _ac: Null<String> = $after;
			_ac == null ? $own : [_ac].concat($own);
		};
	}

	/**
	 * Infix tight / assign sub-builder: tight operators (`...`, arrow
	 * type) and assignment-class operators (right operand at precedence 0) keep flat emission.
	 *
	 */
	private static function lowerInfixTightAssign(pc: PrattLoweringCtx, c: WriterLowering.LowerBranchCtx): Expr {
		final branch: ShapeNode = c.branch;
		final typePath: String = c.typePath;
		final writeFnName: String = c.writeFnName;
		final hasPratt: Bool = c.hasPratt;
		final argNames: Array<String> = c.argNames;
		final children: Array<ShapeNode> = branch.children;
		final prec: Int = (branch.annotations[AnnotationKeys.PRATT_PREC]: Int);
		final assoc: String = (branch.annotations[AnnotationKeys.PRATT_ASSOC]: Null<String>) ?? 'Left';
		final opText: String = getOperatorText(branch);
		final leftCtx: Int = assoc == 'Right' ? prec + 1 : prec;
		final rightCtx: Int = branch.annotations[AnnotationKeys.PRATT_RIGHT_PREC];
		final infixPolicyFlag: Null<String> = firstFmtFlag(branch, ['functionTypeHaxe3', 'intervalPolicy']);
		final isTight: Bool = branch.fmtHasFlag('tight') || infixPolicyFlag != null;
		// Assignment-CLASS emit: the right operand takes a whole expression. Every assignment, `=>`, and
		// the two asymmetric operators that bind tight on the left and greedy on the right (`->`, `in`).
		final isAssign: Bool = rightCtx == 0;
		final opWithSpaces: String = isTight ? opText : ' $opText ';
		final rightChild: ShapeNode = children[1];
		final rightRef: Null<String> = rightChild.kind == Ref ? rightChild.annotations[AnnotationKeys.BASE_REF] : null;
		final isAsymmetric: Bool = rightRef != null && simpleName(rightRef) != simpleName(typePath);
		final rightOptExpr: Null<Expr> = rightOperandOptExpr(branch, macro $i{argNames[1]});
		final leftCall: Expr = guardOpenLeft(
			writeFnName, macro $i{argNames[0]}, leftCtx, prec,
			makeWriteCall(writeFnName, macro $i{argNames[0]}, hasPratt, leftCtx, typedefClearedOperandOpt(branch, null))
		);
		final rightCall: Expr = isAsymmetric
			? makeWriteCall(pc.writeFnFor(rightRef), macro $i{argNames[1]}, false, -1, rightOptExpr)
			: makeWriteCall(writeFnName, macro $i{argNames[1]}, hasPratt, rightCtx, rightOptExpr);
		// Assign / arrow ops (right operand at precedence 0, non-tight): split the trailing
		// space into `_dop(' ')` (OptSpace) so the renderer drops it
		// when the RHS emits a leading break-mode hardline (e.g.
		// `dirty =\n\t\t\tdirty || ...` from a OnePerLine wrapping
		// chain on the RHS), avoiding a spurious `dirty = \n…`
		// trailing-space-before-newline. Flat emission is unchanged
		// — the next Text from `$rightCall` flushes the OptSpace.
		// Tight ops keep the original single-Text shape (no spaces).
		final opEmitExpr: Expr = infixPolicyFlag != null && infixPolicyFlag != 'intervalPolicy'
			? whitespacePolicyInfix(opText, infixPolicyFlag)
			: macro _dt($v{opWithSpaces});
		// ω-thin-arrow-body-marker: the infix `->` lambda (`arg -> body`,
		// Pratt path — no typedef field to carry `@:fmt(arrowBodyLineWrap)`
		// the way `HxThinParenLambda.body` does) opts into the same
		// `_dwb(_dilr(...))` arrow-body wrap marker via a ctor-level
		// `@:fmt(arrowBodyLineWrap)`. Besides the line-wrap itself, the
		// marker is what `WrapList.isArrowBodyMarker` detects — without it
		// a trailing `arg -> { … }` call arg never reaches the sole-arrow /
		// multi-arg block-lambda glue shapes and the enclosing call opens
		// every arg one indent deeper instead of keeping the head glued.
		final afterRun: Null<Expr> = pc.ctx.trivia ? afterOpRunExpr(branch, argNames, isAssign && !isTight) : null;
		// `assignEmitExpr` binds the run as `_run` ahead of the operand, so the marker reads it.
		final rightEmit: Expr = branch.fmtHasFlag('arrowBodyLineWrap')
			? arrowBodyLineWrapExpr(rightCall, afterRun == null ? null : macro _run) : rightCall;
		final ivOpExpr: Expr = intervalPolicyOp(opText);
		final innerExpr: Expr = if (infixPolicyFlag == 'intervalPolicy')
			macro {
				final _leftIv: anyparse.core.Doc = $leftCall;
				_dc([_leftIv, $ivOpExpr, $rightCall]);
			}
		else if (isAssign && !isTight)
			assignEmitExpr(pc, c, opText, isAsymmetric, leftCtx, rightCtx, leftCall, rightOptExpr, rightEmit, afterRun)
		else
			macro _dc([$leftCall, $opEmitExpr, $rightCall]);
		return macro {
			final _inner: anyparse.core.Doc = $innerExpr;
			if ($v{prec} < ctxPrec)
				_dc([_dt('('), _inner, _dt(')')])
			else
				_inner;
		};
	}

	/**
	 * Postfix branch (`postfix.op`): unary postfix (`x++`), bracketed
	 * access (`arr[i]`), suffix-Ref, or Star-suffix forms.
	 */
	private static function lowerPostfixBranch(pc: PrattLoweringCtx, c: WriterLowering.LowerBranchCtx): Expr {
		final branch: ShapeNode = c.branch;
		final typePath: String = c.typePath;
		final writeFnName: String = c.writeFnName;
		final hasPratt: Bool = c.hasPratt;
		final argNames: Array<String> = c.argNames;
		final children: Array<ShapeNode> = branch.children;
		final postfixOp: String = branch.annotations[AnnotationKeys.POSTFIX_OP];
		final postfixClose: Null<String> = branch.annotations[AnnotationKeys.POSTFIX_CLOSE];
		final operandCall: Expr = makeWriteCall(writeFnName, macro $i{argNames[0]}, hasPratt, c.precPostfix);
		if (children.length == 1) {
			final text: String = postfixOp + (postfixClose ?? '');
			return macro _dc([$operandCall, _dt($v{text})]);
		}
		if (children.length == 2 && children[1].kind == Star)
			return lowerPostfixStar(pc, branch, typePath, writeFnName, hasPratt, argNames, operandCall);
		if (children.length == 2) {
			final suffixRef: String = children[1].annotations.get(AnnotationKeys.BASE_REF);
			final suffixFn: String = pc.writeFnFor(suffixRef);
			final suffixCall: Expr = { expr: ECall(macro $i{suffixFn}, [macro $i{argNames[1]}, macro opt]), pos: Context.currentPos() };
			final close: String = postfixClose ?? '';
			if (close.length > 0) {
				// ω-bracket-config: `HxExpr.IndexAccess` (`@:postfix('[',
				// ']') @:fmt(accessBrackets)`) is the sole close-bearing
				// two-child postfix ctor. With the flag, pad the inside of
				// the subscript brackets per `accessBracketsOpen` /
				// `accessBracketsClose` (`arr[ i ]`); without it, the slots
				// collapse to `_de()` so the default `arr[i]` stays byte-
				// identical. The `index` is a mandatory Ref (never empty),
				// so no empty-bracket guard is needed here.
				if (!branch.fmtHasFlag('accessBrackets')) return macro _dc([$operandCall, _dt($v{postfixOp}), $suffixCall, _dt($v{close})]);
				final openInside: Expr = policyInsideSpace('accessBracketsOpen', false);
				final closeInside: Expr = policyInsideSpace('accessBracketsClose', true);
				return macro _dc([
					$operandCall,
					_dt($v{postfixOp}),
					$openInside,
					$suffixCall,
					$closeInside,
					_dt($v{close})
				]);
			}
			// Word-like postfix ops (ω-cond-splice `#if`) sit between two
			// token streams that would glue into one word — pad both sides.
			// ω-postfix-op-space: a branch with `@:fmt(capturePostfixOpSpace)`
			// re-emits the LEFT pad source-faithfully from the `opSpaceBefore`
			// synth slot (`f()#if …` stays glued, `f() #if …` keeps its space);
			// the right pad stays hard — the operator and its raw fragment
			// would glue into one word otherwise. Plain mode has no slot and
			// keeps the unconditional both-side pad.
			if (!~/[A-Za-z0-9_]$/.match(postfixOp)) return macro _dc([$operandCall, _dt($v{postfixOp}), $suffixCall]);
			final opSpaceAccess: Null<Expr> = pc.ctx.trivia ? altSlotAccess(branch, children.length, argNames, PostfixOpSpace) : null;
			return opSpaceAccess != null
				? macro _dc([
					$operandCall,
					_dt(($opSpaceAccess ? ' ' : '') + $v{postfixOp + ' '}),
					$suffixCall
				])
				: macro _dc([$operandCall, _dt($v{' ' + postfixOp + ' '}), $suffixCall]);
		}
		Context.fatalError('WriterLowering: unsupported postfix shape', Context.currentPos());
		throw 'unreachable';
	}

	/**
	 * Compute the call-arg `(`/`)` inner-padding Docs for a postfix Star.
	 * Honours `@:fmt(callParensInside)` (runtime `callParensInsideOpen` /
	 * `callParensInsideClose`) and, for a `(`-open ctor, the
	 * compress-successive-parenthesis policy (a runtime space before a
	 * leading object-literal arg). Instance method because `policyInsideSpace` reads `ctx`.
	 */
	private static function lowerPostfixCallInside(branch: ShapeNode, postfixOp: String, isTriviaStar: Bool): { open: Expr, close: Expr } {
		// ω-call-parens-inside (Stage B): `@:fmt(callParensInside)` opts the
		// call-arg `(`/`)` into runtime inner padding driven by
		// `opt.callParensInsideOpen` / `opt.callParensInsideClose` (the
		// `after`/`before` sub-policies of fork's `parenConfig.callParens`).
		// Threaded into the WrapList.emit / fillList / sepList `openInside` /
		// `closeInside` slots (the same slots `triviaSepStarExpr` uses for
		// anon-type braces). Default `None` on both → `_de()`, byte-identical
		// to the tight `bar1(x)`. Empty `()` short-circuits before padding in
		// every emit path (`items.length == 0` guard).
		final callInsideFlag: Bool = branch.fmtHasFlag('callParensInside');
		var callInsideOpen: Expr = callInsideFlag ? policyInsideSpace('callParensInsideOpen', false) : macro _de();
		final callInsideClose: Expr = callInsideFlag ? policyInsideSpace('callParensInsideClose', true) : macro _de();
		// ω-compress-successive-paren: mirror fork's
		// `whitespace.compressSuccessiveParenthesis` for a paren-call open
		// `(` immediately followed by an object-literal `{` argument. The
		// fork's `successiveParenthesis` keeps the brace's `Before` policy
		// space (`( {`) when the knob is `false`, and removes it (`({`) when
		// `true`. In anyparse the inter-bracket pad lives in the WrapList /
		// fillList / sepList `openInside` slot — so when the open delim is a
		// `(` (compile-time `postfixOp == '('`) we make `openInside` a
		// runtime-conditional space: emit `_dop(' ')` iff
		// `!opt.compressSuccessiveParenthesis` AND the first call argument
		// renders as an object literal (its enum ctor is `ObjectLit`). Only
		// the first arg can sit directly after `(` (later args are preceded
		// by `, `), so the check is on `_args[0]`. Default `true` keeps the
		// glued `TPath({…})` layout byte-identical. `_args` is in scope where
		// this Expr is spliced (the emit call sits inside the
		// `final _args = $argsAccess; …` body). Trivia mode wraps each elem in
		// `Trivial<T>` (`.node` holds the paired enum); plain mode is the raw
		// enum — mirror `elemRead`'s `isTriviaStar` branch.
		if (postfixOp == '(') {
			final firstArgNode: Expr = isTriviaStar ? macro _args[0].node : macro _args[0];
			final firstArgObjLit: Expr = macro _args.length > 0 && Type.enumConstructor(cast $firstArgNode) == 'ObjectLit';
			callInsideOpen = macro !opt.compressSuccessiveParenthesis && $firstArgObjLit ? _dop(' ') : $callInsideOpen;
			// ω-switch-after-paren: a `switch` expression as the FIRST call
			// argument spaces the open `(` — fork emits `f( switch x {` and
			// keeps the close `)` tight to the switch's `}`. The space is the
			// switch keyword's LEADING gap, gated on `opt.switchKwLeadingSpace`
			// (the fork's `whitespace.switchPolicy` `before` / `around`); with
			// the default (or `after` / `none`) there is no leading space and
			// the `(` stays tight. Both `SwitchExpr` and `SwitchExprBare`
			// count. Layered outside the objlit ternary so the switch space
			// wins; a first arg is never both.
			final firstArgSwitch: Expr = macro _args.length > 0 && opt.switchKwLeadingSpace && {
				final _sc: String = Type.enumConstructor(cast $firstArgNode);
				_sc == 'SwitchExpr' || _sc == 'SwitchExprBare';
			};
			callInsideOpen = macro $firstArgSwitch ? _dop(' ') : $callInsideOpen;
		}
		return { open: callInsideOpen, close: callInsideClose };
	}

	/** The wrap-cascade arm of `lowerPostfixSepListCall` (`WrapList.emit` / `fillList` / `sepList`). */
	@:access(anyparse.macro.WriterLowering)
	private static function lowerPostfixCascadeCall(pc: PrattLoweringCtx, c: WriterLowering.PostfixStarCtx): Expr {
		final postfixOp: String = c.postfixOp;
		final postfixClose: String = c.postfixClose;
		final elemSep: String = c.elemSep;
		final tcExpr: Expr = c.tcExpr;
		final callInsideOpen: Expr = c.callInsideOpen;
		final callInsideClose: Expr = c.callInsideClose;
		if (c.wrapRulesField != null) {
			final rulesExpr: Expr = optFieldAccess(c.wrapRulesField);

			// ω-sep-faithful outer elide: thread the per-pair source sep flags
			// (built in `lowerPostfixStar`'s element loop for trivia Stars) so
			// the engine suppresses commas the source elided around conditional
			// element groups. Plain mode passes an empty array — index misses
			// read `false`, byte-identical to the previous `null`.
			// omega-call-grouprestprobe-subposition: the `Call` ctor carries
			// `@:fmt(groupRestProbe)` so a statement/expression-position call
			// subtracts the trailing `;`/rest-of-line width at the cascade-Group
			// fit -- wrapping its args at limit+1 (fork parity). Gated OFF in a
			// sub-position (`opt._suppressCallRestProbe`): a case-pattern ctor
			// (`Nest(_, _)`) keeps its args glued (the `|` chain breaks instead),
			// and a `??` operand keeps pristine plain-Group wrapping (the fork packs
			// the chain, not the operand args). Every non-`groupRestProbe` postfix
			// sep-list ctor passes a constant `false` -- byte-inert.
			final groupRestProbeExpr: Expr = c.branch.fmtHasFlag('groupRestProbe')
				? (macro !opt._suppressCallRestProbe && !opt._suppressPatternRestProbe) : (macro false);
			// ω-complex-item-count (D2): postfix-Star reader for
			// `@:fmt(complexItems)` (`HxExpr.Call`). Classifies each ARGUMENT so
			// the fill-mode chunk policy can give a call-bearing container
			// literal past the first argument a line of its own — the fork's
			// packing for `super(…, null,` / `[{…}]` / `true, false, false)`.
			// Suppressed inside a case pattern / switch subject for the same
			// reason the array literal is (an enum-ctor pattern parses as a
			// `Call`). Absent flag → `null`, byte-identical emission.
			inline function argsPredCall(pred: String): Expr {
				return AstPredLowering.predCallExpr(pc.shape.root, pc.ctx.trivia, false, pred, [macro cast _args]);
			}
			final complexKindsCall: Expr = argsPredCall(WriterLowering.COMPLEX_ITEM_KINDS_PRED);
			final containerKindsCall: Expr = argsPredCall(WriterLowering.CONTAINER_ITEM_KINDS_PRED);
			final complexItems: Bool = c.branch.fmtHasFlag('complexItems');
			final complexKindsExpr: Expr = complexItems
				? macro {
					final _ck: Null<Array<Int>> = opt._suppressComplexItems ? null : $complexKindsCall;
					_ck;
				}
				: macro null;
			final containerKindsExpr: Expr = complexItems
				? macro {
					final _cck: Null<Array<Null<Array<Int>>>> = opt._suppressComplexItems ? null : $containerKindsCall;
					_cck;
				}
				: macro null;
			final comprehensionsExpr: Expr = complexItems ? argsPredCall(WriterLowering.COMPREHENSION_ITEMS_PRED) : macro null;
			// Without `@:fmt(itemWeights)`, in a case pattern, or under a cascade with no weight condition, the args are not weighed.
			final itemWeightsCall: Expr = argsPredCall(WriterLowering.ITEM_WEIGHTS_PRED);
			final itemWeightsExpr: Expr = c.branch.fmtHasFlag('itemWeights')
				? macro (
					opt._suppressComplexItems || !anyparse.format.wrap.WrapConditionType.readsItemWeights($rulesExpr)
						? null : $itemWeightsCall
				)
				: macro null;
			final flatTcExpr: Expr = c.isTriviaStar
				? flatKeepsTrailingCommaExpr(postfixSourceTrailExpr(), c.branch.fmtHasFlag('trailingCommaRemovable')) : macro false;
			return macro anyparse.format.wrap.WrapList.emit(
				$v{postfixOp}, $v{postfixClose}, $v{elemSep}, _docs, opt, $callInsideOpen, $callInsideClose, false, $rulesExpr, {
					appendTrailingComma: $tcExpr,
					groupRestProbe: $groupRestProbeExpr,
					sepBeforeFlags: _sepBeforeFlags,

					flatTrailingComma: $flatTcExpr,
					complexItemKinds: $complexKindsExpr,
					containerItemKinds: $containerKindsExpr,
					comprehensionItems: $comprehensionsExpr,
					itemWeights: $itemWeightsExpr
				}
			);
		}
		if (!c.branch.fmtHasFlag('fill'))
			return macro sepList(
				$v{postfixOp}, $v{postfixClose}, $v{elemSep}, _docs, opt, $tcExpr, $callInsideOpen, $callInsideClose, false, false
			);
		final fillDouble: Bool = c.branch.fmtHasFlag('fillDoubleIndent');
		return macro fillList(
			$v{postfixOp}, $v{postfixClose}, $v{elemSep}, _docs, opt, $tcExpr, $callInsideOpen, $callInsideClose, false, $v{fillDouble}
		);
	}

	/**
	 * Build the args-list emission call for a postfix Star — the three-way
	 * dispatch between the runtime `WrapList.emit` cascade (`@:fmt(wrapRules)`,
	 * with the one-argument-per-line Doc a line comment forces in a trivia Star), the Wadler
	 * `fillList` (`@:fmt(fill)`), and the default `sepList`. Instance method because `optFieldAccess` reads `ctx`.
	 */
	private static function lowerPostfixSepListCall(pc: PrattLoweringCtx, c: WriterLowering.PostfixStarCtx): Expr {
		// ω-callarg-own-line-comment: a LINE comment anywhere in the list pre-empts
		// the cascade (see `lowerPostfixForceMultiDoc`). Trivia-only — plain mode's
		// `_args` carry no comment slots and `_forceArgMulti` is a constant false.
		final cascade: Expr = lowerPostfixCascadeCall(pc, c);
		if (!c.isTriviaStar) return cascade;
		final forceMulti: Expr = lowerPostfixForceMultiDoc(c);
		return macro _forceArgMulti ? $forceMulti : $cascade;
	}

	/** Postfix Star-suffix form: `Call(operand, args:Array<T>)`. */
	private static function lowerPostfixStar(
		pc: PrattLoweringCtx, branch: ShapeNode, typePath: String, writeFnName: String, hasPratt: Bool, argNames: Array<String>,
		operandCall: Expr
	): Expr {
		// noqa: complexity
		final postfixOp: String = branch.annotations[AnnotationKeys.POSTFIX_OP];
		final postfixClose: String = branch.annotations[AnnotationKeys.POSTFIX_CLOSE] ?? '';
		final starNode: ShapeNode = branch.children[1];
		final inner: ShapeNode = starNode.children[0];
		final elemRefName: String = inner.annotations[AnnotationKeys.BASE_REF];
		final isSelfRef: Bool = simpleName(elemRefName) == simpleName(typePath);
		final elemFn: String = isSelfRef ? writeFnName : pc.writeFnFor(elemRefName);
		final elemSep: String = branch.annotations[AnnotationKeys.LIT_SEP_TEXT] ?? ',';

		// ω-postfix-starsuffix-trivia: when TriviaAnalysis auto-marks
		// the postfix Star-suffix Star with `trivia.starCollects=true`
		// (Call.args, IndexAccess analogues, etc.), TriviaTypeSynth wraps
		// each elem in `Trivial<elemT>`. Read `.node` for the element
		// write call and append `.trailingComment` (verbatim, with
		// delimiters intact) as `_dt(' ') + trailingCommentDoc` after
		// the element when non-null. Plain mode and non-trivia-collecting
		// Stars keep the pre-slice direct `_args[_i]` access.
		final isTriviaStar: Bool = pc.ctx.trivia && starNode.annotations[AnnotationKeys.TRIVIA_STAR_COLLECTS] == true;
		final elemRead: Expr = isTriviaStar ? macro _args[_i].node : macro _args[_i];
		// ω-issue-423-mech-a: ctor-level `@:fmt(propagateExprPosition)` on a
		// postfix-Star ctor (e.g. `HxExpr.Call`, `HxNewExpr`) wraps each
		// element's opt arg in `_setExprPosition` so call/ctor args land in
		// expression-position and any case body deeper than them picks
		// `expressionCase` via the dispatched flat-gate.
		final propagateExpr: Bool = branch.fmtHasFlag('propagateExprPosition');
		// ω-callarg-chain-nest: ctor-level `@:fmt(callArgChainNest)` opt-in on a
		// call-arg postfix Star (`HxExpr.Call`). When the call uses leading-break
		// wrapping (`callParameterWrap.defaultMode == FillLineWithLeadingBreak`),
		// the per-element opt is wrapped in `_setCallArgChainNest` so a chain
		// argument suppresses its own continuation Nest — the leading-break
		// call-arg Nest already supplies the +cols indent. Runtime-gated on the
		// cascade default (mirror of the condWrap `_chainModeOverride` path);
		// consumed exactly once via `_clearCallArgChainNest` — at the outermost
		// infix chain (`lowerInfixChain`, which HONOURS it) or at a ternary
		// (`lowerTernaryBranch`, which only CLEARS it: a ternary always keeps its
		// own `?` / `:` Nest, so the flag is stale for its operands).
		// `wrapRulesField` is read here (and reused by the sepList dispatch below)
		// so the per-element opt and the args-list cascade share one lookup.
		final wrapRulesField: Null<String> = branch.fmtReadString('wrapRules');
		final wantChainNest: Bool = branch.fmtHasFlag('callArgChainNest');
		var elemOptArg: Expr = propagateExpr ? macro _setExprPosition(opt) : macro opt;
		if (wantChainNest && wrapRulesField != null) {
			final wrapRulesAccess: Expr = optFieldAccess(wrapRulesField);
			elemOptArg = macro $wrapRulesAccess.defaultMode == anyparse.format.wrap.WrapMode.FillLineWithLeadingBreak
				? _setCallArgChainNest($elemOptArg, opt) : $elemOptArg;
		}
		// omega-call-grouprestprobe-subposition (nested call argument): the two
		// `wrapRules('callParameterWrap')` Stars (`HxExpr.Call` / `HxNewExpr`) write
		// each element with `_suppressCallRestProbe` set, so a `Call` in argument
		// position does NOT rest-probe the outer call's sibling args + trailing `;`.
		// The outer call opens its paren first; the inner call stays flat (fork
		// parity). `HxNewExpr` args lack `groupRestProbe`, so this gates on the shared
		// `callParameterWrap` cascade, not that flag. Compile-time gate -> byte-inert
		// for every non-call sep-list Star (type-params, function sigs, arrays, object
		// lits). Mirrors the case-pattern / `??` / chain-operand guards.
		if (wrapRulesField == 'callParameterWrap')
			elemOptArg = macro _setParenChainInElement(_setSuppressCallRestProbe($elemOptArg, true, opt), false, opt);
		// omega-arrow-value-if-reflow: ctor-level `@:fmt(arrowValueIfElemTrail)`
		// stamps `_arrowValueIfElemTrailComment` on the element that CARRIES a
		// captured trailing comment. The comment after an arrow-body value-`if`
		// chain's LAST branch value belongs to this element, not to any field of
		// the `HxIfExpr` - so neither the chain's `else`-spine walk nor its
		// `_arrowValueIfBlocked` descent can see it, and the chain re-flowed with
		// the comment dangling off the glued line. Runtime-gated on the slot, so
		// every comment-free element keeps the pre-slice opt and stays byte-inert;
		// compile-time gated on the trivia Star, since the slot only exists there.
		if (isTriviaStar && branch.fmtHasFlag('arrowValueIfElemTrail'))
			elemOptArg = macro _args[_i].trailingComment != null ? _setArrowValueIfElemTrailComment($elemOptArg, opt) : $elemOptArg;
		final elemCallArgs: Array<Expr> = [elemRead, elemOptArg];
		if (isSelfRef && hasPratt) elemCallArgs.push(macro -1);
		final elemCall: Expr = { expr: ECall(macro $i{elemFn}, elemCallArgs), pos: Context.currentPos() };

		final argsAccess: Expr = macro $i{argNames[1]};
		final argsInit: Expr = isTriviaStar
			? postfixArgsInit(inner, pc.shape.root, argsAccess, trailingCommaExpr(branch, postfixSourceTrailExpr(argsAccess))) : argsAccess;
		final tcExpr: Expr = trailingCommaExpr(branch, isTriviaStar ? postfixSourceTrailExpr() : null);
		// ω-call-parens: a `@:postfix('(', ')')` ctor with
		// `@:fmt(callParens)` opts into a runtime-switched space before
		// the open delim, mirroring `funcParamParens` on a struct Star.
		// `openDelimPolicySpace` returns null when the flag is absent so
		// the pre-slice tight emission stays byte-identical.
		final openSpace: Null<Expr> = openDelimPolicySpace(branch, ['callParens']);
		final callInside: { open: Expr, close: Expr } = lowerPostfixCallInside(branch, postfixOp, isTriviaStar);
		final c: WriterLowering.PostfixStarCtx = {
			branch: branch,
			postfixOp: postfixOp,
			postfixClose: postfixClose,
			elemSep: elemSep,
			isTriviaStar: isTriviaStar,
			argNames: argNames,
			tcExpr: tcExpr,
			callInsideOpen: callInside.open,
			callInsideClose: callInside.close,
			wrapRulesField: wrapRulesField,
			elemCall: elemCall,
			relocateTrailingComments: isTriviaStar && branch.fmtHasFlag('relocateTrailingComments')
		};
		final sepListCall: Expr = lowerPostfixSepListCall(pc, c);
		// ω-cond-end-call-glue: a callee whose trailing visible text ends with
		// `#end` (a conditional group / splice callee:
		// `#if a X #elseif b Y #end (args)`) keeps a space before the open
		// paren — `#end('curl')` is not a shape any config's callParens policy
		// produces from a human source. Runtime structural probe on the
		// operand Doc (bound once as `_pfxOperand`); every non-`#end` callee
		// keeps the pre-slice emission byte-identically.
		final dcArgs: Array<Expr> = [macro _pfxOperand];
		final condEndSpace: Expr = macro anyparse.format.wrap.WrapList.endsWithCondEnd(_pfxOperand)
			? _dt(' ')
			: ${openSpace ?? macro _de()};
		dcArgs.push(condEndSpace);
		// `@:fmt(callArgs)`: the run is a call's arguments, and its open leaf says so for readers that ask whether an operand calls.
		dcArgs.push(c.branch.fmtHasFlag('callArgs') ? macro anyparse.core.LeafTag.DelimiterLeaf.callArgs($sepListCall) : sepListCall);
		final dcExpr: Expr = dcCall(dcArgs);
		final pushElemExpr: Expr = lowerPostfixPushElem(c);
		final tailExpr: Expr = lowerPostfixTailExpr(c, dcExpr);
		// ω-sep-faithful outer elide: per-pair `sepBefore` flags mirror the
		// array threading — `WrapList.emit` suppresses the engine's
		// inter-element comma when the source elided it (canonical:
		// `g(true #if FSE, true #end)` — no comma between the plain arg and
		// the following conditional group; it lives INSIDE the group).
		final sepFlagsInit: Expr = c.isTriviaStar ? macro _sepBeforeFlags.push(_i != 0 && !_args[_i - 1].sepAfter) : macro {};
		// ω-callarg-own-line-comment: set by the element loop when any argument
		// carries a LINE-style comment. Such a list has exactly one legal layout —
		// one argument per line — so it bypasses the wrap cascade entirely
		// (`lowerPostfixForceMultiDoc`), the way a sep-Star routes to its own
		// force-multi branch for the same reason. Trivia-only: plain-mode elements
		// carry no comment slots, so the local would be dead in that writer.
		final forceMultiDecl: Expr = c.isTriviaStar ? macro var _forceArgMulti: Bool = false : macro {};
		// Each argument without its comments, for the force-multi layout's "comment above" choice.
		final bareArgsDecl: Expr = c.relocateTrailingComments ? macro final _bareArgs: Array<anyparse.core.Doc> = [] : macro {};
		// ω-callarg-empty-inner-comment: for an empty argument list carrying a
		// captured inner comment (`f(/* c */)`), push the comment Doc into
		// `_docs` before the sep-list renders `()` so it emits `(/* c */)`.
		// Gated on the Call ctor having grown the `argsInnerComment` slot
		// (argNames[3]); every other postfix Star has no slot and stays inert.
		final innerCommentEmit: Expr = c.isTriviaStar && c.argNames.length > 3 ? {
			final innerRef: Expr = { expr: EConst(CIdent(c.argNames[3])), pos: Context.currentPos() };
			macro if (_args.length == 0) {
				final _ic: Null<String> = $innerRef;
				if (_ic != null) _docs.push(leadingCommentDoc(_ic, opt));
			};
		} : macro {};
		// ω-keep-call-leading-comment: prepend the parser-captured pre-callee
		// comment (argNames[4]) before the operand Doc so a call emits
		// `/* c */ f()` instead of relocating it inside the parens. Gated on the
		// slot existing; every non-Call postfix Star lacks it and stays inert.
		final callLeadingBind: Expr = c.isTriviaStar && c.argNames.length > 4 ? {
			final clcRef: Expr = { expr: EConst(CIdent(c.argNames[4])), pos: Context.currentPos() };
			macro {
				final _clc: Null<String> = $clcRef;
				_clc != null ? _dc([leadingCommentDoc(_clc, opt), _dt(' '), _pfxOperandBase]) : _pfxOperandBase;
			};
		} : macro _pfxOperandBase;
		return macro {
			final _pfxOperandBase: anyparse.core.Doc = $operandCall;
			final _pfxOperand: anyparse.core.Doc = $callLeadingBind;
			final _args = $argsInit;
			final _docs: Array<anyparse.core.Doc> = [];
			final _sepBeforeFlags: Array<Bool> = [];
			$forceMultiDecl;
			$bareArgsDecl;
			var _i: Int = 0;
			while (_i < _args.length) {
				$sepFlagsInit;
				$pushElemExpr;
				_i++;
			}
			$innerCommentEmit;
			$tailExpr;
		};
	}

	/**
	 * Prefix branch (`prefix.op`): `op operand`.
	 */
	private static function lowerPrefixBranch(c: WriterLowering.LowerBranchCtx): Expr {
		final prefixOp: String = c.branch.annotations[AnnotationKeys.PREFIX_OP];
		final operandCall: Expr = makeWriteCall(
			c.writeFnName, macro $i{c.argNames[0]}, c.hasPratt, c.precPostfix, macro _clearArrowBodyLead(opt, opt)
		);
		return macro _dc([_dt($v{prefixOp}), $operandCall]);
	}

	/**
	 * Ternary branch (`@:fmt`-driven `ternary.op`): dispatch to the
	 * chain-emit engine with a degenerate 3-item / 2-op chain. Like the infix
	 * dispatch it CONSUMES `_callArgChainNest` (see the body) — but it never
	 * suppresses its OWN Nest, so the flag is cleared, not honoured.
	 */
	private static function lowerTernaryBranch(pc: PrattLoweringCtx, c: WriterLowering.LowerBranchCtx): Expr {
		final branch: ShapeNode = c.branch;
		final writeFnName: String = c.writeFnName;
		final hasPratt: Bool = c.hasPratt;
		final argNames: Array<String> = c.argNames;
		final ternaryOp: String = branch.annotations[AnnotationKeys.TERNARY_OP];
		final tPrec: Int = (branch.annotations[AnnotationKeys.TERNARY_PREC]: Int);
		final sep: String = (branch.annotations[AnnotationKeys.TERNARY_SEP]: String);
		// ω-compare-operand-linewrap: mark the ternary CONDITION's opt so a
		// `==`/`!=` compare that IS the condition suppresses its operand-overflow
		// break (`lowerInfixBranch` reads `opt._inTernaryCond`) -- the fork breaks
		// the ternary `?`/`:`, not the compare. Only the cond opt carries the
		// flag; `middleCall` / `rightCall` use the plain `opt`.
		final condCall: Expr = guardOpenLeft(
			writeFnName, macro $i{argNames[0]}, tPrec + 1, tPrec,
			makeWriteCall(writeFnName, macro $i{argNames[0]}, hasPratt, tPrec + 1, macro _setInTernaryCond(opt, true))
		);
		// Both arms follow a token of the ternary (`?` / `:`), so neither is the arrow-body lead.
		final middleCall: Expr = makeWriteCall(
			writeFnName, macro $i{argNames[1]}, hasPratt, -1, closerTailGlueBranchOpt(branch, macro _clearArrowBodyLead(opt, opt))
		);
		final rightCall: Expr = makeWriteCall(
			writeFnName, macro $i{argNames[2]}, hasPratt, -1, closerTailGlueBranchOpt(branch, macro _clearArrowBodyLead(opt, opt))
		);
		// ω-ternary-wrap: dispatch to the chain-emit engine with a
		// degenerate 3-item / 2-op chain (items = [cond, then, else],
		// ops = [ternaryOp, sep]). `BinaryChainEmit.shapeNoWrap`
		// produces `cond ? then : else` with `' op '` spacing —
		// byte-equivalent to the prior flat emit when the cascade
		// resolves to NoWrap (default). `OnePerLineAfterFirst` +
		// BeforeLast (haxe-formatter `ternaryExpression` canonical
		// break shape) yields `cond\n\t? then\n\t: else`. The chain
		// extractor is intentionally NOT applied here: nested ternary
		// `Ternary(a, b, Ternary(c, d, e))` renders the inner ternary
		// as a self-contained leaf Doc through the standard writer
		// path — each `?:` node runs the cascade independently.
		// Collapsing nested ternaries into a single chain is a future
		// slice (no current fixture demands it).
		final rulesExpr: Expr = optFieldAccess('ternaryWrap');
		final inlineBranchExpr: Expr = multilineBranchInlineExpr(pc, branch, argNames);
		final tailBlockExpr: Expr = tailBlockHugExpr(pc, branch, argNames);
		final tailGlueExpr: Expr = closerTailGlueExpr(pc, branch, argNames);
		final blockBranchesExpr: Expr = blockBranchGlueExpr(pc, branch, argNames);
		final simpleShapeExpr: Expr = ternarySimpleShapeExpr(pc, branch, argNames);
		// ω-keep-ternary-operand-comment: the two operand-trailing slots grown by
		// `@:fmt(captureTernaryTrail)`. Each attaches to its operand's Doc so the
		// comment travels with the operand under EVERY shape the cascade can pick.
		// A LINE comment additionally forces the `shapeKeep` layout with
		// every gap broken — a `//` runs to the newline, so leaving `? then` or
		// `: else` glued after it would comment the rest of the ternary out. So
		// does a BLOCK comment running on past its first line: the token after it
		// must start the next line, which is where the condition's slot requires it
		// and where the THEN slot, closed by the mandatory `:`, keeps it on reparse.
		// A one-line block comment is inline-safe: it rides along and the cascade
		// still decides the layout (`a /* c */ ? b : c` stays flat when it fits).
		final trivia: Bool = pc.ctx.trivia;
		final condTrailAccess: Null<Expr> = trivia ? altSlotAccess(branch, branch.children.length, argNames, TernaryCondTrail) : null;
		final thenTrailAccess: Null<Expr> = trivia ? altSlotAccess(branch, branch.children.length, argNames, TernaryThenTrail) : null;
		final trailDecl: Expr = condTrailAccess != null && thenTrailAccess != null
			? macro {
				final _condTrail: Null<String> = ${condTrailAccess};
				final _thenTrail: Null<String> = ${thenTrailAccess};
				if (_condTrail != null) {
					_items[0] = _dc([_items[0], trailingCommentDocVerbatim(_condTrail, opt)]);
					if (StringTools.startsWith(_condTrail, '//') || _condTrail.indexOf('\n') >= 0) _forceKeep = true;
				}
				if (_thenTrail != null) {
					_items[1] = _dc([_items[1], trailingCommentDocVerbatim(_thenTrail, opt)]);
					if (StringTools.startsWith(_thenTrail, '//') || _thenTrail.indexOf('\n') >= 0) _forceKeep = true;
				}
			}
			: macro {};
		final ownDecl: Expr = trivia
			? macro {
				${ternaryOwnLineRun(branch, argNames, 0, TernaryCondOwn)};
				${ternaryOwnLineRun(branch, argNames, 1, TernaryThenOwn)};
			}
			: macro {};
		final leadDecl: Expr = trivia
			? macro {
				${ternaryAfterOpRun(branch, argNames, 1, TernaryThenLead)};
				${ternaryAfterOpRun(branch, argNames, 2, TernaryElseLead)};
			}
			: macro {};
		return macro {
			// omega-ternary-operand-chain-nest: consume the chain-nest flag HERE, the
			// way every other chain dispatch does (`lowerInfixChain`'s
			// `_clearCallArgChainNest`). This dispatch passes `nestSuppress = false`
			// — a ternary ALWAYS adds its own +cols for the `?` / `:` lines — so the
			// +cols the flag advertises (a leading-break call argument's Nest, or the
			// `#if`-splice tail's enclosing chain) is NOT the base indent of the
			// OPERANDS: their branch line is. Left set, an operand that is itself a
			// chain suppresses ITS continuation Nest and the continuation co-indents
			// with `?` / `:`, reading as a third ternary rung
			// (`cond\n? a\n+ b\n: ''`). Every other host already cleared the flag
			// before the ternary saw it (an enclosing chain / paren consumed it),
			// which is why only the call-arg context rendered wrong.
			final opt = _clearCallArgChainNest(opt);
			final _items: Array<anyparse.core.Doc> = [$condCall, $middleCall, $rightCall];
			final _ops: Array<String> = [$v{ternaryOp}, $v{sep}];
			var _forceKeep: Bool = false;
			$trailDecl;
			$ownDecl;
			$leadDecl;
			// ternary-rest-aware: measure the ternary's trailing rest-of-stack
			// (the statement `;`, an enclosing argument `,`, ...) so a ternary whose
			// flat body ends AT the line limit but whose physical line overflows
			// breaks its `?`/`:` - the plain `Group(IfBreak)` pivot measures only
			// `col + flatWidth` and ignores that trailing content, leaving such a
			// ternary glued while the fork wraps it (which then opened an inner
			// branch paren or spilled past the limit). The fork wraps the ternary
			// in every host context (return / assignment / bare statement /
			// array / object field / lambda body / call argument) EXCEPT two,
			// where it keeps the ternary flat and wraps the host instead: a
			// string-interpolation body (`_chainModeOverride == NoWrap`, set at the
			// `${...}` body - the fork never wraps an interpolation) and a ternary
			// kept inside an explicit expression paren (`_keepChainInParen` - that
			// paren owns the wrap and opens itself, `return a + (cond ? b : c)`).
			// ω-keep-ternary-operand-comment: a line comment on an operand breaks
			// EVERY gap (`_ternaryBreaks` all-true under `_forceKeep`) at `BeforeLast`,
			// which is both the only safe shape and the canonical broken ternary
			// the cascade itself emits (`cond\n\t? then\n\t: else`) — so the round
			// trip is byte-stable from the second pass on. The location is PINNED
			// rather than taken from the cascade: `AfterLast` emits ` ?` before the
			// break, which the comment would swallow.
			final _ternaryBreaks: Null<Array<Bool>> = _forceKeep ? [ for (_ in _ops) true ] : null;
			final _ternaryKeepLoc: Null<anyparse.format.wrap.WrappingLocation> = _forceKeep
				? anyparse.format.wrap.WrappingLocation.BeforeLast : null;
			final _inner: anyparse.core.Doc = anyparse.format.wrap.BinaryChainEmit.emit(
				_items, _ops, opt, $rulesExpr, false, false, _ternaryBreaks, _forceKeep, null,
				opt._chainModeOverride != anyparse.format.wrap.WrapMode.NoWrap && !opt._keepChainInParen, _ternaryKeepLoc,
				$inlineBranchExpr, null, null, null, $tailBlockExpr, $tailGlueExpr, null, $blockBranchesExpr, $simpleShapeExpr
			);
			if ($v{tPrec} < ctxPrec)
				_dc([_dt('('), _inner, _dt(')')])
			else
				_inner;
		};
	}

	/**
	 * The own-line comments above a ternary's `?` or `:` (`@:fmt(captureTernaryTrail)`), written after the operand
	 * `_items[item]` that precedes the operator, each on a line of its own at the operator's indent; nothing for a branch
	 * without the slot. Only the source-faithful shape puts the operator on the next line, so a run forces it. That shape
	 * nests every item but the first, which takes the indent here.
	 */
	private static function ternaryOwnLineRun(branch: ShapeNode, argNames: Array<String>, item: Int, slot: WriterLowering.AltSlot): Expr {
		final access: Null<Expr> = altSlotAccess(branch, branch.children.length, argNames, slot);
		if (access == null) return macro {};
		final lines: Expr = macro _dc([ for (_i in 0..._run.length) _dc([_dhl(), leadingCommentDocRun(_run, _i, opt)]) ]);
		final placed: Expr = item == 0
			? macro _dn(opt.indentChar == anyparse.format.IndentChar.Space ? opt.indentSize : opt.tabWidth, $lines) : lines;
		return macro {
			final _run: Array<String> = $access;
			if (_run.length > 0) {
				_items[$v{item}] = _dc([_items[$v{item}], $placed]);
				_forceKeep = true;
			}
		};
	}

	/**
	 * The run after a ternary's `?` or `:` (`@:fmt(captureAfterOp)`), put between the operator and the operand
	 * `_items[item]`, as the assignment-class infix emit places its own; nothing for a branch without the slot. Unlike an
	 * operand-trailing comment it needs no forced layout: the operator is already written before it, and the line break
	 * that ends a line comment breaks the ternary by itself.
	 */
	private static function ternaryAfterOpRun(branch: ShapeNode, argNames: Array<String>, item: Int, slot: WriterLowering.AltSlot): Expr {
		final access: Null<Expr> = altSlotAccess(branch, branch.children.length, argNames, slot);
		if (access == null) return macro {};
		final runDoc: Expr = WriterLoweringSupport.afterLeadDoc(macro _run);
		return macro {
			final _run: Array<String> = $access;
			if (_run.length > 0) _items[$v{item}] = _dc([$runDoc, _items[$v{item}]]);
		};
	}

	/**
	 * The ternary's `inlineMultilineBranch` verdict for `BinaryChainEmit.emit`, read off
	 * `@:fmt(multilineBranchInline('<optBoolField>', '<predicate>'))`: the option is on AND the
	 * grammar's predicate finds a multi-line block in the then or the else operand. The predicate is
	 * the grammar's, so this lowering never spells a block constructor; with no such flag the verdict
	 * is a constant `false` and the emit is byte-identical.
	 */
	private static function multilineBranchInlineExpr(pc: PrattLoweringCtx, branch: ShapeNode, argNames: Array<String>): Expr {
		final read: Null<{ opt: Expr, pred: Expr }> = optPredArgs(pc, branch, 'multilineBranchInline', OPT_BOOL_FIELD);
		if (read == null) return macro false;
		final optAccess: Expr = read.opt;
		final pred: Expr = read.pred;
		return macro $optAccess && ($pred($i{argNames[1]}) || $pred($i{argNames[2]}));
	}

	/**
	 * The option access and the grammar predicate a ternary `@:fmt(<flag>('<option>', '<predicate>'))`
	 * names, or null when the branch carries no such flag; any other argument count is a fatal error.
	 */
	private static function optPredArgs(
		pc: PrattLoweringCtx, branch: ShapeNode, flag: String, optRole: String
	): Null<{ opt: Expr, pred: Expr }> {
		final args: Null<Array<String>> = branch.fmtReadStringArgs(flag);
		if (args == null) return null;
		if (args.length != 2)
			Context.fatalError(
				'WriterLowering: @:fmt($flag) expects 2 string args ($optRole, predicate), got ${args.length}', Context.currentPos()
			);
		return { opt: optFieldAccess(args[0]), pred: AstPredLowering.predFnExpr(pc.shape.root, pc.ctx.trivia, false, args[1]) };
	}

	/**
	 * The ternary's `tailBlockMaxThen` for `BinaryChainEmit.emit`, read off
	 * `@:fmt(tailBlockHug('<optIntField>', '<predicate>'))`: the option's cap when it is positive AND the
	 * grammar's predicate finds the else operand ending in a tail block, else `0`, the hug off. Only the
	 * else operand is asked: a block ending the then branch would hide the `: else` behind it.
	 */
	private static function tailBlockHugExpr(pc: PrattLoweringCtx, branch: ShapeNode, argNames: Array<String>): Expr {
		final read: Null<{ opt: Expr, pred: Expr }> = optPredArgs(pc, branch, 'tailBlockHug', OPT_INT_FIELD);
		if (read == null) return macro 0;
		final optAccess: Expr = read.opt;
		final pred: Expr = read.pred;
		return macro $optAccess > 0 && $pred($i{argNames[2]}) ? $optAccess : 0;
	}

	/**
	 * The ternary's `blockBranches` for `BinaryChainEmit.emit`, read off
	 * `@:fmt(blockBranchGlue('<optField>', '<predicate>'))`: the option's value when the grammar's predicate accepts BOTH
	 * branches, else `TernaryBlockBranches.Off`, the glue off; whether both branches render on several lines is the emit's
	 * reading.
	 */
	private static function blockBranchGlueExpr(pc: PrattLoweringCtx, branch: ShapeNode, argNames: Array<String>): Expr {
		final read: Null<{ opt: Expr, pred: Expr }> = optPredArgs(pc, branch, 'blockBranchGlue', 'optField');
		return read == null
			? macro anyparse.format.wrap.TernaryBlockBranches.Off
			: macro ${read.pred}($i{argNames[1]}) && ${read.pred}($i{argNames[2]})
				? ${read.opt} : anyparse.format.wrap.TernaryBlockBranches.Off;
	}

	/**
	 * The ternary's `simpleShape` for `BinaryChainEmit.emit`, read off `@:fmt(simpleBranchesOneLine('<optField>',
	 * '<predicate>'))`, whose predicate is asked of each branch, `@:fmt(simpleBranchesMaxWeight('<optField>', '<weight>'))`,
	 * whose weight function replaces that predicate with a sum of the two branches' weights held against the option while
	 * the option is above zero, `@:fmt(simpleBranchesLightThen('<optField>', '<nestedPredicate>'))`, which also accepts any
	 * else branch the predicate does not call nested beside a then branch weighing no more than the option (the weight
	 * function is `simpleBranchesMaxWeight`'s), and `@:fmt(simpleHeadOneLine('<optField>', '<predicate>'))`, whose predicate
	 * is asked of the three operands together. The two verdicts, one line and head, are separate flags, so a ternary may hold
	 * both. Whether a branch renders on several lines is the emit's reading.
	 */
	private static function ternarySimpleShapeExpr(pc: PrattLoweringCtx, branch: ShapeNode, argNames: Array<String>): Expr {
		final branches: Null<{ opt: Expr, pred: Expr }> = optPredArgs(pc, branch, 'simpleBranchesOneLine', OPT_BOOL_FIELD);
		final weights: Null<{ opt: Expr, pred: Expr }> = optPredArgs(pc, branch, 'simpleBranchesMaxWeight', OPT_INT_FIELD);
		final head: Null<{ opt: Expr, pred: Expr }> = optPredArgs(pc, branch, 'simpleHeadOneLine', OPT_BOOL_FIELD);
		final thenArg: Expr = macro $i{argNames[1]};
		final elseArg: Expr = macro $i{argNames[2]};
		final plainPair: Null<Expr> = branches == null ? null : macro ${branches.pred}($thenArg) && ${branches.pred}($elseArg);
		final capped: Null<Expr> = weights == null || plainPair == null
			? plainPair : macro ${weights.opt} > 0 ? ${weights.pred}($thenArg) + ${weights.pred}($elseArg) <= ${weights.opt} : $plainPair;
		final light: Null<{ opt: Expr, pred: Expr }> = optPredArgs(pc, branch, 'simpleBranchesLightThen', OPT_INT_FIELD);
		final freed: Null<Expr> = light == null || weights == null
			? null : macro ${light.opt} > 0 && ${weights.pred}($thenArg) <= ${light.opt} && !${light.pred}($elseArg);
		final pair: Null<Expr> = capped == null || freed == null ? capped : macro $capped || $freed;
		final oneLine: Expr = branches == null || pair == null ? macro false : macro ${branches.opt} && $pair;
		final headed: Expr = head == null ? macro false : macro ${head.opt} && ${head.pred}($i{argNames[0]}, $thenArg, $elseArg);
		return macro anyparse.format.wrap.TernarySimpleShape.of($oneLine, $headed);
	}

	/**
	 * The ternary's `tailGlueMax` for `BinaryChainEmit.emit`, read off
	 * `@:fmt(closerTailGlue('<optIntField>', '<predicate>'))`: the option's cap when it is positive, the grammar's predicate
	 * accepts BOTH branches, the ternary is not nested in another one (neither in its condition, `_inTernaryCond`, nor in a
	 * branch, `_inTernaryBranch`) and not the content of an explicit paren, which owns its wrap (`_keepChainInParen`), else
	 * `0`, the glue off.
	 */
	private static function closerTailGlueExpr(pc: PrattLoweringCtx, branch: ShapeNode, argNames: Array<String>): Expr {
		final read: Null<{ opt: Expr, pred: Expr }> = optPredArgs(pc, branch, 'closerTailGlue', OPT_INT_FIELD);
		return read == null
			? macro 0
			: macro ${read.opt} > 0
				&& !opt._inTernaryCond && !opt._inTernaryBranch && !opt._keepChainInParen
				&& ${read.pred}($i{argNames[1]})
				&& ${read.pred}($i{argNames[2]})
				? ${read.opt} : 0;
	}

	/**
	 * The opt a ternary branch is written with: `base`, marked `_inTernaryBranch` while the `@:fmt(closerTailGlue)` option is
	 * on, so a ternary inside the branch keeps its own layout. `base` itself for a branch with no such flag.
	 */
	private static function closerTailGlueBranchOpt(branch: ShapeNode, base: Expr): Expr {
		final args: Null<Array<String>> = branch.fmtReadStringArgs('closerTailGlue');
		if (args == null || args.length == 0) return base;
		final optAccess: Expr = optFieldAccess(args[0]);
		return macro _setInTernaryBranch($base, $optAccess > 0, opt);
	}

	/**
	 * The infix chain's `headLift` for `BinaryChainEmit.emit`, read off `@:fmt(chainHeadLift('<optBoolField>'))`: the option,
	 * except in the content of an explicit paren, which owns its wrap (`_keepChainInParen`, read before the chain's opt clears
	 * it); `false` for a branch with no such flag.
	 */
	private static function chainHeadLiftExpr(branch: ShapeNode): Expr {
		final args: Null<Array<String>> = branch.fmtReadStringArgs('chainHeadLift');
		if (args == null || args.length == 0) return macro false;
		final optAccess: Expr = optFieldAccess(args[0]);
		return macro $optAccess && !opt._keepChainInParen;
	}

	/**
	 * The `openRightField` case of `branch`, a constructor of `typePath`: a ternary is open at its own precedence, an infix
	 * node whose right operand is of this rule as far as that operand is (`helperName` asked of it), a keyword atom over a
	 * whole expression (`atomOpenCase`) at 0. Null for a branch nothing can be read into the right of.
	 */
	private static function openRightCase(
		pc: PrattLoweringCtx, branch: ShapeNode, typePath: String, helperName: String, pos: Position
	): Null<Case> {
		final none: Int = WriterPrattLowering.OPEN_NONE;
		final prec: Null<Int> = branch.annotations[AnnotationKeys.PRATT_PREC];
		final tPrec: Null<Int> = branch.annotations[AnnotationKeys.TERNARY_PREC];
		final children: Array<ShapeNode> = branch.children;
		final arity: Int = children.length + pc.branchExtraArgs(branch);
		final ctorRef: Expr = MacroStringTools.toFieldExpr(pc.ruleCtorPath(typePath, branch.annotations[AnnotationKeys.BASE_CTOR]));
		if (prec == null && tPrec == null) return atomOpenCase(branch, typePath, arity, ctorRef, pos);
		final body: Expr = if (tPrec != null) {
			macro $v{tPrec} < ctx ? $v{none} : 0;
		} else {
			final right: ShapeNode = children[1];
			final rightRef: Null<String> = right.kind == Ref ? right.annotations[AnnotationKeys.BASE_REF] : null;
			// A right operand of another rule (`a is T`) ends in that rule's own syntax.
			if (rightRef == null || simpleName(rightRef) != simpleName(typePath)) return null;
			final rightPrec: Int = branch.annotations[AnnotationKeys.PRATT_RIGHT_PREC];
			macro $v{prec} < ctx ? $v{none} : {
				final _o: Int = $i{helperName}(_r, $v{rightPrec});
				_o < $v{rightPrec} ? _o : $v{rightPrec};
			};
		};
		final args: Array<Expr> = [ for (i in 0...arity) tPrec == null && i == 1 ? macro _r : macro _ ];
		return { values: [{ expr: ECall(ctorRef, args), pos: pos }], expr: body, guard: null };
	}

	/**
	 * The `openRightField` case of a branch of no precedence: a keyword atom whose whole operand is an unbracketed expression
	 * of this rule (`untyped e`, `cast e`, `return e`) takes everything to its right — unless, under
	 * `@:fmt(atomOperandWhen(…))`, a listed atom ends the operand (`cast (x : Int)`). Null for any other branch.
	 */
	private static function atomOpenCase(branch: ShapeNode, typePath: String, arity: Int, ctorRef: Expr, pos: Position): Null<Case> {
		if (!keywordAtomOverWholeExpr(branch, typePath)) return null;
		final none: Int = WriterPrattLowering.OPEN_NONE;
		final atomWhen: Array<String> = branch.fmtReadStringArgs('atomOperandWhen') ?? [];
		final listed: Expr = { expr: EArrayDecl([ for (n in atomWhen) macro $v{n} ]), pos: pos };
		final atomBody: Expr = atomWhen.length == 0 ? macro 0 : macro $listed.contains(Type.enumConstructor(_r)) ? $v{none} : 0;
		final atomArgs: Array<Expr> = [ for (i in 0...arity) i == 0 && atomWhen.length > 0 ? macro _r : macro _ ];
		return { values: [{ expr: ECall(ctorRef, atomArgs), pos: pos }], expr: atomBody, guard: null };
	}

	/**
	 * Whether `branch` is a keyword atom whose one child is a whole expression of `typePath` (unless
	 * an `@:fmt(atomOperandWhen)` atom ends it — `openRightField` asks that at run time) with
	 * nothing after it — the operand parsed at the loosest precedence (`Lowering.lowerKwRefBranch`
	 * without `@:fmt(atomOperand)`), so anything written after the atom joins that operand.
	 */
	private static function keywordAtomOverWholeExpr(branch: ShapeNode, typePath: String): Bool {
		final children: Array<ShapeNode> = branch.children;
		if (children.length != 1 || branch.annotations[AnnotationKeys.KW_LEAD_TEXT] == null) return false;
		if (branch.annotations[AnnotationKeys.LIT_TRAIL_TEXT] != null || branch.fmtHasFlag('atomOperand')) return false;
		final only: ShapeNode = children[0];
		final ref: Null<String> = only.kind == Ref ? only.annotations[AnnotationKeys.BASE_REF] : null;
		return ref != null && simpleName(ref) == simpleName(typePath);
	}

	/**
	 * `@:fmt(operandChain[('<spaceKnob>')])` on a right-associative infix ctor of one rule: the whole right spine is
	 * written as one chain by `OperandChainEmit`, so an operand knows whether the one before it is the chain's head. The
	 * operator takes one space before it and, after it, the `WhitespacePolicy` knob's `After` side (a space when no knob
	 * is named). Under `@:fmt(captureChainNewline)` the comment trailing an operand rides it, and the ones after an
	 * operator are written before its right operand.
	 */
	private static function lowerInfixOperandChain(pc: PrattLoweringCtx, c: WriterLowering.LowerBranchCtx): Expr {
		final branch: ShapeNode = c.branch;
		final argNames: Array<String> = c.argNames;
		final arity: Int = branch.children.length;
		final prec: Int = (branch.annotations[AnnotationKeys.PRATT_PREC]: Int);
		final leftCtx: Int = prec + 1;
		final rightCtx: Int = branch.annotations[AnnotationKeys.PRATT_RIGHT_PREC];
		final opText: String = getOperatorText(branch);
		final captures: Bool = pc.ctx.trivia && TriviaPairAltCtor.isInfixChainBranch(branch);
		final cols: Expr = macro opt.indentChar == anyparse.format.IndentChar.Space ? opt.indentSize : opt.tabWidth;
		final chainArgs: Array<String> = branch.fmtReadStringArgs(OPERAND_CHAIN) ?? [];
		// The option that grants the break after a multi-line body is the chain's own: its operands never inherit it.
		final breakFlag: Null<String> = chainArgs[1];
		final breaks: Expr = breakFlag == null ? macro false : optFieldAccess(breakFlag);
		final operandOpt: Null<Expr> = typedefClearedOperandOpt(branch, breakFlag == null ? null : macro _operandOpt);
		inline function leftWrite(value: Expr): Expr
			return guardOpenLeft(c.writeFnName, value, leftCtx, prec, makeWriteCall(c.writeFnName, value, c.hasPratt, leftCtx, operandOpt));
		// One gap's comments, pushed in lockstep with the operand that precedes it.
		function gap(lead: Expr, after: Expr, own: Expr): Expr return macro {
			final _lc: Null<String> = $lead;
			if (_lc != null) _items[_items.length - 1] = _dc([_items[_items.length - 1], trailingCommentDocVerbatim(_lc, opt)]);
			_leadLine.push(_lc != null && !StringTools.startsWith(_lc, '/*'));
			final _ac: Null<String> = $after;
			final _run: Array<String> = _ac == null ? $own : [_ac].concat($own);
			_afters.push(_run.length == 0 ? null : leadingCommentsBefore(_run, _dn($cols, _dhl()), opt));
		};
		final plainGap: Expr = macro {
			_leadLine.push(false);
			_afters.push(null);
		};
		inline function slot(kind: WriterLowering.AltSlot): Expr return altSlotAccess(branch, arity, argNames, kind) ?? macro null;
		final outerGap: Expr = captures ? gap(slot(ChainLeadComment), slot(ChainAfterComment), slot(ChainOwnComments)) : plainGap;
		final extra: Int = pc.branchExtraArgs(branch);
		final innerArgs: Array<Expr> = [macro _l, macro _r];
		if (captures) for (name in ['_', '_glc', '_gac', '_goc']) innerArgs.push(macro $i{name});
		while (innerArgs.length < arity + extra) innerArgs.push(macro _);
		final ctorRef: Expr = MacroStringTools.toFieldExpr(pc.ruleCtorPath(c.typePath, branch.annotations[AnnotationKeys.BASE_CTOR]));
		final innerCase: Case = {
			values: [{ expr: ECall(ctorRef, innerArgs), pos: Context.currentPos() }],
			expr: macro {
				_items.push(${leftWrite(macro _l)});
				${captures ? gap(macro _glc, macro _gac, macro _goc) : plainGap};
				_gather(_r);
			}
		};
		final tailCase: Case = {
			values: [macro _],
			expr: macro _items.push(${makeWriteCall(c.writeFnName, macro _e, c.hasPratt, rightCtx, operandOpt)})
		};
		final gatherSwitch: Expr = { expr: ESwitch(macro _e, [innerCase, tailCase], null), pos: Context.currentPos() };
		final argTypeCT: ComplexType = pc.ruleValueCT(c.typePath);
		final knob: Null<String> = chainArgs[0];
		final clearBreak: Expr = breakFlag == null ? macro {} : {
			final target: Expr = { expr: EField(macro _cleared, breakFlag), pos: Context.currentPos() };
			macro final _operandOpt = if ($breaks) {
				final _cleared = _copyOpt(opt);
				$target = false;
				_cleared;
			} else {
				opt;
			};
		};
		final spaced: Expr = knob == null ? macro _dc([_dt($v{opText}), _dop(' ')]) : operandChainOp(opText, knob);
		return macro {
			$clearBreak;
			final _items: Array<anyparse.core.Doc> = [${leftWrite(macro $i{argNames[0]})}];
			final _afters: Array<Null<anyparse.core.Doc>> = [];
			final _leadLine: Array<Bool> = [];
			$outerGap;
			function _gather(_e: $argTypeCT): Void $gatherSwitch;
			_gather($i{argNames[1]});
			final _inner: anyparse.core.Doc = anyparse.format.wrap.OperandChainEmit.emit(
				_items, $v{opText}, $spaced, _afters, _leadLine, $cols, $breaks
			);
			if ($v{prec} < ctxPrec)
				_dc([_dt('('), _inner, _dt(')')])
			else
				_inner;
		};
	}

	/**
	 * The infix chain's operand weights (`ChainWeights`), read off `@:fmt(chainWeights('<optIntField>', '<optIntField>',
	 * '<weight>'))`: the cap of a shared continuation line, the cap of a last line that rides a closing line, and the grammar's
	 * weight function. `init` is the value the chain hands to its emit, null while both options are off, and `weigh` adds the weight
	 * of the operand `_e` to `_operandWeights`; a branch with no such flag has none. Any other argument count is a fatal error.
	 */
	private static function chainWeightsExpr(pc: PrattLoweringCtx, branch: ShapeNode): { init: Expr, weigh: Expr } {
		final args: Null<Array<String>> = branch.fmtReadStringArgs('chainWeights');
		if (args == null) return { init: macro null, weigh: macro {} };
		if (args.length != 3)
			Context.fatalError(
				'WriterLowering: @:fmt(chainWeights) expects 3 string args (optIntField, optIntField, weight), got ${args.length}',
				Context.currentPos()
			);
		final maxSum: Expr = optFieldAccess(args[0]);
		final maxTail: Expr = optFieldAccess(args[1]);
		final weight: Expr = AstPredLowering.predFnExpr(pc.shape.root, pc.ctx.trivia, false, args[2]);
		final weighs: Expr = macro $maxSum > 0 || $maxTail > 0;
		return {
			init: macro $weighs ? {
				operands: _operandWeights,
				maxSum: $maxSum,
				maxTail: $maxTail,
				lineWidth: opt.lineWidth
			} : null,
			weigh: macro if ($weighs) _operandWeights.push($weight(_e))
		};
	}

}
#end
