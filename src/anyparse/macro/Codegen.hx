package anyparse.macro;

#if macro
import anyparse.macro.MacroNames.*;
import anyparse.runtime.ByteOrderMark;
import haxe.macro.ComplexTypeTools;
import haxe.macro.Context;
import haxe.macro.Expr;
import haxe.macro.Type;

using StringTools;

/** How a verbatim trailing capture treats a block comment that runs on past its first line. */
private enum abstract TrailingRunOn(Int) {

	/** Refused: left for the next element's leading capture. */
	var Refused;

	/** Taken when it also ends its own last line; code after its closer is what it leads. */
	var EndingItsLine;

	/** Taken whatever follows it (a comment right after an open delimiter). */
	var Always;

	/**
	 * Taken whatever follows it, a documentation comment included: the slot is closed by a mandatory separator
	 * literal, which a comment can neither lead nor document, so nothing after the closer could own it instead.
	 */
	var BeforeSeparator;

}
/**
 * One public `name(source)` entry reading `source` as exactly one node through the rule function `ruleFn`; only
 * whitespace may stand around it, and a comment there is refused, since the node has no slot to keep it. With
 * `interior`, `source` is the list the constructor `ctor` holds between its `lead` and `trail` literals, read between
 * them on lines of its own, and any other node is refused.
 */
typedef ParserEntry = { name: String, ruleFn: String, interior: Null<{ ctor: String, lead: String, trail: String }> };
/**
 * Pass 4 of the macro pipeline — codegen.
 *
 * Takes the list of `GeneratedRule`s produced by `Lowering`, the root
 * rule name (so we know where the public `parse` entry point dispatches
 * to), and the format constants needed by runtime helpers, and returns
 * a full `Array<Field>` ready to be plugged into a `TypeDefinition`
 * via `Context.defineType`.
 *
 * What Codegen owns, specifically:
 *  - Lifting every rule's static `EReg` into a `(APrivate, AStatic,
 *    AFinal)` field keyed by the name the rule's body refers to.
 *  - Writing the `parse(source)` public entry point that constructs a
 *    `Parser`, calls the root rule, and verifies trailing input.
 *  - Emitting the per-rule `parseXxx(ctx)` functions.
 *  - Emitting the runtime helpers (`skipWs`, `matchLit`, `expectLit`)
 *    used by the generated bodies. These are
 *    deliberately duplicated per generated class rather than pulled
 *    from a shared utility module — each generated parser is
 *    self-contained so swapping or regenerating one parser does not
 *    affect others.
 */
class Codegen {

	/** Byte-order mark code point, skipped as whitespace by generated parsers. */
	private static inline final BOM: Int = ByteOrderMark.CODE;

	/**
	 * The parameter of a text entry that holds the source it reads.
	 */
	private static final SOURCE_ARG: String = 'source';

	public static function emit(
		rules: Array<GeneratedRule>, rootTypePath: String, rootReturnCT: ComplexType, formatInfo: FormatReader.FormatInfo,
		trivia: Bool = false, ?rootFnName: Null<String>, ?conditionReader: Null<CondConditionReader.CondReaders>,
		?entries: Null<Array<ParserEntry>>, deferred: Bool = false
	): Array<Field> {
		final fields: Array<Field> = formatInfo.isBinary ? [binaryEntry(rootTypePath, rootReturnCT, rootFnName)] : [
			publicEntryWith(rootTypePath, rootReturnCT, rootFnName, deferred),
			publicEntry(rootReturnCT)
		];
		if (entries != null) for (entry in entries) fields.push(nodeEntry(entry, rules, formatInfo, deferred));
		for (rule in rules) {
			for (ereg in rule.eregs) fields.push(eregField(ereg));
			fields.push(ruleField(rule));
		}
		fields.push(skipWsField(formatInfo));
		fields.push(matchLitField('matchLit', true));
		fields.push(matchLitField('matchTriviaLit', false));
		fields.push(peekLitField());
		fields.push(matchKwField());
		fields.push(peekKwField());
		fields.push(peekWordField());
		fields.push(expectLitField());
		fields.push(expectKwField());
		// `hasNewlineIn` moved out of the trivia gate (ω-cond-splice): the
		// word-op postfix dispatch's same-line gate reads it in EVERY build.
		fields.push(hasNewlineInField());
		fields.push(endsWithBlockCloseField());
		fields.push(spliceFragmentIsInfixField(conditionReader));
		if (trivia) {
			fields.push(collectTriviaField(formatInfo));
			fields.push(collectTrailingField(formatInfo));
			fields.push(collectTrailingFullField(formatInfo));
			fields.push(collectTrailingRunOnField(formatInfo));
			fields.push(collectTrailingAfterOpenField(formatInfo));
			fields.push(collectTrailingBeforeSepField(formatInfo));
			fields.push(collectTrailingBlockField(formatInfo));
			fields.push(rewindOrStashTriviaField(formatInfo));
			if (formatInfo.commentPatterns.length > 0) fields.push(skipWsAndStashField(formatInfo));
		}
		return fields;
	}

	// -------- public entry point --------

	private static function publicEntry(rootReturnCT: ComplexType): Field {
		// The context-owning half is `parseWith`; `parse` exists so the
		// overwhelmingly common "just give me the value" call site does not
		// have to construct an `anyparse.runtime.Parser` of its own. A caller
		// that wants what the parse OBSERVED but did not return — the
		// unknown-key record, the farthest-failure position — builds the
		// context itself and reads it back afterwards.
		final body: Expr = macro {
			return parseWith(new anyparse.runtime.Parser(new anyparse.runtime.StringInput(source)));
		};
		return {
			name: 'parse',
			access: [APublic, AStatic],
			kind: FFun({ args: [{ name: SOURCE_ARG, type: macro : String }], ret: rootReturnCT, expr: body }),
			pos: Context.currentPos()
		};
	}

	private static function publicEntryWith(
		rootTypePath: String, rootReturnCT: ComplexType, rootFnName: Null<String>, deferred: Bool
	): Field {
		final rootFn: String = rootFnName ?? 'parse${simpleName(rootTypePath)}';
		final parseCall: Expr = { expr: ECall(macro $i{rootFn}, [macro ctx]), pos: Context.currentPos() };
		// Takes the context instead of owning it, so a caller can read what
		// the parse observed but did not return. The context must be FRESH:
		// `pos`, `maxFailPos`, `errors`, `indentStack`, `captures` and
		// `unknownFields` are all cumulative, so a reused one resumes mid-way
		// through the previous input and decorates this parse's error with
		// the previous parse's farthest failure. The source text is recovered
		// from `ctx.input` on the ERROR path only — that keeps the text and
		// the positions provably the same string, which a separate `source`
		// parameter could not.
		//
		// Span-mode (`{spans:true}`) routes the root function through the
		// paired `*S` typed AST whose enum values each carry a `_span`
		// arg — the public entry just forwards the value, no side-channel
		// envelope. Trivia and plain modes share the same return shape.
		// On any thrown `ParseError`, re-surface it at the farthest
		// terminal-failure position when that is deeper than where the
		// outermost rule bailed. Recursive-descent backtracking discards
		// inner failure positions, so the raw throw's span collapses to
		// the file head ("expected <root>"); `ctx.maxFailPos` recovers
		// the real innermost blocker for recon / diagnostics. Success
		// path is unchanged — only the error path is rewritten.
		return {
			name: 'parseWith',
			access: [APublic, AStatic],
			kind: FFun({
				args: [{ name: 'ctx', type: macro : anyparse.runtime.Parser }],
				ret: rootReturnCT,
				expr: checkedParse(parseCall, deferred)
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * `parseCall` run over the fresh `ctx` in scope: its value when only whitespace and comments follow it, else the
	 * failure, decorated with the source and re-surfaced at the farthest terminal failure when that lies deeper.
	 */
	private static function checkedParse(parseCall: Expr, deferred: Bool): Expr {
		final save: Expr = deferred ? macro final _deferredEntry = ctx.deferred : macro {};
		final restore: Expr = deferred ? macro ctx.deferred = _deferredEntry : macro {};
		final finish: Expr = deferred ? macro anyparse.runtime.DeferredBodies.finish(ctx) : macro {};
		return macro {
			$save;
			try {
				final _v = $parseCall;
				skipWs(ctx);
				if (ctx.pos != ctx.input.length)
					throw new anyparse.runtime.ParseError(new anyparse.runtime.Span(ctx.pos, ctx.pos), 'trailing data after value');
				$finish;
				return _v;
			} catch (e: anyparse.runtime.ParseError) {
				$restore;
				// Decorate the error with the source string so
				// `ParseError.toString` can render `line:col` instead of
				// the raw byte offset. The entry point is the natural
				// attachment site — the in-body construction sites in
				// generated code have no `source` reference, and only
				// the top-level catch is what callers actually see.
				final source: String = ctx.input.substring(0, ctx.input.length);
				if (ctx.maxFailPos > e.span.from) {
					final farthest: anyparse.runtime.ParseError = new anyparse.runtime.ParseError(
						new anyparse.runtime.Span(ctx.maxFailPos, ctx.maxFailPos), 'unexpected input', ctx.maxFailExpected
					);
					farthest.source = source;
					throw farthest;
				}
				e.source = source;
				throw e;
			}
		};
	}

	/** The public entry `entry` names, over the rule it reads with. */
	private static function nodeEntry(
		entry: ParserEntry, rules: Array<GeneratedRule>, formatInfo: FormatReader.FormatInfo, deferred: Bool
	): Field {
		for (rule in rules) if (rule.fnName == entry.name)
			Context.fatalError('Codegen: the node entry ${entry.name} would shadow a parser rule of that name', Context.currentPos());
		for (rule in rules) if (rule.fnName == entry.ruleFn) {
			if (rule.extraArgs.length > 0)
				Context.fatalError(
					'Codegen: the rule ${entry.ruleFn} takes arguments of its own, so it has no node entry', Context.currentPos()
				);
			final call: Expr = { expr: ECall(macro $i{entry.ruleFn}, [macro ctx]), pos: Context.currentPos() };
			final interior: Null<{ ctor: String, lead: String, trail: String }> = entry.interior;
			final bare: Expr = bareWhitespaceStep(formatInfo);
			final parseCall: Expr = interior == null
				? macro {
					$bare;
					final _node = $call;
					$bare;
					_node;
				}
				: ctorChecked(call, rule.returnCT, interior.ctor);
			final input: Expr = interior == null ? macro source : macro $v{interior.lead + '\n'} + source + $v{'\n' + interior.trail};
			final checked: Expr = checkedParse(parseCall, deferred);
			final body: Expr = macro {
				final ctx: anyparse.runtime.Parser = new anyparse.runtime.Parser(new anyparse.runtime.StringInput($input));
				$checked;
			};
			return {
				name: entry.name,
				access: [APublic, AStatic],
				kind: FFun({ args: [{ name: SOURCE_ARG, type: macro : String }], ret: rule.returnCT, expr: body }),
				pos: Context.currentPos()
			};
		}
		return Context.fatalError('Codegen: no parser rule ${entry.ruleFn} for the node entry ${entry.name}', Context.currentPos());
	}

	/** `call`'s node when it is the constructor `ctor` of the type `returnCT` names, else a parse failure. */
	private static function ctorChecked(call: Expr, returnCT: ComplexType, ctor: String): Expr {
		final pattern: Expr = {
			expr: ECall(macro $i{ctor}, [ for (_ in 0...ctorArity(returnCT, ctor)) macro _ ]),
			pos: Context.currentPos()
		};
		return macro {
			final _node = $call;
			switch _node {
				case $pattern:
					_node;
				case _:
					throw new anyparse.runtime.ParseError(new anyparse.runtime.Span(0, 0), $v{'expected $ctor'});
			}
		};
	}

	/** The number of arguments the constructor `ctor` of the enum `ct` names takes. */
	private static function ctorArity(ct: ComplexType, ctor: String): Int {
		return switch Context.follow(ComplexTypeTools.toType(ct)) {
			case TEnum(_.get() => decl, _) if (decl.constructs.exists(ctor)):
				switch decl.constructs[ctor].type {
					case TFun(args, _): args.length;
					case _: 0;
				}
			case _: Context.fatalError('Codegen: $ctor is no constructor of the node its rule reads', Context.currentPos());
		};
	}

	private static function binaryEntry(rootTypePath: String, rootReturnCT: ComplexType, ?rootFnName: Null<String>): Field {
		final rootFn: String = rootFnName ?? 'parse${simpleName(rootTypePath)}';
		final parseCall: Expr = { expr: ECall(macro $i{rootFn}, [macro ctx]), pos: Context.currentPos() };
		final body: Expr = macro {
			final ctx: anyparse.runtime.Parser = new anyparse.runtime.Parser(new anyparse.runtime.BytesInput(source));
			final _v = $parseCall;
			if (ctx.pos != ctx.input.length)
				throw new anyparse.runtime.ParseError(new anyparse.runtime.Span(ctx.pos, ctx.pos), 'trailing data after value');
			return _v;
		};
		return {
			name: 'parse',
			access: [APublic, AStatic],
			kind: FFun({ args: [{ name: SOURCE_ARG, type: macro : haxe.io.Bytes }], ret: rootReturnCT, expr: body }),
			pos: Context.currentPos()
		};
	}

	// -------- per-rule fields --------

	private static function ruleField(rule: GeneratedRule): Field {
		// Pratt-loop rules take an extra `minPrec:Int = 0` parameter so the
		// loop can know when to stop climbing precedence. Every other rule
		// takes just the context. The default value keeps external call
		// sites (`parseHxExpr(ctx)` from other rules) unchanged.
		//
		// The default-value-is-enough-for-optional form (`minPrec:Int = 0`,
		// no `opt: true`) keeps the parameter typed as non-nullable `Int`.
		// `opt: true` with a default value still widens the type to
		// `Null<Int>` under strict null safety — which would make the
		// `_savedPos` rollback branch's `precValue < minPrec` comparison
		// fail the null-safety binop check inside the generated parser.
		final args: Array<FunctionArg> = [{ name: 'ctx', type: macro : anyparse.runtime.Parser }];
		if (rule.hasMinPrec) args.push({ name: 'minPrec', type: macro : Int, value: macro 0 });
		return {
			name: rule.fnName,
			access: [APrivate, AStatic],
			kind: FFun({ args: args.concat(rule.extraArgs), ret: rule.returnCT, expr: rule.body }),
			pos: Context.currentPos()
		};
	}

	private static function eregField(spec: GeneratedRule.EregSpec): Field {
		return {
			name: spec.varName,
			access: [APrivate, AStatic, AFinal],
			kind: FVar(macro : EReg, macro anyparse.runtime.AnchoredRegex.of($v{spec.pattern})),
			pos: Context.currentPos()
		};
	}

	// -------- runtime helpers --------

	/**
	 * Generate `skipWs` — the whitespace-and-comment skipper called
	 * between every terminal match and at the public entry's tail check.
	 *
	 * Base behaviour: consume the characters of the format's `whitespace`
	 * field, and the BOM.
	 *
	 * When `formatInfo.commentPatterns` is non-empty (e.g. Haxe with
	 * `//` and `/* *\/`), each pattern contributes an inline match block:
	 *  - Line-terminated: consume open literal, scan to next `\n` or
	 *    EOF (newline itself is left for the next iteration's whitespace
	 *    branch — keeps blank-line counting trivially derivable from
	 *    consecutive `\n` consumption for Trivia mode in step 3).
	 *  - Block-terminated: consume open literal, scan until the close
	 *    literal matches (`matchLit` consumes it), then resume the loop.
	 *    No nesting semantics — matches standard C/C++/Java/Haxe block
	 *    comments; formats that need nesting can add it via a dedicated
	 *    CommentPattern flag later.
	 *
	 * Binary formats skip this entirely (empty patterns plus binary
	 * entries never call `skipWs`).
	 */
	private static function skipWsField(formatInfo: FormatReader.FormatInfo): Field {
		final body: Expr = buildSkipWsBody(formatInfo.commentPatterns, formatInfo.whitespace);
		return {
			name: 'skipWs',
			access: [APrivate, AStatic],
			kind: FFun({ args: [{ name: 'ctx', type: macro : anyparse.runtime.Parser }], ret: macro : Void, expr: body }),
			pos: Context.currentPos()
		};
	}

	private static function buildSkipWsBody(patterns: Array<FormatReader.CommentPattern>, whitespace: String): Expr {
		final commentStmts: Array<Expr> = [ for (p in patterns) commentSkipBlock(p) ];
		final isWhitespace: Expr = whitespaceTest(whitespace);
		return macro while (ctx.pos < ctx.input.length) {
			final c: Int = ctx.input.charCodeAt(ctx.pos);
			if ($isWhitespace) {
				ctx.pos++;
				continue;
			}
			$b{commentStmts};
			break;
		};
	}

	private static function commentSkipBlock(p: FormatReader.CommentPattern): Expr {
		final open: String = p.open;
		if (p.lineTerminated) return macro if (matchTriviaLit(ctx, $v{open})) {
			while (ctx.pos < ctx.input.length) {
				if (ctx.input.charCodeAt(ctx.pos) == '\n'.code) break;
				ctx.pos++;
			}
			continue;
		}
		final close: String = p.close;
		return macro if (matchTriviaLit(ctx, $v{open})) {
			while (ctx.pos < ctx.input.length) {
				if (matchTriviaLit(ctx, $v{close})) break;
				ctx.pos++;
			}
			continue;
		}
	}

	/**
	 * ω-pratt-comment-stash — Trivia-mode twin of `skipWs` that captures
	 * each consumed comment VERBATIM (open + body + optional close) into
	 * `ctx.pendingTrivia.leadingComments`. Used by `PrattPostfixLowering.lowerPrattLoop`
	 * (and `lowerPostfixLoop`) inside the matched-branch body where the
	 * outer Pratt rewind-on-no-match cannot reach: once an operator has
	 * matched, the post-op `skipWs` would otherwise drop any line/block
	 * comment between the operator token and the next operand. Stashing
	 * into `pendingTrivia` lets the next `collectTrivia` drain them as
	 * leading-of-next-thing — orphan trivia rather than data loss.
	 */
	private static function skipWsAndStashField(formatInfo: FormatReader.FormatInfo): Field {
		final commentStmts: Array<Expr> = [ for (p in formatInfo.commentPatterns) commentSkipAndStashBlock(p) ];
		final isWhitespace: Expr = whitespaceTest(formatInfo.whitespace);
		final body: Expr = macro while (ctx.pos < ctx.input.length) {
			final c: Int = ctx.input.charCodeAt(ctx.pos);
			if ($isWhitespace) {
				ctx.pos++;
				continue;
			}
			$b{commentStmts};
			break;
		};
		return {
			name: 'skipWsAndStash',
			access: [APrivate, AStatic],
			kind: FFun({ args: [{ name: 'ctx', type: macro : anyparse.runtime.Parser }], ret: macro : Void, expr: body }),
			pos: Context.currentPos()
		};
	}

	private static function commentSkipAndStashBlock(p: FormatReader.CommentPattern): Expr {
		final open: String = p.open;
		if (p.lineTerminated) return macro if (matchTriviaLit(ctx, $v{open})) {
			final _start: Int = ctx.pos - $v{open.length};
			while (ctx.pos < ctx.input.length) {
				if (ctx.input.charCodeAt(ctx.pos) == '\n'.code) break;
				ctx.pos++;
			}
			final _verbatim: String = ctx.input.substring(_start, ctx.pos);
			final _pt = ctx.pendingTrivia;
			if (_pt == null)
				ctx.pendingTrivia = {
					blankBefore: false,
					blankAfterLeadingComments: false,
					newlineBefore: false,
					leadingComments: [_verbatim]
				};
			else
				_pt.leadingComments.push(_verbatim);
			continue;
		}
		final close: String = p.close;
		return macro if (matchTriviaLit(ctx, $v{open})) {
			final _start: Int = ctx.pos - $v{open.length};
			var _end: Int = ctx.pos;
			while (ctx.pos < ctx.input.length) {
				if (matchTriviaLit(ctx, $v{close})) {
					_end = ctx.pos;
					break;
				}
				ctx.pos++;
			}
			final _verbatim: String = ctx.input.substring(_start, _end);
			final _pt = ctx.pendingTrivia;
			if (_pt == null)
				ctx.pendingTrivia = {
					blankBefore: false,
					blankAfterLeadingComments: false,
					newlineBefore: false,
					leadingComments: [_verbatim]
				};
			else
				_pt.leadingComments.push(_verbatim);
			continue;
		}
	}

	/**
	 * The literal-compare preamble shared by `matchLit` / `peekLit` /
	 * `peekKw`: the fits-before-EOF bail, `ctx.input` / `ctx.pos` hoisted
	 * into locals, then a char loop that exits on the first mismatching
	 * character. `onTooShort` runs when the literal cannot fit before
	 * end-of-input, `onMismatch` when a character differs — each caller
	 * supplies its own (record-and-fail vs. a plain `return false`).
	 *
	 * The steps are returned FLAT so the caller can splice them with
	 * `$b{}` as its whole function body: wrapping them in a nested block
	 * would scope `len` / `input` / `base` away from the caller's tail
	 * statements, which read all three.
	 *
	 * `litParam` names the caller's own `String` parameter, so a bail may
	 * reference it (and the loop locals) directly.
	 */
	private static function litCompareSteps(litParam: String, onTooShort: Expr, onMismatch: Expr): Array<Expr> {
		final lit: Expr = macro $i{litParam};
		final steps: Array<Expr> = [];
		steps.push(macro final len: Int = $lit.length);
		steps.push(macro if (ctx.pos + len > ctx.input.length) $onTooShort);
		steps.push(macro final input: anyparse.runtime.Input = ctx.input);
		steps.push(macro final base: Int = ctx.pos);
		steps.push(macro for (i in 0...len) if (input.charCodeAt(base + i) != StringTools.fastCodeAt($lit, i)) $onMismatch);
		return steps;
	}

	/**
	 * The `[A-Za-z0-9_]` test on an already-bound char-code local — the
	 * word boundary `peekKw` / `expectKw` / `matchKw` enforce after a
	 * keyword, and the run condition `peekWord` scans a word with.
	 *
	 * `code` MUST be a bare local: it is substituted seven times, so a
	 * call or an indexed read would be evaluated seven times.
	 */
	private static function isWordCharExpr(code: Expr): Expr {
		return macro ($code >= 'a'.code && $code <= 'z'.code)
			|| ($code >= 'A'.code && $code <= 'Z'.code)
			|| ($code >= '0'.code && $code <= '9'.code)
			|| $code == '_'.code;
	}

	/**
	 * `matchLit`, or with `records` false `matchTriviaLit`: the same match, minus the `TokenLog` record a span parse
	 * keeps of every literal its grammar matched. Comment scanning uses the second, since a comment's delimiters are
	 * trivia, not a token of any node.
	 */
	private static function matchLitField(name: String, records: Bool): Field {
		// Allocation-free compare: this is the single hottest primitive in
		// generated parsers (every failed Alt-branch trial lands here), and
		// the previous `input.substring(pos, pos + len) != lit` allocated a
		// fresh string PER TRIAL. A char loop typically exits on the first
		// character for a miss.
		// `BytesInput` NOTE: the loop compares RAW BYTES, where the
		// substring form compared a UTF-8 DECODE of the same range. For a
		// literal holding a character in `0x80`-`0xFF` the byte compare can
		// match where the decode never could. Every literal the binary
		// grammars actually use is ASCII, so nothing observable moves — and
		// the byte reading is the self-consistent one, since `ctx.pos` has
		// always advanced by `lit.length` BYTES.
		final steps: Array<Expr> = litCompareSteps(
			'lit', macro {
				ctx.recordFail(ctx.pos, lit);
				return false;
			},
			macro {
				ctx.recordFail(base, lit);
				return false;
			}
		);
		steps.push(macro ctx.pos = base + len);
		if (records) steps.push(macro {
			final _log: Null<anyparse.runtime.TokenLog> = ctx.tokens;
			if (_log != null) _log.push(base, base + len);
		});
		steps.push(macro return true);
		return {
			name: name,
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'ctx', type: macro : anyparse.runtime.Parser },
					{ name: 'lit', type: macro : String }
				],
				ret: macro : Bool,
				expr: macro $b{steps}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Non-consuming `lit` check: returns `true` if `lit` is at `ctx.pos`
	 * without advancing the cursor. Used by Star entry guards that need
	 * to distinguish "body continues" from "close delimiter is next"
	 * when the close's first byte can legitimately appear inside an
	 * element (e.g. `@:trail('*\/')` with element content that may
	 * contain `*`). The single-byte `charCodeAt` peek the Star used
	 * before cannot disambiguate multi-byte close delimiters from
	 * element content sharing the same first byte.
	 */
	private static function peekLitField(): Field {
		// Allocation-free compare — see `matchLit`.
		final steps: Array<Expr> = litCompareSteps('lit', macro return false, macro return false);
		steps.push(macro return true);
		return {
			name: 'peekLit',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'ctx', type: macro : anyparse.runtime.Parser },
					{ name: 'lit', type: macro : String }
				],
				ret: macro : Bool,
				expr: macro $b{steps}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Non-consuming keyword peek: `peekLit` plus a trailing word-boundary
	 * check, without ever advancing the cursor. Returns `true` only when
	 * `keyword` is at `ctx.pos` AND the character immediately after it is
	 * not a word character (`[A-Za-z0-9_]`), so `else` does not peek-match
	 * the prefix of `elsewhere`. Distinct from `matchKw` (which consumes
	 * on a successful boundary-checked match) — `peekKw` leaves `ctx.pos`
	 * untouched in every path. Sole consumer: the `ExprStmt` trail-`;`
	 * gate in `Lowering` (ω-slice-V, ω-slice-X2/X3/X4), which treats `;`
	 * as optional when `else` / `case` / `default` follows the just-parsed
	 * expression (each keyword is reserved and unambiguously signals a
	 * statement-arm separator — if-then-body, switch case label, switch
	 * default label respectively).
	 */
	private static function peekKwField(): Field {
		// Allocation-free compare — see `matchLit` for why the substring
		// form had to go.
		final isWordTest: Expr = isWordCharExpr(macro c);
		final steps: Array<Expr> = litCompareSteps('keyword', macro return false, macro return false);
		steps.push(macro if (base + len < input.length) {
			final c: Int = input.charCodeAt(base + len);
			final isWord: Bool = $isWordTest;
			if (isWord) return false;
		});
		steps.push(macro return true);
		return {
			name: 'peekKw',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'ctx', type: macro : anyparse.runtime.Parser },
					{ name: 'keyword', type: macro : String }
				],
				ret: macro : Bool,
				expr: macro $b{steps}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Non-consuming word peek: returns the maximal word at `ctx.pos`
	 * without advancing the cursor, or `''` when the position does not
	 * start a word. A word is `#?[A-Za-z_][A-Za-z0-9_]*` — the optional
	 * leading `#` counts only when an ident-start character follows it,
	 * so a lone `#` yields `''`, while conditional-compilation keywords
	 * (`#if`, `#elseif`, `#else`, `#end`) come back as a single word.
	 *
	 * Sole consumer: the Alt first-token dispatch guards emitted by
	 * `Lowering.lowerEnum`. Those guards are sound only because this is
	 * EXACTLY `expectKw`'s acceptance test for a word-shaped keyword:
	 * for `w` matching `#?[A-Za-z_][A-Za-z0-9_]*`, `expectKw(ctx, w)`
	 * succeeds iff `peekWord(ctx) == w` — both read the word boundary as
	 * "the maximal ident run ends here".
	 *
	 * One `substring` allocation on a hit; the no-word path allocates
	 * nothing.
	 */
	private static function peekWordField(): Field {
		final isWordTest: Expr = isWordCharExpr(macro w);
		return {
			name: 'peekWord',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'ctx', type: macro : anyparse.runtime.Parser }],
				ret: macro : String,
				// `Input.charCodeAt` returns -1 outside `[0, length)`, so
				// the head reads below need no explicit bounds test.
				expr: macro {
					final input: anyparse.runtime.Input = ctx.input;
					final start: Int = ctx.pos;
					var p: Int = start;
					var c: Int = input.charCodeAt(p);
					if (c == '#'.code) {
						p++;
						c = input.charCodeAt(p);
					}
					final isIdentStart: Bool = (c >= 'a'.code && c <= 'z'.code) || (c >= 'A'.code && c <= 'Z'.code) || c == '_'.code;
					if (!isIdentStart) return '';
					p++;
					final len: Int = input.length;
					while (p < len) {
						final w: Int = input.charCodeAt(p);
						final isWord: Bool = $isWordTest;
						if (!isWord) break;
						p++;
					}
					return input.substring(start, p);
				}
			}),
			pos: Context.currentPos()
		};
	}

	private static function expectLitField(): Field {
		return {
			name: 'expectLit',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'ctx', type: macro : anyparse.runtime.Parser },
					{ name: 'lit', type: macro : String }
				],
				ret: macro : Void,
				expr: macro {
					if (!matchLit(ctx, lit)) throw anyparse.runtime.ParseError.backtrack;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * `matchKw` is the peek variant of `expectKw`: on a successful match
	 * AND a passing word-boundary check it consumes the literal and
	 * returns `true`; on either failure it rewinds `ctx.pos` to the
	 * pre-call position and returns `false`. Used by enum-branch Case 2
	 * (multi-`@:lit` on a Bool arg) where the dispatch is a sequence of
	 * `if (matchKw(...)) return Ctor(value)` attempts and a partial
	 * match on the prefix of an identifier (`trueish`) must not consume
	 * `true`. Symbolic literals route through plain `matchLit` — the
	 * word-boundary check is emitted only when the literal ends with a
	 * word character, determined at macro time by `Lowering`.
	 */
	private static function matchKwField(): Field {
		final isWordTest: Expr = isWordCharExpr(macro c);
		return {
			name: 'matchKw',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'ctx', type: macro : anyparse.runtime.Parser },
					{ name: 'keyword', type: macro : String }
				],
				ret: macro : Bool,
				expr: macro {
					final _savedPos: Int = ctx.pos;
					if (!matchLit(ctx, keyword)) return false;
					if (ctx.pos < ctx.input.length) {
						final c: Int = ctx.input.charCodeAt(ctx.pos);
						final isWord: Bool = $isWordTest;
						if (isWord) {
							ctx.pos = _savedPos;
							ctx.tokens?.retract(_savedPos);
							return false;
						}
					}
					return true;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * `expectKw` is `matchKw` that throws instead of answering false: the
	 * keyword must match and end on a word boundary (`[A-Za-z0-9_]` must not
	 * follow), so that e.g. `class` does not match the prefix of `classify`.
	 * Going through `matchKw` leaves one helper that rewinds over its own
	 * match, so the `TokenLog` record of a keyword failing its boundary is
	 * dropped in one place.
	 */
	private static function expectKwField(): Field {
		return {
			name: 'expectKw',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'ctx', type: macro : anyparse.runtime.Parser },
					{ name: 'keyword', type: macro : String }
				],
				ret: macro : Void,
				expr: macro {
					if (!matchKw(ctx, keyword)) throw anyparse.runtime.ParseError.backtrack;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Generate `collectTrivia` — the Trivia-mode twin of `skipWs`. Walks
	 * horizontal whitespace and newlines as `skipWs` does, but captures
	 * every recognised comment verbatim (open + body + close delimiters
	 * included) into an `Array<String>` and sets `blankBefore = true`
	 * when two or more
	 * consecutive newlines appear anywhere in the collected run (before
	 * any comment, between comments, or after the last comment). The
	 * per-newline counter resets to zero after each comment match so a
	 * blank line strictly means ≥2 newlines with nothing but spaces/tabs
	 * between them.
	 *
	 * Return shape mirrors `Trivial<T>`'s leading slots so the Star loop
	 * can splat the result into a struct literal without intermediate
	 * renaming.
	 *
	 * Emitted only when `buildParser` was called with `{trivia: true}`.
	 * Non-trivia parsers keep `skipWs` as their single whitespace
	 * handler.
	 */
	private static function collectTriviaField(formatInfo: FormatReader.FormatInfo): Field {
		final commentStmts: Array<Expr> = [ for (p in formatInfo.commentPatterns) commentCaptureBlock(p) ];
		final body: Expr = macro {
			var _blankBefore: Bool = false;
			// ω-blank2: extra blank lines (beyond the first) preceding the
			// node when no leading comment intervenes. Lets the writer
			// reproduce a >1 blank gap up to `maxAnywhereInFile`; a single
			// bool could only carry 0/1. 0 = one-or-fewer blanks.
			var _blankBefore2: Int = 0;
			var _blankAfterLeadingComments: Bool = false;
			var _newlineBefore: Bool = false;
			// Whether the source broke the line before the FIRST captured comment, so a writer can
			// tell an own-line comment from one that continues the line before the gap.
			var _newlineBeforeFirstComment: Bool = false;
			final _leading: Array<String> = [];
			// Drain any trivia that a previous rule captured between an
			// @:optional @:kw commit and its sub-rule call (ω₆b).
			final _pt = ctx.pendingTrivia;
			if (_pt != null) {
				_blankBefore = _pt.blankBefore;
				_blankAfterLeadingComments = _pt.blankAfterLeadingComments;
				_newlineBefore = _pt.newlineBefore;
				_newlineBeforeFirstComment = _pt.newlineBefore;
				for (_c in _pt.leadingComments) _leading.push(_c);
				ctx.pendingTrivia = null;
			}
			var _nl: Int = 0;
			while (ctx.pos < ctx.input.length) {
				final c: Int = ctx.input.charCodeAt(ctx.pos);
				if (c == '\n'.code) {
					ctx.pos++;
					_nl++;
					_newlineBefore = true;
					// Blank lines split into two slots: those preceding any
					// captured leading comment go to `blankBefore`, those
					// after go to `blankAfterLeadingComments`. The split
					// lets the writer reproduce `\n\n// c\n\nnode` faithfully
					// — single-bool flag would conflate both gaps.
					if (_nl >= 2) {
						if (_leading.length == 0) {
							_blankBefore = true;
							if (_nl >= 3) _blankBefore2 = _nl - 2; // noqa: magic-number
						} else {
							_blankAfterLeadingComments = true;
						}
					}
					continue;
				}
				if (c == ' '.code || c == '\t'.code || c == '\r'.code || c == $v{BOM}) {
					ctx.pos++;
					continue;
				}
				if (_leading.length == 0) _newlineBeforeFirstComment = _newlineBefore;
				$b{commentStmts};
				break;
			}
			// ω-643-leading-block-glue: `_nl` was reset to 0 by the last
			// `commentCaptureBlock` and then counts every newline between
			// that comment's close and the node's first token. When the
			// run held ≥1 captured comment AND no newline followed the last
			// one, the comment is glued to the node on the same source line
			// (`/* c */ field`). The writer keeps a same-line block comment
			// on the field's line instead of force-breaking. False whenever
			// `_leading` is empty (no leading comment to glue).
			final _newlineAfterLeadingComments: Bool = _nl > 0;
			return {
				blankBefore: _blankBefore,
				blankBefore2: _blankBefore2,
				blankAfterLeadingComments: _blankAfterLeadingComments,
				newlineBefore: _newlineBefore,
				newlineAfterLeadingComments: _leading.length > 0 && _newlineAfterLeadingComments,
				newlineBeforeLeadingComments: _leading.length > 0 && _newlineBeforeFirstComment,
				leadingComments: _leading
			};
		};
		return {
			name: 'collectTrivia',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'ctx', type: macro : anyparse.runtime.Parser }],
				ret: macro : {
					blankBefore: Bool,
					blankBefore2: Int,
					blankAfterLeadingComments: Bool,
					newlineBefore: Bool,
					newlineAfterLeadingComments: Bool,
					newlineBeforeLeadingComments: Bool,
					leadingComments: Array<String>
				},
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Generate `collectTrailing` — probe for a single same-line comment
	 * immediately after a just-parsed Trivia-mode element. Horizontal
	 * whitespace (`' '`, `'\t'`, `'\r'`) before the comment is consumed
	 * regardless of whether a comment is found; a newline on the same
	 * line means no trailing (position is rewound so the outer
	 * `collectTrivia` picks the newlines up as leading of the next
	 * element). For block comments, an internal newline disqualifies the
	 * match — a newline-bearing block is left for the next element's
	 * leading capture. Returns the comment body (delimiters stripped) or `null`.
	 */
	private static function collectTrailingField(formatInfo: FormatReader.FormatInfo): Field {
		final attempts: Array<Expr> = [ for (p in formatInfo.commentPatterns) trailingAttemptBlock(p) ];
		final body: Expr = macro {
			final _savedPos: Int = ctx.pos;
			while (ctx.pos < ctx.input.length) {
				final c: Int = ctx.input.charCodeAt(ctx.pos);
				if (c == ' '.code || c == '\t'.code || c == '\r'.code || c == $v{BOM}) {
					ctx.pos++;
					continue;
				}
				break;
			}
			$b{attempts};
			ctx.pos = _savedPos;
			return (null: Null<String>);
		};
		return {
			name: 'collectTrailing',
			access: [APrivate, AStatic],
			kind: FFun({ args: [{ name: 'ctx', type: macro : anyparse.runtime.Parser }], ret: macro : Null<String>, expr: body }),
			pos: Context.currentPos()
		};
	}

	/**
	 * Tiny helper for source-shape capture. Scans the
	 * input range `[from, to)` for a newline byte; used by the optional-
	 * kw path in `StructSeqLowering.lowerStruct` to populate the synth
	 * `<field>BeforeKwNewline` / `<field>BodyOnSameLine` slots. Trivia-mode only.
	 */
	private static function hasNewlineInField(): Field {
		final body: Expr = macro {
			var i: Int = from;
			while (i < to) {
				if (input.charCodeAt(i) == '\n'.code) return true;
				i++;
			}
			return false;
		};
		return {
			name: 'hasNewlineIn',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'input', type: macro : anyparse.runtime.Input },
					{ name: 'from', type: macro : Int },
					{ name: 'to', type: macro : Int }
				],
				ret: macro : Bool,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Companion predicate to `hasNewlineIn` for the word-op postfix
	 * dispatch's own-line gate (`PrattPostfixLowering.buildPostfixOpMatchExpr`).
	 * Reports whether the last non-whitespace byte BEFORE `pos` is a
	 * block close `}`.
	 *
	 * WHY `}` specifically: an own-line `#if` following a complete operand
	 * is a STATEMENT-scope conditional exactly when the statement before it
	 * was already terminable, and in Haxe a statement that needs no `;`
	 * always ends with `}` -- a block, an `if`/`for`/`while`/`switch`/`try`
	 * whose last branch is a block, or a metadata-prefixed block statement.
	 * Any other trailing byte leaves the enclosing expression incomplete, so
	 * a following `#if` can only be an infix splice tail.
	 *
	 * The backward whitespace skip is defensive: the caller passes the
	 * postfix loop's `_preWsPos`, saved immediately after the previously
	 * consumed token, so in practice `pos - 1` is already the operand's last
	 * byte.
	 */
	private static function endsWithBlockCloseField(): Field {
		final body: Expr = macro {
			var i: Int = pos - 1;
			while (i >= 0) {
				final c: Int = input.charCodeAt(i);
				if (c == ' '.code || c == '\t'.code || c == '\n'.code || c == '\r'.code) {
					i--;
					continue;
				}
				return c == '}'.code;
			}
			return false;
		};
		return {
			name: 'endsWithBlockClose',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'input', type: macro : anyparse.runtime.Input },
					{ name: 'pos', type: macro : Int }
				],
				ret: macro : Bool,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Second half of the word-op postfix own-line gate
	 * (`PrattPostfixLowering.buildPostfixOpMatchExpr`). `from` is the byte just past the
	 * matched operator (`#if`); the scan skips the preprocessor CONDITION
	 * ATOM and reports whether the fragment that follows it opens with an
	 * INFIX operator byte.
	 *
	 * That is the discriminator between the two things an own-line `#if` can
	 * be. A splice TAIL continues the operand expression, so its fragment
	 * necessarily opens with an operator:
	 *   `return __idleThreads` + `#if lime_threads - __queuedExitEvents #end`
	 *   `if (intf != null`     + `#if (js_es >= 6) && (...) #end)`
	 * Every other own-line `#if` opens a SCOPE-level region whose fragment
	 * starts with a declaration, statement, list separator or metadata:
	 *   `#if debug final t1:Float = Sys.time(); #end`  (statement scope)
	 *   `#if (haxe_ver >= 4.10) if (...) #else ... #end` (statement scope)
	 *   `#if air, commandKey:Bool = false, ... #end`   (param-list scope)
	 *   `#if debug @doc("...") ["--check-stability"] => ... #end` (array scope)
	 * All four of those were live PASS shapes that a newline-blind relaxation
	 * broke; the infix test is what keeps them with their own productions.
	 *
	 * CONDITION-ATOM SKIP. The atom is the condition the grammar declares, read
	 * by the reader `CondConditionReader` finds on its condition terminal (Haxe:
	 * `!`* and one operand). An unparenthesised
	 * multi-term condition (`#if a && b`) is deliberately read as atom `a`
	 * plus an infix fragment: both readings agree that nothing scope-level
	 * follows, which is all this predicate has to decide. Comments between
	 * the atom and the fragment are skipped so a leading `/` is unambiguously
	 * a division operator.
	 */
	private static function spliceFragmentIsInfixField(conditionReader: Null<CondConditionReader.CondReaders>): Field {
		final skipGap: Expr = spliceGapSkipExpr();
		final infixTest: Expr = infixOpByteTestExpr();
		// A grammar declaring no condition has no splice tail to admit: an own-line word operator never continues.
		final skipCondAtom: Null<Expr> = conditionReader == null ? null : spliceCondAtomSkipExpr(conditionReader);
		final body: Expr = skipCondAtom == null
			? macro return false
			: macro {
				var i: Int = from;
				$skipCondAtom;
				$skipGap;
				if (i >= input.length) return false;
				final c: Int = input.charCodeAt(i);
				return $infixTest;
			};
		return {
			name: 'spliceFragmentIsInfix',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'input', type: macro : anyparse.runtime.Input },
					{ name: 'from', type: macro : Int }
				],
				ret: macro : Bool,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Statement fragment of `spliceFragmentIsInfix`: advance the cursor `i`
	 * past the preprocessor CONDITION ATOM as the grammar's condition reader
	 * reads it, so the parser and the query side agree on where a condition
	 * ends. No operand is read as "no infix fragment".
	 */
	private static function spliceCondAtomSkipExpr(conditionReader: CondConditionReader.CondReaders): Expr {
		final reader: Expr = macro $p{conditionReader.condition.split('.')};
		final blank: Expr = macro $p{conditionReader.blank.split('.')};
		return macro {
			final atom: Null<anyparse.runtime.Span> = anyparse.runtime.CondCondition.conditionIn(input, from, $reader, $blank);
			if (atom == null) return false;
			i = atom.to;
		};
	}

	/**
	 * Statement fragment of `spliceFragmentIsInfix`: advance the cursor `i`
	 * past whitespace AND comments between the condition atom and the
	 * fragment. Skipping comments is what makes a leading `/` unambiguously
	 * a division operator in the byte test that follows.
	 */
	private static function spliceGapSkipExpr(): Expr {
		return macro while (i < input.length) {
			final c: Int = input.charCodeAt(i);
			if (c == ' '.code || c == '\t'.code || c == '\n'.code || c == '\r'.code) {
				i++;
				continue;
			}
			if (c == '/'.code && i + 1 < input.length && input.charCodeAt(i + 1) == '/'.code) {
				while (i < input.length && input.charCodeAt(i) != '\n'.code) i++;
				continue;
			}
			if (c == '/'.code && i + 1 < input.length && input.charCodeAt(i + 1) == '*'.code) {
				i += 2;
				while (i + 1 < input.length && !(input.charCodeAt(i) == '*'.code && input.charCodeAt(i + 1) == '/'.code)) i++;
				i += 2;
				continue;
			}
			break;
		};
	}

	/**
	 * Expression fragment of `spliceFragmentIsInfix`: is byte `c` a legal
	 * FIRST byte of a Haxe infix (or chain) operator? The set is deliberately
	 * over-broad on the accept side -- every byte here is one no declaration,
	 * statement, list separator or metadata tag can start with, which is the
	 * only property the own-line gate needs.
	 */
	private static function infixOpByteTestExpr(): Expr {
		return macro c == '+'.code || c == '-'.code || c == '*'.code || c == '/'.code || c == '%'.code || c == '='.code || c == '!'.code
			|| c == '<'.code || c == '>'.code || c == '&'.code || c == '|'.code || c == '^'.code || c == '?'.code || c == ':'.code
			|| c == '.'.code;
	}

	/**
	 * One inline block inside `collectTrivia` for a specific comment
	 * pattern. Captures the comment VERBATIM — open delimiter + body +
	 * close delimiter — so the writer can round-trip source style
	 * without style-guessing heuristics. Line-style returns
	 * `<open><body>` (no trailing `\n`); block-style returns
	 * `<open><body><close>`. Resets the `_nl` newline counter so a
	 * subsequent blank line is still recognised.
	 */
	private static function commentCaptureBlock(p: FormatReader.CommentPattern): Expr {
		final open: String = p.open;
		if (p.lineTerminated) return macro if (matchTriviaLit(ctx, $v{open})) {
			final _start: Int = ctx.pos - $v{open.length};
			while (ctx.pos < ctx.input.length) {
				if (ctx.input.charCodeAt(ctx.pos) == '\n'.code) break;
				ctx.pos++;
			}
			_leading.push(ctx.input.substring(_start, ctx.pos));
			// ω-D14-blank-between-leading-clear: a blank captured before this
			// comment (when _leading was non-empty) was conflated with
			// "blank AFTER the last leading comment" via the _nl >= 2 +
			// _leading.length > 0 branch above. With a NEW comment now
			// captured, that earlier blank is actually "blank BETWEEN
			// comments" — clear the slot so it doesn't propagate to the
			// writer's blank-before-body emit gate.
			_blankAfterLeadingComments = false;
			_nl = 0;
			continue;
		}
		final close: String = p.close;
		return macro if (matchTriviaLit(ctx, $v{open})) {
			final _start: Int = ctx.pos - $v{open.length};
			var _end: Int = ctx.pos;
			while (ctx.pos < ctx.input.length) {
				if (matchTriviaLit(ctx, $v{close})) {
					_end = ctx.pos;
					break;
				}
				ctx.pos++;
			}
			_leading.push(ctx.input.substring(_start, _end));
			// ω-D14-blank-between-leading-clear: see line-terminated branch.
			_blankAfterLeadingComments = false;
			_nl = 0;
			continue;
		}
	}

	/**
	 * One attempt block inside `collectTrailing` for a specific comment
	 * pattern. Line-style returns the remainder of the line (without the
	 * trailing `\n`). Block-style bails on internal newline — the caller
	 * treats a newline-bearing block comment as leading-of-next.
	 */
	private static function trailingAttemptBlock(p: FormatReader.CommentPattern): Expr {
		final open: String = p.open;
		if (p.lineTerminated) return macro if (matchTriviaLit(ctx, $v{open})) {
			final _start: Int = ctx.pos;
			while (ctx.pos < ctx.input.length) {
				if (ctx.input.charCodeAt(ctx.pos) == '\n'.code) break;
				ctx.pos++;
			}
			return ctx.input.substring(_start, ctx.pos);
		}
		final close: String = p.close;
		final closeLen: Int = close.length;
		final docRefusal: Expr = docEndsLineRefusal(p, macro _start - $v{open.length});
		return macro if (matchTriviaLit(ctx, $v{open})) {
			final _start: Int = ctx.pos;
			var _found: Bool = false;
			var _end: Int = ctx.pos;
			while (ctx.pos < ctx.input.length) {
				final _c: Int = ctx.input.charCodeAt(ctx.pos);
				if (_c == '\n'.code) break;
				if (matchTriviaLit(ctx, $v{close})) {
					_end = ctx.pos - $v{closeLen};
					_found = true;
					break;
				}
				ctx.pos++;
			}
			if (_found) {
				$docRefusal;
				return ctx.input.substring(_start, _end);
			}
			ctx.pos = _savedPos;
			return (null: Null<String>);
		}
	}

	/**
	 * The trailing-capture refusal of a DOCUMENTATION comment: a block token that opens with the format's doc opener
	 * (`CommentPattern.docOpen`, Haxe `/**`) and is followed by nothing but horizontal whitespace up to its line end
	 * documents the declaration on the NEXT line — the compiler attaches it there, whatever code precedes it on its
	 * own line — so it is rewound and left for that element's leading capture. Read as a trailing comment, it stayed
	 * glued to the previous element's last token (`} /** doc *\/`) and the writer reproduced that as canonical.
	 *
	 * Both conditions are positive: a doc followed by more code on its line (`f(a /** c *\/, b)`) is inline and keeps
	 * its trailing slot, and a plain block comment ending a line is still the previous element's note. The empty
	 * `/**\/` token shares its stars with the closer and documents nothing, so a token must be at least as long as
	 * the doc opener plus the closer. `tokenStart` is the offset of the token's opener; `ctx.pos` sits past its closer.
	 */
	private static function docEndsLineRefusal(p: FormatReader.CommentPattern, tokenStart: Expr): Expr {
		final docOpen: Null<String> = p.docOpen;
		if (docOpen == null) return macro {};
		final docLen: Int = docOpen.length;
		final minLen: Int = docLen + p.close.length;
		return macro {
			final _tokStart: Int = $tokenStart;
			if (ctx.pos - _tokStart >= $v{minLen} && ctx.input.substring(_tokStart, _tokStart + $v{docLen}) == $v{docOpen}) {
				var _k: Int = ctx.pos;
				while (_k < ctx.input.length) {
					final _h: Int = ctx.input.charCodeAt(_k);
					if (_h != ' '.code && _h != '\t'.code && _h != '\r'.code) break;
					_k++;
				}
				if (_k >= ctx.input.length || ctx.input.charCodeAt(_k) == '\n'.code) {
					ctx.pos = _savedPos;
					return (null: Null<String>);
				}
			}
		};
	}

	/**
	 * Generate `collectTrailingFull` — structural twin of `collectTrailing`
	 * that returns the captured comment VERBATIM including its delimiters
	 * (e.g. `// foo` or `/* foo *\/`). Used by the close-trailing slots (ω-close-trailing / ω-close-trailing-alt)
	 * and the `AfterKw` slot, where the writer must preserve source style — a captured `/* catch *\/` round-trips
	 * as `/* catch *\/`, not as `// catch` (which feeding the stripped body through the
	 * line-style-only `trailingCommentDoc` would produce). Per-element slots keep
	 * `collectTrailing` because their writer helpers deliberately normalise to line style.
	 */
	private static function collectTrailingFullField(formatInfo: FormatReader.FormatInfo): Field {
		return trailingFullField('collectTrailingFull', [ for (p in formatInfo.commentPatterns) trailingFullAttemptBlock(p, Refused) ]);
	}

	/**
	 * Generate `collectTrailingRunOn` — `collectTrailingFull` that also takes a block comment running on past its
	 * first line when it ends its own last line, for the slots whose writer keeps such a comment where the parse
	 * found it: an operand's comment ahead of an operator on the next line — a binary operator (`"a" /*+ b` newline
	 * `c *\/` newline `+ "d"`), a ternary's `?` or `:`. Every other trailing slot is followed by a token its writer
	 * glues, so it keeps refusing.
	 */
	private static function collectTrailingRunOnField(formatInfo: FormatReader.FormatInfo): Field {
		return trailingFullField(
			'collectTrailingRunOn',
			[ for (p in formatInfo.commentPatterns) trailingFullAttemptBlock(p, EndingItsLine) ]
		);
	}

	/**
	 * Generate `collectTrailingAfterOpen` — `collectTrailingFull` for the comment right after an OPEN delimiter
	 * (`(/* a` newline `b *\/ x)`): a block comment that starts on the delimiter's line belongs to that delimiter
	 * whatever follows its closer, since the delimiter leads no code a comment could lead instead.
	 */
	private static function collectTrailingAfterOpenField(formatInfo: FormatReader.FormatInfo): Field {
		return trailingFullField('collectTrailingAfterOpen', [ for (p in formatInfo.commentPatterns) trailingFullAttemptBlock(p, Always) ]);
	}

	/**
	 * Generate `collectTrailingBeforeSep` — `collectTrailingFull` for an operand slot that a mandatory separator literal
	 * closes, a ternary's THEN operand before its `:`: any block comment there is the operand's, whether it runs on past
	 * its first line with the separator after its closer, or documents (`/**`) and ends its line. Its writer breaks
	 * before the separator when the comment runs on, so the next parse reads it in this slot again.
	 */
	private static function collectTrailingBeforeSepField(formatInfo: FormatReader.FormatInfo): Field {
		return trailingFullField(
			'collectTrailingBeforeSep',
			[ for (p in formatInfo.commentPatterns) trailingFullAttemptBlock(p, BeforeSeparator) ]
		);
	}

	/**
	 * Generate `collectTrailingBlock` — `collectTrailingFull` restricted to the
	 * format's NON-line-terminated comment patterns.
	 *
	 * The one slot that needs it is `<field>BeforeTrail`: the gap between a
	 * mandatory Ref field's last token and its `@:trail` literal (`switch (subject
	 * /* c *\/)`). A line comment cannot live there — it runs to the newline, so
	 * re-emitting one before the close literal would comment the literal out. This
	 * helper never consumes one, which leaves a line comment in that gap exactly
	 * where it was: skipped as whitespace, and reported by the comment-loss guard.
	 *
	 * "Which openers are line-terminated" is the FORMAT's answer
	 * (`FormatInfo.commentPatterns`), not a `//` test in the macro — a format whose
	 * line comment is `#` or `;` gets the same guarantee for free.
	 */
	private static function collectTrailingBlockField(formatInfo: FormatReader.FormatInfo): Field {
		return trailingFullField(
			'collectTrailingBlock',
			[ for (p in formatInfo.commentPatterns) if (!p.lineTerminated) trailingFullAttemptBlock(p, Refused) ]
		);
	}

	/** The shared body of the verbatim-trailing helpers: skip horizontal ws, try each `attempts` block, rewind to null on a miss. */
	private static function trailingFullField(name: String, attempts: Array<Expr>): Field {
		final body: Expr = macro {
			final _savedPos: Int = ctx.pos;
			while (ctx.pos < ctx.input.length) {
				final c: Int = ctx.input.charCodeAt(ctx.pos);
				if (c == ' '.code || c == '\t'.code || c == '\r'.code || c == $v{BOM}) {
					ctx.pos++;
					continue;
				}
				break;
			}
			$b{attempts};
			ctx.pos = _savedPos;
			return (null: Null<String>);
		};
		return {
			name: name,
			access: [APrivate, AStatic],
			kind: FFun({ args: [{ name: 'ctx', type: macro : anyparse.runtime.Parser }], ret: macro : Null<String>, expr: body }),
			pos: Context.currentPos()
		};
	}

	/**
	 * Twin of `trailingAttemptBlock` that captures the open delimiter +
	 * body + close delimiter verbatim. Line-style returns `open + body`
	 * (no trailing `\n`); block-style returns `open + body + close`. A block
	 * that runs on past its first line is taken as `runOn` says — refused by
	 * every slot whose writer glues the next token after the closer, which a
	 * next parse would read as the comment leading that token.
	 */
	private static function trailingFullAttemptBlock(p: FormatReader.CommentPattern, runOn: TrailingRunOn): Expr {
		final open: String = p.open;
		if (p.lineTerminated) return macro if (matchTriviaLit(ctx, $v{open})) {
			final _start: Int = ctx.pos - $v{open.length};
			while (ctx.pos < ctx.input.length) {
				if (ctx.input.charCodeAt(ctx.pos) == '\n'.code) break;
				ctx.pos++;
			}
			return ctx.input.substring(_start, ctx.pos);
		}
		final close: String = p.close;
		final docRefusal: Expr = runOn == BeforeSeparator ? macro {} : docEndsLineRefusal(p, macro _start);
		final runOnRefusal: Expr = switch runOn {
			case Refused: macro if (_comment.indexOf('\n') >= 0) {
				ctx.pos = _savedPos;
				return (null: Null<String>);
			};
			case EndingItsLine: macro if (_comment.indexOf('\n') >= 0) {
				var _k: Int = ctx.pos;
				while (_k < ctx.input.length) {
					final _h: Int = ctx.input.charCodeAt(_k);
					if (_h != ' '.code && _h != '\t'.code && _h != '\r'.code) break;
					_k++;
				}
				if (_k < ctx.input.length && ctx.input.charCodeAt(_k) != '\n'.code) {
					ctx.pos = _savedPos;
					return (null: Null<String>);
				}
			};
			case Always, BeforeSeparator: macro {};
		};
		return macro if (matchTriviaLit(ctx, $v{open})) {
			final _start: Int = ctx.pos - $v{open.length};
			var _found: Bool = false;
			var _end: Int = ctx.pos;
			while (ctx.pos < ctx.input.length) {
				if (matchTriviaLit(ctx, $v{close})) {
					_end = ctx.pos;
					_found = true;
					break;
				}
				ctx.pos++;
			}
			if (_found) {
				$docRefusal;
				final _comment: String = ctx.input.substring(_start, _end);
				$runOnRefusal;
				return _comment;
			}
			ctx.pos = _savedPos;
			return (null: Null<String>);
		}
	}

	/**
	 * Generate `rewindOrStashTrivia` — the one answer to "what did the whitespace/comment run a no-match operator
	 * loop consumed hold" in a Trivia-mode parser. It reads `[runStart, ctx.pos)`: a run holding a comment opener rewinds
	 * `ctx.pos` to `runStart` and returns true, so the enclosing rule re-captures the comment; otherwise a run holding a
	 * line break stashes `newlineBefore` (and `blankBefore` for two newlines apart only by horizontal whitespace, the
	 * `collectTrivia` blank rule) into `ctx.pendingTrivia` and returns false. Comment openers come from the format.
	 */
	private static function rewindOrStashTriviaField(formatInfo: FormatReader.FormatInfo): Field {
		final commentRewinds: Array<Expr> = [
			for (p in formatInfo.commentPatterns)
				macro if (${commentOpenAtExpr(p.open)}) {
					ctx.pos = runStart;
					return true;
				}
		];
		final body: Expr = macro {
			final to: Int = ctx.pos;
			var i: Int = runStart;
			var hadNewline: Bool = false;
			var hadBlank: Bool = false;
			var nlRun: Int = 0;
			while (i < to) {
				final c: Int = ctx.input.charCodeAt(i);
				$b{commentRewinds};
				if (c == '\n'.code) {
					hadNewline = true;
					nlRun++;
					if (nlRun >= 2) hadBlank = true;
				} else if (c != ' '.code && c != '\t'.code && c != '\r'.code) {
					nlRun = 0;
				}
				i++;
			}
			if (hadNewline) {
				final pending: Null<anyparse.runtime.PendingTrivia> = ctx.pendingTrivia;
				if (pending == null) {
					ctx.pendingTrivia = {
						blankBefore: hadBlank,
						blankAfterLeadingComments: false,
						newlineBefore: true,
						leadingComments: []
					};
				} else {
					pending.newlineBefore = true;
					if (hadBlank) pending.blankBefore = true;
				}
			}
			return false;
		};
		return {
			name: 'rewindOrStashTrivia',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'ctx', type: macro : anyparse.runtime.Parser },
					{ name: 'runStart', type: macro : Int }
				],
				ret: macro : Bool,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	/** The condition "the comment opener `open` starts at `i` and ends inside the run `[i, to)`", byte by byte. */
	private static function commentOpenAtExpr(open: String): Expr {
		var cond: Expr = macro i + $v{open.length} <= to;
		for (k in 0...open.length) {
			final code: Int = open.fastCodeAt(k);
			cond = macro $cond && ctx.input.charCodeAt(i + $v{k}) == $v{code};
		}
		return cond;
	}

	/**
	 * The one answer to "which characters does a generated skipper treat as
	 * whitespace": the format's declared `whitespace` plus the BOM. 0xFEFF is
	 * the UTF-8 BOM codepoint, invisible horizontal whitespace anywhere in
	 * the input (editors emit it at the file head), so it is skipped even
	 * when the format does not list it. The tested character is the local `c`.
	 */
	private static function whitespaceTest(whitespace: String): Expr {
		var test: Expr = macro c == $v{BOM};
		for (k in 0...whitespace.length) test = macro c == $v{whitespace.charCodeAt(k)} || $test;
		return test;
	}

	/**
	 * The step skipping the whitespace at `ctx.pos` that refuses a comment there: a node read alone has no slot to keep a
	 * comment standing outside it, so taking the text would drop the comment.
	 */
	private static function bareWhitespaceStep(formatInfo: FormatReader.FormatInfo): Expr {
		final isWhitespace: Expr = whitespaceTest(formatInfo.whitespace);
		return macro {
			while (ctx.pos < ctx.input.length) {
				final c: Int = ctx.input.charCodeAt(ctx.pos);
				if (!($isWhitespace)) break;
				ctx.pos++;
			}
			final _bare: Int = ctx.pos;
			skipWs(ctx);
			if (ctx.pos != _bare)
				throw new anyparse.runtime.ParseError(new anyparse.runtime.Span(_bare, _bare), 'a comment outside the node');
		};
	}

}
#end
