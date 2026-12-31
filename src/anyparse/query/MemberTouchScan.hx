package anyparse.query;

import anyparse.check.scan.UsingScan;
import anyparse.query.CallGraph.FnDeclaration;
import anyparse.query.CallGraph.FnNode;
import anyparse.query.CallGraphTypes.HeldFile;
import anyparse.query.CompilerFacts.ArgumentFact;
import anyparse.query.CompilerFacts.ExpansionFact;
import anyparse.query.CompilerFacts.FactNode;
import anyparse.query.CompilerFacts.FactPos;
import anyparse.query.CompilerFacts.FieldFact;
import anyparse.query.CompilerFacts.ParamUse;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.MemberReach.ReachAccess;
import anyparse.query.MemberReach.ReachStep;
import anyparse.query.MemberReach.ReachUnknown;
import anyparse.query.NominalTypes.ChainTypeContext;
import anyparse.query.StringFold.StringFoldSupport;
import anyparse.query.SymbolIndex.FileInfo;
import anyparse.query.SymbolIndex.MemberInfo;
import anyparse.query.SymbolIndex.TypeDeclInfo;
import anyparse.query.ValueCarriers.CarryRelation;
import anyparse.query.ValueNameBinding.FieldAlias;
import anyparse.query.ValueNameBinding.ImportedStatic;
import anyparse.runtime.Span;

using Lambda;

/**
 * The methods of the built-in container a value holds that the language resolves to the container itself, never to a
 * static extension: the ones that only READ it and hand out nothing that could change it, and the ones that CHANGE it
 * without letting it go anywhere. Both empty for a value of any other type, whose every method call is a change and an
 * escape (`MemberTouchScan.classify`).
 */
typedef OwnMethods = { final reads: Array<String>; final changes: Array<String>; }

/** A site of a member occurrence. */
typedef Occurrence = { var file: String; var span: Span; }

/**
 * The scan's result: toucher node id -> its touch site, the escape sites,
 * a blind spot in the project, and a touch inside the entry region.
 */
typedef MemberTouches = {

	var touchers: Map<String, Occurrence>;

	/** Toucher id -> a touch it makes on an object other than its own `this` (absent when every touch is on `this`). */
	var notOnSelf: Map<String, Occurrence>;

	var escapes: Array<Occurrence>;
	var hidden: Null<ReachUnknown>;
	var inRegion: Null<ReachStep>;

}

/** What `MemberTouchScan.isFresh` needs to type a method call's receiver: the file's tree and text. */
typedef FreshContext = {

	/** The file `tree` is read from. */
	var file: String;

	var tree: QueryNode;
	var source: String;

	/** Whether a call node of `tree` returns an object nothing else holds; absent, no call but a built-in one is fresh. */
	@:optional
	var call: Null<QueryNode -> Bool>;

}

private typedef Verdict = { var touch: Bool; var escape: Bool; }

/** How the typed accesses of a member in a faceted function are read (`MemberTouchScan.nodeAccesses`). */
private enum TypedTouches {

	/** Through these accesses, each where it runs. */
	Typed(accesses: Array<FieldFact>);

	/** Through the function's syntax: some access is of a shape the facts do not answer for, and its text holds it. */
	BySyntax;

	/** By neither: such an access lies in code no text holds — a build macro's method, an expression macro's expansion. */
	Unread;

}

/** The walk `MemberTouchScan.nodeAccesses` makes over one graph node's bodies, for the member `name` of `declaring`. */
private typedef TouchWalk = {

	final g: CallGraph;
	final node: FnNode;
	final name: String;
	final declaring: String;
	final owners: Array<String>;
	final view: FactsView;

	/** Whether the bodies are a build macro's (`CallGraphFacts.adopted`). */
	final made: Bool;

	/** The verdict an access no reading answers for ends the walk with. */
	final unreadable: TypedTouches;

	final out: Array<FieldFact>;
	final work: Array<FactNode>;
	var unread: Bool;

}

/**
 * The toucher half of `MemberReach`: every access of a member BY BINDING across the project files a
 * call graph holds, what each access does for a `ReachAccess` question (a touch, an escape of the
 * member's value, or a harmless read), and whether a LOCAL's value ever escapes before a region ends. Where the compiler facts are
 * the truth (`FactsView.truth`), a faceted function is read through its typed field accesses instead of its syntax (`typedAccesses`).
 */
@:nullSafety(Strict) final class MemberTouchScan {

	/**
	 * The uses a typed read of the member may carry (`FieldFact.use`) — every one `classifyUse` names. A read carrying any
	 * other keeps its function read by its syntax.
	 */
	private static final TYPED_USES: Array<String> = [
		'call',
		'index',
		'elemWrite',
		'member',
		'memberWrite',
		'compare',
		'iter',
		'update',
		'value'
	];

	/**
	 * The accesses a typed access of the member may be (`FieldFact.access`): a field of an instance, a static, a structure
	 * or a dynamic receiver.
	 */
	private static final TYPED_ACCESSES: Array<String> = ['FInstance', 'FStatic', 'FAnon', 'FDynamic'];

	private final _scope: ReachProject;
	private final _hazards: ReachHazards;

	/** Whether code at a span of a file may run in some configured build (`ReachLiveness.live`): what may not touches nothing. */
	private final _live: (String, Span) -> Bool;

	/** Whether a receiver's value may carry the member (`ValueCarriers.relation`). */
	private final _carriers: ValueCarriers;

	public function new(scope: ReachProject, hazards: ReachHazards, carriers: ValueCarriers, live: (String, Span) -> Bool) {
		_carriers = carriers;
		_live = live;
		_scope = scope;
		_hazards = hazards;
	}

	/**
	 * Every access of `name` that binds to the member `declaring` declares, over the project files the
	 * graph holds: the functions that TOUCH it for `access`, the sites where its value escapes, and the
	 * touch (if any) inside `region` of `regionFile` itself. Any project file that did not
	 * parse, and a raw conditional region spelling the name, is recorded as a blind spot. A file no build
	 * runs (`ReachProject.runsInNoBuild`) is none the graph holds: it touches nothing and hides nothing. Under the truth a faceted
	 * function touches as its compiler facts say (`typedAccesses`, `recordTyped`), its syntax aside, reflective names excepted.
	 */
	public function scan(
		g: CallGraph, name: String, declaring: String, access: ReachAccess, owns: OwnMethods, regionFile: String, region: Null<Span>
	): MemberTouches {
		final out: MemberTouches = {
			touchers: [],
			notOnSelf: [],
			escapes: [],
			hidden: null,
			inRegion: null
		};
		// a project file that did not parse may declare an override, a subclass, a function value — any code a dispatch
		// or an admission can enter — without spelling the member at all: its mere presence is a blind spot
		for (file in g.skippedFiles) if (_scope.sources.exists(file)) {
			out.hidden = SkipParse(file);
			break;
		}
		final unread: Array<String> = [];
		final typed: Map<String, Array<FieldFact>> = typedAccesses(g, name, declaring, unread) ?? [];
		for (f in _scope.files) {
			final tree: Null<QueryNode> = g.treeOf(f.file);
			if (tree == null) continue;
			// the member is spelled by its own name, or by a name an import of the file binds it to
			final aliases: Array<String> = aliasesIn(g, f.file, name, declaring);
			final words: Array<String> = [name].concat(aliases);
			if (!words.exists(w -> RawSourceScan.mentionsWord(f.source, w))) continue;
			for (w in words) {
				final opaque: Null<Span> = CondRegionScan.opaqueCondRegionMentioning(tree, f.source, w, _scope.shape);
				// a raw region no configured build compiles hides nothing
				if (opaque != null && _live(f.file, opaque) && out.hidden == null) out.hidden = OpaqueCond(f.file, opaque);
			}
			scanFile(g, f.file, f.source, tree, name, aliases, declaring, access, owns, out, f.file == regionFile ? region : null, typed);
		}
		for (id => accesses in typed) recordTyped(g, id, name, accesses, access, owns, out, regionFile, region);
		for (id in unread) recordUnread(g, id, access, out);
		// a field initializer that is not freshly built shares its value from the start
		if (access == Mutate) {
			final site: Null<{ file: String, span: Span }> = sharedInitializer(g, declaring, name);
			if (site != null) out.escapes.push({ file: site.file, span: site.span });
		}
		return out;
	}

	/**
	 * The first site at which the local `name` stops being provably unshared before the region can run for the
	 * last time, or null when it never does. The scan runs to the end of `region` — or, when a loop of `fn`
	 * encloses it and so re-runs it, to the end of the OUTERMOST such loop: an escape later in one iteration
	 * precedes the region in the next. What `fn` itself returns is no escape: it leaves with the call. A declaration that is
	 * not a local, or whose initializer is not freshly built, escapes at once.
	 */
	public function localEscape(
		ctx: FreshContext, fn: QueryNode, declaration: QueryNode, name: String, region: Span, ?owns: OwnMethods
	): Null<Span> {
		final methods: OwnMethods = owns ?? arrayMethods(_scope.shape);
		final shape: RefShape = _scope.shape;
		final declSpan: Null<Span> = declaration.span;
		if (declSpan == null) return fn.span ?? region;
		if (!(shape.localDeclKinds ?? []).contains(declaration.kind)) return declSpan;
		final init: Null<QueryNode> = CtorFieldFold.declInitializer(declaration, shape);
		if (init == null || !isFresh(init, ctx)) return init?.span ?? declSpan;
		final closures: Array<String> = ShapeVocab.nestedFunctionKinds(shape);
		final end: Int = rerunEnd(fn, region);
		var found: Null<Span> = null;
		final declFrom: Int = declSpan.from;
		final lineage: Array<QueryNode> = [];
		function walk(
			node: QueryNode, parent: Null<QueryNode>, grand: Null<QueryNode>, index: Int, parentIndex: Int, inClosure: Bool
		): Void {
			final at: Null<Span> = node.span;
			if (found != null || at == null) return;
			final span: Span = at;
			if (span.from >= end) return;
			final closure: Bool = inClosure || closures.contains(node.kind);
			if (node.kind == shape.identKind && node.name == name && span.from > declFrom && !leavesWithCall(parent, closure)) {
				final verdict: Verdict = classify(node, parent, grand, lineage, index, parentIndex, Mutate, methods);
				if (closure || verdict.escape) found = span;
			}
			lineage.push(node);
			for (i in 0...node.children.length) walk(node.children[i], node, parent, i, index, closure);
			lineage.pop();
		}
		walk(fn, null, null, 0, 0, false);
		return found;
	}

	/**
	 * The first site in `region` of `fn` that changes, or may change, the object the local `name` declared at `declFrom`
	 * holds BY ITS NAME: a write, an own changer of the container it holds (`owns`), a method that is not one of its own
	 * (a static extension may change it), or any mention inside a closure. Null when none does. `localEscape` answers for
	 * changes through ANOTHER name; this is the direct half. A mention counts whatever it binds, so a shadowing local of
	 * the same name refuses rather than proves.
	 */
	public function localTouch(fn: QueryNode, name: String, declFrom: Int, region: Span, owns: OwnMethods): Null<Span> {
		final shape: RefShape = _scope.shape;
		final closures: Array<String> = ShapeVocab.nestedFunctionKinds(shape);
		var found: Null<Span> = null;
		final lineage: Array<QueryNode> = [];
		function walk(
			node: QueryNode, parent: Null<QueryNode>, grand: Null<QueryNode>, index: Int, parentIndex: Int, inClosure: Bool
		): Void {
			final at: Null<Span> = node.span;
			if (found != null || at == null) return;
			final span: Span = at;
			if (span.to <= region.from || span.from >= region.to) return;
			final closure: Bool = inClosure || closures.contains(node.kind);
			if (node.kind == shape.identKind && node.name == name && span.from > declFrom && within(span, region)) {
				final verdict: Verdict = classify(node, parent, grand, lineage, index, parentIndex, Mutate, owns);
				if (closure || verdict.touch || verdict.escape) found = span;
			}
			lineage.push(node);
			for (i in 0...node.children.length) walk(node.children[i], node, parent, i, index, closure);
			lineage.pop();
		}
		walk(fn, null, null, 0, 0, false);
		return found;
	}

	/** Where code that can run before `region` runs again ends: `region.to`, or the end of the outermost loop of `fn` enclosing it. */
	public function rerunEnd(fn: QueryNode, region: Span): Int {
		final loops: Array<String> = ShapeVocab.statementLoopKinds(_scope.shape);
		var end: Int = region.to;
		function walk(node: QueryNode): Void {
			final span: Null<Span> = node.span;
			if (span == null || span.from > region.from || span.to < region.to) return;
			if (loops.contains(node.kind) && (span.from < region.from || span.to > region.to) && span.to > end) end = span.to;
			for (c in node.children) walk(c);
		}
		walk(fn);
		return end;
	}

	/**
	 * Whether `value` builds a fresh object nothing else holds: an array literal or comprehension, `null`, `new`
	 * of an array or a map type, or — with `ctx` to type the receiver — a call of a method the receiver's built-in
	 * array or string type declares as returning a new object (`xs.copy()`, `'a,b'.split(',')`, `freshResult`), or a call
	 * `ctx.call` proves returns one (a project function whose every `return` hands out a fresh value).
	 */
	public function isFresh(raw: QueryNode, ctx: Null<FreshContext>): Bool {
		final value: QueryNode = BoolExprShape.unwrapParens(raw, _scope.shape.parenKind);
		if (value.kind == _scope.shape.arrayLiteralKind || value.kind == _scope.shape.nullLiteralKind) return true;
		if (value.kind == _scope.shape.newExprKind) {
			final built: String = SourceText.lastSegment(value.name ?? '');
			return (_scope.shape.arrayTypeNames ?? []).contains(built) || (_scope.shape.execution?.mapTypeNames ?? []).contains(built);
		}
		if (ctx == null) return false;
		if (freshResult(value, ctx)) return true;
		final call: Null<QueryNode -> Bool> = ctx.call;
		return call != null && value.kind == _scope.shape.callKind && call(value);
	}

	/**
	 * Record into `out` how the faceted node `id` — one reading a name several types share as one type's member
	 * (`CallGraphFacts.qualify`), made after `scan` — touches the member `declaring` declares as `name`, read through its
	 * typed accesses (`nodeAccesses`, `recordTyped`) as `scan` reads every faceted function of the project. False when the
	 * facts do not answer for them: the node is then none the walk can read as that type's.
	 */
	public function scanNode(
		g: CallGraph, id: String, name: String, declaring: String, access: ReachAccess, owns: OwnMethods, out: MemberTouches,
		regionFile: String, region: Null<Span>
	): Bool {
		final facts: Null<CallGraphFacts> = g.facts;
		final node: Null<FnNode> = g.node(id);
		final bodies: Null<Array<FactNode>> = facts?.faceted[id];
		if (facts == null || node == null || bodies == null || !facts.view.truth) return false;
		final owners: Array<String> = facts.view.bySimpleName()[declaring] ?? [];
		if (owners.length == 0) return false;
		return switch nodeAccesses(g, node, bodies, name, declaring, owners, facts.view, false) {
			case Typed(accesses):
				recordTyped(g, id, name, accesses, access, owns, out, regionFile, region);
				true;
			case BySyntax, Unread: false;
		};
	}

	/** Whether the text at `span` of `file` spells the member `name` on its own `this`: the bare name, or `this.name`. */
	public function selfHandler(g: CallGraph, file: String, span: Span, name: String): Bool {
		final shape: RefShape = _scope.shape;
		var found: Bool = false;
		function walk(node: QueryNode): Void {
			final at: Null<Span> = node.span;
			if (found || (at != null && (at.from > span.from || at.to < span.to))) return;
			if (at != null && at.from == span.from && at.to == span.to && node.name == name) {
				final receiver: Null<QueryNode> = node.children.length > 0 ? node.children[0] : null;
				final self: Bool = receiver != null && receiver.kind == shape.identKind && receiver.name == shape.selfReferenceText;
				if (node.kind == shape.identKind || (_hazards.isAccess(node.kind) && self)) found = true;
			}
			// a node with no span of its own may still hold the text
			for (c in node.children) walk(c);
		}
		final tree: Null<QueryNode> = g.treeOf(file);
		if (tree != null) walk(tree);
		return found;
	}

	private function scanFile(
		g: CallGraph, file: String, source: String, tree: QueryNode, name: String, aliases: Array<String>, declaring: String,
		access: ReachAccess, owns: OwnMethods, out: MemberTouches, region: Null<Span>, factsRead: Map<String, Array<FieldFact>>
	): Void {
		// noqa: complexity
		final shape: RefShape = _scope.shape;
		final identKind: String = shape.identKind;
		final opaqueKinds: Array<String> = shape.opaqueKinds ?? [];
		final bindings: Map<Int, Int> = [];
		for (hits in Refs.findMulti([name].concat(aliases), tree, shape)) for (h in hits) bindings[h.span.from] = h.bindingSpan?.from ?? -1;
		final provider: Null<TypeInfoProvider> = _scope.plugin is TypeInfoProvider ? cast _scope.plugin : null;
		var declaredTypes: Null<Map<Int, String>> = null;
		final stringFold: Null<StringFoldSupport> = _scope.plugin.stringFoldSupport();

		/** Whether the name at `span` binds to a local or a parameter of a function. */
		function boundLocally(span: Span): Bool {
			final bound: Null<Int> = bindings[span.from];
			return bound != null && bound >= 0 && g.functionAt(file, bound) != null;
		}

		function receiverOwns(receiver: QueryNode): Bool {
			// a receiver naming a TYPE (`Store.items`) reaches that type's static member, not an instance one
			if (TypeResolver.receiverRootIsUnboundType(receiver, tree, shape)) {
				final path: String = RefactorSupport.flattenPath(receiver);
				final typeName: String = SourceText.lastSegment(path);
				if (g.types.declarationCount(typeName) > 0) return g.types.declaringTypeOf(typeName, name) == declaring;
			}
			// the compiler's type of the receiver, where its facts replace the syntax of the code holding it
			final at: Null<Span> = receiver.span;
			final typed: Null<String> = at == null ? null : g.facts?.view.typeSourceAt(g, file, at);
			if (typed != null) return typedMayCarry(typed, declaring);
			final types: Map<Int, String> = declaredTypes ?? typesOf(provider, source);
			declaredTypes = types;
			final nominal: Null<String> = NominalTypes.expressionTypeNominal(receiver, tree, shape, types, _scope.index, file, null, true);
			// a nullable wrapper holds the value it wraps: which one is not known here
			final known: Null<String> = nominal == null || (shape.nullableWrapperTypeNames ?? []).contains(nominal) ? null : nominal;
			return _carriers.relation(known, declaring) != CannotCarry;
		}

		var ownsInFile: Null<OwnMethods> = null;
		final lineage: Array<QueryNode> = [];
		function record(node: QueryNode, parent: Null<QueryNode>, grand: Null<QueryNode>, index: Int, parentIndex: Int): Void {
			final at: Null<Span> = node.span;
			if (at == null) return;
			final span: Span = at;
			// a function read through its compiler facts touches as they say (`recordTyped`), not as its syntax reads
			if (!_live(file, span) || factsRead.exists(g.functionAt(file, span.from) ?? '')) return;
			final here: OwnMethods = ownsInFile ?? withReadingExtensions(owns, file, source, tree);
			ownsInFile = here;
			final verdict: Verdict = classify(node, parent, grand, lineage, index, parentIndex, access, here);
			if (verdict.escape) out.escapes.push({ file: file, span: span });
			if (!verdict.touch) return;
			if (within(span, region) && out.inRegion == null) out.inRegion = {
				from: 'entry',
				to: name,
				kind: 'touch',
				file: file,
				span: span
			};
			// an imported name is a static's, never a member of the object under construction
			final onSelf: Bool = node.name == name && (
				node.kind == shape.identKind || (
					node.children.length > 0 && node.children[0].kind == shape.identKind && node.children[0].name == shape.selfReferenceText
				)
			);
			for (id in touchingNodes(g, file, span.from)) {
				out.touchers[id] = { file: file, span: span };
				if (!onSelf && !out.notOnSelf.exists(id)) out.notOnSelf[id] = { file: file, span: span };
			}
		}

		function walk(
			node: QueryNode, parent: Null<QueryNode>, grand: Null<QueryNode>, index: Int, parentIndex: Int, type: Null<String>
		): Void {
			if (opaqueKinds.contains(node.kind)) return;
			final current: Null<String> = RefactorSupport.typeDeclOf(node)?.name ?? type;
			final span: Null<Span> = node.span;
			final spelled: Null<String> = node.name;
			if (spelled == name && span != null) {
				if (node.kind == identKind) {
					final owner: Null<String> = current == null ? null : g.types.declaringTypeOf(current, name);
					if (!boundLocally(span) && (owner == null || owner == declaring)) record(node, parent, grand, index, parentIndex);
				} else if (_hazards.isAccess(node.kind) && node.children.length > 0 && receiverOwns(node.children[0])) {
					record(node, parent, grand, index, parentIndex);
				}
			} else if (spelled != null && span != null && node.kind == identKind && aliases.contains(spelled)) {
				// the import binds the name only where neither a local nor a member of the enclosing type does
				final member: Bool = current != null && g.types.declaringTypeOf(current, spelled) != null;
				if (!boundLocally(span) && !member) record(node, parent, grand, index, parentIndex);
			}
			final reflected: Null<String> = _hazards.reflectiveNameWith(node, source, stringFold);
			if (reflected == name && span != null && _live(file, span)) {
				final site: Span = span;
				for (id in touchingNodes(g, file, site.from)) {
					out.touchers[id] = { file: file, span: site };
					out.notOnSelf[id] = { file: file, span: site };
				}
				if (within(site, region) && out.inRegion == null) out.inRegion = {
					from: 'entry',
					to: name,
					kind: 'reflection',
					file: file,
					span: site
				};
			}
			lineage.push(node);
			for (i in 0...node.children.length) walk(node.children[i], node, parent, i, index, current);
			lineage.pop();
		}
		walk(tree, null, null, 0, 0, null);
	}

	/**
	 * Under the truth (`FactsView.truth`), each faceted function of the project with the accesses the compiler typed in it of
	 * the member `declaring` declares as `name`: that function is read through them (`recordTyped`), not through its syntax.
	 * Every access of a field in typed code is a `FieldFact`, a property's through its accessor a call, so no access of the
	 * member escapes them. An access binds to the member when its declaring type is one of the typed types standing for
	 * `declaring` (`FactsView.bySimpleName`), or, off a structure or a dynamic receiver, when the receiver's value may carry
	 * the member (`ValueCarriers.relation`). Null without the truth, or when no typed type stands for `declaring`. A method a
	 * build macro made (`CallGraphFacts.adopted`) has no text to fall back on: when its accesses are not all of a shape the
	 * facts answer for, its id goes to `unread`, and it touches the member and lets it escape (`recordUnread`) — and so does a
	 * function whose such access lies in the code an expression macro's expansion built (`nodeAccesses`), which no text holds
	 * either.
	 */
	private function typedAccesses(
		g: CallGraph, name: String, declaring: String, unread: Array<String>
	): Null<Map<String, Array<FieldFact>>> {
		final facts: Null<CallGraphFacts> = g.facts;
		if (facts == null || !facts.view.truth) return null;
		final owners: Array<String> = facts.view.bySimpleName()[declaring] ?? [];
		if (owners.length == 0) return null;
		final out: Map<String, Array<FieldFact>> = [];
		for (id => bodies in facts.faceted) {
			final node: Null<FnNode> = g.node(id);
			if (node == null || !_scope.sources.exists(node.file)) continue;
			final made: Bool = facts.adopted.exists(id);
			switch nodeAccesses(g, node, bodies, name, declaring, owners, facts.view, made) {
				case Typed(accesses):
					out[id] = accesses;
				case Unread:
					unread.push(id);
				case BySyntax:
			}
		}
		return out;
	}

	/**
	 * The typed accesses of the member (see `typedAccesses`) in the faceted `node`, whose bodies are `bodies`: their own and
	 * those of every function the compiler made inside them that the graph declares no node for (a `.bind` closure) — one it
	 * does declare is read as that node is. `BySyntax` — the syntax reads `node` — when such an access is of a shape
	 * `classifyTyped` does not answer for, or lies outside the text of every declaration of `node` (`CallGraph.declarationsOf`),
	 * when a call names a field of the member's name (a call of the value a variable holds is a call fact, never a field
	 * one), or when a function inside it was placed by a macro. A body a build macro made (`made`, `CallGraphFacts.adopted`)
	 * is read whole, wherever its facts lie and every function nested in it with it: no text holds any of it, so where that
	 * reading fails it is `Unread`. So is the code an expression macro's expansion built (`expansionCode`), which no text
	 * holds either: an access there is read where the call of the macro was (`expansionRuns`), and one that cannot be read —
	 * of a shape `classifyTyped` does not answer for, a call of a field of the member's name, a function the macro placed
	 * that names it — leaves the node `Unread`.
	 */
	private function nodeAccesses(
		g: CallGraph, node: FnNode, bodies: Array<FactNode>, name: String, declaring: String, owners: Array<String>, view: FactsView,
		made: Bool
	): TypedTouches {
		final declared: Array<FnDeclaration> = g.declarationsOf(node.id);
		if (declared.length == 0 && !made) return BySyntax;
		final walk: TouchWalk = {
			g: g,
			node: node,
			name: name,
			declaring: declaring,
			owners: owners,
			view: view,
			made: made,
			unreadable: made ? Unread : BySyntax,
			out: [],
			work: bodies.copy(),
			unread: false
		};
		while (walk.work.length > 0) {
			final n: Null<FactNode> = walk.work.pop();
			if (n == null) return walk.unreadable;
			if (n.generated && !made) return BySyntax;
			// a field the compiler calls — a function a variable holds, a dynamic receiver's field — is a call, no field fact
			for (c in n.calls) if (calledField(c.target) == name) {
				if (made || !expansionCode(g, node, n, c.at, view)) return walk.unreadable;
				walk.unread = true;
			}
			final ended: Null<TypedTouches> = fieldTouches(walk, n);
			if (ended != null) return ended;
			if (!nestedBodies(walk, n)) return walk.unreadable;
		}
		return walk.unread ? Unread : Typed(walk.out);
	}

	/**
	 * Read the accesses of the member in the body `n` (`nodeAccesses`): each of a typed shape lands in `walk.out` — where an
	 * expansion built it, as the call of the macro runs it (`expansionRuns`). The verdict that ends the walk when one cannot
	 * be read: of another shape outside such code, or outside every declaration's text; null otherwise.
	 */
	private function fieldTouches(walk: TouchWalk, n: FactNode): Null<TypedTouches> {
		for (f in n.fields) if (f.field == walk.name && bindsTo(f, walk.declaring, walk.owners)) {
			final expanded: Bool = !walk.made && expansionCode(walk.g, walk.node, n, f.at, walk.view);
			if (!typedShape(f)) {
				if (!expanded) return walk.unreadable;
				walk.unread = true;
			} else if (expanded) {
				for (run in expansionRuns(n, f, walk.view)) walk.out.push(run);
			} else if (walk.made || declarationHolding(walk.g, walk.node.id, f.at, walk.view) != null) {
				walk.out.push(f);
			} else {
				return BySyntax;
			}
		}
		return null;
	}

	/**
	 * Record the method `id` a build macro made (`CallGraphFacts.adopted`) whose facts do not say how it accesses a name of
	 * the member (`typedAccesses`): it touches the member, and — for `Mutate` — lets its value escape, both where its body is.
	 */
	private function recordUnread(g: CallGraph, id: String, access: ReachAccess, out: MemberTouches): Void {
		final node: Null<FnNode> = g.node(id);
		final body: Null<FactNode> = g.facts?.adopted[id];
		if (node == null || body == null) return;
		final at: Occurrence = { file: node.file, span: node.span ?? body.at.span };
		out.touchers[id] = at;
		out.notOnSelf[id] = at;
		if (access == Mutate) out.escapes.push(at);
	}

	/**
	 * Whether the typed field access `f` binds to the member `declaring` declares: its declaring type is one of `owners`,
	 * or it names no declaring type — a structure's or a dynamic receiver's field — and the receiver's value may carry the
	 * member.
	 */
	private function bindsTo(f: FieldFact, declaring: String, owners: Array<String>): Bool {
		final owner: Null<String> = f.owner;
		return owner == null ? typedMayCarry(FactsView.simpleSource(f.receiver), declaring) : owners.contains(owner);
	}

	/**
	 * Whether a receiver the compiler typed `typed` — a facts type spelled as source declares it, null when it names no
	 * declaration — may hold an object carrying the member `declaring` declares (`ValueCarriers.relation`).
	 */
	private function typedMayCarry(typed: Null<String>, declaring: String): Bool {
		final wrappers: Array<String> = _scope.shape.memberTransparentWrapperTypeNames ?? [];
		final known: Null<String> = typed == null ? null : NominalTypes.unwrapNullable(typed, wrappers, _scope.plugin.typeSyntax);
		return _carriers.relation(known, declaring) != CannotCarry;
	}

	/**
	 * Record the typed accesses `accesses` of the member in the function `id` (`typedAccesses`): each touch, escape and
	 * touch meeting `region` of `regionFile`, as `classifyTyped` reads it — a touch through a local holding the value
	 * (`FieldFact.held`) wherever the declaration holding it holds the region, since the local's reads may lie anywhere in
	 * it. A touch is on the function's own `this` only where its text spells the bare name or `this.name` (`onSelf`). The
	 * facts are code a listed build compiled, so no liveness is asked of them.
	 */
	private function recordTyped(
		g: CallGraph, id: String, name: String, accesses: Array<FieldFact>, access: ReachAccess, owns: OwnMethods, out: MemberTouches,
		regionFile: String, region: Null<Span>
	): Void {
		final node: Null<FnNode> = g.node(id);
		final home: Null<String> = node?.file;
		final view: Null<FactsView> = g.facts?.view;
		if (home == null || view == null) return;
		// a body a build macro made lies in no text: none of it is the region's, and none is `this.name` spelled
		final made: Bool = g.facts?.adopted.exists(id) == true;
		for (f in accesses) {
			final span: Span = f.at.span;
			// the text of the declaration holding the access, which may be another than the node's first (`nodeAccesses`)
			final holding: Null<FnDeclaration> = made ? null : declarationHolding(g, id, f.at, view);
			final file: String = holding?.file ?? home;
			final verdict: Verdict = classifyTyped(f, access, owns, view);
			if (verdict.escape) out.escapes.push({ file: made ? f.at.file : file, span: span });
			if (!verdict.touch) continue;
			// the compiler may place what it made of an expression at a range wider than the expression's own; a local holding
			// the value is read anywhere in the function
			final at: Null<Span> = f.held ? holding?.span ?? node?.span : span;
			if (!made && file == regionFile && meets(at, region) && out.inRegion == null) out.inRegion = {
				from: 'entry',
				to: name,
				kind: 'touch',
				file: file,
				span: span
			};
			out.touchers[id] = { file: file, span: span };
			if ((made || !selfHandler(g, file, span, name)) && !out.notOnSelf.exists(id)) out.notOnSelf[id] = { file: file, span: span };
		}
	}

	/**
	 * What the typed access `f` of the member does for `access` — `classify`, read off the facts: a write touches, and for
	 * `Mutate` escapes unless it stores a value only the field holds (`FieldFact.fresh`); a read touches for `Read`, and for
	 * `Mutate` touches and escapes by its use (`classifyUse`). Under the truth a value handed to a method as an argument
	 * (`FieldFact.argument`) does what that method's code does with its parameter (`ArgumentUses`): each use there is read
	 * as this one, and a method the facts do not answer for lets it escape.
	 */
	private function classifyTyped(f: FieldFact, access: ReachAccess, owns: OwnMethods, view: FactsView): Verdict {
		if (f.write) return switch access {
			case Read: { touch: false, escape: false };
			case Write: { touch: true, escape: false };
			case Mutate: { touch: true, escape: !f.fresh };
		};
		if (access != Mutate) return { touch: access == Read, escape: false };
		final handed: Null<ArgumentFact> = f.argument;
		if (handed == null || !view.truth) return classifyUse(f.use, f.method, owns);
		// handed to a parameter: what the code it is handed to does with it is what this read does
		final met: Null<Array<ParamUse>> = view.argumentUses().uses(handed);
		if (met == null) return { touch: false, escape: true };
		var touch: Bool = false;
		var escape: Bool = false;
		for (u in met) {
			final one: Verdict = classifyUse(u.use, u.method, owns);
			touch = touch || one.touch;
			escape = escape || one.escape;
		}
		return { touch: touch, escape: escape };
	}

	/**
	 * The graph nodes an occurrence at `offset` of `file` belongs to: its innermost
	 * function, or the type's initializer pseudo-nodes outside every function.
	 */
	private function touchingNodes(g: CallGraph, file: String, offset: Int): Array<String> {
		final fn: Null<String> = g.functionAt(file, offset);
		if (fn != null) return [fn];
		final tree: Null<QueryNode> = g.treeOf(file);
		final type: Null<String> = tree == null ? null : TypeResolver.enclosingTypeDeclAt(tree, offset)?.name;
		return type == null ? [] : ['$type.${CallGraph.INIT_NAME}', '$type.${CallGraph.STATIC_INIT_NAME}'];
	}

	/**
	 * What an occurrence of the member does for `access`: `touch` when it is the kind of access asked
	 * about, `escape` when (for `Mutate`) the member's value leaves for a place the analysis does not
	 * follow, or a value that was not freshly built is stored into it. A method call on the member is a
	 * read only when it is one of the readers of the built-in container the member holds (`owns`: an
	 * array's or a map's own methods), and a change without an escape only when it is one of that
	 * container's own changers; a method the container does not declare may be a static extension
	 * handed the container itself.
	 */
	private function classify(
		node: QueryNode, parent: Null<QueryNode>, grand: Null<QueryNode>, lineage: Array<QueryNode>, index: Int, parentIndex: Int,
		access: ReachAccess, owns: OwnMethods
	): Verdict {
		// noqa: complexity
		final shape: RefShape = _scope.shape;
		if (parent == null) return { touch: access == Read, escape: access == Mutate };
		final pk: String = parent.kind;
		if (shape.writeParentKinds.contains(pk) && index == 0) {
			final plain: Bool = pk == shape.assignKind;
			return switch access {
				case Read: { touch: !plain, escape: false };
				case Write: { touch: true, escape: false };
				case Mutate: { touch: true, escape: !storesFreshValue(lineage) };
			};
		}
		switch access {
			case Write:
				return { touch: UnseenCode.handed(parent, shape).contains(node), escape: false };
			case Read:
				return { touch: true, escape: false };
			case null, _:
		}
		final writes: Null<QueryNode> -> Int -> Bool = (n, i) -> n != null && WriteSites.targets(n, shape).contains(n.children[i]);
		if (pk == shape.indexAccessKind && index == 0) return { touch: writes(grand, parentIndex), escape: false };
		if (!_hazards.isAccess(pk) || index != 0) return if (pk == shape.forStmtKind && isIterableOf(parent, node))
			{ touch: false, escape: false }
		else if ((shape.equalityKinds ?? []).contains(pk))
			{ touch: false, escape: false }
		else if (pk == shape.parenKind)
			classify(parent, grand, null, lineage.slice(0, lineage.length - 1), parentIndex, 0, access, owns)
		else
			{ touch: false, escape: true };
		final method: String = parent.name ?? '';
		final reads: Bool = owns.reads.contains(method);
		final own: Bool = reads || owns.changes.contains(method);
		if (grand != null && grand.kind == shape.callKind && parentIndex == 0) return { touch: !reads, escape: !own };
		// all a built-in container has but its size is a method, its own or an extension: read as a value, a closure that keeps
		// the container and may change it whenever it is called
		final container: Bool = owns.reads.length > 0;
		return { touch: writes(grand, parentIndex), escape: container && !(shape.sizeFieldNames ?? []).contains(method) };
	}

	/**
	 * Whether the write that ends `lineage` (the chain of nodes from the root down to it) leaves its target holding a value
	 * nothing else holds: a plain or null-coalescing assignment of a freshly built value whose own value goes nowhere —
	 * a statement whose value is discarded (`valueDiscarded`), or the expression
	 * body of a function declared to return nothing. Any other write — a compound
	 * operator, an increment, a stored value that is not fresh — may leave an alias there, and an assignment used as a
	 * value hands what it stored on too.
	 */
	private function storesFreshValue(lineage: Array<QueryNode>): Bool {
		final shape: RefShape = _scope.shape;
		final at: Int = lineage.length - 1;
		final write: Null<QueryNode> = at >= 0 ? lineage[at] : null;
		if (write == null || write.children.length < 2 || at < 1) return false;
		final replacing: Bool = write.kind == shape.assignKind || write.kind == shape.nullCoalAssignKind;
		if (!replacing || !isFresh(write.children[1], null)) return false;
		final holder: QueryNode = lineage[at - 1];
		if (holder.kind == shape.exprStatementKind) return valueDiscarded(lineage, at - 1);
		final owner: Null<QueryNode> = at >= 2 ? lineage[at - 2] : null;
		if (owner == null || !(shape.expressionBodyKinds ?? []).contains(holder.kind)) return false;
		final memberFunctions: Array<String> = [ for (k in shape.functionKinds ?? []) if (!(shape.lambdaKinds ?? []).contains(k)) k ];
		return memberFunctions.contains(owner.kind)
			&& owner.children.exists(c -> (shape.typeAnnotationKinds ?? []).contains(c.kind) && c.name == shape.voidTypeName);
	}

	/**
	 * Whether the value of the statement `lineage[at]` is discarded: it is followed by another statement of its block or
	 * arm, or it ends one whose own value is discarded — a function's block body (never its value), a loop's body, or a
	 * statement `if` / `switch` / `try` branch or nested block that is itself discarded. The last statement of a block, arm
	 * or branch in value position is that construct's value, and any shape not listed counts as not discarded.
	 */
	private function valueDiscarded(lineage: Array<QueryNode>, at: Int): Bool {
		final shape: RefShape = _scope.shape;
		if (at < 1) return false;
		final node: QueryNode = lineage[at];
		final parent: QueryNode = lineage[at - 1];
		final kind: String = parent.kind;
		final sequence: Bool = kind == shape.blockStmtKind || kind == shape.blockBodyKind || (shape.branchScopeKinds ?? []).contains(kind);
		if (sequence && parent.children[parent.children.length - 1] != node) return true;
		if (ShapeVocab.statementLoopKinds(shape).contains(kind)) return true;
		if (kind == shape.blockBodyKind) return at >= 2 && bodyDiscardsItsValue(lineage[at - 2]);
		final statementForms: Array<String> = (shape.ifStatementKinds ?? []).concat(shape.switchStatementKinds ?? [])
			.concat(shape.tryStatementKinds ?? []);
		// an arm or a catch is climbed to its `switch` / `try`, which decides for itself
		final climbs: Bool = kind == shape.blockStmtKind
			|| statementForms.contains(kind)
			|| (shape.branchScopeKinds ?? []).contains(kind)
			|| kind == shape.catchClauseKind;
		return climbs && valueDiscarded(lineage, at - 1);
	}

	/**
	 * Whether `owner`, holding a block body, discards the body's last statement: a `function` does, an arrow lambda
	 * yields it, and a `do` loop runs it as a statement.
	 */
	private function bodyDiscardsItsValue(owner: QueryNode): Bool {
		final shape: RefShape = _scope.shape;
		final arrows: Array<String> = [ for (k in shape.lambdaKinds ?? []) if (k != shape.fnExprKind && k != shape.namedFnExprKind) k ];
		final discarding: Array<String> = ShapeVocab.functionLikeKinds(shape).concat(shape.doWhileLoopKinds ?? []);
		return !arrows.contains(owner.kind) && discarding.contains(owner.kind);
	}

	/** Whether `node` is the ITERABLE of the `for` statement `loop`, not its body. */
	private function isIterableOf(loop: QueryNode, node: QueryNode): Bool {
		return NominalTypes.iterationIterable(loop, _scope.shape.iterationValueBinderKinds ?? []) == node;
	}

	/**
	 * Whether `value` is a call of a method its receiver's type ITSELF declares as returning a new object
	 * (`ExecutionShape.freshReturningMethods`, keyed by type) — a member always wins over a `using` extension of the
	 * same name, so only a receiver whose type is known counts: an array or string literal, an identifier
	 * declared of the type, or another such call, whose result is the array type. When the index holds the
	 * type's declaration, it must declare the method too.
	 */
	private function freshResult(value: QueryNode, ctx: FreshContext): Bool {
		if (value.kind != _scope.shape.callKind || value.children.length == 0) return false;
		final callee: QueryNode = value.children[0];
		final method: Null<String> = callee.name;
		if (!_hazards.isAccess(callee.kind) || callee.children.length != 1 || method == null) return false;
		final receiverType: Null<String> = builtinTypeOf(BoolExprShape.unwrapParens(callee.children[0], _scope.shape.parenKind), ctx);
		if (receiverType == null || !((_scope.shape.execution?.freshReturningMethods ?? [])[receiverType] ?? []).contains(method))
			return false;
		final declared: Null<FileInfo> = _scope.index.fileInfo(_scope.siteOf(receiverType)?.file ?? '');
		final decl: Null<TypeDeclInfo> = declared?.types.find(t -> t.name == receiverType);
		return decl == null || decl.members.exists(m -> m.name == method);
	}

	/**
	 * The built-in array or string type `node` is known to hold — an array literal, a fresh-returning call (whose
	 * result is an array), or what the shared walk types it as (`NominalTypes.expressionTypeSource`: a string literal, a
	 * binding's annotation or initializer) — or null.
	 */
	private function builtinTypeOf(node: QueryNode, ctx: FreshContext): Null<String> {
		final arrays: Array<String> = _scope.shape.arrayTypeNames ?? [];
		final strings: Array<String> = stringTypeNames();
		if (node.kind == _scope.shape.arrayLiteralKind) return arrays[0];
		if (freshResult(node, ctx)) return arrays[0];
		final provider: Null<TypeInfoProvider> = _scope.plugin is TypeInfoProvider ? cast _scope.plugin : null;
		if (provider == null) return null;
		final chain: ChainTypeContext = {
			declaredTypeSources: provider.declaredTypeSources(ctx.source),
			source: ctx.source,
			typeSyntax: _scope.plugin.typeSyntax,
			constructs: _scope.plugin.constructs()
		};
		// no index: only the walk's arcs that need no file — a literal, a binding's annotation or initializer, a loop binder
		final written: Null<String> = NominalTypes.expressionTypeSource(
			node, ctx.tree, _scope.shape, provider.declaredTypes(ctx.source), null, '', chain
		);
		final path: Null<String> = written == null ? null : NominalTypes.outerPathOf(written, [], _scope.plugin.typeSyntax);
		if (path == null) return null;
		// the read-only view hands on its array's own methods, which build a new array as they do on the array
		if (isReadOnlyView(path, ctx.file)) return arrays[0];
		final outer: String = SourceText.lastSegment(path);
		return arrays.contains(outer) || strings.contains(outer) ? outer : null;
	}

	/** The type names the grammar's string literals denote (`RefShape.literalTypeNames`). */
	private function stringTypeNames(): Array<String> {
		final literalTypes: Map<String, String> = _scope.shape.literalTypeNames ?? [];
		return [ for (kind in _scope.shape.stringLiteralKinds ?? []) if (literalTypes.exists(kind)) literalTypes[kind] ?? '' ];
	}

	/**
	 * The initializer of member `name` on `declaring` that is not freshly built — its value is shared from the start —
	 * in any declaration of the member: one per branch of a conditional region, each of them what some build runs.
	 */
	private function sharedInitializer(g: CallGraph, declaring: String, name: String): Null<{ file: String, span: Span }> {
		final site: Null<{ file: String, span: Span }> = _scope.siteOf(declaring);
		if (site == null) return null;
		final tree: Null<QueryNode> = g.treeOf(site.file);
		if (tree == null) return null;
		final declared: Array<MemberInfo> = [
			for (t in _scope.index.fileInfo(site.file)?.types ?? []) if (t.name == declaring) for (m in t.members) if (m.name == name) m
		];
		for (info in declared) {
			final decl: Null<QueryNode> = RefactorSupport.nodeAtFrom(tree, info.declFrom);
			final init: Null<QueryNode> = decl == null || decl.name != name ? null : CtorFieldFold.declInitializer(decl, _scope.shape);
			final span: Null<Span> = init?.span;
			if (init != null && span != null && !isFresh(init, null)) return { file: site.file, span: span };
		}
		return null;
	}

	/**
	 * `owns` widened by the static extensions `file` provably binds that only read a container
	 * (`ExecutionShape.nonRetainingExtensionMethods`): the module is in the file's `using`s, no other `using` supplies the name and
	 * no project type displaces the module. A container the scan knows no methods of (`owns` empty) may declare the name itself,
	 * and its own member would win over an extension.
	 */
	private function withReadingExtensions(owns: OwnMethods, file: String, source: String, tree: QueryNode): OwnMethods {
		final listed: Null<Map<String, Array<String>>> = _scope.shape.execution?.nonRetainingExtensionMethods;
		if (listed == null || (owns.reads.length == 0 && owns.changes.length == 0)) return owns;
		final info: Null<FileInfo> = _scope.index.fileInfo(file);
		final header: UsingHeader = UsingScan.headerOf(tree, source, _scope.plugin, info);
		final usings: Array<String> = UsingScan.reachingUsings(header, info);
		function symbols(): Null<SymbolIndex> return _scope.index;
		final reads: Array<String> = owns.reads.copy();
		for (module => names in listed) for (method in names) {
			if (
				!reads.contains(method)
				&& !owns.changes.contains(method)
				&& UsingScan.extensionBinds(header, usings, module, method, _scope.plugin, symbols, file)
			)
				reads.push(method);
		}
		return { reads: reads, changes: owns.changes };
	}

	/**
	 * Whether the type name `path`, written so in the file `writer`, is the grammar's read-only view of the array type, and no
	 * project type's.
	 */
	private function isReadOnlyView(path: String, writer: String): Bool {
		final view: Null<String> = _scope.shape.execution?.readOnlyArrayType;
		return view != null
			&& SourceText.lastSegment(view) == SourceText.lastSegment(path)
			&& !NominalTypes.shadowedByNonStdType(_scope.index, path, writer);
	}

	/**
	 * Whether a value read directly under `parent` is what the function itself returns, no `closure` of it: it leaves with
	 * the call, and no code of that run of the function follows it.
	 */
	private function leavesWithCall(parent: Null<QueryNode>, closure: Bool): Bool {
		return !closure && parent != null && (_scope.shape.valueReturnKinds ?? []).contains(parent.kind);
	}

	/** The own methods of the grammar's built-in array type (`RefShape.arrayTypeNames`). */
	public static function arrayMethods(shape: RefShape): OwnMethods {
		return { reads: shape.execution?.nonMutatingArrayMethods ?? [], changes: shape.execution?.mutatingArrayMethods ?? [] };
	}

	/** The own methods of the grammar's built-in map types (`ExecutionShape.mapTypeNames`). */
	public static function mapMethods(shape: RefShape): OwnMethods {
		return { reads: shape.execution?.nonMutatingMapMethods ?? [], changes: shape.execution?.mutatingMapMethods ?? [] };
	}

	/** What a local of a function of `file`, read as `tree` and `source`, is judged fresh over; no call but a built-in one is. */
	public static function contextOf(file: String, tree: QueryNode, source: String): FreshContext {
		return { file: file, tree: tree, source: source };
	}

	/** Whether `span` shares a position with `region`; false when either is missing. */
	private static inline function meets(span: Null<Span>, region: Null<Span>): Bool {
		return span != null && region != null && span.from < region.to && region.from < span.to;
	}

	/** Inline would lose the `region != null` narrowing under null safety, hence the suppression. */
	private static function within(span: Span, region: Null<Span>): Bool {
		return region != null && span.from >= region.from && span.to <= region.to;
	}

	/**
	 * The names the imports of `file` give the static `name` of `declaring` besides its own (`ValueNameBinding.fieldAliases`):
	 * every alias but one whose path names a type proven not to be `declaring` — one declared once, declaring `name` itself.
	 * An alias whose path did not decode may name any static.
	 */
	private static function aliasesIn(g: CallGraph, file: String, name: String, declaring: String): Array<String> {
		final held: Null<HeldFile> = g.types.heldFile(file);
		final aliases: Array<FieldAlias> = held == null ? [] : held.index.values.fieldAliases(held.info);
		final out: Array<String> = [];
		for (a in aliases) {
			final target: Null<ImportedStatic> = a.target;
			// a static of a type declared once, which declares `name` itself, is provably not `declaring`'s
			final other: Bool = target != null && (
				target.member != name
				|| (target.owner != declaring && target.decls.length == 1 && target.decls[0].type.members.exists(m -> m.name == name))
			);
			if (!other && a.alias != name && !out.contains(a.alias)) out.push(a.alias);
		}
		return out;
	}

	/**
	 * Queue the functions the compiler made inside the body `n` that the graph declares no node for (`nodeAccesses`), every
	 * one in a body a build macro made; one an expansion placed that names the member leaves the node unread. False when
	 * one has no facts.
	 */
	private static function nestedBodies(walk: TouchWalk, n: FactNode): Bool {
		for (child in n.fns) {
			final nested: Null<FactNode> = walk.view.node(child);
			if (nested == null) return false;
			// a function an expansion placed outside its type's file runs whenever its value is called: what it does to a
			// name of the member no reading places
			if (!walk.made && nested.generated && expansionCode(walk.g, walk.node, n, nested.at, walk.view)) {
				if (nested.fields.exists(f -> f.field == walk.name) || nested.calls.exists(c -> calledField(c.target) == walk.name))
					walk.unread = true;
			} else if (walk.made || CallGraphFacts.graphNodeOf(walk.g, walk.node, child, walk.view) == null) {
				walk.work.push(nested);
			}
		}
		return true;
	}

	/**
	 * Whether the fact at `at` of `node`'s body `n` lies in code an expression macro's expansion built, under the truth: `n`
	 * holds an expansion (`macro-expansion`), and `at` lies outside the text of every declaration of `node` and in no body
	 * an inlined call spliced in (`FactSites.spliceOf`), whose method's own text answers for it.
	 */
	private static function expansionCode(g: CallGraph, node: FnNode, n: FactNode, at: FactPos, view: FactsView): Bool {
		return view.truth
			&& FactMarkers.carries(n, m -> m.match(MacroExpansion))
			&& declarationHolding(g, node.id, at, view) == null
			&& view.spliceOf(n, at) == null;
	}

	/**
	 * The typed access `f` of code an expression macro's expansion built into `n`, read where it runs: at each site the
	 * expansion holding it runs at (`FactSites.expansionSites`), or over the whole of `n` when none is known.
	 */
	private static function expansionRuns(n: FactNode, f: FieldFact, view: FactsView): Array<FieldFact> {
		final expansion: Null<ExpansionFact> = view.expansionOf(n, f.at);
		final sites: Array<Span> = (expansion == null ? null : view.expansionSites(n, expansion)) ?? [n.at.span];
		return sites.map(s -> {
			owner: f.owner,
			field: f.field,
			access: f.access,
			receiver: f.receiver,
			type: f.type,
			write: f.write,
			at: { file: n.at.file, span: s },
			use: f.use,
			method: f.method,
			fresh: f.fresh,
			held: f.held,
			argument: f.argument
		});
	}

	/**
	 * What a read of the member's value used as `use` does for `Mutate` (`FieldFact.use`): a method call is a read only for one
	 * of the container's own readers (the facts name the method the receiver's type declares, never an extension), a change
	 * without an escape only for one of its own changers; an index, a member read, a comparison, an iteration and the read
	 * half of a compound write of the field are nothing; an element or member write touches; a value handed on escapes. A
	 * POSITIVE list: a use it does not name — a code the facts producer has grown since, an empty one — touches and escapes.
	 */
	private static function classifyUse(use: Null<String>, method: Null<String>, owns: OwnMethods): Verdict {
		return switch use {
			case 'call':
				final called: String = method ?? '';
				final reads: Bool = owns.reads.contains(called);
				final own: Bool = reads || owns.changes.contains(called);
				{ touch: !reads, escape: !own };
			case 'index', 'member', 'compare', 'iter', 'update': { touch: false, escape: false };
			case 'elemWrite', 'memberWrite': { touch: true, escape: false };
			case 'value': { touch: false, escape: true };
			case _: { touch: true, escape: true };
		};
	}

	/** The field a call fact's `target` names (`pack.Type.field`, a bare field name), or null for a call of no field. */
	private static function calledField(target: Null<String>): Null<String> {
		return target == null ? null : SourceText.lastSegment(target);
	}

	/** The declaration of the node `id` (`CallGraph.declarationsOf`) whose text holds the fact position `at`, or null. */
	private static function declarationHolding(g: CallGraph, id: String, at: FactPos, view: FactsView): Null<FnDeclaration> {
		return g.declarationsOf(id).find(d -> at.file == view.keyOf(d.file) && d.span.from <= at.span.from && at.span.to <= d.span.to);
	}

	/**
	 * Whether the typed access `f` is of a shape `classifyTyped` answers for: a field of an instance, a static, a structure
	 * or a dynamic receiver, written, or read with a use it lists (`TYPED_USES`) — a call naming its method.
	 */
	private static function typedShape(f: FieldFact): Bool {
		if (!TYPED_ACCESSES.contains(f.access)) return false;
		final use: Null<String> = f.use;
		return f.write || (use != null && TYPED_USES.contains(use) && (use != 'call' || f.method != null));
	}

	private static function typesOf(provider: Null<TypeInfoProvider>, source: String): Map<Int, String> {
		return provider == null ? [] : provider.declaredTypes(source);
	}

}
