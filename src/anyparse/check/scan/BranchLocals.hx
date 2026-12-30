package anyparse.check.scan;

import anyparse.check.scan.BranchSites.BranchSite;
import anyparse.query.CallGraphNames;
import anyparse.query.CtorFieldFold;
import anyparse.query.ShapeVocab;
import anyparse.query.TreePath;

/** One declaration of a scope: `guarded` where a region of the scope holds it. */
private typedef Entry = { final node: QueryNode; final guarded: Bool; }

/**
 * The one answer to "which declarations of a local, a parameter or a local function may this read bind across the builds
 * `names` holds in, and do they write one type".
 */
@:nullSafety(Strict) final class BranchLocals {

	private final _shape: RefShape;
	private final _sites: BranchSites;
	private final _names: BranchedNames;
	private final _localKinds: Array<String>;

	public function new(shape: RefShape, sites: BranchSites, names: BranchedNames) {
		_shape = shape;
		_sites = sites;
		_names = names;
		_localKinds = ShapeVocab.localOrParamKinds(shape).concat(ShapeVocab.nestedFunctionKinds(shape));
	}

	/** Whether `node` declares a name of a function's body: a member's name is read through its type. */
	public function isLocal(node: QueryNode): Bool {
		return _localKinds.contains(node.kind);
	}

	/** The one declaration a read at `use` of the name `bound` declares has its type from; the reason when none decides it. */
	public function deciding(bound: QueryNode, use: Null<Span>, s: BranchSite): { node: QueryNode, reason: Null<String> } {
		final all: Array<QueryNode> = declarationsOf(bound, use, s);
		final types: Array<Null<String>> = writtenBy(all[0], s);
		return {
			node: all[0],
			reason: all.length < 2 || all.foreach(d -> _names.sameTypes(types, writtenBy(d, s)))
				? null : '`${bound.name}` ${BranchedNames.DIFFERS}'
		};
	}

	/** The declarations a read at `use` may bind: the last one every build has, and each branch's after it. */
	private function declarationsOf(bound: QueryNode, use: Null<Span>, s: BranchSite): Array<QueryNode> {
		final path: Null<Array<QueryNode>> = TreePath.pathAround(s.tree, bound);
		if (path == null || use == null) return [bound];
		final scopes: Array<QueryNode> = path.filter(n -> n != bound && !_sites.isRegion(n));
		final seen: Array<Entry> = entriesOf(scopes[scopes.length - 1], false).filter(entry -> {
			final span: Null<Span> = entry.node.span;
			return entry.node.name == bound.name
				&& isLocal(entry.node)
				&& span != null && span.from <= use.from
				&& !_names.excludes(s.info.file, span.from);
		});
		final plain: Array<Entry> = seen.filter(entry -> !entry.guarded);
		final after: Int = plain.length == 0 ? 0 : seen.indexOf(plain[plain.length - 1]);
		return seen.length == 0 ? [bound] : seen.slice(after).map(entry -> entry.node);
	}

	/** The children of `node`, those of its regions in their place. */
	private function entriesOf(node: QueryNode, guarded: Bool): Array<Entry> {
		return [
			for (c in node.children) for (entry in (_sites.isRegion(c) ? entriesOf(c, true) : [{ node: c, guarded: guarded }])) entry
		];
	}

	/** The types the declaration `node` writes: a function's parameters and result, else its own or its literal's. */
	private function writtenBy(node: QueryNode, s: BranchSite): Array<Null<String>> {
		if (ShapeVocab.nestedFunctionKinds(_shape).contains(node.kind))
			return [ for (c in node.children) if (_sites.isParam(c)) _sites.annotationOf(c, s) ].concat([CallGraphNames.returnSourceOf(
				node, s.returns
			)]);
		final init: Null<QueryNode> = CtorFieldFold.declInitializer(node, _shape);
		return [
			_sites.annotationOf(node, s) ?? (init == null ? null : _shape.literalTypeNames?.get(init.kind))
		];
	}

}
