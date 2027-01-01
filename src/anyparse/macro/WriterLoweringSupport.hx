package anyparse.macro;

#if macro
import anyparse.core.ShapeTree;
import anyparse.macro.WriterLowering.AltSlot;
import haxe.macro.Context;
import haxe.macro.Expr;

using StringTools;
using Lambda;
using anyparse.macro.MetaInspect;

/**
 * Pass 3W — the shared writer-lowering vocabulary.
 *
 * Everything the writer half of the macro says about a grammar node
 * BEFORE it decides a layout: how to reach a field on the generated
 * `value` (`optFieldAccess` and the `before*Access` trivia-slot
 * readers, the `AltSlot` index arithmetic), how to spell a `Doc`
 * constructor call (`dcCall`, `makeWriteCall`), how to read a
 * `@:fmt(...)` argument (`firstFmtFlag`, `fmtReadCall`,
 * `fmtFirstStringArg`, `fmtSingleStringArg`, `ctorBranchHasFlag`,
 * `readBodyPolicyDual`), and the small shape predicates every family
 * asks (`hasPrattBranch`, `isBlockCtorBranch`, `isBareTryparseStar`).
 *
 * Extracted from `WriterLowering` because it is a LAYER, not a family:
 * `optFieldAccess` alone had a fan-in of 46 there, and four sibling
 * modules already reached in for it through `@:access`. Its callers
 * spell these names unqualified — `import
 * anyparse.macro.WriterLoweringSupport.*;` plus a class-level
 * `@:access` is what keeps every call site verbatim across the move,
 * and is why the members stayed private rather than being widened.
 *
 * Every member is static: nothing here reads a build's `_shape` /
 * `_formatInfo` / `LoweringCtx`, which is exactly what made this the
 * layer that could leave.
 */
final class WriterLoweringSupport {

	/** The Star flag naming a function signature whose continuation indent depends on its body. */
	private static final BODY_AWARE_FLAG: String = 'bodyAwareCompactIndent';

	/** The Star flag naming a function-type signature that takes no additional indent unless nested in another type. */
	private static final NESTED_FLAG: String = 'compactUnlessNested';

	/**
	 * The Doc for a `<field>AfterLead` run, emitted right after the lead literal and its own spacing: an inline
	 * block comment is followed by a space, anything else by a line break one indent deeper, so the field's value
	 * never lands inside a line comment. That break yields to one the value already opens with (an arrow body that
	 * breaks after `->`), so the two never make a blank line. Nothing when the run is empty.
	 */
	public static function afterLeadDoc(access: Expr): Expr {
		return macro leadingCommentsBefore(
			$access, _dn(opt.indentChar == anyparse.format.IndentChar.Space ? opt.indentSize : opt.tabWidth, _dohsbh()), opt
		);
	}

	/**
	 * The lead, its run and the value for a non-empty `<field>AfterLead` run: a run of inline blocks keeps the value
	 * behind it; a run breaking a line anywhere puts the rest of the run and the value inside one indent step, so the
	 * value's own later lines (a broken literal, wrapped call args) nest under it as after a width break of the lead.
	 */
	public static function afterLeadSeatedDoc(leadText: String, access: Expr, writeCall: Expr): Expr {
		return macro anyparse.runtime.CommentRun.hasBreak($access)
			? _dc([
				_dt($v{leadText}),
				_dop(' '),
				_dn(
					opt.indentChar == anyparse.format.IndentChar.Space ? opt.indentSize : opt.tabWidth,
					_dc([leadingCommentsBefore($access, _dohsbh(), opt), $writeCall])
				)
			])
			: _dc([_dt($v{leadText}), _dop(' '), ${afterLeadDoc(access)}, $writeCall]);
	}

	/**
	 * Build the field-access Expr `opt.<fieldName>` — used everywhere the
	 * generated writer reads a `WriteOptions` knob (cascade rules, body
	 * policy flags, leftCurly placement, etc.). Replaces 4-line inline
	 * `optFieldAccess(name)`
	 * boilerplate at every such site.
	 *
	 * The sites that build the access with a non-`Context.currentPos()`
	 * position (the `interMemberInfo` / `staticVarSubdivInfo` per-info
	 * loops, now in `TriviaBlockLowering`) stay inline — the helper
	 * assumes `Context.currentPos()`.
	 */
	private static inline function optFieldAccess(fieldName: String): Expr {
		return { expr: EField(macro opt, fieldName), pos: Context.currentPos() };
	}

	/** The function a `@:fmt` hook flag names, as an expression to call. */
	private static inline function hookFn(path: String): Expr {
		return haxe.macro.MacroStringTools.toFieldExpr(path.split('.'));
	}

	/** The generated read `value.<fieldName>` of the struct being written — a field, or a trivia slot named after one. */
	private static inline function valueFieldAccess(fieldName: String): Expr {
		return { expr: EField(macro value, fieldName), pos: Context.currentPos() };
	}

	/**
	 * Build the field-access Expr `value.<fieldName><BEFORE_NEWLINE_SUFFIX>`
	 * for a trivia-bearing struct field's `<field>BeforeNewline:Bool` synth slot
	 * (created by `TriviaTypeSynth.isBareNonFirstRef`). The slot reads `true`
	 * when the parser captured a source newline in the gap before the field.
	 *
	 * Used by `lowerStruct` for source-newline preservation paths
	 * (issue_48-v2 bare-ref hardline).
	 */
	private static inline function beforeNewlineAccess(fieldName: String): Expr {
		return { expr: EField(macro value, fieldName + TriviaTypeSynth.BEFORE_NEWLINE_SUFFIX), pos: Context.currentPos() };
	}

	/** ω-region-prefix-blank — `value.<field>BeforeBlank`, sibling of `beforeNewlineAccess`. */
	private static inline function beforeBlankAccess(fieldName: String): Expr {
		return { expr: EField(macro value, fieldName + TriviaTypeSynth.BEFORE_BLANK_SUFFIX), pos: Context.currentPos() };
	}

	/** `value.<field>BeforeLeadingNewline`, read only where `@:fmt(inlineSep)` grew the slot. */
	private static inline function beforeLeadingNewlineAccess(fieldName: String): Expr {
		return { expr: EField(macro value, fieldName + TriviaTypeSynth.BEFORE_LEADING_NEWLINE_SUFFIX), pos: Context.currentPos() };
	}

	/**
	 * ω-598-member-leading-comment — build `value.<fieldName>BeforeLeading`,
	 * the `Array<String>` of verbatim comments the parser captured in the gap
	 * before a bare non-first Ref field (synth via
	 * `TriviaTypeSynth.isBareNonFirstRef`). Non-empty only when a comment was
	 * dropped between the preceding content (e.g. a member modifier) and the
	 * field's first token; emitted by the bare-Ref non-first separator.
	 */
	private static inline function beforeLeadingAccess(fieldName: String): Expr {
		return { expr: EField(macro value, fieldName + TriviaTypeSynth.BEFORE_LEADING_SUFFIX), pos: Context.currentPos() };
	}

	/**
	 * The `suppressAdditionalIndent` answer a struct Star hands `WrapList.emit`: `false` without
	 * `@:fmt(bodyAwareCompactIndent)`, `true` for the bare flag (an owner with no body), and for
	 * `bodyAwareCompactIndent('<bodyField>', '<emptyPredicate>')` the grammar's typed predicate
	 * applied to `value.<bodyField>` — a signature whose body is empty takes no additional indent.
	 * `@:fmt(compactUnlessNested)` alone answers `!opt._inNestedType`: a function TYPE has no body,
	 * so it continues one unit past its line, and two only while nested in another type.
	 */
	private static function bodyEmptySuppressExpr(starNode: ShapeNode, rootTypePath: String, trivia: Bool): Expr {
		if (!starNode.fmtHasFlag(BODY_AWARE_FLAG)) return starNode.fmtHasFlag(NESTED_FLAG) ? macro !opt._inNestedType : macro false;
		final args: Null<Array<String>> = starNode.fmtReadStringArgs(BODY_AWARE_FLAG);
		if (args == null || args.length == 0) return macro true;
		if (args.length != 2)
			Context.fatalError(
				'@:fmt($BODY_AWARE_FLAG) takes no argument or (\'<bodyField>\', \'<emptyPredicate>\')', Context.currentPos()
			);
		final bodyAccess: Expr = { expr: EField(macro value, args[0]), pos: Context.currentPos() };
		return AstPredLowering.predCallExpr(rootTypePath, trivia, false, args[1], [bodyAccess]);
	}

	/**
	 * Resolves the positional argument access expression for a synth-ctor
	 * Alt slot, given the slot kind. Returns `null` when the branch does
	 * not carry that slot (synth ctor wasn't extended with the matching
	 * positional arg). Callers must additionally gate on `ctx.trivia &&
	 * isTriviaBearing(typePath)` since these slots only exist on
	 * trivia-mode bearing ctors.
	 *
	 * The slot order mirrors `TriviaTypeSynth.buildEnumCtor` push order:
	 *   CloseTrailing (+ 3 conditional `:lead && !:tryparse` slots) →
	 *   TrailOpt → CaptureSource → WrapOpenNewline →
	 *   ChainNewline.
	 *
	 * Centralising this walker keeps idx accounting in lockstep with
	 * `buildEnumCtor`; future slot additions become a single chain extend
	 * here instead of touching every consumer.
	 */
	private static function altSlotAccess(branch: ShapeNode, baseIdx: Int, argNames: Array<String>, slot: AltSlot): Null<Expr> {
		// noqa: complexity
		if (!altSlotHasSlot(branch, slot)) return null;
		// The kw→operand gap pair is the paired ctor's last two args.
		if (slot == KwAfter || slot == KwLeading)
			return macro $i{argNames[baseIdx + TriviaPairAltCtor.extraAltArgs(branch) - (slot == KwAfter ? 2 : 1)]};
		var idx: Int = baseIdx;
		if (slot == CloseTrailing) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isAltCloseTrailingBranch(branch)) {
			idx++;
			if (branch.readMetaString(':lead') != null && !branch.hasMeta(':tryparse')) idx += 3; // noqa: magic-number
		}
		if (slot == TrailOpt) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isAltTrailOptBranch(branch)) idx++;
		if (slot == CaptureSource) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isCaptureSourceBranch(branch)) idx++;

		if (slot == WrapOpenNewline) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isAltWrapOpenNewlineBranch(branch)) idx++;
		if (slot == WrapOpenTrailing) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isAltWrapOpenNewlineBranch(branch)) idx++;

		if (slot == ChainNewline) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isInfixChainBranch(branch)) idx++;
		if (slot == ChainLeadComment) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isAltChainNewlineBranch(branch)) idx++;
		if (slot == ChainAfterComment) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isInfixAfterOpBranch(branch)) idx++;
		if (slot == ChainOwnComments) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isInfixAfterOpBranch(branch)) idx++;
		if (slot == ChainRhsTrail) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isRhsTrailBranch(branch)) idx++;
		if (slot == TernaryCondTrail) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isTernaryTrailBranch(branch)) idx++;
		if (slot == TernaryThenTrail) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isTernaryTrailBranch(branch)) idx++;
		if (slot == TernaryCondOwn) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isTernaryTrailBranch(branch)) idx++;
		if (slot == TernaryThenOwn) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isTernaryTrailBranch(branch)) idx++;
		if (slot == TernaryThenLead) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isTernaryAfterOpBranch(branch)) idx++;
		if (slot == TernaryElseLead) return macro $i{argNames[idx]};
		if (TriviaPairAltCtor.isTernaryAfterOpBranch(branch)) idx++;
		return macro $i{argNames[idx]};
	}

	/**
	 * Whether `branch` carries the synth trivia slot for `slot`, per the
	 * matching `TriviaTypeSynth.isAlt*Branch` predicate.
	 */
	private static function altSlotHasSlot(branch: ShapeNode, slot: AltSlot): Bool {
		return switch slot {
			case CloseTrailing: TriviaPairAltCtor.isAltCloseTrailingBranch(branch);
			case TrailOpt: TriviaPairAltCtor.isAltTrailOptBranch(branch);
			case CaptureSource: TriviaPairAltCtor.isCaptureSourceBranch(branch);

			case WrapOpenNewline, WrapOpenTrailing: TriviaPairAltCtor.isAltWrapOpenNewlineBranch(branch);

			case ChainNewline: TriviaPairAltCtor.isInfixChainBranch(branch);
			case ChainLeadComment: TriviaPairAltCtor.isAltChainNewlineBranch(branch);
			case PostfixOpSpace: TriviaPairAltCtor.isPostfixOpSpaceBranch(branch);
			case ChainAfterComment, ChainOwnComments: TriviaPairAltCtor.isInfixAfterOpBranch(branch);
			case ChainRhsTrail: TriviaPairAltCtor.isRhsTrailBranch(branch);
			case TernaryCondTrail, TernaryThenTrail, TernaryCondOwn, TernaryThenOwn: TriviaPairAltCtor.isTernaryTrailBranch(branch);
			case TernaryThenLead, TernaryElseLead: TriviaPairAltCtor.isTernaryAfterOpBranch(branch);
			case KwAfter, KwLeading: TriviaPairAltCtor.isCtorKwValueBranch(branch);
		};
	}

	private static function findFieldByName(node: ShapeNode, name: String): Null<ShapeNode> {
		return node.children.find(child -> child.annotations.get(AnnotationKeys.BASE_FIELD_NAME) == name);
	}

	/**
	 * `true` when `s` is a non-empty string whose first character is a
	 * Haxe identifier-start (`a-zA-Z_`). Used by Case 3 single-Ref
	 * emission to detect word-keyword `@:lead` (e.g. `var`, `final`,
	 * `function`) — these are second keywords that need spacing on both
	 * sides, unlike symbol leads (`(`, `{`, `<`, `:`, `?`, `->`, `${`).
	 */
	private static function isWordStart(s: String): Bool {
		if (s == null || s.length == 0) return false;
		final c: Int = s.fastCodeAt(0);
		return (c >= 'a'.code && c <= 'z'.code) || (c >= 'A'.code && c <= 'Z'.code) || c == '_'.code;
	}

	/** Build `_dc([elem1, elem2, ...])` from a macro-time array of Exprs. */
	private static function dcCall(parts: Array<Expr>): Expr {
		final arr: Expr = { expr: EArrayDecl(parts), pos: Context.currentPos() };
		return macro _dc($arr);
	}

	private static function makeWriteCall(writeFnName: String, valueExpr: Expr, hasPratt: Bool, ctxPrec: Int, ?optExpr: Expr): Expr {
		// ω-value-yielded-if-tail-barrier (SI-1): callers may override the opt
		// arg threaded into the sub-call (e.g. `_setExprPosition(opt)` for the
		// infix `->`/`=>` `.right` operand). Null → the historic `macro opt`,
		// keeping non-overriding callers byte-identical.
		final optArg: Expr = optExpr ?? macro opt;
		final args: Array<Expr> = [valueExpr, optArg];
		if (hasPratt) args.push(macro $v{ctxPrec});
		return { expr: ECall(macro $i{writeFnName}, args), pos: Context.currentPos() };
	}

	/**
	 * Return the first flag name from `flagNames` that is present on
	 * `node` as an `@:fmt(...)` argument, or `null` if none match.
	 * Shared lookup for ω-E-whitespace's writer helpers.
	 */
	private static function firstFmtFlag(node: ShapeNode, flagNames: Array<String>): Null<String> {
		return flagNames.find(name -> node.fmtHasFlag(name));
	}

	/**
	 * Read a `name(<expr>)` arg from any `@:fmt(...)` entry on the node
	 * and return the inner expression unchanged. Mirror of
	 * `fmtReadString` for cases where the arg should stay a real Haxe
	 * expression (function reference, identifier path) so the macro
	 * can splice it directly into generated code, type-checked by the
	 * compiler. Returns null when the meta is absent or the arg shape
	 * is not exactly `name(<single-expr>)`.
	 */
	private static function fmtReadCall(node: ShapeNode, name: String): Null<Expr> {
		final meta: Null<Metadata> = node.annotations[AnnotationKeys.BASE_META];
		if (meta == null) return null;
		for (entry in meta) if (entry.name == ':fmt') for (param in entry.params) switch param.expr {
			case ECall({ expr: EConst(CIdent(id)) }, [arg]) if (id == name):
				return arg;
			case _:
		}
		return null;
	}

	/**
	 * The first string argument of a call-form `@:fmt(<flag>(...))` on `starNode`, or
	 * null when the flag is absent or bare (no argument at all).
	 */
	private static function fmtFirstStringArg(starNode: ShapeNode, flag: String): Null<String> {
		final args: Null<Array<String>> = starNode.fmtReadStringArgs(flag);
		return args != null && args.length >= 1 ? args[0] : null;
	}

	/**
	 * The single string argument of a call-form `@:fmt(<flag>('<optField>'))`
	 * given its read argument list, or null when the flag is absent. A present
	 * flag carrying any other arity is a grammar-author error and aborts the build.
	 */
	private static function fmtSingleStringArg(flag: String, args: Null<Array<String>>): Null<String> {
		if (args != null && args.length != 1)
			Context.fatalError(
				'WriterLowering: @:fmt($flag) expects exactly 1 string arg (optField), got ${args.length}', Context.currentPos()
			);
		return args != null ? args[0] : null;
	}

	private static function ctorBranchHasFlag(branch: ShapeNode, flag: String): Bool {
		final meta: Null<Metadata> = branch.annotations[AnnotationKeys.BASE_META];
		if (meta == null) return false;
		for (entry in meta) if (entry.name == ':fmt') for (param in entry.params) switch param.expr {
			case EConst(CIdent(id)) if (id == flag):
				return true;
			case _:
		}
		return false;
	}

	/**
	 * Build the Doc expression for a try-parse trivia Star field
	 * (last field, no `@:trail`, `@:tryparse`). Mirrors the plain-mode
	 * tryparse layout but threads `Trivial<T>` unwrapping through the
	 * loop: when an element carries leading comments, the normal
	 * separator (`sepExpr`) is suppressed in favour of a hardline
	 * followed by each comment on its own line — line-style comments
	 * cannot share a line with trailing content. Between elements
	 * without leading comments the separator runs unchanged.
	 *
	 * Without `@:fmt(nestBody)`, trailing slots are not consulted —
	 * `@:tryparse` rewinds on parse failure so orphan trivia flows
	 * outward to the enclosing Star (matches `HxTryCatchStmt.catches`
	 * behaviour where a comment after the last catch belongs to the
	 * next statement's leading, not to the catches list).
	 *
	 * When `nestBody` is true (`@:fmt(nestBody)`), the whole body Doc
	 * is wrapped in `_dn(_cols, ...)` — one extra indent level — and
	 * every element is preceded by a hardline so the body drops to a
	 * fresh line at inner indent after the preceding field's content
	 * (e.g. a `case X:` pattern). The parser co-captures trailing
	 * orphan comments (own-line comments after the last element, with
	 * no blank-line separator) into the synth trailing slots; the
	 * writer renders them at body-indent right after the last element.
	 * Empty bodies with no trailing orphans emit nothing (no stray
	 * hardline, no dangling nest).
	 * Build a per-flag flat-gate predicate for the case-body
	 * `bodyPolicy` mechanism: `opt.<flag> == Same || (opt.<flag> ==
	 * Keep && !_arr[0].newlineBefore)`. The emitted Expr references
	 * the runtime block's local `_arr` (bound by the outer
	 * `final _arr = $fieldAccess`).
	 *
	 * Used by `triviaTryparseStarExpr.flatGateExpr` for both single-
	 * flag callers (e.g. `bodyPolicy('returnBody')`) and the dual-flag
	 * case-body form (`bodyPolicy('caseBody', 'expressionCase')` on
	 * `HxCaseBranch.body` / `HxDefaultBranch.stmts`). The dual form
	 * dispatches at runtime on `opt._inExprPosition` to pick which
	 * predicate fires; this helper just builds the predicate body for
	 * one flag at a time.
	 * ω-issue-257-else-in-return-switch — read the dual-flag form of
	 * `@:fmt(bodyPolicy('<stmtFlag>')` or `@:fmt(bodyPolicy('<stmtFlag>',
	 * '<exprFlag>'))` from a grammar node. Single-flag form returns
	 * `{stmt, expr: null}`; dual-flag form returns both names. Arity
	 * outside [1, 2] is a fatal error mirroring the policy in
	 * `triviaTryparseStarExpr` for case-body Star fields. Centralised so
	 * the four reader sites (ctor-level branch, optional-Ref shared
	 * branch, mandatory-Ref shared branch, `sameLineSeparator`) stay in
	 * lockstep on validation rules.
	 */
	private static function readBodyPolicyDual(node: ShapeNode): { stmt: Null<String>, expr: Null<String> } {
		final args: Null<Array<String>> = node.fmtReadStringArgs('bodyPolicy');
		if (args == null) return { stmt: null, expr: null };
		if (args.length < 1 || args.length > 2)
			Context.fatalError('WriterLowering: @:fmt(bodyPolicy(...)) takes 1 or 2 args, got ${args.length}', Context.currentPos());
		return { stmt: args[0], expr: args.length == 2 ? args[1] : null };
	}

	/**
	 * `isBlockCtorBranch` narrowed to genuine curly-brace block bodies:
	 * the branch must be a block-ctor shape (lead + trail + single `Star`)
	 * AND its `@:lead` literal must open a curly brace (`{`). Bracket
	 * list ctors (`[ … ]`) and any other delimiter are excluded. Used by
	 * the body-placement block-split so `[for …]`-style value lists follow
	 * the resolved body policy instead of the keyword-glue override.
	 */
	private static function isCurlyBlockCtorBranch(branch: ShapeNode): Bool {
		if (!isBlockCtorBranch(branch)) return false;
		final leadText: Null<String> = branch.annotations[AnnotationKeys.LIT_LEAD_TEXT];
		return leadText != null && leadText.startsWith('{');
	}

	private static function isBlockCtorBranch(branch: ShapeNode): Bool {
		final leadText: Null<String> = branch.annotations[AnnotationKeys.LIT_LEAD_TEXT];
		final trailText: Null<String> = branch.annotations[AnnotationKeys.LIT_TRAIL_TEXT];
		return leadText != null && trailText != null && (branch.children.length == 1 && branch.children[0].kind == Star);
	}

	/**
	 * The `[` half of the split `isCurlyBlockCtorBranch` makes: a block-ctor
	 * shape whose `@:lead` literal opens a square bracket (`HxExpr.ArrayExpr`
	 * — an array literal AND an array comprehension, which share one ctor).
	 *
	 * The two predicates are deliberately separate rather than one
	 * parameterised on the delimiter. The curly one is UNCONDITIONAL — a `{`
	 * block body always overrides the body policy, because a block owns its
	 * own indent — while this one only ever fires behind a config flag
	 * (`@:fmt(bracketBodyGlueIfFlag(...))`), since a bracket body hugging its
	 * head is a house-style choice, not a structural fact.
	 */
	private static function isBracketBlockCtorBranch(branch: ShapeNode): Bool {
		if (!isBlockCtorBranch(branch)) return false;
		final leadText: Null<String> = branch.annotations[AnnotationKeys.LIT_LEAD_TEXT];
		return leadText != null && leadText.startsWith('[');
	}

	/**
	 * Sister predicate to `isBlockCtorBranch`: includes `@:fmt(blockShape)`
	 * opt-in ctors that wrap a block via an inner Ref but emit visually as
	 * `kw … { … }` (e.g. `UntypedBlockStmt(body:HxUntypedFnBody)` →
	 * `untyped { … }`). Used ONLY by shape-aware writers that care about
	 * "ends with a `}`" — e.g. `bareBodyBreaks` on a Star where the prev
	 * sibling body decides whether to force a hardline before the next
	 * element. `bodyPolicyWrap`'s body-placement override uses the strict
	 * `isBlockCtorBranch` so per-ctor overrides like
	 * `bodyPolicyOverride('UntypedBlockStmt', 'untypedBody')` still fire.
	 */
	private static function isBlockShapeEquivalentBranch(branch: ShapeNode): Bool {
		return isBlockCtorBranch(branch) || branch.fmtHasFlag('blockShape');
	}

	/**
	 * True when the given Star struct field has no `@:lead` / `@:trail`
	 * / `@:sep`, so its emitted Doc is empty whenever the runtime array
	 * is empty. The next bare-Ref field's leading separator must then
	 * be gated on `field.length > 0`, otherwise the writer emits a
	 * dangling space (`\t function` instead of `\tfunction` when
	 * `HxMemberDecl.modifiers` is empty).
	 */
	private static function isBareTryparseStar(child: ShapeNode): Bool {
		if (child.kind != Star) return false;
		final leadText: Null<String> = child.annotations[AnnotationKeys.LIT_LEAD_TEXT];
		final trailText: Null<String> = child.annotations[AnnotationKeys.LIT_TRAIL_TEXT];
		final sepText: Null<String> = child.annotations[AnnotationKeys.LIT_SEP_TEXT];
		return leadText == null && trailText == null && sepText == null;
	}

	/**
	 * The runtime test behind `@:fmt(glueToPrevious('<Ctor>'))` and `@:fmt(glueToPrevious('<field>', '<Ctor>'))`:
	 * whether the Star element `node` — or its `<field>` — is the ctor written right after the previous element, on
	 * that element's line. Null when the Star carries no glue. The trivia and the plain writer both ask it, so the
	 * two pipelines glue the same elements.
	 */
	private static function glueElemTestExpr(args: Null<Array<String>>, node: Expr): Null<Expr> {
		if (args == null) return null;
		if (args.length != 1 && args.length != 2)
			Context.fatalError('@:fmt(glueToPrevious) expects (ctor) or (field, ctor), got ${args.length} args', Context.currentPos());
		final value: Expr = args.length == 1 ? node : { expr: EField(node, args[0]), pos: Context.currentPos() };
		final ctor: String = args[args.length - 1];
		return macro {
			final _gv: Null<EnumValue> = $value;
			_gv != null && Type.enumConstructor(_gv) == $v{ctor};
		};
	}

	/**
	 * `glueElemTestExpr` on a trivia Star's current element `_t`: it glues only when no comment sits between it and
	 * the previous element, since gluing would move it into that comment. `macro false` when the Star carries no glue.
	 */
	private static function triviaGlueToPreviousExpr(args: Null<Array<String>>): Expr {
		final test: Null<Expr> = glueElemTestExpr(args, macro _t.node);
		return test == null
			? macro false
			: macro (_si > 0 && _t.leadingComments.length == 0 && _arr[_si - 1].trailingComment == null && $test);
	}

	/**
	 * The one answer to "which pad stands between a `#if` region marker and its body": `broken` puts the body on lines of
	 * its own and `glued` keeps it on the marker's line, and `leads` says the body breaks by shape. A body carrying
	 * `@:fmt(siblingPad(fn, knob))` hands the three to that hook, so the enclosing region decides its branches together;
	 * both writers build their pads here, so a body breaks alike in each.
	 */
	private static function regionPadSlotExpr(siblingPad: Null<Array<String>>, leads: Expr, broken: Expr, glued: Expr): Expr {
		return siblingPad == null
			? macro ($leads ? $broken : $glued) : macro ${hookFn(siblingPad[0])}(${optFieldAccess(siblingPad[1])}, $leads, $broken, $glued);
	}

	/**
	 * A region body's broken pad with the slot of its marker's blank lines (`anyparse.format.RegionMarkerGaps`), when the
	 * body carries `@:fmt(markerGapSlots(knob[, 'else']))`: after the pad that opens the body (`lead`), before the one that
	 * closes it, whose slot carries `multiline`. The pad alone when the record sets no count, so the Doc is then the one
	 * without slots.
	 */
	private static function markerGapPadExpr(markerGapSlots: Null<Array<String>>, broken: Expr, lead: Bool, multiline: Expr): Expr {
		if (markerGapSlots == null) return broken;
		final gaps: Expr = optFieldAccess(markerGapSlots[0]);
		final elseBody: Bool = markerGapSlots.length > 1 && markerGapSlots[1] == 'else';
		return lead
			? macro ($gaps.active ? _dc([$broken, anyparse.format.RegionMarkerGaps.leadSlot($v{elseBody})]) : $broken)
			: macro ($gaps.active ? _dc([anyparse.format.RegionMarkerGaps.trailSlot($multiline), $broken]) : $broken);
	}

	/**
	 * A tryparse body's orphan comments pushed into `_docs`; a region body that holds nothing else closes them with its
	 * closing marker-gap slot, since it has no pad to carry one, so the region's last closing slot stays its own. It puts
	 * no opening slot: a blank between a marker and a branch of comments alone does not survive the re-parse.
	 */
	private static function regionTrailDocsExpr(markerGapSlots: Null<Array<String>>): Expr {
		final push: Expr = macro for (_d in _trailDocs) _docs.push(_d);
		if (markerGapSlots == null) return push;
		final gaps: Expr = optFieldAccess(markerGapSlots[0]);
		return macro {
			$push;
			if (_arr.length == 0 && _padTrailing && $gaps.active) _docs.push(anyparse.format.RegionMarkerGaps.trailSlot(false));
		};
	}

	/** Whether the elements a tryparse body wrote since `_bodyFrom` span several lines: more than one, or one holding a forced break. */
	private static function bodyMultilineExpr(): Expr {
		return macro (_arr.length > 1 || anyparse.format.wrap.WrapList.flatLength(_dc(_docs.slice(_bodyFrom))) < 0);
	}

	/**
	 * The runtime test that a `#if` region body carrying `@:fmt(conditionalBodyIndent)` nests one level past its markers:
	 * `opt.conditionalPolicy` is AlignedIncrease or AlignedDecrease. Both writers ask it, so a body indents alike in each.
	 */
	private static function condIncreaseGateExpr(condBodyIndent: Bool): Expr {
		return condBodyIndent
			? macro (
				opt.conditionalPolicy == anyparse.format.ConditionalIndentationPolicy.AlignedIncrease
				|| opt.conditionalPolicy == anyparse.format.ConditionalIndentationPolicy.AlignedDecrease
			)
			: macro false;
	}

	/**
	 * The comments between a mandatory field's OWN keyword and its value (a comment after `untyped`, before `{`),
	 * held in the kw-trivia slots of a first field opted in by `@:fmt(ctorKwTrivia)`; null when the field grows none.
	 */
	private static function ownKwGapComments(trivia: Bool, child: ShapeNode, isFirstField: Bool, fieldAccess: Expr): Null<Expr> {
		if (!trivia || !TriviaPairSlots.isCtorKwBodyRef(child, isFirstField)) return null;
		final fieldName: String = switch fieldAccess.expr {
			case EField(_, name): name;
			case _: Context.fatalError('WriterLowering: ctorKwTrivia field access is not a field read', Context.currentPos());
		};
		final afterKw: Expr = valueFieldAccess(fieldName + TriviaTypeSynth.AFTER_KW_SUFFIX);
		final kwLeading: Expr = valueFieldAccess(fieldName + TriviaTypeSynth.KW_LEADING_SUFFIX);
		return macro {
			final _gapAfter: Null<String> = $afterKw;
			final _gapLeading: Array<String> = $kwLeading;
			final _gapCm: Array<String> = _gapAfter == null ? _gapLeading : [_gapAfter].concat(_gapLeading);
			_gapCm.length == 0 ? _de() : _dc([ for (_c in _gapCm) trailingCommentDocGuarded(_c, opt) ]);
		};
	}

	/**
	 * `@:fmt(yieldsToRest)`: the field's own group stays whole while what follows it on the line can break by
	 * itself (a type hint ahead of its initializer). `e` unchanged without the flag.
	 */
	private static function yieldsToRestOpt(child: ShapeNode, e: Expr): Expr {
		return child.fmtHasFlag('yieldsToRest') ? macro anyparse.core.D.yieldsToRest($e) : e;
	}

	/**
	 * Folds `parts` from `start` into one Doc: the head up to `bodyStart` and the body after it, the line comment that closes
	 * the head written after the brace that opens the body under `opt.leftCurlyBeforeHeadComment` (`HeadCommentIntoBody.join`).
	 */
	private static function joinHeadComment(parts: Array<Expr>, start: Int, bodyStart: Int): Void {
		final body: Expr = dcCall(parts.splice(bodyStart, parts.length - bodyStart));
		final head: Expr = dcCall(parts.splice(start, parts.length - start));
		parts.push(macro {
			final _headDoc: anyparse.core.Doc = $head;
			final _bodyDoc: anyparse.core.Doc = $body;
			opt.leftCurlyBeforeHeadComment ? anyparse.format.HeadCommentIntoBody.join(_headDoc, _bodyDoc) : _dc([_headDoc, _bodyDoc]);
		});
	}

	/** The break before a statement of a `nestBody` Star; under `padLeading` the pad placed the first statement already. */
	private static function nestBodyBreakExpr(padLeading: Bool): Expr {
		return padLeading ? macro if (_si > 0) _docs.push(_dhl()) : macro _docs.push(_dhl());
	}

}
#end
