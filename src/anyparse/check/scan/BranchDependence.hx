package anyparse.check.scan;

import anyparse.check.scan.BranchSites.BranchSite;
import anyparse.check.scan.BranchedMembers.CarriedTypes;
import anyparse.check.scan.BranchedMembers.ReachedMember;
import anyparse.check.scan.ValueParts.ReturnedValue;
import anyparse.ds.Set;
import anyparse.query.CallGraphNames;
import anyparse.query.CondRegionLiveness;
import anyparse.query.CtorFieldFold;
import anyparse.query.LoopBinders;
import anyparse.query.Refs;
import anyparse.query.ShapeVocab;
import anyparse.query.SymbolIndex;
import anyparse.query.TreePath;

using anyparse.util.Arrays;

/** What a name read as a value is bound to: a part of `source`, or the declaration `local` of its function; neither for a member. */
private typedef Binding = { final source: Null<QueryNode>; final local: Null<QueryNode>; }

/**
 * The one answer to "does the type the compiler infers here depend on which `#if` branch the build compiled". The compiler
 * types one build, so its answer is right for the others only when nothing the type is taken from is written per branch: a
 * member declared in several branches that do not all write the same type (one written without a type is unknown), a name
 * imported or aliased per branch, a value itself under `#if`.
 *
 * The walk follows the inference: through a declaration written with no type into its initializer, its returned values or
 * its uses, and it stops at a written type. A callee nothing resolves is no evidence of branches. A branch no build that
 * compiles the asked position takes (`CondRegionLiveness.provenAt`) does not count.
 */
@:nullSafety(Strict) final class BranchDependence {

	/** The declarations the current question has walked, by reading, file and offset. */
	private final _walked: Set<String> = new Set();

	private final _sites: BranchSites;
	private final _plugin: GrammarPlugin;
	private final _shape: RefShape;
	private final _index: SymbolIndex;
	private final _functionKinds: Array<String>;
	private final _parts: ValueParts;

	/** What a name denotes in the builds that compile the position of the current question. */
	private var _names: BranchedNames;

	/** What a member name reaches in those builds. */
	private var _members: BranchedMembers;

	/** What a local name binds in those builds. */
	private var _locals: BranchLocals;

	public function new(plugin: GrammarPlugin, index: SymbolIndex) {
		_plugin = plugin;
		_index = index;
		_sites = new BranchSites(plugin, index);
		_names = new BranchedNames(plugin, index, { defined: [], undefined: [] });
		_members = new BranchedMembers(plugin, index, _sites, _names);
		_shape = plugin.refShape();
		_locals = new BranchLocals(_shape, _sites, _names);
		_parts = new ValueParts(plugin, _sites);
		_functionKinds = ShapeVocab.functionLikeKinds(_shape).concat(ShapeVocab.methodDeclKinds(_shape));
	}

	/** Why the type of the local or field declared at `decl` of `file` depends on the build, or null. */
	public inline function ofDeclaration(file: String, decl: Span): Null<String> {
		return ask(file, decl, declared);
	}

	/** Why the type of the value the function declared at `fn` of `file` returns depends on the build, or null. */
	public inline function ofResult(file: String, fn: Span): Null<String> {
		return ask(file, fn, result);
	}

	/** Why the type of the expression at `expr` of `file` depends on the build, or null. */
	public inline function ofExpression(file: String, expr: Span): Null<String> {
		return ask(file, expr, typed);
	}

	/** Why the type of the `index`-th parameter of the function declared at `fn` of `file` depends on the build, or null. */
	public function ofParameter(file: String, fn: Span, index: Int): Null<String> {
		return ask(file, fn, (node, site) -> {
			final param: Null<QueryNode> = node.children.filter(_sites.isParam)[index];
			return param == null ? null : declared(param, site);
		});
	}

	private function ask(file: String, at: Span, walk: (node: QueryNode, site: BranchSite) -> Null<String>): Null<String> {
		final site: Null<BranchSite> = _sites.at(file);
		if (site == null) return null;
		final node: Null<QueryNode> = TreePath.firstAround(site.tree, at, n -> TreePath.spansExactly(n, at));
		if (node == null) return null;
		_walked.clear();
		_names = new BranchedNames(
			_plugin, _index, CondRegionLiveness.provenAt(site.source, _shape, at.from, _plugin.lexicalRegions(site.source))
		);
		_members = new BranchedMembers(_plugin, _index, _sites, _names);
		_locals = new BranchLocals(_shape, _sites, _names);
		return walk(node, site);
	}

	/** The type of the value `node`: what it is composed of, down to a written type. */
	private function typed(node: QueryNode, s: BranchSite): Null<String> {
		final kind: String = node.kind;
		return if (kind == _shape.identKind)
			named(node, s)
		else if (kind == _shape.callKind)
			called(node, s)
		else if (_sites.isAccess(node))
			opened(node.children[0], s)
				?? used(_members.reached(node, s), BranchedMembers.valueTypes, true)
				?? _members.unlistedField(node, s)
		else if (kind == _shape.newExprKind)
			constructed(node, s)
		else if (_functionKinds.contains(kind))
			result(node, s)
		else if (_sites.isRegion(node))
			branched(node.children, s)
		else
			_parts.operands(node).findMap(child -> typed(child, s));
	}

	/** A value whose type is taken apart — a receiver, an iterable: `typed`, and the alias its type is written with. */
	private function opened(node: QueryNode, s: BranchSite): Null<String> {
		return typed(node, s) ?? (s.binder.receiverDecls(node) ?? []).findMap(decl -> _names.aliased(decl)) ?? takenOut(node, s);
	}

	/** An identifier: the binding it reads, the member or the type it names. */
	private function named(node: QueryNode, s: BranchSite): Null<String> {
		final binding: Binding = bindingOf(node, s);
		final source: Null<QueryNode> = binding.source;
		final local: Null<QueryNode> = binding.local;
		if (source != null) return opened(source, s);
		if (local == null) return importedBare(node, s) ?? used(_members.reached(node, s), BranchedMembers.valueTypes, true);
		final deciding: { node: QueryNode, reason: Null<String> } = _locals.deciding(local, node.span, s);
		return deciding.reason ?? declared(deciding.node, s);
	}

	/** The subject of the `switch` whose case pattern binds a name at `from`; null for a binding outside every pattern. */
	private function subjectAround(from: Int, s: BranchSite): Null<QueryNode> {
		final path: Array<QueryNode> = TreePath.ancestorsAt(s.tree, from);
		final arms: Array<QueryNode> = path.filter(n -> n.kind == _shape.caseBranchKind);
		final subjects: Array<QueryNode> = path.filter(n -> (_shape.switchKinds ?? []).contains(n.kind));
		return arms.length > 0 && path.contains(arms[arms.length - 1].children[0]) ? subjects[subjects.length - 1].children[0] : null;
	}

	/** A call: its receiver, then its result — and its arguments where the result may be taken from them. */
	private function called(call: QueryNode, s: BranchSite): Null<String> {
		final callee: QueryNode = call.children[0];
		final found: Array<ReachedMember> = _members.reached(callee, s);
		final head: Null<String> = if (_sites.isAccess(callee))
			opened(callee.children[0], s)
		else if (found.length == 0)
			typed(callee, s)
		else
			importedBare(callee, s);
		return head
			?? used(found, m -> [m.returnSource], true)
			?? (resultIsWritten(found) ? null : call.children.slice(1).findMap(argument -> typed(argument, s)));
	}

	/** Whether every declaration of `found` writes its result, and none with a type parameter a call binds. */
	private function resultIsWritten(found: Array<ReachedMember>): Bool {
		return found.length > 0 && found.foreach(r -> {
			final written: Null<String> = r.member.returnSource ?? r.member.typeSource;
			final parameters: Array<String> = r.host.type.typeParamNames.concat(r.member.typeParamNames);
			return written != null && !_names.headsOf(written).exists(head -> parameters.contains(head));
		});
	}

	/** A construction: the type it names, and its arguments where they decide the type's own arguments. */
	private function constructed(node: QueryNode, s: BranchSite): Null<String> {
		final name: Null<String> = node.name;
		return name == null
			? null
			: _names.imported(name.split('.')[0], s.info)
				?? builtBy(node, s).findMap(decl -> _names.aliased(decl))
				?? (bindsNothing(node, s) ? node.children.findMap(c -> typed(c, s)) : null);
	}

	/** The declarations the construction `node` names. */
	private function builtBy(node: QueryNode, s: BranchSite): Array<ResolvedType> {
		return switch s.binder.tierOf(node) {
			case Bound(decls): decls;
			case _: [];
		};
	}

	/** Whether the construction `node` leaves the type arguments of what it builds to inference. */
	private function bindsNothing(node: QueryNode, s: BranchSite): Bool {
		if (node.children.exists(c -> (_shape.typeAnnotationKinds ?? []).contains(c.kind))) return false;
		final decls: Array<ResolvedType> = builtBy(node, s);
		return decls.length == 0 || decls.exists(d -> d.type.typeParamArity > 0);
	}

	/** The type a function or lambda gives its result: the written one, else the values it returns. */
	private function result(fn: QueryNode, s: BranchSite): Null<String> {
		final written: Null<String> = CallGraphNames.returnSourceOf(fn, s.returns);
		if (written != null) return _names.spelled(written, s.info, fn.name ?? 'the function');
		final returned: Array<ReturnedValue> = _parts.returnedBy(fn);
		final values: Array<QueryNode> = returned.map(r -> r.value);
		return returned.exists(r -> !r.guarded) ? values.findMap(value -> typed(value, s)) : branched(values, s);
	}

	/** Values of which a build compiles some: one type only when each is a literal of it, or a single one is left to compile. */
	private function branched(values: Array<QueryNode>, s: BranchSite): Null<String> {
		final live: Array<QueryNode> = values.filter(v -> {
			final span: Null<Span> = v.span;
			return span == null || !_names.excludes(s.info.file, span.from);
		});
		if (live.length == 1) return typed(live[0], s);
		final literals: Array<Null<String>> = live.map(_parts.literalType);
		return literals.foreach(type -> type != null && type == literals[0])
			? null : 'a value its type is taken from is written per `#if` branch, ${BranchedNames.CONSEQUENCE}';
	}

	/** A declaration of `s`: the type it writes, else what the compiler infers one from. Walked once per question. */
	private function declared(node: QueryNode, s: BranchSite): Null<String> {
		final span: Null<Span> = node.span;
		if (span == null || !enter(s, span.from, 'typed')) return null;
		if (_functionKinds.contains(node.kind)) return result(node, s);
		final written: Null<String> = s.annotations[span.from];
		if (written != null) return _names.spelled(written, s.info, node.name ?? 'the declaration');
		final init: Null<QueryNode> = CtorFieldFold.declInitializer(node, _shape);
		final known: Null<String> = init == null ? null : typed(init, s);
		return if (known != null)
			known
		else if (_sites.isParam(node))
			expected(node, s) ?? usesOf(node, s)
		else if (init == null || leavesOpen(init, s))
			usesOf(node, s)
		else
			null;
	}

	/** Whether `init` leaves part of the declaration's type to its later uses: `null`, `[]`, a generic built with no arguments. */
	private function leavesOpen(init: QueryNode, s: BranchSite): Bool {
		return init.kind == _shape.nullLiteralKind
			|| (init.kind == _shape.arrayLiteralKind && init.children.length == 0)
			|| (init.kind == _shape.newExprKind && bindsNothing(init, s));
	}

	/** A lambda's parameter: what the call taking the lambda passes it. Null for the parameter of any other function. */
	private function expected(param: QueryNode, s: BranchSite): Null<String> {
		final taking: Null<{ call: QueryNode, lambda: QueryNode }> = callTaking(param, s);
		if (taking == null) return null;
		final call: QueryNode = taking.call;
		final callee: QueryNode = call.children[0];
		return (_sites.isAccess(callee) ? opened(callee.children[0], s) : null)
			?? passed(call, call.children.indexOf(taking.lambda), s)
			?? call.children.slice(1).findMap(c -> c == taking.lambda ? null : typed(c, s));
	}

	/** What the uses of the declaration `node` give its type: a value written into it, a parameter it is passed to. */
	private function usesOf(node: QueryNode, s: BranchSite): Null<String> {
		final name: Null<String> = node.name;
		final from: Null<Int> = node.span?.from;
		return name == null
			? null
			: _sites.hitsOf(name, s)
				.findMap(hit -> hit.bindingSpan?.from == from ? useOf(TreePath.ancestorsAt(s.tree, hit.span.from), s) : null);
	}

	/** What the read at the end of the node path `path` gives the type of the binding it reads. */
	private function useOf(path: Array<QueryNode>, s: BranchSite): Null<String> {
		final use: QueryNode = path[path.length - 1];
		final parent: QueryNode = path[path.length - 2];
		final outer: QueryNode = path[path.length - 3];
		if (parent.kind == _shape.assignKind) return parent.children.findMap(side -> typed(side, s));
		if (parent.kind == _shape.callKind) return passed(parent, parent.children.indexOf(use), s);
		final opens: Bool = outer.children[0] == parent && parent.children[0] == use;
		return opens && [_shape.callKind, _shape.assignKind].contains(outer.kind)
			? outer.children.slice(1).findMap(value -> typed(value, s))
			: null;
	}

	/** The parameter the child `at` of `call` binds, as the callee's declarations write it. */
	private function passed(call: QueryNode, at: Int, s: BranchSite): Null<String> {
		final found: Array<ReachedMember> = _members.reached(call.children[0], s);
		final position: Int = found.exists(r -> r.extension) ? at : at - 1;
		return used(found, m -> [m.paramTypeSources[position]], false);
	}

	/**
	 * A use of the member `found` declares: its declarations must write one type at each place `carried` reads when a branch
	 * holds one of them; a single one written with no type is walked where `follows` lets its own inference decide.
	 */
	private function used(found: Array<ReachedMember>, carried: CarriedTypes, follows: Bool): Null<String> {
		if (found.length == 0) return null;
		final first: ReachedMember = found[0];
		return _members.disagreement(found, carried)
			?? carried(first.member)
				.findMap(type -> type == null ? null : _names.spelled(type, first.host.file, BranchedMembers.labelOf(first)))
			?? (follows ? inferred(first) : null);
	}

	/** The type of the member `r`, written with none, as its own declaration infers it. */
	private function inferred(r: ReachedMember): Null<String> {
		final site: Null<BranchSite> = _sites.at(r.host.file.file);
		if (site == null) return null;
		final from: Int = r.member.declFrom;
		final node: Null<QueryNode> = TreePath.firstAround(site.tree, new Span(from, from), n -> n.span?.from == from);
		return node == null ? null : declared(node, site);
	}

	/** The import the identifier `node` reads (`BranchedNames.imported`), unless its own file declares what it reads. */
	private function importedBare(node: QueryNode, s: BranchSite): Null<String> {
		final name: Null<String> = node.name;
		return name == null || OperandBinder.bindsHere(_sites.hitOf(node, s)) ? null : _names.imported(name, s.info);
	}

	/** Whether the current question had not walked the declaration at `from` of `s` yet; it has now. */
	private function enter(s: BranchSite, from: Int, reading: String): Bool {
		final key: String = '$reading:${s.info.file}:$from';
		if (_walked.has(key)) return false;
		_walked.add(key);
		return true;
	}

	/** The call that takes the lambda `param` belongs to, and the lambda; null for the parameter of any other function. */
	private function callTaking(param: QueryNode, s: BranchSite): Null<{ call: QueryNode, lambda: QueryNode }> {
		final path: Null<Array<QueryNode>> = TreePath.pathAround(s.tree, param);
		return path == null || path[path.length - 3].kind != _shape.callKind
			? null : { call: path[path.length - 3], lambda: path[path.length - 2] };
	}

	/**
	 * What an alias per branch leaves open in the type of `node` itself: an element, an iterated value, a result a type parameter
	 * decides is named by an argument of another written type, where the alias is no longer read by its own name.
	 */
	private function takenOut(node: QueryNode, s: BranchSite): Null<String> {
		return if (node.kind == _shape.callKind)
			resultIsWritten(_members.reached(node.children[0], s)) ? null : handedTo(node, s)
		else if (node.kind == _shape.indexAccessKind)
			held(node.children[0], s)
		else if (node.kind == _shape.identKind)
			takenFrom(bindingOf(node, s), s)
		else if (_sites.isAccess(node)) {
			final found: Array<ReachedMember> = _members.reached(node, s);
			found.length == 0 || resultIsWritten(found) ? null : held(node.children[0], s);
		} else {
			partsOf(node, s).findMap(part -> takenOut(part, s));
		};
	}

	/** `takenOut` of the binding the identifier `node` reads. */
	private function takenFrom(binding: Binding, s: BranchSite): Null<String> {
		final source: Null<QueryNode> = binding.source;
		final local: Null<QueryNode> = binding.local;
		if (source != null) return held(source, s);
		if (local == null || _sites.annotationOf(local, s) != null || !enter(s, local.span?.from ?? 0, 'taken')) return null;
		final init: Null<QueryNode> = CtorFieldFold.declInitializer(local, _shape);
		final taking: Null<{ call: QueryNode, lambda: QueryNode }> = _sites.isParam(local) ? callTaking(local, s) : null;
		return if (taking != null)
			handedTo(taking.call, s)
		else if (init != null)
			takenOut(init, s)
		else
			null;
	}

	/** What the receiver and the arguments of `call` hold. */
	private function handedTo(call: QueryNode, s: BranchSite): Null<String> {
		final callee: QueryNode = call.children[0];
		return (_sites.isAccess(callee) ? held(callee.children[0], s) : null) ?? call.children.slice(1).findMap(c -> held(c, s));
	}

	/** An alias per branch in the type written for `node`, or for what `node` is taken out of. */
	private function held(node: QueryNode, s: BranchSite): Null<String> {
		final local: Null<QueryNode> = bindingOf(node, s).local;
		final own: Null<String> = local == null ? null : _sites.annotationOf(local, s);
		final init: Null<QueryNode> = local == null ? null : CtorFieldFold.declInitializer(local, _shape);
		if (own != null) return _names.opened(own, s.info);
		if (init != null) return enter(s, local?.span?.from ?? 0, 'held') ? held(init, s) : null;
		final reached: Array<ReachedMember> = _members.reached(node.kind == _shape.callKind ? node.children[0] : node, s);
		return typesWrittenIn(node, s).findMap(written -> _names.opened(written, s.info))
			?? reached.findMap(r -> {
				final written: Null<String> = r.member.returnSource ?? r.member.typeSource;
				return written == null ? null : _names.opened(written, r.host.file);
			})
			?? partsOf(node, s).findMap(part -> held(part, s))
			?? takenOut(node, s);
	}

	/** What the identifier `node` reads: a part of the value a loop walks or a `switch` matches, or a declaration of its function. */
	private function bindingOf(node: QueryNode, s: BranchSite): Binding {
		final hit: Null<RefHit> = _sites.hitOf(node, s);
		final from: Null<Int> = hit?.bindingSpan?.from;
		final bound: Null<QueryNode> = hit?.bindingNode;
		return {
			source: from == null ? null : LoopBinders.bindingAt(s.tree, from, _shape)?.iterable ?? subjectAround(from, s),
			local: bound != null && _locals.isLocal(bound) ? bound : null
		};
	}

	/** The types written in `node` itself: the type arguments of a construction, the type of a cast. */
	private function typesWrittenIn(node: QueryNode, s: BranchSite): Array<String> {
		final target: Null<String> = node.span == null ? null : s.casts[node.span.from];
		return target != null ? [target] : [
			for (c in node.children)
				if ((_shape.typeAnnotationKinds ?? []).contains(c.kind) && c.span != null) s.source.substring(c.span.from, c.span.to)
		];
	}

	/** The values `node` is composed of: none for a read, a call or a value of a written type, which are no composition. */
	private function partsOf(node: QueryNode, s: BranchSite): Array<QueryNode> {
		return if (node.kind == _shape.newExprKind)
			bindsNothing(node, s) ? node.children : []
		else if (_functionKinds.contains(node.kind))
			_parts.returnedBy(node).map(r -> r.value)
		else if (_sites.isAccess(node) || [_shape.callKind, _shape.indexAccessKind, _shape.identKind].contains(node.kind))
			[]
		else
			_parts.operands(node);
	}

}
