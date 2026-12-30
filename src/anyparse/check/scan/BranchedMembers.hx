package anyparse.check.scan;

import anyparse.check.scan.BranchSites.BranchSite;
import anyparse.check.scan.CalleeResolver.ResolvedCallee;
import anyparse.query.AncestorTable;
import anyparse.query.ArgumentSlots.ArgumentFit;
import anyparse.query.ImportBindings;
import anyparse.query.StaticExtensions;
import anyparse.query.SymbolIndex;
import anyparse.query.TreePath;

using anyparse.util.Arrays;

/** The written types of a member one use of it carries: its result for a call, one parameter for an argument. */
typedef CarriedTypes = (member: MemberInfo) -> Array<Null<String>>;

/** One declaration a member name may reach: `branched` where only some builds reach it, `extension` through a `using`. */
typedef ReachedMember = {
	final member: MemberInfo;
	final host: ResolvedType;
	final branched: Bool;
	final extension: Bool;
}

/**
 * The one answer to "which declarations may this member name reach across the builds `names` holds in, and do they write one
 * type": the declarations of the receiver's own type in every `#if` branch, those of the supertypes each branch of a header
 * names, and those of the `using` each branch brings in.
 */
@:nullSafety(Strict) final class BranchedMembers {

	private final _index: SymbolIndex;
	private final _shape: RefShape;
	private final _sites: BranchSites;
	private final _names: BranchedNames;

	public function new(plugin: GrammarPlugin, index: SymbolIndex, sites: BranchSites, names: BranchedNames) {
		_index = index;
		_shape = plugin.refShape();
		_sites = sites;
		_names = names;
	}

	/** The declarations the callee or access `node` names; none for the overloads of one build, whose types no branch decides. */
	public function reached(node: QueryNode, s: BranchSite): Array<ReachedMember> {
		final name: Null<String> = node.name;
		if (name == null || readsLocal(node, s)) return [];
		final owners: Array<ResolvedType> = ownersOf(node, s);
		final own: Array<ReachedMember> = owners.flatMap(owner -> declaredBy(owner, name, []));
		final live: Array<ReachedMember> = (
			own.length > 0 ? own : reachedBeyond(node, name, owners, s)
		).filter(r -> carriesType(r) && !_names.excludes(r.host.file.file, r.member.declFrom));
		return live.length > 1 && !live.exists(r -> r.branched) ? [] : live;
	}

	/** Why the declarations `found` do not carry one type at each place `carried` reads, or null when they do. */
	public function disagreement(found: Array<ReachedMember>, carried: CarriedTypes): Null<String> {
		if (found.length < 2 || found.foreach(r -> _names.sameTypes(carried(found[0].member), carried(r.member)))) return null;
		final labels: Array<String> = found.map(labelOf).distinct();
		return labels.length == 1
			? '`${labels[0]}` ${BranchedNames.DIFFERS}'
			: '`'
				+ labels.join('` or `')
				+ '` is what one name reaches per `#if` branch and they do not all write one type, ${BranchedNames.CONSEQUENCE}';
	}

	/**
	 * Why the short-form structure field the access `node` reads has no one type: the index lists no such field under `#if`, so
	 * its declarations are read from the tree.
	 */
	public function unlistedField(node: QueryNode, s: BranchSite): Null<String> {
		return ownersOf(node, s).findMap(owner -> {
			final file: String = owner.file.file;
			final host: Null<BranchSite> = owner.type.isAnonStruct ? _sites.at(file) : null;
			final written: Array<Array<Null<String>>> = host == null ? [] : [
				for (field in shortFieldsUnder(host.tree))
					if (field.name == node.name)
						for (span in spanIn(field, owner))
							if (!_names.excludes(file, span.from)) [host.annotations[span.from]]
			];
			written.foreach(types -> _names.sameTypes(written[0], types))
				? null : '`${owner.type.name}.${node.name}` ${BranchedNames.DIFFERS}';
		});
	}

	/** The types whose members `node` may name: the receiver's, or for a bare name the enclosing one. */
	private function ownersOf(node: QueryNode, s: BranchSite): Array<ResolvedType> {
		if (_sites.isAccess(node)) return s.binder.receiverDecls(node.children[0]) ?? [];
		final span: Null<Span> = node.span;
		final enclosing: Null<ResolvedType> = span == null ? null : s.binder.enclosingDeclaration(span);
		return enclosing == null ? [] : [enclosing];
	}

	/** The declarations of `name` in `owner`, or in what it inherits from: every supertype a branch names, else the first. */
	private function declaredBy(owner: ResolvedType, name: String, below: Array<ResolvedType>): Array<ReachedMember> {
		if (below.exists(b -> AncestorTable.same(b, owner))) return [];
		final own: Array<MemberInfo> = owner.type.members.filter(m -> m.name == name);
		if (own.length > 0) return own.map(m -> reach(m, owner, inBranch(m, owner), false));
		final target: Null<ResolvedType> = _index.typing.ancestors.aliasTarget(owner);
		final above: Array<Array<ReachedMember>> = [
			for (type in (target == null ? liveSupertypes(owner) : [target])) {
				final found: Array<ReachedMember> = declaredBy(type, name, below.concat([owner]));
				if (found.length > 0) found;
			}
		];
		return headerBranches(owner) ? [ for (found in above) for (r in found) reach(r.member, r.host, true, false) ] : above[0] ?? [];
	}

	/** The supertypes the header of `owner` names in the branches a build may compile. */
	private function liveSupertypes(owner: ResolvedType): Array<ResolvedType> {
		final file: String = owner.file.file;
		final live: Array<String> = [
			for (clause in clausesOf(owner))
				for (span in spanIn(clause, owner))
					if (!_names.excludes(file, span.from))
						for (type in clause.children)
							if (type.name != null) type.name
		];
		return [ for (link in _index.typing.ancestors.links(owner)) if (live.contains(link.raw)) for (match in link.matches) match ].concat(
			[
				for (written in owner.type.supertypesWritten)
					for (path in _names.pathsPerBranch(written))
						for (match in _index.resolveTypeRefsFrom(path, file)) match
			]
		);
	}

	/** Whether the header of `owner` is written per branch: several declarations, a clause or a clause's type under `#if`. */
	private function headerBranches(owner: ResolvedType): Bool {
		final tree: Null<QueryNode> = _sites.at(owner.file.file)?.tree;
		return owner.type.branches.length > 1
			|| owner.type.supertypesWritten.exists(written -> _names.pathsPerBranch(written).length > 0)
			|| (tree != null && clausesOf(owner).exists(clause -> {
				final parent: Null<QueryNode> = TreePath.parentOf(tree, clause);
				return parent != null && _sites.isRegion(parent);
			}));
	}

	/** The `extends` / `implements` clauses of the declarations of `owner`. */
	private function clausesOf(owner: ResolvedType): Array<QueryNode> {
		final tree: Null<QueryNode> = _sites.at(owner.file.file)?.tree;
		return tree == null ? [] : clausesUnder(tree).filter(clause -> spanIn(clause, owner).length > 0);
	}

	private function clausesUnder(node: QueryNode): Array<QueryNode> {
		return (_shape.supertypeClauseKinds ?? []).contains(node.kind) ? [node] : node.children.flatMap(clausesUnder);
	}

	/** The span of `node` when one of the declarations of `owner` holds it, else none. */
	private function spanIn(node: QueryNode, owner: ResolvedType): Array<Span> {
		final span: Null<Span> = node.span;
		return span != null && owner.type.branches.exists(b -> b.span.from <= span.from && span.from < b.span.to) ? [span] : [];
	}

	/** The short-form fields under `node`, those of a field's own structure aside. */
	private function shortFieldsUnder(node: QueryNode): Array<QueryNode> {
		return node.children.flatMap(
			child -> (_shape.plainStructureFieldKinds ?? []).contains(child.kind) ? [child] : shortFieldsUnder(child)
		);
	}

	/** The extensions `name` each `using` of the file offers, from the nearest one up to the first every build brings in. */
	private function extensionsOf(name: String, owners: Array<ResolvedType>, s: BranchSite): Array<ReachedMember> {
		final offers: Array<{ certain: Bool, members: Array<ReachedMember> }> = [
			for (group in ImportBindings.groupsOf(s.info)) for (used in StaticExtensions.reversedUsings(group.imports)) {
				final compiled: Null<Bool> = _names.compiled(group.file, used.guarded, used.span);
				if (compiled != false)
					{
						certain: compiled == true,
						members: [
							for (host in _index.typing.extensions.usingHosts(used.raw)?.types ?? [])
								for (m in host.type.members)
									if (m.name == name && m.isStatic && fits(used.raw, owners, name))
										reach(m, host, compiled == null || inBranch(m, host), true)
						]
					}
			}
		].filter(offer -> offer.members.length > 0);
		final last: Int = offers.findIndex(offer -> offer.certain);
		return offers.slice(0, last < 0 ? offers.length : last + 1).flatMap(offer -> offer.members);
	}

	/** Whether the extension `name` of `path` may take a receiver of one of `owners`; one of an unknown type it may. */
	private function fits(path: String, owners: Array<ResolvedType>, name: String): Bool {
		return owners.length == 0 || owners.exists(owner -> _index.typing.extensions.offers(path, owner, name) != ArgumentFit.Misfits);
	}

	/** Whether `r` writes or infers a type of its own: an enum's constructor or value has the enum's. */
	private function carriesType(r: ReachedMember): Bool {
		final m: MemberInfo = r.member;
		return r.host.type.isAnonStruct
			|| ((_shape.memberDeclKinds ?? []).contains(m.kind) && (!r.host.type.isEnumAbstract || m.isStatic || isFunction(m)));
	}

	/** The declarations of `name` none of `owners` holds: what the callee resolves to, or an extension the usings per branch offer. */
	private function reachedBeyond(node: QueryNode, name: String, owners: Array<ResolvedType>, s: BranchSite): Array<ReachedMember> {
		final callee: Null<ResolvedCallee> = s.callees.resolve(node);
		return if (callee != null)
			callee.members.map(m -> reach(m, callee.host, inBranch(m, callee.host), callee.extension))
		else if (_sites.isAccess(node))
			extensionsOf(name, owners, s)
		else
			[];
	}

	/** Whether the bare name `node` reads a local, a parameter or a binder, which hides a member of its name. */
	private function readsLocal(node: QueryNode, s: BranchSite): Bool {
		final bound: Null<QueryNode> = _sites.hitOf(node, s)?.bindingNode;
		return bound != null && !(_shape.memberDeclKinds ?? []).contains(bound.kind);
	}

	/** The written types a member read as a value carries: a field's own, a method's parameters and result. */
	public static function valueTypes(m: MemberInfo): Array<Null<String>> {
		return isFunction(m) ? m.paramTypeSources.concat([m.returnSource]) : [m.typeSource];
	}

	/** How a reason names the declaration `r`. */
	public static function labelOf(r: ReachedMember): String {
		return '${r.host.type.name}.${r.member.name}';
	}

	private static inline function isFunction(m: MemberInfo): Bool {
		return m.signatures.length > 0;
	}

	private static inline function inBranch(member: MemberInfo, host: ResolvedType): Bool {
		return member.guarded || host.type.guarded;
	}

	private static function reach(member: MemberInfo, host: ResolvedType, branched: Bool, extension: Bool): ReachedMember {
		return {
			member: member,
			host: host,
			branched: branched,
			extension: extension
		};
	}

}
