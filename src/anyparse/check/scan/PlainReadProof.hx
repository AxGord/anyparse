package anyparse.check.scan;

import anyparse.check.scan.PurityScan.PurityCtx;
import anyparse.query.BinderScan;
import anyparse.query.CasePatterns;
import anyparse.query.CaseSlotTypes;
import anyparse.query.MemberKinds;
import anyparse.query.PatternNameScope;
import anyparse.query.RefactorSupport;
import anyparse.query.SymbolIndex;
import anyparse.query.TreePath;
import anyparse.query.TypeInfoProvider;
import anyparse.query.TypeResolver;

/** The `RefShape` kinds the plain-read proof reads. */
typedef PlainReadSeams = {

	final fieldAccessKind: String;
	final selfText: Null<String>;
	final opaqueKinds: Array<String>;
	final localDeclKinds: Array<String>;
	final paramKinds: Array<String>;
	final scopeKinds: Array<String>;

	/**
	 * The member kinds that project a PHYSICAL field: the field-root
	 * proof's whitelist, empty when the grammar names no extern modifier.
	 */
	final fieldDeclKinds: Array<String>;

	/** The extern-modifier node kind, a preceding sibling of the type it marks: an extern host refuses the field-root proof. */
	final externKind: Null<String>;

};

/** One type declaration's lexical extent: the span it covers, the node hosting its members, and whether `extern` marks it. */
typedef TypeScope = { var span: Span; var host: QueryNode; var isExtern: Bool; }

/**
 * The one answer to "is a second read of this value unobservable": a rewrite that turns one read of a value into
 * two (or two into one) asks it, so a property getter is never run a different number of times. Proven only for
 * the self reference, a bound local, parameter, loop binder or decided case capture, an own physical field of a
 * non-extern type, and a `.field` chain over one of those whose every step the resolution index proves a plain
 * member, the root typed as written or as the typer binds it. Everything else refuses.
 */
@:nullSafety(Strict) final class PlainReadProof {

	/** The proof's seams, or null for a grammar with no field-access kind. */
	public static function seamsOf(shape: RefShape): Null<PlainReadSeams> {
		final fieldAccessKind: Null<String> = shape.fieldAccessKind;
		return fieldAccessKind == null ? null : {
			fieldAccessKind: fieldAccessKind,
			selfText: shape.selfReferenceText,
			opaqueKinds: shape.opaqueKinds ?? [],
			localDeclKinds: shape.localDeclKinds ?? [],
			paramKinds: shape.paramKinds ?? [],
			scopeKinds: shape.scopeKinds,
			// The extern gate is what keeps a foreign slot's read out of the field proof, so a
			// grammar that cannot name its extern modifier gets no field roots at all.
			fieldDeclKinds: shape.externModifierKind == null ? [] : shape.fieldDeclKinds ?? [],
			externKind: shape.externModifierKind
		};
	}

	/**
	 * The proof over one parsed file: whether a second read of the node it is given is unobservable. `index` is asked
	 * only for a `.field` step, `file` names where `source` is read from (a lambda parameter's type comes from a function
	 * type read there); a grammar without the seams proves nothing.
	 */
	public static function prover(
		tree: QueryNode, source: String, file: String, plugin: GrammarPlugin, index: () -> Null<SymbolIndex>
	): QueryNode -> Bool {
		final shape: RefShape = plugin.refShape();
		final seams: Null<PlainReadSeams> = seamsOf(shape);
		if (seams == null) return _ -> false;
		final s: PlainReadSeams = seams;
		final bindings: Array<{ name: String, scope: Span, declEnd: Int }> = bindingsOf(tree, s);
		final declaredTypes: () -> Map<Int, String> = TypeResolver.memoizedDeclaredTypeSources(plugin, source);
		final purity: () -> Null<PurityCtx> = PurityScan.lazyContextOf(plugin, source, tree, index, file);
		// A receiver whose binding writes no type is typed as the program binds it: `PurityScan` answers that step.
		final plainRead: QueryNode -> Bool = subject -> {
			final resolved: Null<SymbolIndex> = index();
			if (resolved == null) return false;
			if (TypeResolver.isPlainFieldRead(subject, tree, shape, declaredTypes(), resolved)) return true;
			final ctx: Null<PurityCtx> = purity();
			return ctx != null && PurityScan.readsPlainField(subject, ctx);
		};
		final fieldOk: (String, Span) -> Bool = fieldProver(tree, source, plugin, s, false);
		final binderKinds: Array<String> = BinderScan.binderKinds(shape);
		final capture: QueryNode -> Bool = captureProver(tree, source, file, plugin, index);
		final binder: (String, Span) -> Bool = resolvedToBinder.bind(_, _, tree, shape, binderKinds, capture);
		return subject -> acceptedReceiver(subject, bindings, fieldOk, binder, plainRead, s);
	}

	/**
	 * The write-side twin of `prover`: whether storing into the node it is given, and reading it, run no accessor. Proven
	 * only for a bound local or parameter and for an own physical field of a non-extern type with neither a getter nor a
	 * setter, written bare or through the self reference; everything else refuses.
	 */
	public static function storeProver(tree: QueryNode, source: String, plugin: GrammarPlugin): QueryNode -> Bool {
		final seams: Null<PlainReadSeams> = seamsOf(plugin.refShape());
		return seams == null ? _ -> false : storeProof(tree, source, plugin, seams);
	}

	/**
	 * Whether `subject` is a receiver whose double read is provably free: the self reference
	 * (a keyword, never an accessor), a local / param binding whose scope encloses it and
	 * that lexically precedes it, a binder the scope resolver places (`binder`: a loop binder, a decided
	 * case capture), or a field `fieldOk` proves physical.
	 *
	 * A one-step `<root>.<field>` path reads BOTH parts twice, so it needs both proofs: `root`
	 * accepted on its own terms, and `plainRead` — the resolution index proving the step itself
	 * resolves to a physical member rather than a property whose read runs a getter.
	 */
	private static function acceptedReceiver(
		subject: QueryNode, bindings: Array<{ name: String, scope: Span, declEnd: Int }>, fieldOk: (String, Span) -> Bool,
		binder: (String, Span) -> Bool, plainRead: QueryNode -> Bool, s: PlainReadSeams
	): Bool {
		if (subject.kind == s.fieldAccessKind)
			return acceptedReceiver(subject.children[0], bindings, fieldOk, binder, plainRead, s) && plainRead(subject);
		final name: Null<String> = subject.name;
		final span: Null<Span> = subject.span;
		return name != null && span != null
			&& (name == s.selfText || boundAt(bindings, name, span) || fieldOk(name, span) || binder(name, span));
	}

	/**
	 * The per-file predicate deciding whether a NON-local receiver named `name` at `span` is a
	 * field whose double read is a provable no-op: it must be a PHYSICAL `var` / `final`
	 * (`fieldDeclKinds`) with no read accessor, declared directly by the type declaration that
	 * lexically encloses the use.
	 *
	 * A Haxe field cannot be redeclared by a subtype, and property accessors resolve from the
	 * STATIC type — so a plain field stays plain at every use of the declaring type. That, and only
	 * that, is what makes `if (f != null) f.m()` (two reads) and `f?.m()` (one) the same
	 * observation. Everything unproven refuses: a get-accessor property (`(get, …)` / `dynamic`,
	 * whose read RUNS code), a member of any other kind (a method value), a name the enclosing type
	 * does not itself declare (an inherited member, a static import, an out-of-scope local — none of
	 * which this proof can see), an EXTERN host (a foreign slot whose read may run host code), and a
	 * grammar with no accessor information at all (`TypeInfoProvider` absent — every property would
	 * then read as plain) or no extern modifier to name (`readSeams` empties `fieldDeclKinds`).
	 *
	 * Coverage is deliberately the enclosing type's OWN members. A resolution index that can prove
	 * the same facts about an INHERITED member widens this predicate without changing any caller —
	 * but the extern gate MUST move with it: `collectTypeScopes` reads only this file, so an
	 * inherited field whose declaring type is an `extern` class in another module would pass a gate
	 * that never saw it.
	 */
	private static function fieldProver(
		tree: QueryNode, source: String, plugin: GrammarPlugin, s: PlainReadSeams, stores: Bool
	): (String, Span) -> Bool {
		final provider: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
		if (provider == null || s.fieldDeclKinds.length == 0) return (_, _) -> false;
		final getters: Map<Int, Bool> = provider.propertyAccessors(source);
		final setters: Map<Int, Bool> = stores ? provider.propertyWriteAccessors(source) : [];
		final runsCode: Int -> Bool = from -> getters[from] == true || setters[from] == true;
		final scopes: Array<TypeScope> = [];
		collectTypeScopes(tree, false, s, scopes);
		return (name, span) -> {
			final host: Null<TypeScope> = innermostScope(scopes, span);
			return host != null && !host.isExtern && declaresPlainField(host.host, name, runsCode, s);
		};
	}

	/**
	 * Whether the scope resolver binds the bare `name` read at `span` to a named binder (`BinderScan.binderKinds`: a loop
	 * binder, a key-value value binder) or to a pattern identifier `capture` proves a capture (the resolver records a
	 * capture's declaration as that identifier), the bindings the scope walk of `collectBindings` does not see.
	 */
	private static function resolvedToBinder(
		name: String, span: Span, tree: QueryNode, shape: RefShape, binderKinds: Array<String>, capture: QueryNode -> Bool
	): Bool {
		final node: Null<QueryNode> = TypeResolver.resolveBindingHit(name, span, tree, shape)?.bindingNode;
		return node != null && (binderKinds.contains(node.kind) || (node.kind == shape.identKind && capture(node)));
	}

	/**
	 * Whether a pattern identifier is a PROVEN capture of its arm (`CasePatterns.provesCaptureAt`): a bare name one file
	 * cannot tell from a constant it compares against may read a property. The name scope and the slot types are built
	 * on the first ask; a null index leaves only the proofs the file alone gives.
	 */
	private static function captureProver(
		tree: QueryNode, source: String, file: String, plugin: GrammarPlugin, index: () -> Null<SymbolIndex>
	): QueryNode -> Bool {
		final shape: RefShape = plugin.refShape();
		final resolve: QueryNode -> Null<QueryNode> = CasePatternScan.subjectResolver(tree, shape);
		var built: Bool = false;
		var scope: Null<PatternNameScope> = null;
		var slots: Null<CaseSlotTypes> = null;
		return node -> {
			if (!built) {
				built = true;
				final resolved: Null<SymbolIndex> = index();
				final provider: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
				if (resolved != null) {
					scope = PatternNameScope.of(file, tree, plugin, resolved);
					if (provider != null) slots = new CaseSlotTypes(file, source, tree, plugin, provider, resolved);
				}
			}
			final path: Array<QueryNode> = TreePath.pathAround(tree, node) ?? [];
			var at: Int = path.length - 1;
			while (at > 0 && path[at].kind != shape.caseBranchKind) at--;
			if (at <= 0 || at + 1 >= path.length) return false;
			final switchNode: QueryNode = path[at - 1];
			final plain: QueryNode = path[at + 1];
			final types: Null<CaseSlotTypes> = slots;
			final typedSlot: Null<PatternIdent -> Bool> = types != null && plain.children.length == 1
				? types.slotProof(switchNode, plain.children[0])
				: null;
			return CasePatterns.provesCaptureAt(path[at], switchNode, node, resolve, scope, tree, shape, typedSlot);
		};
	}

	/** The innermost type declaration whose span contains `span`, or null when `span` sits outside every type. */
	private static function innermostScope(scopes: Array<TypeScope>, span: Span): Null<TypeScope> {
		var best: Null<TypeScope> = null;
		for (t in scopes) if (t.span.from <= span.from && span.to <= t.span.to && (best == null || t.span.from >= best.span.from)) best = t;
		return best;
	}

	/**
	 * Every type declaration under `node`, with the span it occupies and whether an extern
	 * modifier precedes it. `pendingExtern` carries an `extern` keyword forward across the
	 * modifier / metadata siblings that may sit between it and the declaration it marks — and
	 * into nested regions, since over-attaching it only ever REFUSES more.
	 */
	private static function collectTypeScopes(node: QueryNode, pendingExtern: Bool, s: PlainReadSeams, out: Array<TypeScope>): Void {
		if (s.opaqueKinds.contains(node.kind)) return;
		var marked: Bool = pendingExtern;
		for (child in node.children) {
			if (child.kind == s.externKind) {
				marked = true;
				continue;
			}
			final decl: Null<TypeDeclMatch> = RefactorSupport.typeDeclOf(child);
			if (decl != null) {
				out.push({ span: decl.fullSpan, host: decl.nameNode, isExtern: marked });
				marked = false;
			}
			collectTypeScopes(child, marked, s, out);
		}
	}

	/**
	 * Whether `host` declares `name` as a physical field whose accessor `runsCode` does not report. A member of that
	 * name whose kind is not a field kind, or that carries such an accessor, REFUSES outright rather than
	 * being ignored — two same-named members cannot both be the receiver, so a single unproven
	 * declaration is enough to lose the proof.
	 */
	private static function declaresPlainField(host: QueryNode, name: String, runsCode: Int -> Bool, s: PlainReadSeams): Bool {
		var proven: Bool = false;
		var refused: Bool = false;
		MemberKinds.eachMemberHost(host, memberHost -> {
			for (child in memberHost.children) if (child.name == name && MemberKinds.isMemberDeclNode(child)) {
				final span: Null<Span> = child.span;
				if (span == null || !s.fieldDeclKinds.contains(child.kind) || runsCode(span.from))
					refused = true;
				else
					proven = true;
			}
		});
		return proven && !refused;
	}

	/**
	 * Walk `node`, tracking the innermost enclosing scope, recording every local
	 * declaration (`localDeclKinds`) and parameter (`paramKinds`) with the span of
	 * its enclosing scope. A reification subtree (`opaqueKinds`) is skipped wholesale.
	 */
	private static function collectBindings(
		node: QueryNode, enclosingScope: Null<QueryNode>, s: PlainReadSeams, out: Array<{ name: String, scope: Span, declEnd: Int }>
	): Void {
		if (s.opaqueKinds.contains(node.kind)) return;
		if (s.localDeclKinds.contains(node.kind) || s.paramKinds.contains(node.kind)) {
			final name: Null<String> = node.name;
			final declSpan: Null<Span> = node.span;
			final scope: Null<Span> = enclosingScope?.span;
			if (name != null && declSpan != null && scope != null) out.push({ name: name, scope: scope, declEnd: declSpan.to });
		}
		final childScope: Null<QueryNode> = s.scopeKinds.contains(node.kind) ? node : enclosingScope;
		for (c in node.children) collectBindings(c, childScope, s, out);
	}

	/** Every local and parameter binding of `tree`, each with the span of its enclosing scope and where its declaration ends. */
	private static function bindingsOf(tree: QueryNode, s: PlainReadSeams): Array<{ name: String, scope: Span, declEnd: Int }> {
		final out: Array<{ name: String, scope: Span, declEnd: Int }> = [];
		collectBindings(tree, null, s, out);
		return out;
	}

	/** Whether a binding named `name` encloses `span` and lexically precedes it, so the name read there is that binding. */
	private static function boundAt(bindings: Array<{ name: String, scope: Span, declEnd: Int }>, name: String, span: Span): Bool {
		return bindings.exists(b -> b.name == name && b.scope.from <= span.from && span.to <= b.scope.to && b.declEnd <= span.from);
	}

	/** `storeProver` over the grammar's seams `s`. */
	private static function storeProof(tree: QueryNode, source: String, plugin: GrammarPlugin, s: PlainReadSeams): QueryNode -> Bool {
		final bindings: Array<{ name: String, scope: Span, declEnd: Int }> = bindingsOf(tree, s);
		final fieldOk: (String, Span) -> Bool = fieldProver(tree, source, plugin, s, true);
		return target -> {
			final selfField: Bool = target.kind == s.fieldAccessKind && target.children.length == 1
				&& target.children[0].name == s.selfText;
			final name: Null<String> = target.name;
			final span: Null<Span> = target.span;
			if (name == null || span == null) return false;
			return selfField
				? fieldOk(name, span)
				: target.kind != s.fieldAccessKind && target.children.length == 0 && (boundAt(bindings, name, span) || fieldOk(name, span));
		};
	}

}
