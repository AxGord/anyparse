package anyparse.macro;

#if macro
import haxe.macro.Context;
import haxe.macro.Expr;

using Lambda;

/**
 * Which `WriteOptions` context flag a generated shim sets or clears.
 *
 * The text writer threads ONE options record down the whole emit. A
 * layout decision that depends on where a node sits — an expression
 * position, an arrow-lambda body, a typedef body, a chain inside a
 * paren — is carried as a field on that record, and the generated
 * writer reaches it through a `_setXxx` / `_clearXxx` shim this module
 * emits. Every member here answers one half of that: which shims a
 * grammar gets (`pushOptFanoutHelpers`, gated per field on the opt
 * typedef via `optionsHasField`), and what one shim's body looks like
 * (the `set*Field` / `clear*Field` pair per flag).
 *
 * `chainBaseArg` and `copyOptField` are the mechanism the whole family
 * shares: `_copyOpt` is the record clone, and `_b` is the chain-root
 * argument that lets a composed chain of shims mutate the clone the
 * previous step already made instead of minting one per step. Both are
 * called from nowhere else — `chainBaseArg`'s callers are exactly the shims below.
 *
 * Every shim is emitted out of line: its body is several statements and the
 * rule methods call it at many sites, so inlining would copy that body into
 * each site of the generated writer.
 *
 * Split out of `WriterCodegen`, which kept the entry points, the
 * per-rule fields and the Doc / layout / comment helpers. Nothing here
 * reads state: `WriterCodegen` declared no field at all, so the split
 * is by QUESTION, not by a state seam. `WriterCodegen` reaches these
 * members unqualified through `import anyparse.macro.WriterOptFanout.*;`
 * plus a class-level `@:access`, so the move rewrote no call site.
 */
final class WriterOptFanout {

	/**
	 * ω-issue-423-mech-a — true iff the writer's `WriteOptions` typedef
	 * carries the `_inExprPosition:Bool` field. Used to gate emission
	 * of the `_setExprPosition` helper: grammars whose options struct
	 * doesn't declare the field (Json, Bin, etc.) skip the helper to
	 * avoid a compile-time field-resolution error inside its body.
	 *
	 * Walks `TType`/`TAnon` so it sees the intersection-typedef form (`MyWriteOptions = WriteOptions & {...}`) — `getType`
	 * resolves to the alias before unification. `TLazy` is followed
	 * eagerly to handle forward-referenced typedefs.
	 */
	private static inline function optionsHasInExprPosition(optionsTypePath: String): Bool {
		return optionsHasField(optionsTypePath, '_inExprPosition');
	}

	/**
	 * ω-optclone-chain-fusion — the trailing `_b` (chain-base) argument every
	 * opt-fanout shim carries.
	 *
	 * A composition site threads one opt through several shims in ONE emitted
	 * expression (`_setSuppressCallRestProbe(_setCallArgChainNest(_setExprPosition(opt)))`).
	 * Each shim used to clone, so a three-step chain minted three whole records
	 * where one would do: most `_copyOpt` calls had a source object the PREVIOUS
	 * step had just created, and threading the base retires them outright.
	 *
	 * `_b` is the chain's ROOT expression. It is spelled with the same
	 * identifier (`opt`) as the root and sits in the same scope, so the two
	 * always denote the same binding — including where generated code rebinds
	 * `opt` (`final opt = _setParenInCondition(… opt …, opt)`, whose `_b` still
	 * resolves to the outer one). An incoming `o` that is not `_b` can
	 * therefore only be a clone an EARLIER step of the same expression just
	 * made: it is reachable from nowhere else, so the shim mutates it in place
	 * instead of cloning again. The first step still clones, and a callee
	 * re-roots at its own `opt`, so ownership never crosses a call boundary —
	 * which is what keeps the output byte-identical.
	 *
	 * The `_b != null` conjunct is load-bearing, not defensive: `o` is never
	 * null, so a bare `o != _b` would read as `true` at every site that passes
	 * no base and would license in-place mutation there.
	 *
	 * One rule for a shim body: after the clone line, only WRITE `_c` — never
	 * read `o` for a field already written, since on the fusion path `_c` and
	 * `o` are the same record. Hoist such reads above the clone line the way
	 * `_setChainModeOverride` does.
	 *
	 * Defaults to `null` (own nothing, always clone), so an emission site that
	 * has not been audited for its chain root stays on the old behaviour.
	 */
	private static inline function chainBaseArg(optionsCT: ComplexType): FunctionArg {
		return { name: '_b', type: macro : Null<$optionsCT>, value: macro null };
	}

	/**
	 * ω-anonfunction-empty-curly — generic field-presence probe sister
	 * to `optionsHasInExprPosition`. Walks the same `TType`/`TAnon`
	 * intersection chain so it sees the merged `HxModuleWriteOptions =
	 * WriteOptions & {...}` shape. Used to gate the emission of
	 * per-flag opt-fanout helpers (`_setAnonFnBody` etc.) so that
	 * grammars whose options struct doesn't declare the matching
	 * internal flag skip the helper.
	 */
	private static function optionsHasField(optionsTypePath: String, fieldName: String): Bool {
		final t: Null<haxe.macro.Type> = try Context.getType(optionsTypePath) catch (exception: haxe.Exception) null;
		return t != null && anonHasField(t, fieldName);
	}

	private static function anonHasField(t: haxe.macro.Type, name: String): Bool {
		switch t {
			case TLazy(f):
				return anonHasField(f(), name);
			case TType(_, _):
				return anonHasField(Context.follow(t), name);
			case TAnonymous(aRef):
				final fields: Array<haxe.macro.Type.ClassField> = aRef.get().fields;
				for (cf in fields) if (cf.name == name) return true;
				return false;
			case TInst(cRef, _):
				final fields: Array<haxe.macro.Type.ClassField> = cRef.get().fields.get();
				for (cf in fields) if (cf.name == name) return true;
				return false;
			case _:
				return false;
		}
	}

	/**
	 * Every field of the writer options struct, base-first.
	 *
	 * The options typedef is an intersection (`MyWriteOptions = WriteOptions & {...}`), and the compiler already merges both halves
	 * into the resolved anon's own `fields`. The `AExtend` walk is
	 * therefore not what makes the list complete; it only groups the base's
	 * fields first, and it is insurance against a future compiler
	 * representation that leaves the halves unmerged.
	 *
	 * Order inside each group is whatever `AnonType.fields` yields, which is
	 * ALPHABETICAL, not declaration order — so the emitted clone does NOT
	 * share a hidden class with a format's hand-written `defaultWriteOptions`
	 * literal. Harmless in practice — a handful of root objects against the
	 * whole clone traffic — but the macro API exposes no declaration order, so
	 * matching it is not a cheap change.
	 *
	 * An empty result means the type is not an anon; the caller falls back to `Reflect.copy` rather than emitting a literal that would
	 * drop fields.
	 */
	private static function optionsStructFields(optionsType: haxe.macro.Type): Array<haxe.macro.Type.ClassField> {
		final fields: Array<haxe.macro.Type.ClassField> = [];
		collectAnonFields(optionsType, fields);
		return fields;
	}

	private static function collectAnonFields(t: haxe.macro.Type, out: Array<haxe.macro.Type.ClassField>): Void {
		switch t {
			case TLazy(f):
				collectAnonFields(f(), out);
			case TType(_, _):
				collectAnonFields(Context.follow(t, true), out);
			case TAnonymous(aRef):
				final anon: haxe.macro.Type.AnonType = aRef.get();
				switch anon.status {
					case AExtend(tl):
						for (base in tl.get()) collectAnonFields(base, out);
					case _:
				}
				for (cf in anon.fields) if (!out.exists(seen -> seen.name == cf.name))
					out.push(cf);
			case _:
		}
	}

	/**
	 * ω-expression-case-flat-fanout helper — typed shallow copy of `opt`.
	 *
	 * Emits a monomorphic structural clone: an object literal naming every
	 * field of the options struct (`{f1: o.f1, …}`), which the macro knows
	 * at compile time. `Reflect.copy` on js is a `for…in` walk with a
	 * dynamic read per field and dominates writer self-CPU; the literal is one
	 * hidden class and one store per field. `Object.assign({}, o)` is NOT an
	 * alternative — it is worse again than `Reflect.copy`.
	 *
	 * The helper is deliberately NOT `AInline`: the whole-struct literal
	 * expanded into every call site would add megabytes to the js bundle and
	 * blow the JVM method-body limit. One out-of-line function keeps a
	 * single literal site, so every clone shares one hidden class.
	 *
	 * An options class clones through its generated constructor instead, a struct literal past the JVM slots is refused (`OptionsRecord`).
	 * Falls back to `Reflect.copy` when the options type resolves to neither (no field list to enumerate), and warns at compile time so
	 * a grammar silently losing the fast path is visible. Only that branch
	 * returns `Null<T>` — which strict null safety refuses to narrow at the
	 * call site — so `@:nullSafety(Off)` is attached to it alone; the
	 * literal path stays strict-checked.
	 *
	 * Used by `triviaTryparseStarExpr` when a Star carries
	 * `@:fmt(flatChildOpt(...))` and by every opt-fanout helper below — the
	 * runtime needs a per-call mutable copy to override knob fields without
	 * touching the shared `opt` singleton.
	 */
	private static function copyOptField(optionsTypePath: String, optionsCT: ComplexType): Field {
		final pos: Position = Context.currentPos();
		final optionsType: Null<haxe.macro.Type> = try Context.getType(optionsTypePath) catch (exception: haxe.Exception) null;
		final isRecordClass: Bool = optionsType != null && optionsType.match(TInst(_, _));
		final fields: Array<haxe.macro.Type.ClassField> = optionsType == null || isRecordClass ? [] : optionsStructFields(optionsType);
		final fallback: Bool = !isRecordClass && fields.length == 0;
		if (fallback)
			Context.warning(
				'WriterCodegen: options type $optionsTypePath did not resolve to an anon — _copyOpt falls back to Reflect.copy', pos
			);
		final body: Expr = if (isRecordClass) {
			final typePath: TypePath = {
				pack: MacroNames.packOf(optionsTypePath),
				name: MacroNames.simpleName(optionsTypePath),
				params: []
			};
			macro return new $typePath(o);
		} else if (fallback) {
			macro {
				final _c: $optionsCT = cast Reflect.copy(o);
				if (_c == null) throw 'WriterCodegen._copyOpt: Reflect.copy returned null';
				return _c;
			};
		} else {
			OptionsRecord.refuseOverSlotLimit(optionsTypePath, fields, pos);
			final objFields: Array<ObjectField> = [
				for (f in fields) { field: f.name, expr: { expr: EField(macro o, f.name), pos: pos } }
			];
			final literal: Expr = { expr: EObjectDecl(objFields), pos: pos };
			macro return $literal;
		};
		return {
			name: '_copyOpt',
			access: [APrivate, AStatic],
			meta: fallback ? [{ name: ':nullSafety', params: [macro Off], pos: pos }] : [],
			kind: FFun({ args: [{ name: 'o', type: optionsCT }], ret: optionsCT, expr: body }),
			pos: pos
		};
	}

	/**
	 * ω-issue-423-mech-a — opt-fanout shim for the `propagateExprPosition`
	 * meta. Idempotent: returns `o` unchanged when `_inExprPosition` is
	 * already `true` (avoids per-call allocation in already-propagating
	 * descendant chains); otherwise returns a `_copyOpt(o)` with the
	 * flag flipped on. Emitted unconditionally so consumer call sites
	 * (Ref-field writer call, sep-Star element call, kw-Ref ctor body
	 * sub-call) can invoke it without per-grammar gating.
	 *
	 * Signature requires `_inExprPosition:Bool` on the opt typedef —
	 * grammars whose `HxModuleWriteOptions`-equivalent struct lacks the
	 * field would fail field-resolution at codegen time. Currently
	 * declared on `HxModuleWriteOptions` only (Haxe grammar).
	 *
	 * ω-expressionif-collapse: when the opt typedef ALSO carries
	 * `_literalReflow` (`clearsValueIfBranch == true`), entering a
	 * fresh expression-position frame CLEARS that narrow flag — a call
	 * argument / array element / operand / arrow body is a new value
	 * context, never the immediate value of a value-if branch. This is
	 * the consumed-once discipline: the flag set on a branch value
	 * survives only the transparent descent into the branch's own object
	 * literal (those ctors carry no `propagateExprPosition`, so they never
	 * call this helper), and is dropped the moment a propagating ctor
	 * re-establishes expression position one level deeper.
	 */
	private static function setExprPositionField(
		optionsCT: ComplexType, clearsValueIfBranch: Bool, clearsArrowLambdaBody: Bool, clearsArrowValueIfBlocked: Bool,
		clearsArrowBodyLead: Bool, clearsStatementFrame: Bool, clearsBracketChainRefused: Bool
	): Field {
		// Each dropped signal: whether the opt type has it, the test that it is already clear, and its reset on the copy.
		final drops: Array<{ final on: Bool; final kept: Expr; final reset: Expr; }> = [
			{
				on: clearsValueIfBranch,
				kept: macro o._literalReflow == anyparse.format.LiteralReflow.Off,
				reset: macro _c._literalReflow = anyparse.format.LiteralReflow.Off
			},
			{ on: clearsArrowLambdaBody, kept: macro !o._inArrowLambdaBody, reset: macro _c._inArrowLambdaBody = false },
			{ on: clearsArrowValueIfBlocked, kept: macro !o._arrowValueIfBlocked, reset: macro _c._arrowValueIfBlocked = false },
			{ on: clearsArrowBodyLead, kept: macro !o._arrowBodyLead, reset: macro _c._arrowBodyLead = false },
			{ on: clearsStatementFrame, kept: macro !o._statementFrame, reset: macro _c._statementFrame = false },
			{ on: clearsBracketChainRefused, kept: macro !o._bracketChainRefused, reset: macro _c._bracketChainRefused = false }
		];
		var guard: Expr = macro o._inExprPosition;
		final clears: Array<Expr> = [];
		for (drop in drops) if (drop.on) {
			guard = macro $guard && ${drop.kept};
			clears.push(drop.reset);
		}
		final body: Expr = macro {
			if ($guard) return o;
			final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
			_c._inExprPosition = true;
			$b{clears};
			return _c;
		};
		return {
			name: '_setExprPosition',
			access: [APrivate, AStatic],
			kind: FFun({ args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)], ret: optionsCT, expr: body }),
			pos: Context.currentPos()
		};
	}

	private static function setLiteralReflowField(optionsCT: ComplexType, name: String, state: Expr): Field {
		return {
			name: name,
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (!o._inExprPosition || o._literalReflow == $state) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._literalReflow = $state;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-expressionif-collapse — sister reset to `_setValueIfBranch`.
	 * Returns `o` unchanged when `_literalReflow` is already `false`;
	 * otherwise returns a `_copyOpt(o)` with the flag cleared. Consumed by
	 * `triviaBlockStarExpr`'s per-element call when the parent Star carries
	 * `@:fmt(clearExprPositionNonTail)` (BlockExpr): an object literal
	 * inside a BLOCK-shaped branch (`if (c) { …; {obj} }`) is the value of
	 * the block, not the immediate value of the value-if branch, so the
	 * narrow collapse frame must not reach it — the block is an opaque
	 * barrier for the value-if-branch semantic even though the block's tail
	 * keeps the broad `_inExprPosition` frame. Emitted alongside
	 * `_setValueIfBranch`.
	 */
	private static function clearValueIfBranchField(optionsCT: ComplexType): Field {
		return {
			name: '_clearValueIfBranch',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._literalReflow == anyparse.format.LiteralReflow.Off) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._literalReflow = anyparse.format.LiteralReflow.Off;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * omega-arrow-value-if-reflow - opt-fanout setter for the chain-refusal
	 * descent signal. An `HxIfExpr` that refuses the arrow-body reflow (a
	 * comment anywhere on its `else`-spine) stamps this on both branch writes
	 * so every deeper member of the SAME chain reads the refusal too - without
	 * it the member holding the comment keeps its policy shape while the
	 * comment-free tail re-flows, and the output carries both forms at once.
	 *
	 * Deliberately its OWN field rather than a clear of `_inArrowLambdaBody`:
	 * that flag is a shared context signal the object-literal arrow knobs also
	 * read, so borrowing it as a private refusal channel silently disabled the
	 * objlit open-pad / reflow inside the refused branch.
	 *
	 * Idempotent, and cleared by `_setExprPosition` on any fresh
	 * expression-position frame, so it never leaves the chain that set it.
	 * omega-arrow-value-if-reflow - opt-fanout setter for the ELEMENT-trailing
	 * refusal signal, set by a list Star on the element whose captured trailing
	 * comment sits right after it (`@:fmt(arrowValueIfElemTrail)`).
	 *
	 * Unlike `_setArrowValueIfBlocked`, this one is NOT cleared by
	 * `_setExprPosition`: the comment's owner is the element, and the chain it
	 * has to reach lives two expression-position frames deeper (the call
	 * argument, then the arrow-lambda body). A clear on either frame would
	 * throw the signal away before it arrives. It stays confined anyway - it is
	 * stamped per element, so a sibling element never sees it.
	 */
	private static function setArrowValueIfElemTrailCommentField(optionsCT: ComplexType): Field {
		return {
			name: '_setArrowValueIfElemTrailComment',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._arrowValueIfElemTrailComment) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._arrowValueIfElemTrailComment = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	private static function setArrowValueIfBlockedField(optionsCT: ComplexType): Field {
		return {
			name: '_setArrowValueIfBlocked',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._arrowValueIfBlocked) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._arrowValueIfBlocked = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	private static function setArrowLambdaBodyField(optionsCT: ComplexType, withLead: Bool): Field {
		final setLead: Expr = withLead ? macro _c._arrowBodyLead = true : macro {};
		final leadSet: Expr = withLead ? macro o._arrowBodyLead : macro true;
		return {
			name: '_setArrowLambdaBody',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._inArrowLambdaBody && $leadSet) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inArrowLambdaBody = true;
					$setLead;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	private static function clearArrowLambdaBodyField(optionsCT: ComplexType, withLead: Bool): Field {
		final clearLead: Expr = withLead ? macro _c._arrowBodyLead = false : macro {};
		return {
			name: '_clearArrowLambdaBody',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (!o._inArrowLambdaBody) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inArrowLambdaBody = false;
					$clearLead;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * The `_clearArrowBodyLead` shim a descent calls when its node is written after a token of its
	 * parent, so the arrow-body lead reaches only the body's leftmost leaf. Emitted for every writer,
	 * as the identity when the opt typedef declares no `_arrowBodyLead`, so a lowering site that
	 * cannot see the opt typedef calls it without a per-grammar gate.
	 */
	private static function clearArrowBodyLeadField(optionsCT: ComplexType, present: Bool): Field {
		final body: Expr = present
			? macro {
				if (!o._arrowBodyLead) return o;
				final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
				_c._arrowBodyLead = false;
				return _c;
			}
			: macro return o;
		return {
			name: '_clearArrowBodyLead',
			access: [APrivate, AStatic],
			kind: FFun({ args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)], ret: optionsCT, expr: body }),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-value-yielded-if-tail-barrier — sister reset helper to
	 * `_setExprPosition`. Returns the input opt unchanged when
	 * `_inExprPosition` is already `false` (no allocation on non-expr
	 * descents); otherwise returns a `_copyOpt(o)` with the flag cleared.
	 * A carried `_statementFrame` goes with the frame it corrected (and the
	 * pass-through needs both flags already clear).
	 * Consumed by `triviaBlockStarExpr`'s per-element call when the parent
	 * Star carries `@:fmt(clearExprPositionNonTail)` (BlockExpr / BlockStmt)
	 * so the expression-position frame is cleared for every NON-tail block
	 * statement — a Haxe block yields the value of its LAST statement, so
	 * only the tail keeps `_inExprPosition`. Emitted only when the opt
	 * typedef carries `_inExprPosition:Bool` — paired with `_setExprPosition`
	 * emission.
	 */
	private static function clearExprPositionField(optionsCT: ComplexType, clearsStatementFrame: Bool): Field {
		final guard: Expr = clearsStatementFrame ? macro !o._inExprPosition && !o._statementFrame : macro !o._inExprPosition;
		final clears: Array<Expr> = clearsStatementFrame ? [macro _c._statementFrame = false] : [];
		return {
			name: '_clearExprPosition',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if ($guard) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inExprPosition = false;
					$b{clears};
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-elseif-body-break — opt-fanout setter for `@:fmt(propagateElseIfBranch)`
	 * on `HxIfStmt.elseBody`. Flips `_inElseIfBranch` on so the inner `else if`'s
	 * then-body fit-gate breaks a fitting single-statement body (fork's
	 * `MarkSameLine.isPartOfIfElse` "if inside else" clause). Idempotent: returns
	 * `o` unchanged when the flag is already set. Emitted only when the opt
	 * typedef carries `_inElseIfBranch:Bool`.
	 */
	private static function setElseIfBranchField(optionsCT: ComplexType): Field {
		return {
			name: '_setElseIfBranch',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._inElseIfBranch) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inElseIfBranch = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-elseif-body-break — sister clear to `_setElseIfBranch`. The signal is a
	 * one-level marker (mirrors the fork's local tree check), so the inner
	 * `if`'s then-body recursion (`@:fmt(clearElseIfBranch)`) drops it before
	 * rendering the body content — a statement nested inside the else-if body is
	 * not itself an else-branch. Idempotent: returns `o` unchanged when the flag
	 * is already false (no allocation on the common non-else-if descent). With
	 * `chainBare` it drops the link's `_ladderChainBare` too, which lives exactly
	 * as long as the link marker.
	 */
	private static function clearElseIfBranchField(optionsCT: ComplexType, chainBare: Bool): Field {
		final clearBare: Expr = chainBare ? macro _c._ladderChainBare = false : macro {};
		final bareSet: Expr = chainBare ? macro o._ladderChainBare : macro false;
		return {
			name: '_clearElseIfBranch',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (!o._inElseIfBranch && !$bareSet) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inElseIfBranch = false;
					$clearBare;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Opt-fanout setter `name` for a chain signal: the head of an `else if` link hands it the chain's verdict
	 * (`_ladderChainBare`: a brace-less branch stands at or above it; `_bracketChainRefused`: a then-branch above it is no
	 * `[`). `current` reads the signal off `o`, `assign` writes `v` into the copy `_c`. Idempotent: returns `o` unchanged
	 * when the signal already equals `v`.
	 */
	private static function setChainVerdictField(optionsCT: ComplexType, name: String, current: Expr, assign: Expr): Field {
		return {
			name: name,
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'o', type: optionsCT },
					{ name: 'v', type: macro : Bool },
					chainBaseArg(optionsCT)
				],
				ret: optionsCT,
				expr: macro {
					if ($current == v) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					$assign;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-anonfunction-empty-curly — opt-fanout shim for the
	 * `propagateAnonFnContext` meta. Idempotent sister to
	 * `_setExprPosition` — returns `o` unchanged when `_inAnonFnBody`
	 * is already `true`; otherwise returns a `_copyOpt(o)` with the
	 * flag flipped on. Consumed at `HxFnExpr.body`'s optional-Ref
	 * writer call site to flag the descendant `HxFnBlock.stmts`
	 * emptyCurlyBreak emit so it reads `opt.anonFunctionEmptyCurly`
	 * instead of `opt.emptyCurly`. Emitted only when the opt typedef
	 * declares `_inAnonFnBody:Bool` (currently `HxModuleWriteOptions`).
	 */
	private static function setAnonFnBodyField(optionsCT: ComplexType): Field {
		return {
			name: '_setAnonFnBody',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._inAnonFnBody) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inAnonFnBody = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-arrow-lambda-body-context — sister reset helper to
	 * `_setAnonFnBody`. Returns the input opt unchanged when
	 * `_inAnonFnBody` is already `false` (no allocation in non-lambda
	 * descents); otherwise returns a `_copyOpt(o)` with the flag
	 * cleared. Consumed by `triviaBlockStarExpr`'s per-element call
	 * when the parent Star carries `@:fmt(leftCurlyAnonFnOverride(...))`
	 * so the anon-fn brace placement decision is consumed exactly once
	 * at `HxExpr.BlockExpr` and nested statements / nested `BlockExpr`
	 * inside the body fall back to the default `blockLeftCurly` knob.
	 * Emitted only when the opt typedef carries `_inAnonFnBody:Bool` —
	 * paired with `_setAnonFnBody` emission.
	 */
	private static function clearAnonFnBodyField(optionsCT: ComplexType): Field {
		return {
			name: '_clearAnonFnBody',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (!o._inAnonFnBody) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inAnonFnBody = false;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-typedef-anon-force-multi — opt-fanout shim for the
	 * `propagateTypedefContext` meta. Idempotent sister to
	 * `_setAnonFnBody` — returns `o` unchanged when `_inTypedefBody` is
	 * already `true`; otherwise returns a `_copyOpt(o)` with the flag
	 * flipped on. Consumed at `HxTypedefDecl.type`'s Ref writer call
	 * site to flag the descendant `HxType.Anon.fields` Star so the
	 * `forceMultiInTypedef` predicate threads `WrapMode.OnePerLine`
	 * into `WrapList.emit`, forcing typedef-RHS anons to multi-line
	 * layout even when fields fit flat. Emitted only when the opt
	 * typedef declares `_inTypedefBody:Bool`.
	 */
	private static function setTypedefBodyField(optionsCT: ComplexType): Field {
		return {
			name: '_setTypedefBody',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._inTypedefBody) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inTypedefBody = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-typedef-anon-force-multi — sister reset helper to
	 * `_setTypedefBody`. Returns the input opt unchanged when
	 * `_inTypedefBody` is already `false`; otherwise returns a
	 * `_copyOpt(o)` with the flag cleared. Consumed by the
	 * `HxType.Anon.fields` per-element call when the parent Star
	 * carries `@:fmt(forceMultiInTypedef)` so the force-multi
	 * decision fires exactly once at the outermost typedef-RHS anon
	 * and nested anon types inside the body fall back to the default
	 * fit-driven `wrapRules` cascade. Emitted only when the opt
	 * typedef carries `_inTypedefBody:Bool` — paired with
	 * `_setTypedefBody` emission.
	 */
	private static function clearTypedefBodyField(optionsCT: ComplexType): Field {
		return {
			name: '_clearTypedefBody',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (!o._inTypedefBody) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inTypedefBody = false;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-fieldlevel-var-value-expr-indent — opt-fanout shim for the
	 * `propagateFieldLevelVar` meta. Idempotent sister to `_setExprPosition`
	 * — returns `o` unchanged when `_inFieldLevelVar` is already `true`;
	 * otherwise returns a `_copyOpt(o)` with the flag flipped on. Consumed at
	 * `HxClassMember.VarMember` / `FinalMember`'s single-Ref ctor opt-arg so
	 * the descendant `HxVarDecl.init` write forces the
	 * `indentComplexValueExpressions` value-expr indent (fork's
	 * `Indenter.isFieldLevelVar`). Emitted only when the opt typedef declares
	 * `_inFieldLevelVar:Bool` (currently `HxModuleWriteOptions`).
	 */
	private static function setFieldLevelVarField(optionsCT: ComplexType): Field {
		return {
			name: '_setFieldLevelVar',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._inFieldLevelVar) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inFieldLevelVar = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-fieldlevel-var-value-expr-indent — sister reset helper to
	 * `_setFieldLevelVar`. Returns the input opt unchanged when
	 * `_inFieldLevelVar` is already `false`; otherwise returns a `_copyOpt(o)`
	 * with the flag cleared. Threaded into a function-body writer call so a
	 * local `var x = if (…)` nested inside a member initializer reverts to the
	 * knob-gated value-expr indent — matching fork's candidate walk that
	 * returns false once a `KwdFunction` is crossed. Emitted only when the opt
	 * typedef carries `_inFieldLevelVar:Bool` — paired with `_setFieldLevelVar`
	 * emission.
	 */
	private static function clearFieldLevelVarField(optionsCT: ComplexType): Field {
		return {
			name: '_clearFieldLevelVar',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (!o._inFieldLevelVar) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inFieldLevelVar = false;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-callarg-chain-nest — opt-fanout shim for the `@:fmt(callArgChainNest)`
	 * opt-in. Idempotent sister to `_setExprPosition` — returns `o` unchanged
	 * when `_callArgChainNest` is already `true`; otherwise returns a
	 * `_copyOpt(o)` with the flag flipped on. Threaded into a call's per-arg
	 * writer call (gated at runtime on `callParameterWrap.defaultMode ==
	 * FillLineWithLeadingBreak`) so a chain argument suppresses its own
	 * continuation Nest — the leading-break call-arg Nest already supplies the
	 * +cols indent, mirroring the condWrap `_chainModeOverride` path. Emitted
	 * only when the opt typedef declares `_callArgChainNest:Bool` (currently
	 * `HxModuleWriteOptions`).
	 */
	private static function setCallArgChainNestField(optionsCT: ComplexType): Field {
		return {
			name: '_setCallArgChainNest',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._callArgChainNest) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._callArgChainNest = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-callarg-chain-nest — sister reset helper to `_setCallArgChainNest`.
	 * Returns the input opt unchanged when `_callArgChainNest` is already
	 * `false` (no allocation off the call-arg path); otherwise returns a
	 * `_copyOpt(o)` with the flag cleared. Consumed at each chain dispatch —
	 * the outermost infix chain (`makeInfixWriteCall`, which also HONOURS the
	 * flag as `_chainNestSuppress`) and the ternary (`lowerTernaryBranch`,
	 * which only clears it: a ternary always adds its own `?` / `:` Nest, so
	 * the advertised +cols is not its operands' base indent) — so the flag
	 * fires exactly once and leaf operands / nested chains fall back to their
	 * own continuation Nest. Paired with `_setCallArgChainNest` emission.
	 */
	private static function clearCallArgChainNestField(optionsCT: ComplexType): Field {
		return {
			name: '_clearCallArgChainNest',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (!o._callArgChainNest) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._callArgChainNest = false;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * omega-stmt-list-callarg-barrier: the opt a STATEMENT-LIST element is
	 * written with — every block statement (`BlockExpr` / `BlockStmt` /
	 * `HxFnBlock.stmts`, via `triviaBlockElemCallExpr`) and every case / default
	 * body statement (`triviaTryparseElemCallExprs`), tail included. A statement
	 * is never itself a call argument, so the `_callArgChainNest` flag a
	 * leading-break call set on an argument that is a lambda / anonymous
	 * function / arrow-body `switch` is stale inside its body: before this
	 * barrier it reached the first binary chain of the body (`return a && b`,
	 * `final v = a + b`, `x = a + b`), which then dropped its own continuation
	 * Nest and wrapped `&&` at the statement's indent instead of one level
	 * deeper (fork: +1, as in a plain function body). A statement is not on
	 * Both statement-list
	 * Stars call this one helper, so a further statement-irrelevant
	 * expression flag joins the barrier here. Emitted only inside the
	 * `clearExprPositionNonTail` branch, which only the Haxe statement
	 * Stars carry, and their shared `HxModuleWriteOptions` always declares
	 * `_callArgChainNest`.
	 */
	private static function statementListElemOpt(optExpr: Expr): Expr {
		return macro _clearCallArgChainNest($optExpr);
	}

	/**
	 * ω-expr-paren-in-condition (cond F2) — opt-fanout shim for the
	 * `@:fmt(condWrap)` site. Sets `_parenInCondition` to the supplied
	 * value (idempotent: returns `o` unchanged when already equal — no
	 * allocation when the condition does not request the flag). Read ONLY
	 * by the `ParenExpr` lowering, which threads a fillLine
	 * `_chainModeOverride` into the paren's own inner chain when set. Sister
	 * to `_setCallArgChainNest`. Gated on `_parenInCondition:Bool`.
	 */
	private static function setParenInConditionField(optionsCT: ComplexType): Field {
		return {
			name: '_setParenInCondition',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'o', type: optionsCT },
					{ name: 'v', type: macro : Bool },
					chainBaseArg(optionsCT)
				],
				ret: optionsCT,
				expr: macro {
					if (o._parenInCondition == v) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._parenInCondition = v;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-compare-operand-linewrap — opt-fanout shim for the ternary condition
	 * (`lowerTernaryBranch`). Sets `_inTernaryCond` to the supplied value
	 * (idempotent: returns `o` unchanged when already equal). Read ONLY by the
	 * `lowerInfixBranch` compare arm to suppress the `==`/`!=` operand-overflow
	 * break for a compare that IS a ternary condition. Sister to
	 * `_setParenInCondition`. Gated on `_inTernaryCond:Bool`.
	 */
	private static function setInTernaryCondField(optionsCT: ComplexType): Field {
		return {
			name: '_setInTernaryCond',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'o', type: optionsCT },
					{ name: 'v', type: macro : Bool },
					chainBaseArg(optionsCT)
				],
				ret: optionsCT,
				expr: macro {
					if (o._inTernaryCond == v) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inTernaryCond = v;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Opt-fanout shim for a ternary BRANCH (`lowerTernaryBranch`), sister to `_setInTernaryCond`: sets `_inTernaryBranch`
	 * to the supplied value (idempotent). Read ONLY by the ternary's own `@:fmt(closerTailGlue)` gate, so a ternary nested
	 * in another's branch keeps its layout. Gated on `_inTernaryBranch:Bool`.
	 */
	private static function setInTernaryBranchField(optionsCT: ComplexType): Field {
		return {
			name: '_setInTernaryBranch',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'o', type: optionsCT },
					{ name: 'v', type: macro : Bool },
					chainBaseArg(optionsCT)
				],
				ret: optionsCT,
				expr: macro {
					if (o._inTernaryBranch == v) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inTernaryBranch = v;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * omega-call-grouprestprobe-subposition — opt-fanout shim for a `Call`
	 * subtree that is NOT in statement/expression position (case-pattern body
	 * via `HxCasePattern.expr`'s `@:fmt(suppressCallRestProbe)`; `??` operands
	 * via `lowerInfixBranch`). Sets `_suppressCallRestProbe` to the supplied
	 * value (idempotent: returns `o` unchanged when already equal). Read ONLY by
	 * the `Call` ctor's `groupRestProbe` gate in `lowerPostfixSepListCall` to
	 * skip the rest-of-line fit bias. Sister to `_setInTernaryCond`. Gated on
	 * `_suppressCallRestProbe:Bool`.
	 */
	private static function setSuppressCallRestProbeField(optionsCT: ComplexType): Field {
		return {
			name: '_setSuppressCallRestProbe',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'o', type: optionsCT },
					{ name: 'v', type: macro : Bool },
					chainBaseArg(optionsCT)
				],
				ret: optionsCT,
				expr: macro {
					if (o._suppressCallRestProbe == v) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._suppressCallRestProbe = v;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-complex-item-count — opt-fanout shim marking a case-PATTERN body or a
	 * switch SUBJECT (`@:fmt(suppressComplexItems)`), so an array literal below
	 * it skips the per-element complexity classification that feeds
	 * `complexItemCount >= n`. Idempotent (returns `o` unchanged when already
	 * set). Sister to `_setSuppressCallRestProbe`. Gated on
	 * `_suppressComplexItems:Bool`.
	 */
	private static function setSuppressComplexItemsField(optionsCT: ComplexType): Field {
		return {
			name: '_setSuppressComplexItems',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._suppressComplexItems) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._suppressComplexItems = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-pattern-rest-probe — opt-fanout shim marking a case-PATTERN body
	 * (`@:fmt(suppressPatternRestProbe)`), so no construct below it rest-probes the
	 * line on the TRIVIA write path. Idempotent (returns `o` unchanged when already
	 * set). Sister to `_setSuppressComplexItems`, and deliberately NOT the same flag:
	 * that one a switch SUBJECT also sets, and a subject is a real expression whose
	 * call must keep wrapping. Gated on `_suppressPatternRestProbe:Bool`.
	 *
	 * The non-trivia struct-Star dispatch (`WriterLowering.emitSepStarList`) reads the
	 * flag too — it is the plain writer's path for a `@:trivia` Star and the ONLY
	 * path, in both writers, for a Star that has none.
	 */
	private static function setSuppressPatternRestProbeField(optionsCT: ComplexType): Field {
		return {
			name: '_setSuppressPatternRestProbe',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._suppressPatternRestProbe) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._suppressPatternRestProbe = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-expr-paren-in-condition — sister reset helper to
	 * `_setParenInCondition`. Returns `o` unchanged when `_parenInCondition`
	 * is already `false`; otherwise returns a `_copyOpt(o)` with the flag
	 * cleared. Consumed at the `ParenExpr` inner writeCall so a nested expr
	 * paren inside the in-condition paren does not re-trigger the fillLine
	 * override. Paired with `_setParenInCondition`.
	 */
	private static function clearParenInConditionField(optionsCT: ComplexType): Field {
		return {
			name: '_clearParenInCondition',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (!o._parenInCondition) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._parenInCondition = false;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-keep-chain (increment: opadd_chain_keep) — opt-fanout shim set by an
	 * enclosing `ParenExpr` so the chain inside it suppresses its headBreak +
	 * Nest (the return-head newline + continuation indent are supplied at the
	 * value level). Idempotent. Gated on `_keepChainInParen:Bool`.
	 */
	private static function setKeepChainInParenField(optionsCT: ComplexType): Field {
		return {
			name: '_setKeepChainInParen',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'o', type: optionsCT },
					{ name: 'v', type: macro : Bool },
					chainBaseArg(optionsCT)
				],
				ret: optionsCT,
				expr: macro {
					if (o._keepChainInParen == v) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._keepChainInParen = v;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-keep-chain (increment: opadd_chain_keep) — sister reset helper to
	 * `_setKeepChainInParen`. Cleared at the chain emit so nested chains / leaf
	 * operands inside the kept chain do not re-trigger the suppression.
	 */
	private static function clearKeepChainInParenField(optionsCT: ComplexType): Field {
		return {
			name: '_clearKeepChainInParen',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (!o._keepChainInParen) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._keepChainInParen = false;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-multivar-wrap — opt-fanout shim for the multi-var head-only emit.
	 * Idempotent sister to `_setCallArgChainNest`: returns `o` unchanged
	 * when `_suppressMore` is already `true`; otherwise returns a
	 * `_copyOpt(o)` with the flag flipped on. A recursive `writeHxVarDeclT`
	 * self-call made with the flag set emits only the head binding — the
	 * `more` Star field degrades to `_de()`. Emitted only when the opt
	 * typedef declares `_suppressMore:Bool` (currently `HxModuleWriteOptions`).
	 */
	private static function setSuppressMoreField(optionsCT: ComplexType): Field {
		return {
			name: '_setSuppressMore',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._suppressMore) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._suppressMore = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-multivar-wrap — sister reset helper to `_setSuppressMore`. Returns
	 * the input opt unchanged when `_suppressMore` is already `false` (no
	 * allocation off the multi-var path); otherwise returns a `_copyOpt(o)`
	 * with the flag cleared. Consumed before the head binding's own nested
	 * writes so a var decl nested inside an initializer keeps its own
	 * `more`. Paired with `_setSuppressMore` emission.
	 */
	private static function clearSuppressMoreField(optionsCT: ComplexType): Field {
		return {
			name: '_clearSuppressMore',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (!o._suppressMore) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._suppressMore = false;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Marks an array or map element's opt so a chain parenthesis written under it may leave a `noWrap` list's `Flatten`, and ends the
	 * mark at any other list below it. Idempotent; `_setCondWrapChainMode` also clears it.
	 */
	private static function setParenChainInElementField(optionsCT: ComplexType): Field {
		return {
			name: '_setParenChainInElement',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'o', type: optionsCT },
					{ name: 'on', type: macro : Bool },
					chainBaseArg(optionsCT)
				],
				ret: optionsCT,
				expr: macro {
					if (o._parenChainInElement == on) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._parenChainInElement = on;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * The two chain-mode shims. `forceRules` builds `_setChainModeOverride`, for a site that forces ONE mode on every chain
	 * below it — a string-interpolation body and a `switch` subject (`NoWrap`), an expression paren inside a condition (its
	 * `expressionWrapping` mode): it swaps both chain cascades for `_overrideChainMode` copies, even when `_chainModeOverride`
	 * already holds the mode. Without it, `_setCondWrapChainMode` only records a condition wrap's mode, so a chain inside the
	 * condition knows its `(` supplies the indent and keeps its OWN cascade — haxe-formatter's `collapseChainWraps` repack is
	 * deliberately not reproduced. A null mode returns `o` without allocating.
	 */
	private static function setChainModeOverrideField(optionsCT: ComplexType, forceRules: Bool): Field {
		final body: Expr = forceRules
			? macro {
				if (mode == null) return o;
				final _mode: anyparse.format.wrap.WrapMode = mode;
				// Read every `o` field BEFORE the clone line: on the fusion
				// path `_c` and `o` are the SAME record, so a read after a
				// write would see the new value.
				final _bool: anyparse.format.wrap.WrapRules = _overrideChainMode(o.opBoolChainWrap, _mode);
				final _addSub: anyparse.format.wrap.WrapRules = _overrideChainMode(o.opAddSubChainWrap, _mode);
				// A `??` chain takes only a forced `NoWrap`: any other forced mode would break a chain the default keeps glued.
				final _nullCoal: anyparse.format.wrap.WrapRules = _mode == anyparse.format.wrap.WrapMode.NoWrap
					? _overrideChainMode(o.opNullCoalChainWrap, _mode)
					: o.opNullCoalChainWrap;
				final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
				_c._chainModeOverride = _mode;
				_c.opBoolChainWrap = _bool;
				_c.opAddSubChainWrap = _addSub;
				_c.opNullCoalChainWrap = _nullCoal;
				return _c;
			}
			: macro {
				if (mode == null) return o;
				final _mode: anyparse.format.wrap.WrapMode = mode;
				if (o._chainModeOverride == _mode && !o._parenChainInElement) return o;
				final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
				_c._chainModeOverride = _mode;
				// A condition nested under a list element owns its header's glue-or-open decision again.
				_c._parenChainInElement = false;
				return _c;
			};
		return {
			name: forceRules ? '_setChainModeOverride' : '_setCondWrapChainMode',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'o', type: optionsCT },
					{ name: 'mode', type: macro : Null<anyparse.format.wrap.WrapMode> },
					chainBaseArg(optionsCT)
				],
				ret: optionsCT,
				expr: body
			}),
			pos: Context.currentPos()
		};
	}

	private static function pushOptFanoutHelpers(fields: Array<Field>, optionsTypePath: String, optionsCT: ComplexType): Void {
		// noqa: complexity
		final hasValueIfBranch: Bool = optionsHasField(optionsTypePath, '_literalReflow');
		final hasArrowLambdaBody: Bool = optionsHasField(optionsTypePath, '_inArrowLambdaBody');
		// omega-arrow-value-if-reflow: the chain-refusal descent signal shares
		// the consumed-once discipline of `_literalReflow` - a fresh
		// expression-position frame (call arg, operand, a NESTED arrow body) is
		// a new chain, so `_setExprPosition` clears it. The chain's own
		// `else`-descent carries no `propagateExprPosition` and therefore keeps
		// it, which is exactly the reach the signal needs.
		final hasArrowValueIfBlocked: Bool = optionsHasField(optionsTypePath, '_arrowValueIfBlocked');
		final hasArrowBodyLead: Bool = optionsHasField(optionsTypePath, '_arrowBodyLead');
		fields.push(clearArrowBodyLeadField(optionsCT, hasArrowBodyLead));
		final hasStatementFrame: Bool = optionsHasField(optionsTypePath, '_statementFrame');
		// A value-if chain's link verdict follows the chain's own `else` descent only: a fresh expression frame (a call
		// argument, a link's condition) holds a new chain, so `_setExprPosition` drops it as it drops `_arrowValueIfBlocked`.
		final hasBracketChainRefused: Bool = optionsHasField(optionsTypePath, '_bracketChainRefused');
		if (optionsHasInExprPosition(optionsTypePath)) {
			fields.push(setExprPositionField(
				optionsCT, hasValueIfBranch, hasArrowLambdaBody, hasArrowValueIfBlocked, hasArrowBodyLead, hasStatementFrame,
				hasBracketChainRefused
			));
			fields.push(clearExprPositionField(optionsCT, hasStatementFrame));
		}
		if (hasStatementFrame) fields.push(setStatementFrameField(optionsCT));
		if (hasArrowValueIfBlocked) fields.push(setArrowValueIfBlockedField(optionsCT));

		if (optionsHasField(optionsTypePath, '_arrowValueIfElemTrailComment')) fields.push(setArrowValueIfElemTrailCommentField(optionsCT));
		// ω-elseif-body-break: opt-fanout helper pair for `propagateElseIfBranch`
		// (HxIfStmt.elseBody set-site) and `clearElseIfBranch` (inner if's
		// then-body one-level clear). Gated on `_inElseIfBranch:Bool` presence.
		if (optionsHasField(optionsTypePath, '_inElseIfBranch')) {
			final chainBare: Bool = optionsHasField(optionsTypePath, '_ladderChainBare');
			fields.push(setElseIfBranchField(optionsCT));
			fields.push(clearElseIfBranchField(optionsCT, chainBare));
			if (chainBare)
				fields.push(
					setChainVerdictField(optionsCT, '_setLadderChainBare', macro o._ladderChainBare, macro _c._ladderChainBare = v)
				);
		}
		if (hasBracketChainRefused)
			fields.push(
				setChainVerdictField(optionsCT, '_setBracketChainRefused', macro o._bracketChainRefused, macro _c._bracketChainRefused = v)
			);

		if (hasValueIfBranch) {
			fields.push(setLiteralReflowField(optionsCT, '_setValueIfBranch', macro anyparse.format.LiteralReflow.Here));
			fields.push(setLiteralReflowField(optionsCT, '_setReflowThroughWrap', macro anyparse.format.LiteralReflow.ThroughWrap));
			fields.push(clearValueIfBranchField(optionsCT));
		}
		// ω-arrow-body-objlit-pad: opt-fanout helper pair for
		// `propagateArrowLambdaBody` (`HxExpr.ThinArrow` right operand /
		// `HxThinParenLambda.body` set-sites) and the `_setExprPosition`
		// descent clear. The setter has NO `_inExprPosition` gate — an
		// arrow-lambda body is always an expression. Sister to
		// `_setValueIfBranch`/`_clearValueIfBranch`. Gated on
		// `_inArrowLambdaBody:Bool` field presence on the opt typedef.
		if (hasArrowLambdaBody) {
			fields.push(setArrowLambdaBodyField(optionsCT, hasArrowBodyLead));
			fields.push(clearArrowLambdaBodyField(optionsCT, hasArrowBodyLead));
		}
		// ω-anonfunction-empty-curly: opt-fanout helper for
		// `propagateAnonFnContext`. Returns the input opt unchanged when
		// `_inAnonFnBody` is already true; otherwise returns a `_copyOpt`
		// with the flag flipped on. Sister to `_setExprPosition`. Emitted
		// only when the opt typedef carries `_inAnonFnBody:Bool` —
		// currently declared on `HxModuleWriteOptions` only.
		if (optionsHasField(optionsTypePath, '_inAnonFnBody')) {
			fields.push(setAnonFnBodyField(optionsCT));
			fields.push(clearAnonFnBodyField(optionsCT));
		}
		// ω-typedef-anon-force-multi: opt-fanout helper pair for
		// `propagateTypedefContext` (typedef-RHS Ref dispatch) and
		// `forceMultiInTypedef` (Anon-body Star per-element clear).
		// Sister to `_setAnonFnBody`/`_clearAnonFnBody`. Gated on
		// `_inTypedefBody:Bool` field presence on the opt typedef.
		if (optionsHasField(optionsTypePath, '_inTypedefBody')) {
			fields.push(setTypedefBodyField(optionsCT));
			fields.push(clearTypedefBodyField(optionsCT));
		}
		// Nested-type context for `@:fmt(compactUnlessNested)`: set at a nesting site, cleared per anon element.
		if (optionsHasField(optionsTypePath, '_inNestedType')) for (f in nestedTypeFields(optionsCT)) fields.push(f);
		if (optionsHasField(optionsTypePath, '_metaChain')) fields.push(setMetaChainField(optionsCT));
		// ω-enumabstract-begin-end: opt-fanout helper for
		// `@:fmt(propagateEnumAbstractContext)` on `EnumAbstractDecl(decl)`.
		// Set-only (an `enum abstract` body nests no further type decl, so no
		// clear sister is needed). Gated on `_inEnumAbstract:Bool`.
		if (optionsHasField(optionsTypePath, '_inEnumAbstract')) fields.push(setEnumAbstractField(optionsCT));

		// ω-fieldlevel-var-value-expr-indent: opt-fanout helper pair for
		// `@:fmt(propagateFieldLevelVar)` (class-member `var`/`final` ctor
		// init dispatch) and the function-body clear. `_setFieldLevelVar`
		// flags the descendant `HxVarDecl.init` write so the
		// `indentValueIfCtor('IfExpr', 'indentComplexValueExpressions')`
		// entry forces its indent (fork's `isFieldLevelVar`);
		// `_clearFieldLevelVar` resets the flag at a function-body boundary
		// so a nested local var inside a member initializer stays
		// knob-gated. Sister to `_setAnonFnBody`/`_clearAnonFnBody`. Gated
		// on `_inFieldLevelVar:Bool` field presence on the opt typedef.
		if (optionsHasField(optionsTypePath, '_inFieldLevelVar')) {
			fields.push(setFieldLevelVarField(optionsCT));
			fields.push(clearFieldLevelVarField(optionsCT));
		}
		// ω-single-stmt-braces: opt-fanout helper for the dangling-else
		// suppress frame consumed by `SingleStmtBraces.unwrapStmt`. Gated
		// on `_ssbSuppress:Bool` field presence on the opt typedef.
		if (optionsHasField(optionsTypePath, '_ssbSuppress')) fields.push(setSsbSuppressField(optionsCT));
		// ω-single-stmt-braces CHAIN symmetry: two-way setter for the else-if
		// chain-suppress flag consumed by `SingleStmtBraces.chainForcesBraces`
		// propagation. Gated on `_ssbChainSuppress:Bool` field presence.
		if (optionsHasField(optionsTypePath, '_ssbChainSuppress')) fields.push(setSsbChainSuppressField(optionsCT));

		// The chain-mode channel: `_setChainModeOverride` (+ `_overrideChainMode`) forces one mode on every chain below a site,
		// `_setCondWrapChainMode` only records a condition wrap's mode. Emitted when the opt typedef declares
		// `_chainModeOverride:Null<WrapMode>` AND carries every chain cascade:
		// `opBoolChainWrap`, `opAddSubChainWrap`, `opNullCoalChainWrap`.
		if (
			optionsHasField(optionsTypePath, '_chainModeOverride')
			&& optionsHasField(optionsTypePath, 'opBoolChainWrap')
			&& optionsHasField(optionsTypePath, 'opAddSubChainWrap')
			&& optionsHasField(optionsTypePath, 'opNullCoalChainWrap')
		) {
			fields.push(setChainModeOverrideField(optionsCT, true));
			fields.push(setChainModeOverrideField(optionsCT, false));
			fields.push(overrideChainModeField());
			fields.push(setParenChainInElementField(optionsCT));
		}
		// ω-callarg-chain-nest: opt-fanout helper pair for the
		// `@:fmt(callArgChainNest)` opt-in on a call-arg Star (currently
		// `HxExpr.Call`). `_setCallArgChainNest` flags a chain arg of a
		// leading-break call so its own continuation Nest collapses to the
		// inherited indent (the call-arg Nest already supplies +cols);
		// `_clearCallArgChainNest` consumes the flag at the outermost chain
		// so nested chains keep their own Nest. Sister to
		// `_setAnonFnBody`/`_clearAnonFnBody`. Gated on `_callArgChainNest:Bool`.
		if (optionsHasField(optionsTypePath, '_callArgChainNest')) {
			fields.push(setCallArgChainNestField(optionsCT));
			fields.push(clearCallArgChainNestField(optionsCT));
		}
		// ω-multivar-wrap: opt-fanout helper pair for the multi-var
		// declaration head-only emit (`HxVarDecl.more` wrapping).
		// `_setSuppressMore` flags a recursive `writeHxVarDeclT` self-call
		// so it emits only the head binding (the `more` Star degrades to
		// `_de()`); `_clearSuppressMore` resets the flag before the head's
		// own nested-init writes so a var decl inside an initializer keeps
		// its own `more`. Sister to `_setCallArgChainNest`/
		// `_clearCallArgChainNest`. Gated on `_suppressMore:Bool`.
		if (optionsHasField(optionsTypePath, '_suppressMore')) {
			fields.push(setSuppressMoreField(optionsCT));
			fields.push(clearSuppressMoreField(optionsCT));
		}
		// ω-expr-paren-in-condition (cond F2): opt-fanout helper pair for
		// the `@:fmt(condWrap)` site. `_setParenInCondition` marks the
		// condition content so an expression paren inside it routes its
		// inner chain through `expressionWrapping` (fillLine);
		// `_clearParenInCondition` consumes the flag at the paren's inner
		// writeCall so a nested expr paren does not re-trigger. Gated on
		// `_parenInCondition:Bool`.
		if (optionsHasField(optionsTypePath, '_parenInCondition')) {
			fields.push(setParenInConditionField(optionsCT));
			fields.push(clearParenInConditionField(optionsCT));
		}
		// ω-compare-operand-linewrap: gate `_setInTernaryCond` and `_setInTernaryBranch`
		// each on the field it touches (its own line, matching the one-field-per-block
		// precedent) so each is emitted iff the grammar declares its flag.
		if (optionsHasField(optionsTypePath, '_inTernaryCond')) fields.push(setInTernaryCondField(optionsCT));
		if (optionsHasField(optionsTypePath, '_inTernaryBranch')) fields.push(setInTernaryBranchField(optionsCT));
		// omega-call-grouprestprobe-subposition: gate `_setSuppressCallRestProbe`
		// on the field it touches (one-field-per-block precedent) so it is emitted
		// iff the grammar declares `_suppressCallRestProbe`.
		if (optionsHasField(optionsTypePath, '_suppressCallRestProbe')) fields.push(setSuppressCallRestProbeField(optionsCT));
		// ω-complex-item-count: same one-field-per-block gate for
		// `_setSuppressComplexItems`.
		if (optionsHasField(optionsTypePath, '_suppressComplexItems')) fields.push(setSuppressComplexItemsField(optionsCT));
		// ω-pattern-rest-probe: same one-field-per-block gate for
		// `_setSuppressPatternRestProbe`.
		if (optionsHasField(optionsTypePath, '_suppressPatternRestProbe')) fields.push(setSuppressPatternRestProbeField(optionsCT));

		// Opt-fanout helper pair for the enclosing-`ParenExpr` signal. `_setKeepChainInParen`
		// marks the inner opt; `_clearKeepChainInParen` resets it at the chain emit so nested
		// chains / leaf operands don't re-trigger. Gated on `_keepChainInParen:Bool`.
		if (!optionsHasField(optionsTypePath, '_keepChainInParen')) return;
		fields.push(setKeepChainInParenField(optionsCT));
		fields.push(clearKeepChainInParenField(optionsCT));
	}

	/**
	 * ω-enumabstract-begin-end — opt-fanout helper for
	 * `@:fmt(propagateEnumAbstractContext)` on `EnumAbstractDecl(decl)`.
	 * Idempotent sister to `_setTypedefBody`: returns `o` unchanged when
	 * `_inEnumAbstract` is already `true`, else a `_copyOpt(o)` with the flag
	 * set — so the inner `HxAbstractDecl` body's `beginEndType` count reads the
	 * `enumAbstractBeginType` / `enumAbstractEndType` knobs instead of the
	 * class-scoped `beginType` / `endType`. Emitted only when the opt typedef
	 * declares `_inEnumAbstract:Bool`.
	 */
	private static function setEnumAbstractField(optionsCT: ComplexType): Field {
		return {
			name: '_setEnumAbstract',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._inEnumAbstract) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inEnumAbstract = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-single-stmt-braces — opt-fanout shim for the dangling-else
	 * suppress frame. Set-only (never cleared on descent — over-
	 * suppression inside nested braced regions is safe, merely
	 * conservative). Idempotent: returns `o` unchanged when
	 * `_ssbSuppress` is already `true`. Applied by
	 * `WriterLowering.buildMandatoryRefWriteCall` to the then-body
	 * writeCall of an `if` statement whose `else` sibling is present AND
	 * whose then-body renders WITHOUT braces (a brace-bearing then-body
	 * seals its subtree with its own `}`), so every
	 * `dropSingleStmtBraces` unwrap nested inside that then-body is put
	 * through the trailing-spine dangling-else test rather than allowed
	 * unconditionally (`SingleStmtBraces.unwrapStmt` reads the flag).
	 * Gated on `_ssbSuppress:Bool` field presence on the opt typedef.
	 */
	private static function setSsbSuppressField(optionsCT: ComplexType): Field {
		return {
			name: '_setSsbSuppress',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._ssbSuppress) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._ssbSuppress = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * ω-single-stmt-braces CHAIN symmetry — two-way opt-fanout shim for the
	 * else-if chain-suppress flag. `WriterLowering` SETS it on an else-if
	 * continuation writeCall (propagating the chain root's
	 * `chainForcesBraces` verdict down the spine) and CLEARS it on a branch's
	 * own content writeCall (then-body / terminal-else), so an independent
	 * if-chain nested inside a branch still de-braces on its own merits.
	 * Idempotent: returns `o` unchanged when `_ssbChainSuppress` already
	 * equals `v`. Gated on `_ssbChainSuppress:Bool` field presence.
	 */
	private static function setSsbChainSuppressField(optionsCT: ComplexType): Field {
		return {
			name: '_setSsbChainSuppress',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'o', type: optionsCT },
					{ name: 'v', type: macro : Bool },
					chainBaseArg(optionsCT)
				],
				ret: optionsCT,
				expr: macro {
					if (o._ssbChainSuppress == v) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._ssbChainSuppress = v;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * The cascade `_setChainModeOverride` installs on a chain: the rules kept with their conditions and `location`, only the
	 * MODE forced to `mode`, so the rule that matches still places the operator and `defaultLocation` still answers only when
	 * none does. A rule that wants the line to fit (`exceedsMaxLineLength` 0) drops out and the condition that wants it to
	 * overflow is met. Sister to `setChainModeOverrideField`, emitted whenever that helper is.
	 */
	private static function overrideChainModeField(): Field {
		return {
			name: '_overrideChainMode',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'r', type: macro : anyparse.format.wrap.WrapRules },
					{ name: 'mode', type: macro : anyparse.format.wrap.WrapMode }
				],
				ret: macro : anyparse.format.wrap.WrapRules,
				expr: macro {
					final _rules: Array<anyparse.format.wrap.WrapRule> = [];
					for (_r in r.rules) {
						var _wantsFit: Bool = false;
						final _conds: Array<anyparse.format.wrap.WrapCondition> = [];
						for (_c in _r.conditions)
							if (_c.cond == anyparse.format.wrap.WrapConditionType.ExceedsMaxLineLength)
								_wantsFit = _wantsFit || _c.value == 0;
							else
								_conds.push(_c);
						if (!_wantsFit) _rules.push({ conditions: _conds, mode: mode, location: _r.location });
					}
					return { rules: _rules, defaultMode: mode, defaultLocation: r.defaultLocation };
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Opt-fanout shims for the nested-type context, `_setNestedType` / `_clearNestedType`.
	 * `@:fmt(propagateNestedType)` marks the descendant write as a type nested in a type argument,
	 * parentheses or `#if` arm, which `@:fmt(compactUnlessNested)` reads; an anon-body element starts a
	 * line of its own and so resets it. Both are idempotent. Emitted only when the opt typedef
	 * declares `_inNestedType:Bool`.
	 */
	private static function nestedTypeFields(optionsCT: ComplexType): Array<Field> {
		function shim(name: String, nested: Bool): Field return {
			name: name,
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._inNestedType == $v{nested}) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._inNestedType = $v{nested};
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
		return [shim('_setNestedType', true), shim('_clearNestedType', false)];
	}

	/**
	 * Opt-fanout shim `_setMetaChain(o, v)` for the metadata-chain context `_metaChain` (`WriterMetaLineEndLowering.chainOptExpr`).
	 * Idempotent: returns `o` when the context already equals `v`. Emitted only when the opt typedef declares `_metaChain:Int`.
	 */
	private static function setMetaChainField(optionsCT: ComplexType): Field {
		return {
			name: '_setMetaChain',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [
					{ name: 'o', type: optionsCT },
					{ name: 'v', type: macro : Int },
					chainBaseArg(optionsCT)
				],
				ret: optionsCT,
				expr: macro {
					if (o._metaChain == v) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._metaChain = v;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

	/**
	 * Opt-fanout setter for `_statementFrame`: the code below stands as a statement whatever the expression frame says.
	 * Set on the tail of a statement-switch case and by `@:fmt(statementIfBody(...))`; idempotent, allocation-free when
	 * the flag is already set. Emitted only when the opt typedef carries `_statementFrame:Bool`.
	 */
	private static function setStatementFrameField(optionsCT: ComplexType): Field {
		return {
			name: '_setStatementFrame',
			access: [APrivate, AStatic],
			kind: FFun({
				args: [{ name: 'o', type: optionsCT }, chainBaseArg(optionsCT)],
				ret: optionsCT,
				expr: macro {
					if (o._statementFrame) return o;
					final _c: $optionsCT = _b != null && o != _b ? o : _copyOpt(o);
					_c._statementFrame = true;
					return _c;
				}
			}),
			pos: Context.currentPos()
		};
	}

}
#end
