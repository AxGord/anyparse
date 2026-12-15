package anyparse.macro;

#if macro
import anyparse.core.ShapeTree;
import anyparse.macro.MacroNames.*;
import haxe.macro.Context;
import haxe.macro.Expr;

using Lambda;
using anyparse.macro.MetaInspect;

/**
 * One generated walker function descriptor.
 */
typedef WalkerFn = {

	/** Full grammar type path this function serves. */
	final typePath: String;

	/** Generated function name. */
	final fnName: String;

	/** The paired `*S` type - the function's value parameter. */
	final paramCT: ComplexType;

	/** Body expression. */
	final body: Expr;

};

/**
 * Result of query-walker lowering: every function to emit plus the root entry.
 */
typedef QueryWalkerResult = {

	/** Full grammar root type path. */
	final rootTypePath: String;

	/** Paired root type - the public entry's `root` parameter. */
	final rootCT: ComplexType;

	/** `_walk` function name for the root type, which the public entry delegates to. */
	final rootFnName: String;

	/** One `_walk<T>` per non-Terminal rule. */
	final walks: Array<WalkerFn>;

	/** One `_nameOf<T>` per non-Terminal rule. */
	final names: Array<WalkerFn>;

	/** One `_typeRefs<T>` per rule reachable from a `type` field. */
	final typeRefs: Array<WalkerFn>;

	/**
	 * Projected node kinds that SWALLOW a conditional-compilation region as raw bytes -
	 * derived from the `@:condRegionRaw` terminals the grammar declares, never from a list of
	 * ctor names. What the engine's fail-closed gate over a name-driven rewrite reads.
	 */
	final opaqueCondRegionKinds: Array<String>;

	/**
	 * Projected node kinds that denote a conditional-compilation region at all - the
	 * `opaqueCondRegionKinds` superset, adding the regions whose interior the grammar DOES
	 * model. Derived by the same walk from the `@:condRegionCondition` terminal as well.
	 */
	final conditionalRegionKinds: Array<String>;

	/**
	 * The qualified readers of where the grammar's conditional-compilation condition ends and of the blank around it
	 * (`CondConditionReader`), or null when the grammar declares no condition terminal.
	 */
	final conditionReader: Null<CondConditionReader.CondReaders>;

	/**
	 * Every node kind the generated walker can project - the grammar's whole
	 * `QueryNode.kind` vocabulary, derived from the same shape the walk is emitted from.
	 * Published so a plugin's hand-written `RefShape` kind sets can be differenced against
	 * what its parser actually emits; a stale name there fails open and no build sees it.
	 */
	final projectedKinds: Array<String>;

	/**
	 * The subset of `projectedKinds` that MORE THAN ONE grammar rule declares. A kind set
	 * names a spelling and not a rule, so an entry here is admitted for every rule that
	 * spells it.
	 */
	final ambiguousProjectedKinds: Array<String>;

};

/**
 * Pass 3Q of the macro pipeline - query-walker lowering.
 *
 * Walks the same `ShapeTree` as `Lowering` / `WriterLowering` /
 * `TransformLowering`, and emits the translation from the span-paired typed AST
 * (`SpanTypeSynth`'s `*S` types) into the engine's language-agnostic
 * `QueryNode` tree.
 *
 * This replaces a hand-written reflective walk. Every dispatch it emits was
 * previously a runtime probe over the same information: `Type.typeof` for
 * `Alt` / `Seq` / `Star`, `Reflect.fields` for a `Seq`'s field list,
 * `Type.enumParameters` for an `Alt` ctor's args, `Std.isOfType(p, Span)` for
 * the trailing span arg that `SpanTypeSynth` itself appends. The grammar shape
 * is known at compile time, so none of it needs discovering at run time - and
 * the generated switch is exhaustive, so a new grammar ctor becomes a compile
 * error instead of a silently missing node.
 *
 * Three mutually recursive functions are emitted per non-Terminal rule:
 *
 *  - `_walk<Leaf>S(v, into, withTypeRefs)` - append this value's `QueryNode`s
 *    to `into`. An `Alt` contributes one node per ctor (kind = ctor name, span
 *    = the ctor's `_span` arg); a plain `Seq` is TRANSPARENT and contributes
 *    its fields' nodes directly; a `@:spanned` `Seq` contributes one
 *    addressable node of its `_kind`.
 *  - `_nameOf<Leaf>S(v)` - the typed form of the old `extractName`: the
 *    node's display name, resolved through the same slot priority.
 *  - `_typeRefs<Leaf>S(v, into, fallbackSpan)` - the `TypeRef` projection used
 *    by `parseFileTypeRefs`, emitted only for rules reachable from a `type`
 *    field (in the Haxe grammar: `HxType` and what it reaches).
 *
 * Enum constructors are never called inside a `macro {}` block (that would
 * trigger macro-time type checking); patterns are built with `ECall` over a
 * `MacroStringTools.toFieldExpr` ctor reference, matching `TransformLowering`.
 */
class QueryWalkerLowering extends PairedShapeLowering {

	/** The `HxType` ctor whose body is a decl host - the one `type` field value the walk descends instead of skipping. */
	private static final ANON_CTOR: String = 'Anon';

	/**
	 * Grammar opt-in on a `type` field: project it in the DEFAULT walk too, not
	 * only under `withTypeRefs`.
	 *
	 * A `type` slot is normally a name-slot leaf the default projection drops,
	 * which keeps `ast` / `search` / `refs` / `meta` lean. That is the right
	 * default for an annotation whose owner already names itself (a var, a
	 * member, a parameter): the type is looked up through `uses` / `blast`,
	 * which read `parseFileTypeRefs`.
	 *
	 * It is the WRONG default where the type is the only thing distinguishing
	 * two otherwise identical nodes. An anonymous structure has no name of its
	 * own — its identity IS its field names and their types — so dropping the
	 * types made `{ xml:Xml, text:String }` and `{ xml:Int, text:Int }` render
	 * the byte-identical `(Anon (Required xml) (Required text))`, and any rule
	 * or rewrite keyed on that tree would have merged two different types.
	 *
	 * The tag routes the slot through the SAME `_typeRefs` function
	 * `parseFileTypeRefs` uses, so the two projections agree on the shape by
	 * construction rather than by a second, parallel emit.
	 */
	private static final QUERY_TYPE_REF_META: String = ':queryTypeRef';

	/**
	 * Grammar opt-in on a `type` field: WALK it in the default tree, exactly as
	 * an ordinary field is walked.
	 *
	 * The sibling of `QUERY_TYPE_REF_META`, and the other answer to the same
	 * question. `@:queryTypeRef` routes the slot through `_typeRefs`, which
	 * FLATTENS a type into one `TypeRef` node per nominal name; that is right for
	 * an anon field, whose identity is its field names and their types and whose
	 * consumers only ever ask "which names appear". `@:queryType` keeps the
	 * type's own shape: one node whose kind is the `HxType` ctor (`Named`,
	 * `Anon`, `Arrow`, `ArrowFn`, …), the projection a function's return type and
	 * an `extends` clause already carry.
	 *
	 * Two properties are load-bearing where a DECLARATION hosts the slot. The
	 * node count is FIXED at one, so every consumer indexing a declaration's
	 * children moves by a constant rather than by an amount that depends on how
	 * many nominals the annotation happens to mention. And nesting survives:
	 * `Map<String, Array<Int>>` is `(Named Map (Named String) (Named Array (Named
	 * Int)))`, where the flat form cannot tell a second argument from the second
	 * argument's own argument.
	 *
	 * The tag moves the DEFAULT tree only — `parseFileTypeRefs` keeps its flat
	 * `TypeRef` projection, so the two trees stay the two answers they are.
	 */
	private static final QUERY_TYPE_META: String = ':queryType';

	/**
	 * Grammar opt-in on a String field of a `@:spanned` `Seq`: the field NAMES the node, ahead of the
	 * conventional `name` / `type` / `varName` slots. The JSON grammar tags `JEntry.key`, so an object
	 * member projects as `Member` named by its decoded key — the name `--select 'Member:rules'` matches.
	 * Without it a struct whose identifying field has any other name projects unnamed.
	 */
	private static final QUERY_NAME_META: String = ':queryName';

	/**
	 * Grammar opt-in on a String field: the field is the PATH the node binds under the name its name slot holds
	 * (`QueryNode.target`). Haxe tags `HxImportAlias.path`, so `import a.b.C as D;` projects named `D` with target
	 * `a.b.C`. Read on the node's own `Seq`, or on the struct a ctor's payload is — the alias import's shape.
	 */
	private static final QUERY_TARGET_META: String = ':queryTarget';

	/**
	 * Grammar opt-in on an `Alt` ctor: the ctor projects no node of its own, its operands' nodes go to the node above it,
	 * as an unspanned `Seq`'s do. Haxe tags `HxTypeParamBound`'s ctors, so a type parameter's constraint reads as its
	 * types whichever alternative spelled it.
	 */
	private static final QUERY_TRANSPARENT_META: String = ':queryTransparent';

	/**
	 * Grammar opt-in on a `type` field — or on any other field holding the one type a
	 * node is ABOUT, such as an abstract's underlying type: project it into the ENCLOSING
	 * addressable node's `QueryNode.type` SLOT, leaving that node's children exactly as they were.
	 *
	 * The third answer to the `type`-slot question, and the only one a DECLARATION can
	 * take. `@:queryType` makes the annotation a child, which is right where the host
	 * has no other children to displace (a type argument, an `extends` clause) and wrong
	 * on a `var` / `final`: a declaration's children are its initializer and its
	 * comma-continuations, and the checks read them positionally — `decl.children[0]` IS
	 * the initializer in many rules. Tagging `HxVarDecl.type` `@:queryType` instead
	 * breaks the suite wholesale, every failure an index that moved.
	 *
	 * A dedicated child KIND would not have rescued it either. `declTypeChildKinds`
	 * already exists for exactly this filtering, and it cannot express the Haxe answer:
	 * `Arrow` is both `HxType.Arrow` (`Int->Void`, an annotation) and `HxExpr.Arrow`
	 * (`k => v`, an initializer), so "which child is the type" has no kind-level answer.
	 * A slot has no such ambiguity, which is the same reason `name` is a slot.
	 *
	 * The tagged field is walked into a private accumulator and the FIRST node lands in
	 * the slot; whatever the pre-existing arm contributed to `into` is untouched, so the
	 * `Anon` decl-host descent (`var x:{a:Int}` publishes its fields as declarations)
	 * keeps working and every children-walking consumer sees a byte-identical tree.
	 */
	private static final QUERY_TYPE_SLOT_META: String = ':queryTypeSlot';

	/**
	 * Grammar opt-in on a `Star` field holding TYPE ARGUMENTS beside value children (Haxe
	 * `HxNewExpr.params`, the `<String, Int>` of `new Map<String, Int>(x)`): the node the field's
	 * nodes land in records how many it contributed (`QueryNode.typeArgCount`).
	 *
	 * The children stay one run on purpose — `uses` reads those `Named` nodes as type references
	 * and the graph's argument expectation skips them by count — so the tag adds a fact rather than
	 * moving nodes. Each element is one `HxType` value, and an `Alt` value always walks to exactly
	 * one node, so the element count IS the node count, and the nodes lead the span-ordered children
	 * because the type arguments are written before the value ones.
	 */
	private static final QUERY_TYPE_ARGS_META: String = ':queryTypeArgs';

	/**
	 * Name of the `_walk` parameter carrying the enclosing node's type
	 * slot, and of the local a node-forming rule allocates for its own.
	 */
	private static final TYPE_OUT_PARAM: String = 'typeOut';

	private static final TYPE_SLOT_LOCAL: String = '_typeSlot';

	/** Name of the local a `@:queryTypeSlot` field walks into before its first node becomes the slot. */
	private static final TYPE_SLOT_OWN_LOCAL: String = '_typeSlotOwn';

	/**
	 * Grammar opt-in on a TERMINAL: the bytes it matches are conditional-compilation region text
	 * that the model does NOT project as nodes - a raw fallback capture, the `#end` a splice
	 * swallows, the operators between a splice's operands.
	 *
	 * The MECHANISM behind the fail-closed gate, declared where the mechanism lives. A ctor
	 * reaching such a terminal captures bytes no scan can read, so a name-driven rewrite over it
	 * would part-apply; the gate refuses instead. Marking the TERMINAL rather than each ctor is
	 * what makes the derivation survive the grammar growing: the raw terminals are a small stable
	 * set (a fallback ctor cannot capture a region without one), while the ctors that reuse them
	 * are added freely - `CondSpliceReturnStmt`, `CondSpliceReturnExpr` and `MetaCondStmt` all
	 * appeared in one series two days after the hand-kept ctor list shipped, and every name-driven
	 * op wrote silently over them for eighteen days.
	 */
	private static final COND_REGION_RAW_META: String = ':condRegionRaw';

	/**
	 * Grammar opt-in on a TERMINAL: the bytes it matches are the CONDITION of a
	 * conditional-compilation directive (Haxe `HxPpCondLit`, the atom after `#if` / `#elseif`).
	 *
	 * The seed that separates "this node IS a `#if` region" from "this node captured one RAW".
	 * Every conditional production carries a condition, balanced or not, so it derives the wider
	 * set; the raw seed derives the subset whose interior projects nothing. Deliberately NOT
	 * `COND_REGION_RAW_META`: a balanced region's condition text is unmodelled too, and seeding
	 * the raw set with it would make every ordinary `#if` refuse a rename of a name its CONDITION
	 * spells.
	 */
	private static final COND_REGION_CONDITION_META: String = CondConditionReader.META;

	/**
	 * The kind the `_typeRefs` projection MINTS for a nominal type name. No grammar ctor
	 * spells it, so it is the one entry of `projectedKinds` that the shape walk cannot
	 * find - and `RefShape.typeRefChildKinds` / `declTypeChildKinds` and
	 * `TypeRefShape.typeRefKinds` all name it, so leaving it out of the projected
	 * vocabulary would report three live declarations as stale.
	 */
	private static final TYPE_REF_KIND: String = 'TypeRef';

	private static final DEFERRED_BODY_KIND: String = 'DeferredBody';

	/** Struct fields consulted, in order, for a String-valued display name. */
	private static final NAME_STRING_SLOTS: Array<String> = ['name', 'type', 'varName'];

	/**
	 * Struct fields consulted, in order, for a name that lives one level deeper; the FIRST present one decides, even if it yields null.
	 *
	 * `decl` serves `HxVarMore` (`@:spanned('VarMore')`), whose single field holds the binding
	 * after a comma in `var a = 1, b = 2;`. It is inert on the only other `decl`-bearing struct,
	 * the TRANSPARENT `HxTopLevelDecl` — a Seq with no `@:spanned` tag materialises no node, so
	 * nothing ever asks it for a name.
	 */
	private static final NAME_UNWRAP_SLOTS: Array<String> = ['param', 'node', 'fn', 'decl'];

	/** Ctors of a single-Ref wrapper enum whose payload carries the name (`HxAnonVarBody`). */
	private static final NAME_UNWRAP_CTORS: Array<String> = ['Optional', 'Plain'];

	/**
	 * Ctors whose first operand names a nominal type - the `TypeRef` emit sites.
	 *
	 * Matched by ctor NAME, so the match is qualified by `_typeRefSeeds`: a rule
	 * that only sits INSIDE a type expression may carry a same-named ctor that
	 * means something else (`HxArrowParam.Named(body)` is a NAMED PARAMETER of a
	 * new-form arrow type, whose head operand resolves to the parameter's name).
	 * Without the qualifier that name is emitted as a type reference, and every
	 * consumer that rewrites what the projection reports - `CrossRename` above all
	 * - would rename a parameter as if it were a type.
	 */
	private static final TYPE_REF_NAME_CTORS: Array<String> = ['Named', 'DollarType'];

	/** Rule names reachable from a `type` field - the rules that need a `_typeRefs` function. */
	private final _typeRefRules: Array<String> = [];

	/**
	 * Rules that DIRECTLY front a `type` field - the seeds of `_typeRefRules`,
	 * and the only rules whose `TYPE_REF_NAME_CTORS` ctor names a type.
	 */
	private final _typeRefSeeds: Array<String> = [];

	public function new(shape: ShapeBuilder.ShapeResult) {
		super(shape);
		collectTypeRefRules();
	}

	/**
	 * Build every generated function: one `_walk` and one `_nameOf` per
	 * non-Terminal rule, one `_typeRefs` per rule reachable from a `type` field,
	 * and the public entry rooted on `shape.root`.
	 */
	public function generate(): QueryWalkerResult {
		final ruleNames: Array<String> = sortedRuleNames();
		final walks: Array<WalkerFn> = [];
		final names: Array<WalkerFn> = [];
		final typeRefs: Array<WalkerFn> = [];
		for (rule in ruleNames) {
			final node: Null<ShapeNode> = _shape.rules.get(rule);
			if (node == null || node.kind == Terminal) continue;
			final ct: ComplexType = pairedComplexType(rule);
			walks.push({
				typePath: rule,
				fnName: walkFnName(rule),
				paramCT: ct,
				body: lowerWalk(rule, node)
			});
			names.push({
				typePath: rule,
				fnName: nameFnName(rule),
				paramCT: ct,
				body: lowerName(rule, node)
			});
			if (_typeRefRules.contains(rule)) typeRefs.push({
				typePath: rule,
				fnName: typeRefsFnName(rule),
				paramCT: ct,
				body: lowerTypeRefs(rule, node)
			});
		}

		final rawSeeds: Array<String> = condSeedRules(COND_REGION_RAW_META);
		return {
			rootTypePath: _shape.root,
			rootCT: pairedComplexType(_shape.root),
			rootFnName: walkFnName(_shape.root),
			walks: walks,
			names: names,
			typeRefs: typeRefs,
			opaqueCondRegionKinds: condKindsReaching(rawSeeds),
			conditionalRegionKinds: condKindsReaching(rawSeeds.concat(condSeedRules(COND_REGION_CONDITION_META))),
			conditionReader: CondConditionReader.of(_shape),
			projectedKinds: projectedKinds(),
			ambiguousProjectedKinds: ambiguousProjectedKinds()
		};
	}

	private inline function descendCore(child: ShapeNode, access: Expr, intoName: String, typeOutName: String, depth: Int): Array<Expr> {
		return switch child.kind {
			case Ref:
				final ref: String = child.annotations[AnnotationKeys.BASE_REF];
				final node: Null<ShapeNode> = _shape.rules.get(ref);
				if (node == null)
					[];
				else if (node.hasMeta(anyparse.macro.strategy.Deferred.DRAIN_META))
					[
						macro {
							final batch: anyparse.runtime.DeferredBodies.DeferredBatch = $access;
							for (entry in batch.bodies) {
								final span: anyparse.runtime.Span = entry.body;
								final text: String = batch.raw.substring(span.from - batch.span.from, span.to - batch.span.from);
								// Quote literal text so a record starting with a dollar sign stays literal in a pattern.
								$i{intoName}.push(
									new anyparse.query.QueryNode($v{DEFERRED_BODY_KIND}, haxe.Json.stringify(text), [], span)
								);
							}
						}
					];
				else if (node.kind == Terminal)
					[];
				else
					[
						call(walkFnName(ref), [access, ident(intoName), ident(typeOutName), ident('withTypeRefs')])
					];
			case Star:
				final loopVar: String = '_e$depth';
				final body: Array<Expr> = descend(child.children[0], ident(loopVar), intoName, typeOutName, depth + 1);
				body.length == 0 ? [] : [macro for ($i{loopVar} in $access) $e{block(body)}];
			case Terminal: [];
			case Seq, Alt, Opt:
				Context.fatalError(
					'QueryWalkerLowering: inline ${child.kind} child cannot be walked - named rules must arrive as Ref',
					Context.currentPos()
				);
				throw 'unreachable';
		};
	}

	private inline function typeRefsDescendCore(child: ShapeNode, access: Expr, depth: Int): Array<Expr> {
		return switch child.kind {
			case Ref:
				final ref: String = child.annotations[AnnotationKeys.BASE_REF];
				final refs: Expr = call(typeRefsFnName(ref), [access, ident('into'), ident('_s')]);
				// A NOMINAL reference written directly in a `type` slot — a `Seq` carrying its own `name`
				// (`HxTypeRef`, the `> T` of `HxAnonField.ExtendsField(type: HxTypeRef)`) — emits its head
				// here: its `_typeRefs` lowering skips `name` like every `Seq`'s, because the usual way in is
				// `HxType.Named(ref: HxTypeRef)`, whose arm emits the head itself. Reached through a `type`
				// slot nobody did, and a struct extension nested in an annotation (`Array<{ > T, }>`)
				// projected its fields' types and never `T` (N35).
				final rule: Null<ShapeNode> = _shape.rules[ref];
				final nominal: Bool = fieldNameOf(child) == PairedShapeLowering.TYPE_FIELD
					&& rule != null
					&& seqField(rule, PairedShapeLowering.NAME_FIELD) != null;
				final head: Null<Expr> = nominal ? nameOfValue(child, access) : null;
				if (!_typeRefRules.contains(ref))
					[]
				else if (head == null)
					[refs]
				else
					[
						macro {
							final _nm: Null<String> = $head;
							if (_nm != null) into.push(new anyparse.query.QueryNode($v{TYPE_REF_KIND}, _nm, [], _s));
						},
						refs
					];
			case Star:
				final loopVar: String = '_r$depth';
				final body: Array<Expr> = typeRefsDescend(child.children[0], ident(loopVar), depth + 1);
				body.length == 0 ? [] : [macro for ($i{loopVar} in $access) $e{block(body)}];
			case Terminal, Seq, Alt, Opt: [];
		};
	}

	// ---------------- paired-type resolution (mirrors SpanTypeSynth) ----------------
	/** Whether a Terminal rule's underlying primitive is `String` - the only shape the name resolution can read directly. */
	// ---------------- shape helpers ----------------

	/**
	 * Seed `_typeRefRules` from every `type` field in the grammar and close over
	 * what those rules reach, so a `_typeRefs` function exists exactly where the
	 * `parseFileTypeRefs` projection can reach and nowhere else.
	 */
	private function collectTypeRefRules(): Void {
		for (node in _shape.rules) for (child in node.children) {
			// An Alt's children are ctors, whose own children are the args.
			final args: Array<ShapeNode> = node.kind == Alt ? child.children : [child];
			for (arg in args) if (fieldNameOf(arg) == PairedShapeLowering.TYPE_FIELD) {
				final ref: Null<String> = refOf(arg);
				if (ref != null && !isTerminalRule(ref) && !_typeRefSeeds.contains(ref)) _typeRefSeeds.push(ref);
			}
		}
		final pending: Array<String> = _typeRefSeeds.copy();
		while (pending.length > 0) {
			final rule: String = pending.shift();
			if (_typeRefRules.contains(rule)) continue;
			_typeRefRules.push(rule);
			final node: Null<ShapeNode> = _shape.rules.get(rule);
			if (node == null) continue;
			for (reached in reachableRules(node)) if (!_typeRefRules.contains(reached)) pending.push(reached);
		}
	}

	// ---------------- _walk lowering ----------------

	/**
	 * Body of `_walk<Leaf>S`. An `Alt` switches over its ctors; a `Seq` is
	 * transparent (its fields' nodes go straight into `into`) unless it carries
	 * an envelope `node` field or opted into addressability with `@:spanned`.
	 */
	private function lowerWalk(rule: String, node: ShapeNode): Expr {
		return switch node.kind {
			case Alt:
				{ expr: ESwitch(ident('v'), [ for (branch in node.children) walkCase(rule, branch) ], null), pos: Context.currentPos() };
			case Seq: lowerWalkSeq(rule, node);
			case Star: block(descend(node.children[0], ident('_e0'), 'into', TYPE_OUT_PARAM, 0).length == 0 ? [] : [macro for (_e0 in v) $e{block(
				descend(node.children[0], ident('_e0'), 'into', TYPE_OUT_PARAM, 0)
			)}]);
			case Ref: block(descend(node, ident('v'), 'into', TYPE_OUT_PARAM, 0));
			case Terminal, Opt: macro {};
		};
	}

	/**
	 * One `case Ctor(_a0, ..., _span):` arm. Collects the ctor's args' nodes
	 * into a local, then contributes ONE node whose kind is the ctor name and
	 * whose span is the ctor's own trailing `_span` arg.
	 */
	private function walkCase(rule: String, branch: ShapeNode): Case {
		final ctor: String = branch.annotations[AnnotationKeys.BASE_CTOR];
		final argNames: Array<String> = [ for (i in 0...branch.children.length) '_a$i' ];
		final pattern: Expr = ctorPattern(rule, ctor, argNames);
		if (branch.hasMeta(QUERY_TRANSPARENT_META))
			return {
				values: [pattern],
				expr: block([
					for (i in 0...branch.children.length)
						for (e in descend(branch.children[i], ident(argNames[i]), 'into', TYPE_OUT_PARAM, 0)) e
				])
			};

		final body: Array<Expr> = [
			(macro final _children: Array<anyparse.query.QueryNode> = []),
			(macro final _typeSlot: Array<anyparse.query.QueryNode> = [])
		];
		for (i in 0...branch.children.length) for (e in descend(branch.children[i], ident(argNames[i]), '_children', TYPE_SLOT_LOCAL, 0))
			body.push(e);
		final nameExpr: Expr = firstNonNullName(
			[ for (i in 0...branch.children.length) nameOfValue(branch.children[i], ident(argNames[i])) ]
		);
		final typeArgs: Expr = ctorTypeArgCount(branch, argNames);
		final targetExpr: Expr = firstNonNullName(
			[ for (i in 0...branch.children.length) payloadTargetOf(branch.children[i], ident(argNames[i])) ]
		);
		body.push(macro into.push(new anyparse.query.QueryNode(
			$v{ctor}, $nameExpr, anyparse.query.QueryWalkSupport.orderBySpan(_children), _span,
			anyparse.query.QueryWalkSupport.first(_typeSlot), $typeArgs, $targetExpr
		)));
		return { values: [pattern], expr: block(body) };
	}

	/**
	 * Body of `_walk<Leaf>S` for a `Seq` rule, in the order the reflective walk
	 * tested these cases: an envelope `node` field makes the struct transparent
	 * on that one field; `@:spanned` makes it an addressable node of its own
	 * `_kind`; otherwise it is transparent and its fields append to the caller's
	 * accumulator.
	 */
	private function lowerWalkSeq(rule: String, node: ShapeNode): Expr {
		final envelope: Null<ShapeNode> = seqField(node, PairedShapeLowering.ENVELOPE_FIELD);
		if (envelope != null)
			return block(descend(envelope, field(ident('v'), PairedShapeLowering.ENVELOPE_FIELD), 'into', TYPE_OUT_PARAM, 0));

		// A transparent Seq forwards the CALLER's slot: `HxVarDecl` materialises no node
		// of its own, so its `type` field belongs to the `VarStmt` / `VarMember` / … ctor
		// node that hosts it.
		if (!isSpanned(node)) {
			final out: Array<Expr> = [ for (child in node.children) for (e in seqFieldDescent(child, 'into', TYPE_OUT_PARAM, null)) e ];
			return block(out);
		}

		final body: Array<Expr> = [
			(macro final _children: Array<anyparse.query.QueryNode> = []),
			(macro final _typeSlot: Array<anyparse.query.QueryNode> = [])
		];
		for (child in node.children)
			for (e in seqFieldDescent(child, '_children', TYPE_SLOT_LOCAL, field(ident('v'), PairedShapeLowering.SPAN_FIELD))) body.push(e);
		final nameExpr: Expr = call(nameFnName(rule), [ident('v')]);
		final typeArgs: Expr = seqTypeArgCount(node, ident('v')) ?? macro 0;
		final targetExpr: Expr = seqTargetOf(node, ident('v')) ?? macro null;
		body.push(macro into.push(new anyparse.query.QueryNode(
			v._kind, $nameExpr, anyparse.query.QueryWalkSupport.orderBySpan(_children), v._span,
			anyparse.query.QueryWalkSupport.first(_typeSlot), $typeArgs, $targetExpr
		)));
		return block(body);
	}

	/**
	 * Descend one `Seq` FIELD. The `name` slot is the node's display name, never
	 * a child. A `type` slot is a name-slot leaf and is skipped - except an
	 * `HxType.Anon`, whose body hosts declarations, except under
	 * `withTypeRefs`, where the skipped type is surfaced as `TypeRef` nodes,
	 * except a slot the grammar tagged `@:queryTypeRef`, which surfaces
	 * those same `TypeRef` nodes unconditionally (see `QUERY_TYPE_REF_META`),
	 * and except a slot tagged `@:queryType`, which is WALKED like any ordinary
	 * field in the default tree (see `QUERY_TYPE_META`).
	 */
	private function seqFieldDescent(child: ShapeNode, intoName: String, typeOutName: String, fallbackSpan: Null<Expr>): Array<Expr> {
		final name: String = fieldNameOf(child);
		if (name == PairedShapeLowering.NAME_FIELD && isStringSlot(child)) return [];
		final access: Expr = field(ident('v'), name);
		if (name != PairedShapeLowering.TYPE_FIELD) {
			final walked: Array<Expr> = descend(child, access, intoName, typeOutName, 0);
			if (!child.hasMeta(QUERY_TYPE_SLOT_META)) return walked;
			if (!isOptional(child)) return walked.concat(typeSlotFill(child, access, typeOutName));
			final fill: Expr = block(typeSlotFill(child, ident('_ty'), typeOutName));
			return walked.concat([
				block([
					{ expr: EVars([{ name: '_ty', type: null, expr: access }]), pos: Context.currentPos() },
					macro if (_ty != null) $fill
				])
			]);
		}

		final ref: Null<String> = refOf(child);
		// A `Null<HxType>` slot is bound to a local first: the switch below must
		// not run on null (`case _` does not match it), and the reflective
		// version reached `isLeafValue(null)` and did nothing.
		final optional: Bool = isOptional(child);
		final value: Expr = optional ? ident('_ty') : access;

		final walkArm: Expr = block(descendCore(child, value, intoName, typeOutName, 0));
		final refsAware: Expr = typeFieldArm(child, ref, value, intoName, typeOutName, fallbackSpan ?? macro null);

		// `@:queryType` moves the DEFAULT tree only. Under `withTypeRefs` the arm
		// is the unchanged one, so `parseFileTypeRefs` - and every consumer keyed
		// on its flat `TypeRef` kind: `uses`, `blast`, `mentions`, `CrossRename`,
		// `MoveSymbol`, `Naming`, `UnusedImport` - sees a byte-identical tree.
		final core: Expr = if (child.hasMeta(QUERY_TYPE_META))
			macro if (withTypeRefs)
				$refsAware
			else
				$walkArm;
		else if (child.hasMeta(QUERY_TYPE_SLOT_META))
			// The slot is filled from a walk of its own, so the pre-existing arm's
			// contribution to `into` stays exactly what it was.
			block([refsAware].concat(typeSlotFill(child, value, typeOutName)));
		else
			refsAware;

		return optional ? [
			block([
				{ expr: EVars([{ name: '_ty', type: null, expr: access }]), pos: Context.currentPos() },
				macro if (_ty != null) $core
			])
		] : [core];
	}

	/**
	 * The pre-`@:queryType` arm of a `type` field holding `value`: a decl host (`Anon`) is walked, anything else is
	 * skipped, its names going to the type-ref tree only. Where the rule has an operand-chain ctor (`A & B`), each
	 * operand is that value in turn, so a decl host among the operands is still descended and the chain itself
	 * projects no node here.
	 */
	private function typeFieldArm(
		child: ShapeNode, ref: Null<String>, value: Expr, intoName: String, typeOutName: String, fallback: Expr
	): Expr {
		function skipOf(subject: Expr): Expr {
			final refsCall: Expr = ref != null && _typeRefRules.contains(ref)
				? call(typeRefsFnName(ref), [subject, ident(intoName), fallback])
				: macro {};
			return child.hasMeta(QUERY_TYPE_REF_META) ? refsCall : macro if (withTypeRefs) $refsCall;
		}
		if (ref == null || !altHasCtor(ref, ANON_CTOR)) return skipOf(value);
		final chain: Null<String> = operandChainCtor(ref);
		final subject: Expr = chain == null ? value : ident('_operand');
		final anonPattern: Expr = ctorPattern(ref, ANON_CTOR, [ for (_ in 0...ctorArity(ref, ANON_CTOR)) '_' ]);
		final cases: Array<Case> = [{
			values: [anonPattern],
			expr: block(descendCore(child, subject, intoName, typeOutName, 0))
		}];
		if (chain != null) cases.push({
			values: [ctorPattern(ref, chain, ['_l', '_r'])],
			expr: macro {
				_operandWalk(_l);
				_operandWalk(_r);
			}
		});
		cases.push({ values: [macro _], expr: skipOf(subject) });
		final arms: Expr = { expr: ESwitch(subject, cases, null), pos: Context.currentPos() };
		if (chain == null) return arms;
		final operandCT: ComplexType = pairedComplexType(ref);
		return macro {
			function _operandWalk(_operand: $operandCT): Void $arms;
			_operandWalk($value);
		};
	}

	/** The ctor of `rule` carrying `@:fmt(operandChain)`, whose tree is one flat chain of operands, or null. */
	private function operandChainCtor(rule: String): Null<String> {
		return PrattMeta.operandChainBranch(_shape.rules.get(rule))?.annotations.get(AnnotationKeys.BASE_CTOR);
	}

	/**
	 * Fill the enclosing node's `QueryNode.type` slot from `value`: a walk of its own, in the
	 * DEFAULT mode, whose first node lands in the slot; the node's children do not change. The
	 * slot is a DEFAULT-tree projection: `parseFileTypeRefs` answers with its flat `TypeRef` run
	 * and its consumers never read the slot, so filling it there would only cost a second walk of
	 * every annotation and print twice.
	 */
	private function typeSlotFill(child: ShapeNode, value: Expr, typeOutName: String): Array<Expr> {
		final slotWalk: Expr = block(descendCore(child, value, TYPE_SLOT_OWN_LOCAL, TYPE_SLOT_OWN_LOCAL, 0));
		return [
			macro if (!withTypeRefs) {
				final _typeSlotOwn: Array<anyparse.query.QueryNode> = [];
				final withTypeRefs: Bool = false;
				$slotWalk;
				if (_typeSlotOwn.length > 0) $i{typeOutName}.push(_typeSlotOwn[0]);
			}
		];
	}

	/**
	 * Descend one value into `intoName`, guarding an optional field and looping
	 * a `Star`. A Terminal contributes nothing - it is a primitive leaf.
	 * `depth` keeps nested `Star` loop variables from colliding.
	 */
	private function descend(child: ShapeNode, access: Expr, intoName: String, typeOutName: String, depth: Int): Array<Expr> {
		final inner: Array<Expr> = descendCore(child, access, intoName, typeOutName, depth);
		if (inner.length == 0 || !isOptional(child)) return inner;
		final local: String = '_o$depth';
		final guarded: Array<Expr> = descendCore(child, ident(local), intoName, typeOutName, depth);
		return [
			block([
				{ expr: EVars([{ name: local, type: null, expr: access }]), pos: Context.currentPos() },
				macro if ($i{local} != null) $e{block(guarded)}
			])
		];
	}

	/**
	 * `_nameOf` of one value, or null when the value can never carry a name. A
	 * `Star` never can: the reflective `extractName` fell through its `TClass`
	 * arm and returned null for an array, so a repeated field is not a name slot.
	 */
	private function nameOfValue(child: ShapeNode, access: Expr): Null<Expr> {
		final ref: Null<String> = refOf(child);
		// A `Bool` payload is the one primitive whose VALUE is the whole content of
		// its node: `BoolLit(true)` and `BoolLit(false)` project the same kind, no
		// children and no span text, so without a name every consumer comparing
		// projected shape — `RefactorSupport.structurallyEqual`, and through it the
		// pattern matcher's leaf test and its reused-metavariable check — reports
		// `true` and `false` as the same node. Rendered as the canonical spelling
		// rather than the source slice: a name only has to DISCRIMINATE, and the
		// walker has the decoded value, not the tokens.
		if (ref == null) return isBoolShape(child) ? macro ($access ? 'true' : 'false') : null;
		return if (isStringTerminal(ref))
			macro ($access: String)
		else if (isTerminalRule(ref))
			null
		else
			call(nameFnName(ref), [access]);
	}

	/** Fold candidate name expressions into `a ?? b ?? ... ?? null`, dropping the ones that can never yield a name. */
	private function firstNonNullName(candidates: Array<Null<Expr>>): Expr {
		var out: Expr = macro null;
		var i: Int = candidates.length - 1;
		while (i >= 0) {
			final c: Null<Expr> = candidates[i];
			if (c != null) out = macro $c ?? $out;
			i--;
		}
		return out;
	}

	// ---------------- _nameOf lowering ----------------

	/**
	 * Body of `_nameOf<Leaf>S` - the typed form of the reflective `extractName`,
	 * with its slot priority preserved exactly:
	 *
	 *  1. A `Seq`'s `name` / `type` / `varName` field, in that order, but ONLY
	 *     when that field is a String (a `type` holding an `HxType` is not one,
	 *     and the reflective version fell through on it).
	 *  2. Otherwise the FIRST present of `param` / `node` / `fn`, whose result is
	 *     returned even when null - the reflective version returned rather than
	 *     falling through, and later slots were never consulted.
	 *  3. For an `Alt`, only the single-Ref wrapper ctors `Optional` / `Plain`
	 *     surface a name; every other ctor is null, because a general recurse
	 *     would leak names onto non-decl nodes.
	 */
	private function lowerName(rule: String, node: ShapeNode): Expr {
		return switch node.kind {
			case Seq: lowerNameSeq(node);
			case Alt:
				final cases: Array<Case> = [ for (branch in node.children) nameCase(rule, branch) ];
				block([
					{ expr: ESwitch(ident('v'), cases, null), pos: Context.currentPos() },
					macro return null
				]);
			case Ref:
				final n: Null<Expr> = nameOfValue(node, ident('v'));
				n == null ? macro return null : macro return $n;
			case Star, Terminal, Opt: macro return null;
		};
	}

	private function lowerNameSeq(node: ShapeNode): Expr {
		final out: Array<Expr> = [];
		// A field the grammar TAGS as the name names the node whatever the field is called — a JSON object
		// entry is named by its `key`. Positive: the tag is the whole criterion, and a tagged field that is
		// no String cannot be a name, so it stops the build rather than being skipped.
		final tagged: Null<ShapeNode> = node.children.find(f -> f.hasMeta(QUERY_NAME_META));
		if (tagged != null) {
			if (!isStringSlot(tagged)) Context.error('@:queryName field "${fieldNameOf(tagged)}" is not a String', Context.currentPos());
			final named: Expr = field(ident('v'), fieldNameOf(tagged));
			return macro return ($named: String);
		}
		for (slot in NAME_STRING_SLOTS) {
			final f: Null<ShapeNode> = seqField(node, slot);
			if (f == null || !isStringSlot(f)) continue;
			final access: Expr = field(ident('v'), slot);
			out.push(macro if ($access != null) return ($access: String));
		}
		for (slot in NAME_UNWRAP_SLOTS) {
			final f: Null<ShapeNode> = seqField(node, slot);
			if (f == null) continue;
			final access: Expr = field(ident('v'), slot);
			final n: Null<Expr> = nameOfValue(f, access);
			// The reflective version RETURNED here, so only the first present
			// unwrap slot is ever consulted - later ones stay unreachable.
			out.push(n == null ? macro return null : isOptional(f) ? macro return $access == null ? null : $n : macro return $n);
			break;
		}
		out.push(macro return null);
		return block(out);
	}

	/**
	 * The `@:queryTarget` field of the `Seq` `node` read off `owner`, or null when no field carries the tag. A tagged
	 * field that is no String cannot be a path, so it stops the build rather than being skipped.
	 */
	private function seqTargetOf(node: ShapeNode, owner: Expr): Null<Expr> {
		final tagged: Null<ShapeNode> = node.children.find(f -> f.hasMeta(QUERY_TARGET_META));
		if (tagged == null) return null;
		if (!isStringSlot(tagged)) Context.error('@:queryTarget field "${fieldNameOf(tagged)}" is not a String', Context.currentPos());
		final value: Expr = field(owner, fieldNameOf(tagged));
		return macro ($value: Null<String>);
	}

	/** The `@:queryTarget` path of a ctor operand whose payload is a `Seq` struct, or null when it carries none. */
	private function payloadTargetOf(child: ShapeNode, access: Expr): Null<Expr> {
		final ref: Null<String> = refOf(child);
		final rule: Null<ShapeNode> = ref == null ? null : _shape.rules.get(ref);
		if (rule == null || rule.kind != Seq) return null;
		final target: Null<Expr> = seqTargetOf(rule, access);
		return target == null || !isOptional(child) ? target : macro $access == null ? null : $target;
	}

	/** Whether the `Seq` field `f` holds a String — a `Ref` to a String terminal, or an inline String terminal. */
	private function isStringSlot(f: ShapeNode): Bool {
		final ref: Null<String> = refOf(f);
		return ref != null ? isStringTerminal(ref) : f.kind == Terminal && isStringShape(f);
	}

	/** `case Ctor(...): return <first non-null arg name>;` for a wrapper ctor, `case Ctor(...):` (fall to null) otherwise. */
	private function nameCase(rule: String, branch: ShapeNode): Case {
		final ctor: String = branch.annotations[AnnotationKeys.BASE_CTOR];
		final argNames: Array<String> = [ for (i in 0...branch.children.length) '_a$i' ];
		final pattern: Expr = ctorPattern(rule, ctor, NAME_UNWRAP_CTORS.contains(ctor) ? argNames : [ for (_ in argNames) '_' ]);
		if (!NAME_UNWRAP_CTORS.contains(ctor)) return { values: [pattern], expr: macro {} };
		final nameExpr: Expr = firstNonNullName(
			[ for (i in 0...branch.children.length) nameOfValue(branch.children[i], ident(argNames[i])) ]
		);
		return { values: [pattern], expr: macro return $nameExpr };
	}

	/** Whether an inline (unnamed) Terminal field's primitive is `String`. */
	// ---------------- _typeRefs lowering ----------------

	/**
	 * Body of `_typeRefs<Leaf>S` - the `parseFileTypeRefs` projection. Surfaces
	 * every nominal type name inside a type value as a `TypeRef` node so
	 * `apq uses` can see it. `Anon` recurses here like any other ctor: the
	 * decl-host descent in `_walk` reaches an anon only when the anon IS the
	 * value of a `type` slot, so one nested inside a type expression
	 * (`Array<{ f: T }>`, `{ f: T } -> Void`, `?{ f: T }`) arrives here — and
	 * skipping it dropped the whole struct, with every nominal name in it.
	 */
	private function lowerTypeRefs(rule: String, node: ShapeNode): Expr {
		return switch node.kind {
			case Alt:
				{
					expr: ESwitch(ident('v'), [ for (branch in node.children) typeRefsCase(rule, branch) ], null),
					pos: Context.currentPos()
				};
			case Seq:
				// `_s` is the span the recursion passes down; outside an Alt ctor
				// there is no own span, so the caller's fallback carries through.
				final bind: Expr = macro final _s: Null<anyparse.runtime.Span> = fallbackSpan;
				final envelope: Null<ShapeNode> = seqField(node, PairedShapeLowering.ENVELOPE_FIELD);
				if (envelope != null)
					return block([bind].concat(typeRefsDescend(envelope, field(ident('v'), PairedShapeLowering.ENVELOPE_FIELD), 0)));
				final out: Array<Expr> = [bind];
				for (child in node.children)
					if (fieldNameOf(child) != PairedShapeLowering.NAME_FIELD)
						for (e in typeRefsDescend(child, field(ident('v'), fieldNameOf(child)), 0)) out.push(e);
				block(out);
			case Star:
				block(
					[(macro final _s: Null<anyparse.runtime.Span> = fallbackSpan)].concat(typeRefsDescend(node.children[0], ident('v'), 0))
				);
			case Ref: block([(macro final _s: Null<anyparse.runtime.Span> = fallbackSpan)].concat(typeRefsDescend(node, ident('v'), 0)));
			case Terminal, Opt: macro {};
		};
	}

	/**
	 * One ctor arm of `_typeRefs`. On a rule that fronts a `type` slot,
	 * `Named` / `DollarType` emit the `TypeRef` for their head operand and
	 * then recurse it for nested type parameters; on any deeper rule those
	 * ctor names mean something else and recurse like any other operand.
	 * every other ctor, `Anon` included, just recurses its operands.
	 * The ctor's own `_span` is the node position, replacing the
	 * caller's `fallbackSpan`.
	 */
	private function typeRefsCase(rule: String, branch: ShapeNode): Case {
		final ctor: String = branch.annotations[AnnotationKeys.BASE_CTOR];
		final argNames: Array<String> = [ for (i in 0...branch.children.length) '_a$i' ];

		final pattern: Expr = ctorPattern(rule, ctor, argNames);
		final body: Array<Expr> = [];
		if (TYPE_REF_NAME_CTORS.contains(ctor) && _typeRefSeeds.contains(rule)) {
			// Only the FIRST operand is the name head; the reflective version
			// broke out of its loop after it.
			if (branch.children.length > 0) {
				final head: ShapeNode = branch.children[0];
				final access: Expr = ident(argNames[0]);
				final n: Null<Expr> = nameOfValue(head, access);
				if (n != null) body.push(macro {
					final _nm: Null<String> = $n;
					if (_nm != null) into.push(new anyparse.query.QueryNode($v{TYPE_REF_KIND}, _nm, [], _span));
				});
				for (e in typeRefsDescend(head, access, 0)) body.push(e);
			}
		} else {
			for (i in 0...branch.children.length) for (e in typeRefsDescend(branch.children[i], ident(argNames[i]), 0)) body.push(e);
		}

		return body.length == 0
			? { values: [pattern], expr: macro {} }
			: { values: [pattern], expr: block([macro final _s: anyparse.runtime.Span = _span].concat(body)) };
	}

	/** Recurse one value for nested type refs, guarding optionality and looping arrays. */
	private function typeRefsDescend(child: ShapeNode, access: Expr, depth: Int): Array<Expr> {
		final inner: Array<Expr> = typeRefsDescendCore(child, access, depth);
		if (inner.length == 0 || !isOptional(child)) return inner;
		final local: String = '_t$depth';
		final guarded: Array<Expr> = typeRefsDescendCore(child, ident(local), depth);
		return [
			block([
				{ expr: EVars([{ name: local, type: null, expr: access }]), pos: Context.currentPos() },
				macro if ($i{local} != null) $e{block(guarded)}
			])
		];
	}

	/** Every named rule a node's own children reference directly (through `Star` elements too), Terminals excluded. */
	private function reachableRules(node: ShapeNode): Array<String> {
		final out: Array<String> = [];
		inline function visit(n: ShapeNode): Void {
			final target: ShapeNode = n.kind == Star && n.children.length > 0 ? n.children[0] : n;
			final ref: Null<String> = refOf(target);
			if (ref != null && !isTerminalRule(ref) && !out.contains(ref)) out.push(ref);
		}
		for (child in node.children) {
			visit(child);
			for (arg in child.children) visit(arg);
		}
		return out;
	}

	/**
	 * Every rule name the fields (or ctor args) of `node` reference DIRECTLY, Terminals
	 * INCLUDED - the one difference from `reachableRules`, which drops them because its
	 * consumer emits functions and a Terminal gets none. A derivation asking "does this
	 * production reach a MARKED terminal" needs precisely the names that one throws away.
	 */
	private function fieldRuleRefs(node: ShapeNode): Array<String> {
		final out: Array<String> = [];
		inline function visit(n: ShapeNode): Void {
			final target: ShapeNode = (n.kind == Star || n.kind == Opt) && n.children.length > 0 ? n.children[0] : n;
			final ref: Null<String> = refOf(target);
			if (ref != null && !out.contains(ref)) out.push(ref);
		}
		for (child in node.children) visit(child);
		return out;
	}

	/**
	 * Whether `rule`'s own production reaches one of `seeds`, stopping at every `Alt`.
	 *
	 * An `Alt` is a DISPATCH point, not a container: each of its ctors materialises its own
	 * node and is classified on its own, so letting a ctor's verdict flow up into every
	 * production that can hold the enum is what turns this into the closure that was tried
	 * and rejected - seeding on the raw terminals and closing over type MENTIONS reaches
	 * nearly every module of the Haxe package. Stopping at the dispatch point keeps the answer
	 * to the
	 * question every consumer actually asks: which bytes does THIS node's own span leave
	 * unmodelled.
	 */
	private function reachesCondSeed(rule: String, seeds: Array<String>, seen: Array<String>): Bool {
		if (seeds.contains(rule)) return true;
		if (seen.contains(rule)) return false;
		seen.push(rule);
		final node: Null<ShapeNode> = _shape.rules.get(rule);
		if (node == null || node.kind == Alt || node.kind == Terminal) return false;
		return fieldRuleRefs(node).exists(ref -> reachesCondSeed(ref, seeds, seen));
	}

	/** The Terminal rules the grammar tagged with `meta` - one derivation's seed set. */
	private function condSeedRules(meta: String): Array<String> {
		final out: Array<String> = [];
		for (rule in sortedRuleNames()) {
			final node: Null<ShapeNode> = _shape.rules.get(rule);
			if (node != null && node.kind == Terminal && node.hasMeta(meta)) out.push(rule);
		}
		return out;
	}

	/**
	 * Visit every node kind `lowerWalk` materialises a `QueryNode` for, once per DECLARING
	 * rule - one call per `Alt` ctor and one per `@:spanned` `Seq`, which are exactly those
	 * shapes. `visit` receives the node that DECIDES the kind (the `Alt` branch, or the
	 * `@:spanned` `Seq` rule itself) beside the kind name, so a caller can filter on the
	 * declaring node's own fields. A transparent `Seq` contributes its fields to the enclosing
	 * node instead and is deliberately not visited.
	 *
	 * Two rules may declare the SAME kind - `Public` is a ctor of all three modifier enums -
	 * and the visitor sees each declaration, so a caller counting visits per kind reads how
	 * AMBIGUOUS the spelling is. That is what a `RefShape` kind set cannot express: it names a
	 * spelling, never the rule that owns it.
	 */
	private function eachProjectedKind(visit: (declaring: ShapeNode, kind: Null<String>) -> Void): Void {
		for (rule in sortedRuleNames()) {
			final node: Null<ShapeNode> = _shape.rules.get(rule);
			if (node == null) continue;
			switch node.kind {
				case Alt:
					for (branch in node.children) if (!branch.hasMeta(QUERY_TRANSPARENT_META))
						visit(branch, branch.annotations[AnnotationKeys.BASE_CTOR]);
				case Seq:
					if (isSpanned(node)) visit(node, node.readMetaString(PairedShapeLowering.SPANNED_META));
				case Terminal:
					if (node.hasMeta(anyparse.macro.strategy.Deferred.DRAIN_META)) visit(node, DEFERRED_BODY_KIND);
				case _:
			}
		}
	}

	/** The sorted, deduplicated projected kinds whose declaring node `accept` admits. */
	private function collectKinds(accept: ShapeNode -> Bool): Array<String> {
		final out: Array<String> = [];
		eachProjectedKind((declaring, kind) -> if (kind != null && !out.contains(kind) && accept(declaring)) out.push(kind));
		out.sort(Reflect.compare);
		return out;
	}

	/** Every projected node kind whose own production reaches one of `seeds`. */
	private function condKindsReaching(seeds: Array<String>): Array<String> {
		return collectKinds(declaring -> fieldRuleRefs(declaring).exists(ref -> reachesCondSeed(ref, seeds, [])));
	}

	/**
	 * Every node kind the generated walker can project - this grammar's whole
	 * `QueryNode.kind` vocabulary.
	 *
	 * `Address.unknownSelectorKinds` reads it to tell a `--select` typed against the wrong vocabulary
	 * from one that merely matches nothing here. It is also the PROJECTED half of the differential that
	 * answers whether a kind name a plugin's `RefShape` declares is a name its own parser ever
	 * emits: a stale entry there fails OPEN - the query silently does not see the node - and no
	 * build error can catch it, because every kind set is an `Array<String>`.
	 */
	private function projectedKinds(): Array<String> {
		final out: Array<String> = collectKinds(_ -> true);
		if (_typeRefSeeds.length > 0 && !out.contains(TYPE_REF_KIND)) {
			out.push(TYPE_REF_KIND);
			out.sort(Reflect.compare);
		}
		return out;
	}

	/**
	 * The projected kinds MORE THAN ONE grammar rule declares - `Conditional`, the modifier
	 * ctors the three modifier enums share, `Required` / `Optional` across the parameter enums.
	 *
	 * A `RefShape` kind set carries no rule qualifier, so naming one of these admits every
	 * rule's spelling of it at once. `HxArrowParam.Named` collided with the type-level `Named`
	 * exactly that way and made `uses` / `rename` read an arrow-parameter LABEL as a type.
	 */
	private function ambiguousProjectedKinds(): Array<String> {
		final counts: Map<String, Int> = [];
		eachProjectedKind((_, kind) -> if (kind != null) counts[kind] = (counts[kind] ?? 0) + 1);
		final out: Array<String> = [ for (kind => n in counts) if (n > 1) kind ];
		out.sort(Reflect.compare);
		return out;
	}

	/**
	 * The `typeArgCount` of the node a ctor arm forms: the `@:queryTypeArgs` field of a TRANSPARENT
	 * `Seq` argument — whose fields' nodes are this node's children — or 0.
	 */
	private function ctorTypeArgCount(branch: ShapeNode, argNames: Array<String>): Expr {
		for (i in 0...branch.children.length) {
			final ref: Null<String> = refOf(branch.children[i]);
			final rule: Null<ShapeNode> = ref == null ? null : _shape.rules.get(ref);
			if (rule == null || rule.kind != Seq || isSpanned(rule) || seqField(rule, PairedShapeLowering.ENVELOPE_FIELD) != null) continue;
			final count: Null<Expr> = seqTypeArgCount(rule, ident(argNames[i]));
			if (count != null) return count;
		}
		return macro 0;
	}

	/** The element count of `rule`'s `@:queryTypeArgs` field read off `owner`, or null when it has none. */
	private function seqTypeArgCount(rule: ShapeNode, owner: Expr): Null<Expr> {
		final tagged: Null<ShapeNode> = rule.children.find(f -> f.hasMeta(QUERY_TYPE_ARGS_META));
		if (tagged == null) return null;
		final access: Expr = field(owner, fieldNameOf(tagged));
		return isOptional(tagged) ? macro ($access == null ? 0 : $access.length) : macro $access.length;
	}

	/** Generated walk-function name for a rule type path (`anyparse.grammar.haxe.expr.HxExpr` to `_walkHxExprS`). */
	public static inline function walkFnName(typePath: String): String {
		return '_walk${simpleName(typePath)}S';
	}

	/** Generated name-resolution function name for a rule type path. */
	public static inline function nameFnName(typePath: String): String {
		return '_nameOf${simpleName(typePath)}S';
	}

	/** Generated type-ref projection function name for a rule type path. */
	public static inline function typeRefsFnName(typePath: String): String {
		return '_typeRefs${simpleName(typePath)}S';
	}

}
#end
