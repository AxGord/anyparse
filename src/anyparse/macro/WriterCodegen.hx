package anyparse.macro;

#if macro
import anyparse.macro.MacroNames.*;
import anyparse.macro.WriterOptFanout.*;
import haxe.macro.Context;
import haxe.macro.Expr;

private typedef WriterEntryOptions = { final arg: FunctionArg; final resolve: Expr; };
/** A public writer entry for one grammar type: its name and the rule function that writes a node of that type. */
typedef NodeEntry = { name: String, ruleFn: String };
/**
 * Pass 4W of the macro pipeline — writer codegen.
 *
 * Takes the list of `WriterRule`s produced by `WriterLowering`, the root
 * rule name and format info, and returns a full `Array<Field>` ready to
 * be plugged into a marker class via `@:build`.
 *
 * What WriterCodegen owns:
 *  - Writing the `write(value, ?options)` public entry point that
 *    resolves options against the format's defaults, calls the root
 *    write function, and hands the Doc to Renderer; and one such entry
 *    per type the build's `entries` option names, which writes a node
 *    of that type alone.
 *  - Emitting the per-rule `writeXxx(value, opt)` functions. Internal
 *    helpers operate on a fully resolved `WriteOptions` struct — no
 *    nullable fields, no per-call defaulting.
 *  - Emitting Doc wrapper helpers (`_dt`, `_dc`, etc.) that avoid
 *    direct enum constructor calls in macro expressions.
 *  - Emitting layout helpers (`blockBody`, `sepList`) and encoding
 *    helpers (`formatFloat`, `escapeString`).
 *
 * What LEFT is the opt-fanout half. `WriterOptFanout` owns which
 * `WriteOptions` context flag a generated `_setXxx` / `_clearXxx` shim
 * sets or clears, the per-grammar gate deciding which of those shims a
 * grammar gets, and the `_copyOpt` / `_b` chain-base mechanism they all
 * share — 48 of this class's 75 members and 1601 of its 2733 lines.
 * Neither half reads state: this class declared no field at all, so the
 * seam is the QUESTION each member answers, not a state boundary. Its
 * members are reached UNQUALIFIED from here through a wildcard import
 * plus the class-level `@:access`, so the split rewrote no call site.
 */
@:access(anyparse.macro.WriterOptFanout) class WriterCodegen {

	public static function emit(
		rules: Array<WriterLowering.WriterRule>, rootTypePath: String, rootReturnCT: ComplexType, formatInfo: FormatReader.FormatInfo,
		optionsTypePath: Null<String>, ?rootFnName: Null<String>, ?entries: Null<Array<NodeEntry>>
	): Array<Field> {
		final fields: Array<Field> = [];
		if (formatInfo.isBinary) {
			fields.push(binaryEntry(rootTypePath, rootReturnCT));
			for (rule in rules) fields.push(binaryRuleField(rule));
		} else {
			if (optionsTypePath == null)
				Context.fatalError('WriterCodegen.emit: text writer requires optionsTypePath', Context.currentPos());
			final optionsCT: ComplexType = optionsComplexType(optionsTypePath);
			final resolvedRootFn: String = rootFnName ?? ('write${simpleName(rootTypePath)}');
			fields.push(renderedEntry('write', resolvedRootFn, rootReturnCT, formatInfo, optionsCT, false));
			fields.push(publicDocEntry(resolvedRootFn, rootReturnCT, formatInfo, optionsCT));
			if (entries != null) for (entry in entries) fields.push(nodeEntry(entry, rules, formatInfo, optionsCT));
			for (rule in rules) fields.push(ruleField(rule, optionsCT));
			// Doc wrapper helpers
			for (f in docHelperFields()) fields.push(f);
			// ω-expression-case-flat-fanout: the `_copyOpt` clone, emitted unconditionally so triviaTryparseStarExpr's flat-fanout
			// path can call it without per-grammar gating.
			fields.push(copyOptField(optionsTypePath, optionsCT));
			// Per-grammar opt-fanout context helpers — each set/clear pair is
			// emitted only when the opt typedef declares the gating field, so
			// grammars whose options struct omits it skip the helper.
			pushOptFanoutHelpers(fields, optionsTypePath, optionsCT);
			// Layout helpers
			fields.push(blockBodyField());
			fields.push(sepListField());
			fields.push(fillListField());
			// Encoding helpers
			fields.push(formatFloatField());
			if (formatInfo.hasInstance || formatInfo.stringEncoder != null) fields.push(escapeStringField(formatInfo));
			// Trivia helpers (ω₅). Always emitted — unused when
			// the marker class doesn't opt into `{trivia: true}`,
			// but cost is small private-static methods.
			fields.push(leadingCommentDocField());
			fields.push(trailingCommentDocField());
			fields.push(trailingCommentDocVerbatimField());
			// Head -> body seam guard: verbatim emission plus a forward-
			// looking hardline for LINE-style comments, so the next token
			// cannot be swallowed by the comment.
			fields.push(trailingCommentDocGuardedField());
			// `comments.trailingCommentOverflow: "above"`: one list element's trailing
			// comment beside it, or above it when it alone overflows the line.
			fields.push(trailingCommentAboveOrField());
			// An infix chain operator's comments, split into the per-gap channels `BinaryChainEmit` reads.
			fields.push(pushChainOpCommentsField());
			// ω-line-comment-indent: run-aware line-comment core. Every
			// array-indexed leading-comment site routes through
			// `leadingCommentDocRun` so the adapter sees the entry's
			// neighbours; `lineCommentStr` centralises the null-adapter
			// fallback the three helpers above used to inline.
			fields.push(lineCommentStrField());
			fields.push(leadingCommentDocRunField());
			fields.push(leadingCommentsBeforeDocField());
			// ω₆c: BodyGroup trailing-comment folder. Used by
			// `triviaBlockStarExpr` / `triviaEofStarExpr` to splice
			// a trailing comment into the body's FitLine measure.
			fields.push(foldTrailingIntoBodyGroupField());
			fields.push(foldTrailingRecursiveField());
			fields.push(appendInsideBodyGroupField());
			// ω-issue-316: renders the gap between a just-emitted `@:optional
			// @:kw` and its body (Same-policy / block-ctor path). Picks
			// `Text(' ')` when no trivia present — byte-identical to the
			// pre-slice separator; otherwise inlines a same-line trailing
			// and/or indents own-line leading comments at body interior
			// indent, closing with a hardline so the body's outer brace
			// lands at the parent's indent level.
			fields.push(kwGapDocField());
			// ω-trivia-after-kw-next-layout: renders the kw→body gap on
			// the Next-layout side of `bodyPolicyWrap`. Mirror of
			// `kwGapDoc` (Same-layout) but pre-puts the body inside a
			// `Nest(cols, …)` and threads any captured `kwLeading` comments
			// at the body's interior indent. Empty slots degrade to the
			// pre-slice `Nest(cols, [hardline, body])` shape — fixtures
			// without kw-trivia stay byte-identical.
			fields.push(nextLayoutKwGapDocField());
			// The `Same`-policy layout of a kw-led NON-block body, comment-aware.
			fields.push(kwSameLayoutDocField());
			// ω-trivia-before-kw: renders the gap between the preceding token
			// and a `@:optional @:kw` keyword. Returns the caller's plain
			// separator when no comments captured; otherwise emits each
			// captured leading comment on its own indented line, closing with
			// a hardline so the kw lands at the parent's indent level. Line-
			// comment style inherently breaks, so we always force own-line
			// layout even when `sameLine`/`Same` would otherwise put the kw
			// on the same line as `}`.
			fields.push(kwBeforeDocField());
			// ω-trivia-before-kw-trailing: prepends a same-line trailing
			// comment captured between the preceding sibling's last token and
			// the optional kw (`resize(); // first\nelse`). Returns the
			// caller's plain separator when no trailing captured.
			fields.push(kwBeforeTrailingDocField());
		}
		// JVM has a hard 64 KB limit on a method body, and the inline helpers
		// pushed above are tiny but called hundreds of times from a single
		// rule method, so inlining them overflows the u2 offsets of the Code
		// attribute (`IO.Overflow("write_ui16")`). Dropping `AInline` on the
		// JVM target alone keeps every other target's codegen byte-identical.
		if (Context.defined('jvm')) for (f in fields) if (f.access != null) f.access.remove(AInline);
		return fields;
	}

	/**
	 * The public entry that writes one node of the type `entry` was asked for, rendered as `write` renders the root: a construct
	 * built alone (a member, a statement) is spelled by the very rule that spells it inside a whole file.
	 */
	private static function nodeEntry(
		entry: NodeEntry, rules: Array<WriterLowering.WriterRule>, formatInfo: FormatReader.FormatInfo, optionsCT: ComplexType
	): Field {
		for (rule in rules) if (rule.fnName == entry.name)
			Context.fatalError('WriterCodegen: the node entry ${entry.name} would shadow a writer rule of that name', Context.currentPos());
		for (rule in rules) if (rule.fnName == entry.ruleFn)
			return renderedEntry(entry.name, entry.ruleFn, rule.valueCT, formatInfo, optionsCT, true);
		return Context.fatalError('WriterCodegen: no writer rule ${entry.ruleFn} for the node entry ${entry.name}', Context.currentPos());
	}

	/**
	 * A public `name(value, ?options): String` that resolves options against the format's defaults, writes `value` by `ruleFn`
	 * and renders the Doc. A node written `alone` is no file, so it never ends in the file's final newline.
	 */
	private static function renderedEntry(
		name: String, ruleFn: String, valueCT: ComplexType, formatInfo: FormatReader.FormatInfo, optionsCT: ComplexType, alone: Bool
	): Field {
		final finalNewline: Expr = alone ? macro false : macro _opt.finalNewline;
		final options: WriterEntryOptions = entryOptions(formatInfo, optionsCT);
		final writeCall: Expr = { expr: ECall(macro $i{ruleFn}, [macro value, macro _opt]), pos: Context.currentPos() };
		final body: Expr = macro {
			final _opt: $optionsCT = $e{options.resolve};
			return anyparse.core.Renderer.render(
				anyparse.core.CollapsePass.run($writeCall, _opt.lineWidth, _opt.indentChar, _opt.tabWidth, _opt.indentSize), _opt.lineWidth,
				_opt.indentChar, _opt.tabWidth, _opt.indentSize, _opt.lineEnd, $finalNewline, _opt.trailingWhitespace,
				_opt.maxConsecutiveBlanks
			);
		};
		return {
			name: name,
			access: [APublic, AStatic],
			kind: FFun({ args: [{ name: 'value', type: valueCT }, options.arg], ret: macro : String, expr: body }),
			pos: Context.currentPos()
		};
	}

	/**
	 * Doc-returning counterpart of the root `write` — resolves options the
	 * same way, calls the root rule function, but skips the final
	 * `Renderer.render` step and hands the raw Doc tree to the caller.
	 *
	 * Used when a generated writer needs to be composed into a larger
	 * Doc stream rather than rendered in isolation — e.g. block-comment
	 * rendering embedded inside a class-member writer's output.
	 */
	private static function publicDocEntry(
		rootFn: String, rootReturnCT: ComplexType, formatInfo: FormatReader.FormatInfo, optionsCT: ComplexType
	): Field {
		final options: WriterEntryOptions = entryOptions(formatInfo, optionsCT);
		final writeCall: Expr = { expr: ECall(macro $i{rootFn}, [macro value, macro _opt]), pos: Context.currentPos() };
		final body: Expr = macro {
			final _opt: $optionsCT = $e{options.resolve};
			return $writeCall;
		};
		return {
			name: 'writeDoc',
			access: [APublic, AStatic],
			kind: FFun({ args: [{ name: 'value', type: rootReturnCT }, options.arg], ret: macro : anyparse.core.Doc, expr: body }),
			pos: Context.currentPos()
		};
	}

	private static function optionsComplexType(optionsTypePath: String): ComplexType {
		final simple: String = simpleName(optionsTypePath);
		final pack: Array<String> = packOf(optionsTypePath);
		return TPath({ pack: pack, name: simple, params: [] });
	}

	private static function binaryEntry(rootTypePath: String, rootReturnCT: ComplexType): Field {
		final rootFn: String = 'write${simpleName(rootTypePath)}';
		final writeCall: Expr = { expr: ECall(macro $i{rootFn}, [macro value, macro output]), pos: Context.currentPos() };
		final body: Expr = macro {
			final output: haxe.io.BytesOutput = new haxe.io.BytesOutput();
			$writeCall;
			return output.getBytes();
		};
		return {
			name: 'write',
			access: [APublic, AStatic],
			kind: FFun({ args: [{ name: 'value', type: rootReturnCT }], ret: macro : haxe.io.Bytes, expr: body }),
			pos: Context.currentPos()
		};
	}

	private static function binaryRuleField(rule: WriterLowering.WriterRule): Field {
		return {
			name: rule.fnName,
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'value', type: rule.valueCT },
					{ name: 'output', type: macro : haxe.io.BytesOutput }
				],
				ret: macro : Void,
				expr: rule.body
			}),
			pos: Context.currentPos()
		};
	}

	// -------- per-rule fields --------

	private static function ruleField(rule: WriterLowering.WriterRule, optionsCT: ComplexType): Field {
		final args: Array<FunctionArg> = [{ name: 'value', type: rule.valueCT }, { name: 'opt', type: optionsCT }];
		if (rule.hasCtxPrec) args.push({ name: 'ctxPrec', type: macro : Int, value: macro -1 });
		return {
			name: rule.fnName,
			access: [APrivate, AStatic],
			kind: FFun({ args: args, ret: macro : anyparse.core.Doc, expr: tagDelimiterLeaves(rule.body) }),
			pos: Context.currentPos()
		};
	}

	// -------- Doc wrapper helpers --------
	// Avoids direct enum constructor calls (`anyparse.core.Doc.Text(...)`)
	// in macro expressions, which trigger macro-time type checking.
	// Generated code calls `_dt(s)` instead — resolved at compile time
	// of the generated class, not at macro expansion time.

	private static function docHelperFields(): Array<Field> {
		return [
			docHelper('_dt', [{ name: 's', type: macro : String }], macro anyparse.core.Doc.Text(s)),
			// `_dt`'s VERBATIM sibling — the bytes are the author's, so the
			// renderer may not trim a trailing blank off them. The comment
			// helpers below emit through it, each naming its comment's kind;
			// every other generated `_dt` is writer syntax by construction.
			docHelper('_dtv', [
				{ name: 's', type: macro : String },
				{ name: 'tag', type: macro : anyparse.core.LeafTag }
			], macro anyparse.core.Doc.Text(s, true, tag)),
			// `_dt` of a delimiter literal, carrying the edge `tagDelimiterLeaves` classified.
			docHelper('_dtt', [
				{ name: 's', type: macro : String },
				{ name: 'tag', type: macro : anyparse.core.LeafTag }
			], macro anyparse.core.Doc.Text(s, null, tag)),
			// `_dt` of a runtime string: only what its bytes decide is known (`DelimiterLeaf.runtimeLeaf`), read where the leaf is built.
			docHelper('_dtr', [{ name: 's', type: macro : String }], macro anyparse.core.LeafTag.DelimiterLeaf.runtimeLeaf(s)),
			docHelper('_dop', [{ name: 's', type: macro : String }], macro anyparse.core.Doc.OptSpace(s)),
			docHelper('_dc', [{ name: 'items', type: macro : Array<anyparse.core.Doc> }], macro anyparse.core.Doc.Concat(items)),
			docHelper('_dn', [
				{ name: 'n', type: macro : Int },
				{ name: 'inner', type: macro : anyparse.core.Doc }
			], macro anyparse.core.Doc.Nest(n, inner)),
			docHelper('_dg', [{ name: 'inner', type: macro : anyparse.core.Doc }], macro anyparse.core.Doc.Group(inner)),
			docHelper('_dbg', [{ name: 'inner', type: macro : anyparse.core.Doc }], macro anyparse.core.Doc.BodyGroup(inner)),
			// ω-group-rest-probe: opt-in Group variant whose render-time fit
			// decision subtracts rest-of-stack flat width from the budget.
			// Emit via `_dgrp(...)` instead of `_dg(...)` at sites where
			// trailing same-line content should bias toward MBreak.
			docHelper('_dgrp', [{ name: 'inner', type: macro : anyparse.core.Doc }], macro anyparse.core.Doc.GroupWithRestProbe(inner)),
			docHelper('_dhl', [], macro anyparse.core.Doc.Line('\n')),
			docHelper('_doh', [], macro anyparse.core.Doc.OptHardline),
			// ω-opthardlineskipbeforehardline: forward-looking opt-hardline.
			// Defers the `\n+indent` emit to the first content-bearing
			// follower; a follower hardline-like emit clears the slot
			// without write. Sister to `_doh` (`OptHardline` — drops on
			// PREVIOUS hardline) but for the trailing-side. Emit at
			// `trailFollowExpr` (close-trailing-of-Alt-branch-BlockStmt)
			// to suppress the spurious blank line between a
			// `} // comment` BlockStmt close and the parent stmt-list
			// Star's per-element-sep hardline.
			docHelper('_dohsbh', [], macro anyparse.core.Doc.OptHardlineSkipBeforeHardline),
			docHelper('_dossh', [], macro anyparse.core.Doc.OptSpaceSkipAfterHardline),
			docHelper('_dsl', [], macro anyparse.core.Doc.Line('')),
			docHelper('_dl', [], macro anyparse.core.Doc.Line(' ')),
			docHelper('_de', [], macro anyparse.core.Doc.Empty),
			docHelper('_dib', [
				{ name: 'br', type: macro : anyparse.core.Doc },
				{ name: 'fl', type: macro : anyparse.core.Doc }
			], macro anyparse.core.Doc.IfBreak(br, fl)),
			docHelper('_diwe', [
				{ name: 'n', type: macro : Int },
				{ name: 'br', type: macro : anyparse.core.Doc },
				{ name: 'fl', type: macro : anyparse.core.Doc }
			], macro anyparse.core.Doc.IfWidthExceeds(n, br, fl)),
			docHelper('_difle', [
				{ name: 'n', type: macro : Int },
				{ name: 'br', type: macro : anyparse.core.Doc },
				{ name: 'fl', type: macro : anyparse.core.Doc }
			], macro anyparse.core.Doc.IfFirstLineExceeds(n, br, fl)),
			// ω-ifnaturalfirstlineexceeds-infra: natural-shape first-line
			// probe. Fires `br` when the NATURAL first line of `fl` (rendered
			// speculatively at the current column, resolving each inner Group
			// by its own fitsFlat decision) reaches `n` — distinguishing a
			// NoWrap-pinned RHS (full flat width → break) from a RHS that
			// wraps its own call-args (short natural first line → stay inline).
			// Enum ctors can't be called in macro{}, so consumers (macro-
			// generated WriterLowering) call this generated wrapper.
			docHelper('_dinfle', [
				{ name: 'n', type: macro : Int },
				{ name: 'br', type: macro : anyparse.core.Doc },
				{ name: 'fl', type: macro : anyparse.core.Doc }
			], macro anyparse.core.Doc.IfNaturalFirstLineExceeds(n, br, fl)),
			// ω-natural-trailwidth: rest-aware sibling of `_dinfle`. The probe additionally
			// counts what rides the same rendered line AFTER `fl` — for the `return` body,
			// the statement terminator its `@:trailOpt(';')` emits outside the value's Doc.
			docHelper('_dinfler', [
				{ name: 'n', type: macro : Int },
				{ name: 'br', type: macro : anyparse.core.Doc },
				{ name: 'fl', type: macro : anyparse.core.Doc }
			], macro anyparse.core.Doc.IfNaturalFirstLineExceedsWithRest(n, br, fl)),
			// ω-abstract-clauses-linewrap: column-threshold probe consuming
			// rest-of-stack flat width. Fires `br` when
			// `col + flatTokenWidth(fl) + flatTokenWidthOfRestStack(stack) >= n`.
			// Used by the bare-Star `padLeading + lineLengthAwareSeps` emit
			// branch to break before `from`/`to` clauses on abstract decls
			// when the full decl line exceeds `opt.lineWidth`.
			docHelper('_dile', [
				{ name: 'n', type: macro : Int },
				{ name: 'br', type: macro : anyparse.core.Doc },
				{ name: 'fl', type: macro : anyparse.core.Doc }
			], macro anyparse.core.Doc.IfLineExceeds(n, br, fl)),
			// ω-arrow-residual-linewrap: render-identical sibling of `_dile`
			// whose natural-first-line walk defers the rest-of-line to the
			// enclosing measurer. Consumed by the `@:fmt(arrowBodyLineWrap)`
			// arrow-body marker so an enclosing `&&`/`||` / ternary / assignment
			// breaks first instead of the arrow pre-empting it.
			docHelper('_dilr', [
				{ name: 'n', type: macro : Int },
				{ name: 'br', type: macro : anyparse.core.Doc },
				{ name: 'fl', type: macro : anyparse.core.Doc }
			], macro anyparse.core.Doc.IfResidualLineExceeds(n, br, fl)),
			docHelper('_dfill', [
				{ name: 'items', type: macro : Array<anyparse.core.Doc> },
				{ name: 'sep', type: macro : anyparse.core.Doc }
			], macro anyparse.core.Doc.Fill(items, sep)),
			// ω-fill-rest-probe: opt-in Fill variant whose per-item-fit probe
			// in FillCont resumption subtracts rest-of-stack flat width from
			// the budget. Sister to `_dgrp` at the Fill primitive layer.
			docHelper('_dfwrp', [
				{ name: 'items', type: macro : Array<anyparse.core.Doc> },
				{ name: 'sep', type: macro : anyparse.core.Doc }
			], macro anyparse.core.Doc.FillWithRestProbe(items, sep)),
			// ω-force-flat-engine slice D follow-up: WrapBoundary helper so the
			// hand-rolled trivia-branch dispatchers (triviaSepStarExpr et al.)
			// can reset force-flat for their inner content the same way the
			// 4 cascade-emit functions do via Slice C's wraps.
			docHelper('_dwb', [{ name: 'inner', type: macro : anyparse.core.Doc }], macro anyparse.core.Doc.WrapBoundary(inner)),
			// ω-iffulllineexceeds-primitive: full-line probe consuming the
			// primitive's own flat width PLUS the rest-of-stack lookahead
			// (calibration-gated in the renderer: BG-descending at
			// `n == lineWidth`, BG-deferring at the strict-`>` `lineWidth + 1`
			// this consumer uses). Fires `br` when
			// `col + flatTokenWidth(fl) + restWidth >= n`. Used by the
			// expression-paren collapse consumer (C2a/B) to decide paren-open.
			docHelper('_dfle', [
				{ name: 'n', type: macro : Int },
				{ name: 'br', type: macro : anyparse.core.Doc },
				{ name: 'fl', type: macro : anyparse.core.Doc }
			], macro anyparse.core.Doc.IfFullLineExceeds(n, br, fl)),
			// ω-hardflatten (increment-2): HardFlatten helper. Pins the
			// subtree force-flat through every inner WrapBoundary — the
			// inner-collapse half of the chain-collapse family (fork's
			// `collapseInnerChainBreaks`). Consumed by the ParenExpr
			// `@:fmt(expressionParenHardFlatten)` open-branch emit.
			docHelper('_dhf', [{ name: 'inner', type: macro : anyparse.core.Doc }], macro anyparse.core.Doc.HardFlatten(inner)),
			// ω-collapse-probe (increment-2): CollapseProbe helper. Render-
			// transparent marker on an expression-paren collapse-candidate
			// open branch so `CollapsePass` recognises the paren and commits
			// the enclosing op-chain to glued, regardless of the inner's
			// operator class (opAddSub wraps a HardFlatten inside; opBool /
			// ternary wraps the plain inner). Consumed by the ParenExpr
			// `@:fmt(expressionParenHardFlatten)` open-branch emit.
			docHelper('_dcp', [{ name: 'inner', type: macro : anyparse.core.Doc }], macro anyparse.core.Doc.CollapseProbe(inner)),
			// ω-cond-indent-policy FixedZero: ConditionalMarkerZero helper.
			// Wraps a whole `#if … #end` construct Doc; at render time every
			// fresh `#`-leading line (a `#if`/`#elseif`/`#else`/`#end` marker)
			// is flushed at column 0 while body lines keep their frame indent.
			// Emitted by the generated writer only under
			// `opt.conditionalPolicy == FixedZero`. Structurally transparent.
			docHelper('_dcmz', [{ name: 'inner', type: macro : anyparse.core.Doc }], macro anyparse.core.Doc.ConditionalMarkerZero(inner)),
			// ω-cond-indent-policy AlignedDecrease: ConditionalMarkerDecrease
			// helper. Wraps a whole `#if … #end` construct Doc; at render time
			// EVERY fresh line (markers AND body) is shifted one indent level
			// shallower, moving the increase-style layout `-1` uniformly. Emitted
			// by the generated writer only under
			// `opt.conditionalPolicy == AlignedDecrease`. Structurally transparent.
			docHelper(
				'_dcmd', [{ name: 'inner', type: macro : anyparse.core.Doc }], macro anyparse.core.Doc.ConditionalMarkerDecrease(inner)
			)
		];
	}

	private static function docHelper(name: String, args: Array<FunctionArg>, body: Expr): Field {
		return {
			name: name,
			access: [APrivate, AStatic, AInline],
			kind: FFun({ args: args, ret: macro : anyparse.core.Doc, expr: macro return $body }),
			pos: Context.currentPos()
		};
	}

	// -------- layout helpers --------

	/** Block layout: `open + nest(indent, [hardline+item]*) + hardline + close`. */
	private static function blockBodyField(): Field {
		final body: Expr = macro {
			if (docs.length == 0) return anyparse.core.LeafTag.DelimiterLeaf.leaf(open + close);
			final _items: Array<anyparse.core.Doc> = [];
			var _i: Int = 0;
			while (_i < docs.length) {
				_items.push(_dhl());
				_items.push(docs[_i]);
				_i++;
			}
			final _cols: Int = opt.indentChar == anyparse.format.IndentChar.Space ? opt.indentSize : opt.tabWidth;
			return _dc([
				anyparse.core.LeafTag.DelimiterLeaf.leaf(open),
				_dn(_cols, _dc(_items)),
				_dhl(),
				anyparse.core.LeafTag.DelimiterLeaf.leaf(close)
			]);
		};
		return {
			name: 'blockBody',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'open', type: macro : String },
					{ name: 'close', type: macro : String },
					{ name: 'docs', type: macro : Array<anyparse.core.Doc> },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Separated list in delimiters with fit-or-break layout.
	 *
	 * When `trailingComma` is `true`, a trailing `sep` is emitted after
	 * the last item only when the enclosing Group lays out in break
	 * mode — an `IfBreak` node carries the conditional. In flat mode
	 * the trailing position is `Empty`, so short lists render unchanged.
	 *
	 * `openInside` / `closeInside` are inside-of-delimiter padding Docs
	 * spliced between the open/close literals and the items, driven by
	 * `WhitespacePolicy.After`/`Both` on the open delim and
	 * `Before`/`Both` on the close delim (see `delimInsidePolicySpace`
	 * in `WriterLowering`). Default `Empty` keeps the pre-slice tight
	 * layout. Empty lists short-circuit to `_dt(open + close)` and skip
	 * inside padding regardless — `< >` for `Array<>` would be visually
	 * surprising and no fixture asks for it.
	 *
	 * `keepInnerWhenEmpty` (slice ω-anon-fn-empty-paren-inner-space) —
	 * when `true` AND the list is empty, splices a single space between
	 * the open and close literals (`( )` instead of `()`). Routed by
	 * `WriterPolicyLowering.keepInnerWhenEmptyExpr` from a per-field
	 * `@:fmt(keepInnerWhenEmpty('<flagName>'))` annotation; default
	 * `false` preserves the pre-slice tight emission for every other
	 * sepList caller that does not opt in.
	 */
	private static function sepListField(): Field {
		final body: Expr = macro {
			if (items.length == 0) return anyparse.core.LeafTag.DelimiterLeaf.leaf(open + (keepInnerWhenEmpty ? ' ' : '') + close);
			final _inner: Array<anyparse.core.Doc> = [];
			var _i: Int = 0;
			while (_i < items.length) {
				if (_i > 0) {
					_inner.push(_dt(sep));
					_inner.push(opt.entrySpace ? _dl() : _dsl());
				}
				_inner.push(items[_i]);
				_i++;
			}
			if (trailingComma) _inner.push(_dib(_dt(sep), _de()));
			final _cols: Int = opt.indentChar == anyparse.format.IndentChar.Space ? opt.indentSize : opt.tabWidth;
			// `cuddleHead` collapses the leading/trailing softlines into
			// empty docs so the first item cuddles to `open` and the last
			// to `close` — Lisp-style `(head\n  …rest)` instead of the
			// default JSON-style `(\n  …items\n)`. The break-mode indent
			// continues to flow from the surrounding `Nest`, so multi-line
			// layout still indents inner items.
			final _lead: anyparse.core.Doc = cuddleHead ? _de() : _dsl();
			final _trail: anyparse.core.Doc = cuddleHead ? _de() : _dsl();
			return _dg(_dc([
				anyparse.core.LeafTag.DelimiterLeaf.leaf(open),
				openInside,
				_dn(_cols, _dc([_lead, _dc(_inner)])),
				_trail,
				closeInside,
				anyparse.core.LeafTag.DelimiterLeaf.leaf(close)
			]));
		};
		return {
			name: 'sepList',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'open', type: macro : String },
					{ name: 'close', type: macro : String },
					{ name: 'sep', type: macro : String },
					{ name: 'items', type: macro : Array<anyparse.core.Doc> },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions },
					{ name: 'trailingComma', type: macro : Bool },
					{ name: 'openInside', type: macro : anyparse.core.Doc },
					{ name: 'closeInside', type: macro : anyparse.core.Doc },
					{ name: 'keepInnerWhenEmpty', type: macro : Bool },
					{ name: 'cuddleHead', type: macro : Bool }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Fill-mode list in delimiters (Wadler `fillSep`). Items pack
	 * left-to-right inside the surrounding `Group`; on overflow the
	 * separator before the offending item breaks at the Fill's indent.
	 *
	 * Activated by `@:fmt(fill)` on a Star field; routed through
	 * `WriterLowering` instead of the canonical `sepList` for that field.
	 *
	 * Signature mirrors `sepList` for caller-site uniformity. Empty and
	 * single-item lists short-circuit through the standard delimited
	 * paths — Fill itself only kicks in for two-or-more items, where a
	 * fit decision matters. Trailing-comma / inside-pad / keep-inner-when-
	 * empty knobs are honoured the same way as in `sepList`.
	 */
	private static function fillListField(): Field {
		final body: Expr = macro {
			if (items.length == 0) return anyparse.core.LeafTag.DelimiterLeaf.leaf(open + (keepInnerWhenEmpty ? ' ' : '') + close);
			final _sepDoc: anyparse.core.Doc = _dc([_dt(sep), _dl()]);
			final _baseCols: Int = opt.indentChar == anyparse.format.IndentChar.Space ? opt.indentSize : opt.tabWidth;
			final _cols: Int = doubleIndent ? _baseCols * 2 : _baseCols;
			final _fill: anyparse.core.Doc = items.length == 1 ? items[0] : _dfill(items, _sepDoc);
			final _trail: anyparse.core.Doc = trailingComma ? _dib(_dt(sep), _de()) : _de();
			// No leading / trailing softline around items: in Fill mode the
			// first item follows `open` inline and the closing delim sits
			// directly after the last item. Hardlines between items get
			// their indent from the surrounding `Nest`. `doubleIndent` doubles
			// the continuation indent — matches haxe-formatter's convention
			// of indenting wrapped function parameters one level deeper than
			// the body so they remain visually distinct.
			return _dg(_dc([
				anyparse.core.LeafTag.DelimiterLeaf.leaf(open),
				openInside,
				_dn(_cols, _dc([_fill, _trail])),
				closeInside,
				anyparse.core.LeafTag.DelimiterLeaf.leaf(close)
			]));
		};
		return {
			name: 'fillList',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'open', type: macro : String },
					{ name: 'close', type: macro : String },
					{ name: 'sep', type: macro : String },
					{ name: 'items', type: macro : Array<anyparse.core.Doc> },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions },
					{ name: 'trailingComma', type: macro : Bool },
					{ name: 'openInside', type: macro : anyparse.core.Doc },
					{ name: 'closeInside', type: macro : anyparse.core.Doc },
					{ name: 'keepInnerWhenEmpty', type: macro : Bool },
					{ name: 'doubleIndent', type: macro : Bool }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	// -------- encoding helpers --------

	/**
	 * A float as the target prints it (`2`, `0.5`, `1e+21`): the spelling the compact writer and a native writer give it, and
	 * one a by-name `Float` field reads back. A decimal point appended to a whole number would make an exponent form no
	 * number at all.
	 */
	private static function formatFloatField(): Field {
		final body: Expr = macro return '$value';
		return {
			name: 'formatFloat',
			access: [APrivate, AStatic],
			kind: FFun({ args: [{ name: 'value', type: macro : Float }], ret: macro : String, expr: body }),
			pos: Context.currentPos()
		};
	}

	/**
	 * Render a captured leading-comment atom as a Doc.
	 * `content` is VERBATIM per `ω-leading-block-style` — it already
	 * carries its open/close delimiters (`//…` or `/*…*\/`), so line-
	 * vs-block choice survives round-trip without style guessing.
	 *
	 * Line-style comments and single-line block comments pass through
	 * as a single `Doc.Text` — there is no handle for re-indent when a
	 * comment fits on one line.
	 *
	 * Multi-line block comments and `//`-line bodies are delegated to
	 * the plugin-supplied trivia adapters carried on `WriteOptions`
	 * (`opt.blockCommentAdapter` / `opt.lineCommentAdapter`). The
	 * format singleton's `defaultWriteOptions` populates both — e.g.
	 * `HaxeFormat` wires them to `anyparse.format.comment.BlockCommentNormalizer` /
	 * `LineCommentNormalizer` entry
	 * points. Routing through `opt` keeps the macro core format-
	 * neutral: no module reference here names a specific grammar's
	 * normalizer, so a non-C-family format with its own comment
	 * adapter functions just sets these fields and reuses this
	 * helper unchanged.
	 */
	private static function leadingCommentDocField(): Field {
		final body: Expr = macro return leadingCommentDocRun([content], 0, opt);
		return {
			name: 'leadingCommentDoc',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'content', type: macro : String },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Route one captured line-comment entry through the plugin-supplied
	 * `opt.lineCommentAdapter`, or pass it through verbatim when no adapter
	 * is bound. `run` is the whole captured contiguous comment array and
	 * `index` names the entry to render, so a run-aware adapter (see
	 * `anyparse.format.comment.LineCommentNormalizer`) can compute a
	 * run-wide common indent; single-comment slots pass a 1-element array.
	 * Centralises the null-adapter fallback all three comment helpers used
	 * to inline.
	 */
	private static function lineCommentStrField(): Field {
		final body: Expr = macro {
			final _line = opt.lineCommentAdapter;
			return _line == null ? run[index] : _line(run, index, opt);
		};
		return {
			name: 'lineCommentStr',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'run', type: macro : Array<String> },
					{ name: 'index', type: macro : Int },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : String,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Run-aware core of `leadingCommentDoc`: renders `run[index]` with the
	 * whole captured array in hand so the line-comment adapter can see the
	 * entry's neighbours. `leadingCommentDoc` is the 1-element wrapper; every
	 * array-indexed call site passes its own array so a contiguous `//` run
	 * shares one common-indent computation.
	 */
	private static function leadingCommentDocRunField(): Field {
		final body: Expr = macro {
			final content: String = run[index];
			if (StringTools.startsWith(content, '//')) return _dtv(lineCommentStr(run, index, opt), anyparse.core.LeafTag.LineComment);
			if (!StringTools.startsWith(content, '/*')) return _dtv(content, anyparse.core.LeafTag.BlockComment);
			if (content.indexOf('\n') < 0) return _dtv(content, anyparse.core.LeafTag.BlockComment);
			final _block = opt.blockCommentAdapter;
			return _block == null ? _dtv(content, anyparse.core.LeafTag.BlockComment) : _block(content, opt);
		};
		return {
			name: 'leadingCommentDocRun',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'run', type: macro : Array<String> },
					{ name: 'index', type: macro : Int },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Render a captured trailing-comment body as a Doc text atom
	 * prefixed with a space separator from the preceding element.
	 * Trailing capture rule guarantees single-line content (block
	 * comments with an internal newline attach as leading-of-next),
	 * so line style is always safe.
	 *
	 * `content` is the body AFTER `//`; we re-prepend the delimiter
	 * before passing through the line-comment normalizer so the
	 * `addLineCommentSpace` knob gates the same `//foo` → `// foo`
	 * rewrite the leading and verbatim variants apply.
	 */
	private static function trailingCommentDocField(): Field {
		final body: Expr = macro return _dtv(' ' + lineCommentStr(['//' + content], 0, opt), anyparse.core.LeafTag.LineComment);
		return {
			name: 'trailingCommentDoc',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'content', type: macro : String },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Render a captured trailing-comment body as a Doc text atom
	 * prefixed with a space separator from the preceding element —
	 * VERBATIM variant that expects `content` to already include its
	 * delimiters (e.g. `// foo` or `/* foo *\/`). Used by close-trailing
	 * slots (ω-close-trailing / ω-close-trailing-alt) where the parser
	 * captures via `collectTrailingFull` so block-vs-line style is
	 * preserved across a round-trip. Per-element + AfterKw slots keep
	 * the stripped-body `trailingCommentDoc` helper above — that path
	 * normalises to line style by construction.
	 *
	 * ω-line-comment-space: routes through `opt.lineCommentAdapter`
	 * for the `addLineCommentSpace` rewrite (`//foo` → `// foo` when
	 * the knob is on, decoration runs survive tight). The plugin
	 * normalizer short-circuits non-`//` input, so a verbatim block-
	 * style trailing (`/* foo *\/`) passes through unchanged.
	 */
	private static function trailingCommentDocVerbatimField(): Field {
		// A run that `CommentRun.join` put on several lines writes each at the current indent, never at column 0.
		final body: Expr = macro {
			final _runLines: Array<String> = anyparse.runtime.CommentRun.lines(content);
			if (_runLines.length == 1) return _dtv(' ' + lineCommentStr([content], 0, opt), $e{commentTagOf(macro content)});
			final _runParts: Array<anyparse.core.Doc> = [
				_dtv(' ' + lineCommentStr([_runLines[0]], 0, opt), $e{commentTagOf(macro _runLines[0])})
			];
			for (_k in 1..._runLines.length) {
				_runParts.push(_dhl());
				_runParts.push(_dtv(lineCommentStr([_runLines[_k]], 0, opt), $e{commentTagOf(macro _runLines[_k])}));
			}
			return _dc(_runParts);
		};
		return {
			name: 'trailingCommentDocVerbatim',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'content', type: macro : String },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Render a captured trailing comment like `trailingCommentDocVerbatim`
	 * and, for LINE style only, append an `OptHardlineSkipBeforeHardline`
	 * so whatever the caller emits next cannot land on the comment's line.
	 *
	 * A `//` comment terminates at `\n` by definition: any token glued
	 * after it is swallowed. At a head -> body seam
	 * (`function f() // c` + newline `{`) the glued token is the body's
	 * opening brace, so the emitted source stops parsing - data loss with
	 * a broken file on top. Sites that emit a captured trailing comment
	 * with sibling content still to come use this variant.
	 *
	 * The guard is forward-looking (`_dohsbh`), so it DROPS when the next
	 * emit is already a hardline - every site where the seam was sound
	 * stays byte-identical. Block style (`/* c *\/`) never gets the guard:
	 * it does not terminate at a newline, so the glue is legal and the
	 * fork keeps it.
	 */
	private static function trailingCommentDocGuardedField(): Field {
		final body: Expr = macro {
			final _doc: anyparse.core.Doc = trailingCommentDocVerbatim(content, opt);
			return anyparse.runtime.CommentRun.endsWithLineComment(content) ? _dc([_doc, _dohsbh()]) : _doc;
		};
		return {
			name: 'trailingCommentDocGuarded',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'content', type: macro : String },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Splice a trailing Doc atom inside the outermost `BodyGroup`
	 * reachable by walking the Doc tree from the root. The match is
	 * "outermost" in the sense that once a `BodyGroup` is found, the
	 * folder stops descending — nested `BodyGroup`s inside the matched
	 * one are left alone. Walks `Concat` items right-to-left so the
	 * `BodyGroup` emitted by `bodyPolicyWrap` at the tail of a bearing
	 * writer's output is found first.
	 *
	 * Purpose: lets the trivia writer's `trailing`-comment attachment
	 * enter the body's fit/break measurement. Without this, the
	 * `BodyGroup` measures only its own inner content and picks `flat`
	 * on bodies that fit without the trailing, producing output that
	 * overflows once the comment is appended outside.
	 *
	 * Fallback: when no `BodyGroup` is found anywhere, returns a plain
	 * `Concat([doc, trailing])` — the trailing comment appends as a
	 * sibling, matching the behaviour writers without a FitLine body
	 * had before this helper was introduced (byte-identical for block
	 * bodies and simple statements like `VarStmt`/`ReturnStmt`).
	 */
	private static function foldTrailingIntoBodyGroupField(): Field {
		final body: Expr = macro {
			final _folded: Null<anyparse.core.Doc> = _foldTrailingIntoBodyGroup(doc, trailing);
			return _folded ?? _dc([doc, trailing]);
		};
		return {
			name: 'foldTrailingIntoBodyGroup',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'doc', type: macro : anyparse.core.Doc },
					{ name: 'trailing', type: macro : anyparse.core.Doc }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	private static function foldTrailingRecursiveField(): Field {
		final body: Expr = macro {
			switch doc {
				case anyparse.core.Doc.BodyGroup(inner):
					return _dbg(_appendInsideBodyGroup(inner, trailing));
				case anyparse.core.Doc.Concat(items):
					var _i: Int = items.length - 1;
					while (_i >= 0) {
						final _item: anyparse.core.Doc = items[_i];
						// ω-fold-trailing-stop-at-text: abort the backward walk at
						// a concrete `Text(s)` literal (non-empty `s`). Folding past
						// a trail keyword like `#end` or `}` would splice the
						// trailing comment INSIDE preceding structure (e.g. inner
						// BodyGroup), placing it BEFORE the literal in output.
						// Empty Text, Empty, Line, IfBreak etc. keep walking so
						// trailing whitespace/separator items don't block fold.
						switch _item {
							case anyparse.core.Doc.Text(s) if (s.length > 0):
								return null;
							case _:
						}
						final _folded: Null<anyparse.core.Doc> = _foldTrailingIntoBodyGroup(_item, trailing);
						if (_folded != null) {
							final _newItems: Array<anyparse.core.Doc> = items.copy();
							_newItems[_i] = _folded;
							return _dc(_newItems);
						}
						_i--;
					}
					return null;
				case anyparse.core.Doc.Nest(n, inner):
					final _folded: Null<anyparse.core.Doc> = _foldTrailingIntoBodyGroup(inner, trailing);
					return _folded != null ? _dn(n, _folded) : null;
				case _:
					return null;
			}
		};
		return {
			name: '_foldTrailingIntoBodyGroup',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'doc', type: macro : anyparse.core.Doc },
					{ name: 'trailing', type: macro : anyparse.core.Doc }
				],
				ret: macro : Null<anyparse.core.Doc>,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	private static function appendInsideBodyGroupField(): Field {
		final body: Expr = macro {
			switch inner {
				case anyparse.core.Doc.Nest(n, innerInner):
					return _dn(n, _appendInsideBodyGroup(innerInner, trailing));
				case anyparse.core.Doc.Concat(items):
					return _dc(items.concat([trailing]));
				case _:
					return _dc([inner, trailing]);
			}
		};
		return {
			name: '_appendInsideBodyGroup',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'inner', type: macro : anyparse.core.Doc },
					{ name: 'trailing', type: macro : anyparse.core.Doc }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-issue-316 — render the kw→body gap for `@:optional @:kw(...)` Ref
	 * fields in Trivia mode. Output shape depends on captured trivia:
	 *  - both slots empty → space when `nextCurly` is `false`, hardline
	 *    when `true` (byte-identical pre-slice when `false`).
	 *  - `afterKw != null` → ` //<body>` trailing after the kw, then
	 *    hardline back to outer indent.
	 *  - `kwLeading` non-empty → each comment on its own line at the
	 *    body's interior indent (`cols` deeper than outer), then hardline
	 *    back to outer indent before the body token.
	 *  - both populated → trailing first (same line as kw), then the
	 *    own-line leading block, then closing hardline.
	 *
	 * `nextCurly` (ω-issue-316-curly-both) only affects the no-trivia
	 * path. When trivia is captured, the function already emits a
	 * trailing hardline — adding another would produce a blank row. The
	 * caller passes `opt.leftCurly == Next` only when the body writeCall
	 * begins with `{` (block ctor); in every other context, pass `false`.
	 *
	 * Caller concatenates the result with the body's writeCall — the
	 * closing hardline hands control to the Renderer at the parent's
	 * indent level so the body's lead brace lands there.
	 */
	private static function kwBeforeDocField(): Field {
		final body: Expr = macro {
			if (beforeKwLeading.length == 0) return sepDoc;
			// Emit at the parent's indent (no `_dn` wrap) — the comment block
			// occupies the same indent column as `}` and `else`. Hardline
			// before each comment, plus a final hardline so the kw lands on
			// its own line at the parent indent.
			final _parts: Array<anyparse.core.Doc> = [];
			for (_ci in 0...beforeKwLeading.length) {
				_parts.push(_dhl());
				_parts.push(leadingCommentDocRun(beforeKwLeading, _ci, opt));
			}
			_parts.push(_dhl());
			return _dc(_parts);
		};
		return {
			name: 'kwBeforeDoc',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'beforeKwLeading', type: macro : Array<String> },
					{ name: 'sepDoc', type: macro : anyparse.core.Doc },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-trivia-before-kw-trailing — render the same-line trailing comment
	 * captured between a preceding sibling's last token and an
	 * `@:optional @:kw` keyword (e.g. `resize(); // first\nelse`). Returns
	 * the caller's separator unchanged when `trailing` is `null`. Otherwise
	 * concatenates the verbatim comment BEFORE the separator so it cuddles to the prior token; after a line
	 * comment the separator (hardline or `kwBeforeDoc` output) breaks back to the parent indent before the kw.
	 */
	private static function kwBeforeTrailingDocField(): Field {
		final body: Expr = macro {
			if (trailing == null) return sepDoc;
			// The comment is captured with its delimiters: a block comment ends nowhere, so the gap follows it as it is.
			if (!StringTools.startsWith(trailing, '//')) return _dc([trailingCommentDocVerbatim(trailing, opt), sepDoc]);
			// A line comment ends its line, so whatever follows it must start a new
			// line. A FLAT gap (`sameLine.expressionIf: same` answers a plain space before a value
			// `if`'s `else`) is turned into a hardline, every other gap gets the forward-looking
			// guard that drops when it already opens with one — so every gap that was sound before
			// renders byte-identically, and one that glued the keyword onto the comment's line (a
			// comment loss the round trip refused) now keeps the comment.
			final _gap: anyparse.core.Doc = switch sepDoc {
				case Text(_s, _) if (StringTools.trim(_s) == ''): _dhl();
				case Line(_), OptSpace(_), OptSpaceSkipAfterHardline: _dhl();
				case _: _dc([_dohsbh(), sepDoc]);
			};
			return _dc([trailingCommentDocVerbatim(trailing, opt), _gap]);
		};
		return {
			name: 'kwBeforeTrailingDoc',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'trailing', type: macro : Null<String> },
					{ name: 'sepDoc', type: macro : anyparse.core.Doc },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	private static function kwGapDocField(): Field {
		final body: Expr = macro {
			if (afterKw == null && kwLeading.length == 0) return nextCurly ? _dhl() : _dt(' ');
			final _parts: Array<anyparse.core.Doc> = [];
			if (afterKw != null) {
				_parts.push(_dt(' '));
				// ω-line-comment-indent: this slot historically bypassed the
				// adapter entirely. Only the new knob routes it, so with the
				// knob off the emitted bytes stay exactly as before.
				_parts.push(_dt(opt.normalizeLineCommentIndent ? lineCommentStr([afterKw], 0, opt) : afterKw));
			}
			if (kwLeading.length > 0) {
				final _nested: Array<anyparse.core.Doc> = [];
				for (_ci in 0...kwLeading.length) {
					_nested.push(_dhl());
					_nested.push(leadingCommentDocRun(kwLeading, _ci, opt));
				}
				_parts.push(_dn(cols, _dc(_nested)));
			}
			_parts.push(_dhl());
			return _dc(_parts);
		};
		return {
			name: 'kwGapDoc',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'afterKw', type: macro : Null<String> },
					{ name: 'kwLeading', type: macro : Array<String> },
					{ name: 'cols', type: macro : Int },
					{ name: 'nextCurly', type: macro : Bool },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-trivia-after-kw-next-layout — render the kw→body gap on the
	 * `bodyPolicyWrap` Next-layout path for `@:optional @:kw(...)` Ref
	 * fields in Trivia mode. Mirror of `kwGapDoc` (which serves the
	 * Same-layout side); the difference is that here the body MUST land
	 * one indent deeper at the next line regardless of whether trivia
	 * was captured. The body always lands inside `Nest(cols, …)` so it
	 * sits at the parent's indent + cols.
	 *
	 *  - Both slots empty → `Nest(cols, [hardline, body])` (byte-
	 *    identical to the pre-slice nextLayoutExpr).
	 *  - `afterKw != null` → ` //<afterKw>` cuddled to the kw OUTSIDE
	 *    the Nest, then `Nest(cols, [hardline, body])`.
	 *  - `kwLeading` non-empty → each leading comment on its own line
	 *    at the body's interior indent (inside the Nest), separated by
	 *    hardlines, then the body at the same interior indent.
	 *  - Both populated → afterKw first (sameline cuddle), then the
	 *    nested leadings + body block.
	 */
	private static function nextLayoutKwGapDocField(): Field {
		final body: Expr = macro {
			final _innerParts: Array<anyparse.core.Doc> = [gap];
			for (_ci in 0...kwLeading.length) {
				_innerParts.push(leadingCommentDocRun(kwLeading, _ci, opt));
				_innerParts.push(_dhl());
			}
			_innerParts.push(bodyDoc);
			final _nested: anyparse.core.Doc = _dn(cols, _dc(_innerParts));
			return afterKw == null ? _nested : _dc([trailingCommentDocVerbatim(afterKw, opt), _nested]);
		};
		return {
			name: 'nextLayoutKwGapDoc',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'afterKw', type: macro : Null<String> },
					{ name: 'kwLeading', type: macro : Array<String> },
					{ name: 'cols', type: macro : Int },
					{ name: 'bodyDoc', type: macro : anyparse.core.Doc },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions },
					// omega-value-if-fit: the kw->body gap, supplied by the caller so an
					// `arrowValueIfReflowSite` can hand in a SOFT `Line(' ')` the enclosing `Group`
					// may flatten. The comment separators below stay hard: a captured comment
					// refuses the re-flow outright, so they are only ever reached with a hard gap.
					{ name: 'gap', type: macro : anyparse.core.Doc }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Generate `kwSameLayoutDoc` — the `Same`-policy kw→body layout of a body that does not open with
	 * `{`. A block body and empty kw-trivia slots keep `kwGapDoc`, with the glued `' ' + body`; a captured comment forces the body
	 * off the keyword line, and then it takes the `Next` layout, indented one step — a body that
	 * follows a comment at the keyword's own column reads as a sibling of the `if`, not its branch.
	 */
	private static function kwSameLayoutDocField(): Field {
		final body: Expr = macro {
			return bodyIsBlock || cuddled == null && ownLines.length == 0
				? _dc([kwGapDoc(cuddled, ownLines, step, false, opt), bodyDoc])
				: nextLayoutKwGapDoc(cuddled, ownLines, step, bodyDoc, opt, _dhl());
		};
		return {
			name: 'kwSameLayoutDoc',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'cuddled', type: macro : Null<String> },
					{ name: 'ownLines', type: macro : Array<String> },
					{ name: 'step', type: macro : Int },
					{ name: 'bodyDoc', type: macro : anyparse.core.Doc },
					{ name: 'bodyIsBlock', type: macro : Bool },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Spell a string for double-quoted output: through the format's `stringEncoder` when it declares one, else one code
	 * unit at a time through its `escapeChar`.
	 */
	private static function escapeStringField(formatInfo: FormatReader.FormatInfo): Field {
		final fmtParts: Array<String> = formatInfo.schemaTypePath.split('.');
		final encoder: Null<String> = formatInfo.stringEncoder;
		final perUnit: Expr = macro {
			final _buf: StringBuf = new StringBuf();
			_buf.add('"');
			var _i: Int = 0;
			while (_i < value.length) {
				final _c: Null<Int> = value.charCodeAt(_i);
				if (_c != null) _buf.add($p{fmtParts}.instance.escapeChar(_c));
				_i++;
			}
			_buf.add('"');
			return _buf.toString();
		};
		var body: Expr = perUnit;
		if (encoder != null) {
			final encodeCall: Expr = { expr: ECall(macro $p{encoder.split('.')}, [macro value]), pos: Context.currentPos() };
			body = macro return $encodeCall;
		}
		return {
			name: 'escapeString',
			access: [APrivate, AStatic],
			kind: FFun({ args: [{ name: 'value', type: macro : String }], ret: macro : String, expr: body }),
			pos: Context.currentPos()
		};
	}

	/**
	 * The `comments.trailingCommentOverflow: "above"` choice for ONE list element carrying a same-line trailing
	 * comment: `flat` (the element with the comment beside it) unless `above` holds and the comment may move
	 * (`CommentDirective.relocatableTrailing`), then the `IfTrailingCommentOverflows` whose break side is the
	 * comment on its own line followed by `code` at the element's indent.
	 *
	 * `above` is the caller's proof that the moved comment reads back as the element's WHOLE leading list on the
	 * next pass: the knob, no leading comment of its own, and an element that starts its own line.
	 */
	private static function trailingCommentAboveOrField(): Field {
		final body: Expr = macro {
			if (!above || !anyparse.format.comment.CommentDirective.relocatableTrailing(content)) return flat;
			final _run: Array<String> = [content];
			final _width: Int = 1 + lineCommentStr(_run, 0, opt).length;
			final _breakDoc: anyparse.core.Doc = _dc([leadingCommentDocRun(_run, 0, opt), _dhl(), code]);
			return anyparse.core.Doc.IfTrailingCommentOverflows(opt.lineWidth, _width, code, _breakDoc, flat);
		};
		return {
			name: 'trailingCommentAboveOr',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'above', type: macro : Bool },
					{ name: 'content', type: macro : String },
					{ name: 'code', type: macro : anyparse.core.Doc },
					{ name: 'flat', type: macro : anyparse.core.Doc },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Push one infix chain operator's comments onto the three per-gap channels `BinaryChainEmit.emit` reads: the
	 * same-line comment after the operator as a trailing Doc, the own-line run before the right operand, and, when
	 * `above` and the trailing comment is a relocatable `//` one, that comment as its own line. True when the gap
	 * carries any comment, which commits the chain to its source-faithful shape.
	 */
	private static function pushChainOpCommentsField(): Field {
		final body: Expr = macro {
			afters.push(after == null ? null : trailingCommentDocVerbatim(after, opt));
			if (own.length == 0) {
				owns.push(null);
			} else {
				final _run: Array<anyparse.core.Doc> = [];
				for (_ci in 0...own.length) {
					if (_ci > 0) _run.push(_dhl());
					_run.push(leadingCommentDocRun(own, _ci, opt));
				}
				owns.push(_dc(_run));
			}
			if (above && after != null && anyparse.format.comment.CommentDirective.relocatableTrailing(after))
				aboves.push(leadingCommentDocRun([after], 0, opt));
			else
				aboves.push(null);
			return after != null || own.length > 0;
		};
		return {
			name: 'pushChainOpComments',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'after', type: macro : Null<String> },
					{ name: 'own', type: macro : Array<String> },
					{ name: 'above', type: macro : Bool },
					{ name: 'afters', type: macro : Array<Null<anyparse.core.Doc>> },
					{ name: 'owns', type: macro : Array<Null<anyparse.core.Doc>> },
					{ name: 'aboves', type: macro : Array<Null<anyparse.core.Doc>> },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : Bool,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Generate `leadingCommentsBefore(run, brk, opt)`: a captured run of comments laid out in front of the token
	 * that follows them. An inline block comment keeps that token on its line behind one space; anything else (a
	 * line comment, a multi-line block) is followed by `brk`, the caller's own line break, so the token never lands
	 * inside the comment.
	 */
	private static function leadingCommentsBeforeDocField(): Field {
		final body: Expr = macro {
			final parts: Array<anyparse.core.Doc> = [];
			for (i in 0...run.length) {
				final c: String = run[i];
				parts.push(leadingCommentDocRun(run, i, opt));
				parts.push(anyparse.runtime.CommentRun.isInlineBlock(c) ? _dt(' ') : brk);
			}
			return _dc(parts);
		};
		return {
			name: 'leadingCommentsBefore',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'run', type: macro : Array<String> },
					{ name: 'brk', type: macro : anyparse.core.Doc },
					{ name: 'opt', type: macro : anyparse.format.WriteOptions }
				],
				ret: macro : anyparse.core.Doc,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/** The generated expression naming the `LeafTag` of the captured comment `c`, by `CommentRun.isLine`'s two-way split. */
	private static function commentTagOf(c: Expr): Expr {
		return macro anyparse.runtime.CommentRun.isLine($c) ? anyparse.core.LeafTag.LineComment : anyparse.core.LeafTag.BlockComment;
	}

	/**
	 * Every `_dt` of a constant string (as the compiler's interpolation
	 * reader sees it) that carries a delimiter edge or starts a word becomes
	 * `_dtt` with that tag, classified once from the grammar literal; every `_dt` of a runtime or interpolated string becomes `_dtr`, which
	 * reads the facts its bytes decide (word start, leading `.`, trailing digit) where the leaf is built. The Doc's readers ask the
	 * leaf's tag and never its bytes.
	 */
	private static function tagDelimiterLeaves(e: Expr): Expr {
		return switch e.expr {
			case ECall({ expr: EConst(CIdent('_dt')) }, [arg]):
				final value: Null<String> = constantString(arg);
				if (value == null) return macro @:pos(e.pos) _dtr(${tagDelimiterLeaves(arg)});
				final tag: Null<anyparse.core.LeafTag> = anyparse.core.LeafTag.DelimiterLeaf.tagOf(value);
				tag == null ? e : macro @:pos(e.pos) _dtt($v{value}, ${leafTagExpr(tag)});
			case _: haxe.macro.ExprTools.map(e, tagDelimiterLeaves);
		};
	}

	/** The generated expression naming `tag`. */
	private static function leafTagExpr(tag: anyparse.core.LeafTag): Expr {
		return switch tag {
			case Delimiter(opens, ends):
				final open: String = Std.string(opens);
				final end: String = Std.string(ends);
				macro anyparse.core.LeafTag.Delimiter(anyparse.core.LeafTag.OpenEdge.$open, anyparse.core.LeafTag.EndEdge.$end);
			case LineComment: macro anyparse.core.LeafTag.LineComment;
			case BlockComment: macro anyparse.core.LeafTag.BlockComment;
			case HeadEnd: macro anyparse.core.LeafTag.HeadEnd;
		};
	}

	/**
	 * The value of the string literal `e`, or null when it is not a constant: a single-quoted literal is read through the
	 * compiler's own interpolation reader, so a doubled dollar before a paren is the constant `$(` and a named hole is not.
	 */
	private static function constantString(e: Expr): Null<String> {
		return switch e.expr {
			case EConst(CString(s, SingleQuotes)): foldedString(haxe.macro.MacroStringTools.formatString(s, e.pos));
			case EConst(CString(s, _)): s;
			case _: null;
		};
	}

	/** The text of `e` when it is a string constant or a `+` of them, which is how the compiler's reader spells an escaped dollar. */
	private static function foldedString(e: Expr): Null<String> {
		return switch e.expr {
			case EConst(CString(s, _)): s;
			case EBinop(OpAdd, a, b):
				final left: Null<String> = foldedString(a);
				final right: Null<String> = left == null ? null : foldedString(b);
				right == null ? null : left + right;
			case _: null;
		};
	}

	/** A schema without a singleton supplies no default options, so its writer requires them from the caller. */
	private static function entryOptions(formatInfo: FormatReader.FormatInfo, optionsCT: ComplexType): WriterEntryOptions {
		if (!formatInfo.hasInstance) return { arg: { name: 'options', type: optionsCT }, resolve: macro options };
		final fmtParts: Array<String> = formatInfo.schemaTypePath.split('.');
		return {
			arg: { name: 'options', type: macro : Null<$optionsCT>, value: macro null },
			resolve: macro options ?? $p{fmtParts}.instance.defaultWriteOptions
		};
	}

}
#end
