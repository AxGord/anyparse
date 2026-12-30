package anyparse.check.scan;

import anyparse.query.CallGraphNames;
import anyparse.query.ParseGate;
import anyparse.query.Refs;
import anyparse.query.ShapeVocab;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoProvider;

/** One file of the index as the branch walk reads it: its declarations, its tree and the types it writes, by declaration offset. */
typedef BranchSite = {
	final info: FileInfo;
	final source: String;
	final tree: QueryNode;
	final binder: OperandBinder;
	final callees: CalleeResolver;
	final annotations: Map<Int, String>;
	final returns: Map<Int, String>;
	final casts: Map<Int, String>;
}

/**
 * The files of one index as `BranchDependence` and `BranchedMembers` read them, each parsed once: the one answer to "what does
 * the branch walk read of this file".
 */
@:nullSafety(Strict) final class BranchSites {

	private final _sites: Map<String, Null<BranchSite>> = [];

	/** The reads and writes of a name in a file, by file and name: one question asks after the same names over and over. */
	private final _hits: Map<String, Array<RefHit>> = [];

	private final _plugin: GrammarPlugin;
	private final _shape: RefShape;
	private final _index: SymbolIndex;

	public function new(plugin: GrammarPlugin, index: SymbolIndex) {
		_shape = plugin.refShape();
		_plugin = plugin;
		_index = index;
	}

	/** `file` as the walk reads it; null for a file the index holds no text of, or one that does not parse. */
	public function at(file: String): Null<BranchSite> {
		if (!_sites.exists(file)) _sites[file] = read(file);
		return _sites[file];
	}

	/** What the identifier `node` reads in its own file; null for a name nothing there declares. */
	public function hitOf(node: QueryNode, s: BranchSite): Null<RefHit> {
		final name: Null<String> = node.name;
		final span: Null<Span> = node.span;
		return name == null || span == null || node.kind != _shape.identKind
			? null : hitsOf(name, s).find(hit -> hit.span.from == span.from);
	}

	public function isAccess(node: QueryNode): Bool {
		return ShapeVocab.memberAccessKinds(_shape).contains(node.kind);
	}

	public function isRegion(node: QueryNode): Bool {
		return (_shape.conditionalRegionKinds ?? []).contains(node.kind);
	}

	/** The type written for the declaration `node`; null for one written without. */
	public function annotationOf(node: QueryNode, s: BranchSite): Null<String> {
		final from: Null<Int> = node.span?.from;
		return from == null ? null : s.annotations[from];
	}

	public function isParam(node: QueryNode): Bool {
		return (_shape.paramKinds ?? []).contains(node.kind);
	}

	/** Every read and write of `name` in the file of `s`, each with what it binds. */
	public function hitsOf(name: String, s: BranchSite): Array<RefHit> {
		final key: String = '${s.info.file}:$name';
		final known: Null<Array<RefHit>> = _hits[key];
		if (known != null) return known;
		final hits: Array<RefHit> = Refs.find(name, s.tree, _shape);
		_hits[key] = hits;
		return hits;
	}

	private function read(file: String): Null<BranchSite> {
		final info: Null<FileInfo> = _index.fileInfo(file);
		final source: Null<String> = _index.sourceOf(file);
		final provider: Null<TypeInfoProvider> = RunScan.typeInfoOf(_plugin);
		final tree: Null<QueryNode> = source == null ? null : ParseGate.parseOrNull(_plugin, source);
		if (info == null || source == null || provider == null || tree == null) return null;
		final binder: Null<OperandBinder> = OperandBinder.forFile(_plugin, file, source, tree, _index);
		return binder == null ? null : {
			info: info,
			source: source,
			tree: tree,
			binder: binder,
			callees: binder.callees(),
			annotations: provider.declaredTypeSources(source),
			returns: CallGraphNames.returnSourcesOf(_plugin, source),
			casts: provider.castTargetSources(source)
		};
	}

}
