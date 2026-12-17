package anyparse.check.haxe;

import anyparse.ds.Set;
import anyparse.query.CondRegionLiveness;
import anyparse.query.GrammarPlugin;
import anyparse.query.ImportBindings;
import anyparse.query.MemberKinds;
import anyparse.query.NominalTypes;
import anyparse.query.ParseGate;
import anyparse.query.SourceText;
import anyparse.query.StaticExtensions;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeNameBinding;
import anyparse.query.TypeResolver;

private typedef ModuleEdges = { final runtime: Map<String, Bool>; final macroTime: Map<String, Bool>; final entryPoint: Bool; };

private typedef ModuleUses = {
	final file: FileInfo;
	final tree: QueryNode;
	final shape: RefShape;
	final index: SymbolIndex;
	final names: Map<String, Bool>;
	final aliases: Set<String>;
	final statics: Set<String>;
};

/**
 * The one answer to "which scanned Haxe modules are reached only through macro code". Written references form a
 * module graph. Macro references seed macro reach, and files outside that reach can still bring a helper into runtime.
 */
@:nullSafety(Strict) final class HaxeMacroReach {

	public static function onlyMacro(
		files: Array<{ file: String, source: String }>, plugin: GrammarPlugin, index: SymbolIndex
	): Map<String, Bool> {
		if (files.length < 2) return [];
		final scanned: Map<String, Bool> = [ for (entry in files) entry.file => true ];
		final names: Map<String, Bool> = [ for (fi in index.allFiles()) if (scanned.exists(fi.file)) for (t in fi.types) t.name => true ];
		final graph: Map<String, ModuleEdges> = [];
		for (entry in files) {
			final fi: Null<FileInfo> = index.fileInfo(entry.file);
			final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, entry.source);
			if (fi != null && tree != null) graph[fi.file] = dependencies(fi, entry.source, tree, plugin, index, names);
		}
		final macroRoots: Array<String> = [ for (edges in graph) for (file in edges.macroTime.keys()) file ];
		if (macroRoots.length == 0) return [];
		final macroFiles: Map<String, Bool> = reachable(graph, macroRoots, true);
		final runtimeRoots: Array<String> = [ for (file => edges in graph) if (edges.entryPoint || !macroFiles.exists(file)) file ];
		final runtimeFiles: Map<String, Bool> = reachable(graph, runtimeRoots, false);
		return [ for (file in macroFiles.keys()) if (graph.exists(file) && !runtimeFiles.exists(file)) file => true ];
	}

	private static function reachable(graph: Map<String, ModuleEdges>, roots: Array<String>, macroTime: Bool): Map<String, Bool> {
		final seen: Map<String, Bool> = [];
		final todo: Array<String> = roots.copy();
		while (todo.length > 0) {
			final file: Null<String> = todo.pop();
			if (file == null || seen.exists(file)) continue;
			seen[file] = true;
			final edges: Null<ModuleEdges> = graph[file];
			if (edges == null) continue;
			for (target in edges.runtime.keys()) todo.push(target);
			if (macroTime) for (target in edges.macroTime.keys()) todo.push(target);
		}
		return seen;
	}

	private static function dependencies(
		fi: FileInfo, source: String, tree: QueryNode, plugin: GrammarPlugin, index: SymbolIndex, names: Map<String, Bool>
	): ModuleEdges {
		final shape: RefShape = plugin.refShape();
		final macroSpans: Array<Span> = CondRegionLiveness.deadWithout(source, shape, 'macro', plugin.lexicalRegions(source));
		final quotes: Array<Span> = ReificationScan.quotationSpans(tree, plugin);
		collectMacroSpans(tree, shape, macroSpans);
		final edges: ModuleEdges = {
			runtime: [],
			macroTime: [],
			entryPoint: fi.types.exists(t -> t.members.exists(m -> m.isStatic && m.name == 'main'))
		};
		function record(target: String, at: Span): Void {
			if (target == fi.file) return;
			final destinations: Map<String, Bool> = ReificationScan.insideAny(macroSpans, at) ? edges.macroTime : edges.runtime;
			destinations[target] = true;
		}
		final uses: ModuleUses = {
			file: fi,
			tree: tree,
			shape: shape,
			index: index,
			names: names,
			aliases: new Set(),
			statics: new Set()
		};
		importedNames(uses, record);
		walkUses(tree, quotes, (node, name, at) -> for (target in valueFiles(uses, node, name, at)) record(target, at));
		final typeKinds: Array<String> = plugin.typeRefShape().typeRefKinds;
		walkUses(plugin.parseFileTypeRefs(source), quotes, (node, name, at) -> {
			if (typeKinds.contains(node.kind) && (names.exists(SourceText.lastSegment(name)) || uses.aliases.has(name)))
				for (target in typeFiles(name, fi, at.from, index)) record(target, at);
		});
		return edges;
	}

	private static function typeFiles(path: String, fi: FileInfo, at: Int, index: SymbolIndex): Array<String> {
		if (path.indexOf('.') >= 0) return index.refs.resolveTypeRefAll(path, fi, at).map(decl -> decl.file.file);
		final found: NameTargets = index.refs.names.bindingsOf(path, fi, at);
		final out: Array<String> = [];
		for (candidate in [found.bound].concat(found.guarded)) switch candidate {
			case InIndex(decls):
				for (decl in decls) out.push(decl.file.file);
			case _:
		}
		return out;
	}

	private static function collectMacroSpans(node: QueryNode, shape: RefShape, spans: Array<Span>): Void {
		final functions: Array<String> = shape.functionKinds ?? [];
		final macros: Array<String> = shape.typeBuildMacroMetaNames ?? [];
		for (i => child in node.children) {
			final span: Null<Span> = child.span;
			if (
				span != null && (
					(
						functions.contains(child.kind)
						&& MemberKinds.macroModifierPrecedes(node.children, i, shape.macroModifierKind, MemberKinds.isMemberDeclNode)
					) || (MemberKinds.META_KINDS.contains(child.kind) && macros.contains(child.name ?? ''))
				)
			)
				spans.push(span);
			else
				collectMacroSpans(child, shape, spans);
		}
	}

	private static function importedNames(uses: ModuleUses, record: (String, Span) -> Void): Void {
		final fi: FileInfo = uses.file;
		final isUsing: ImportFilter = StaticExtensions.usingFilter(fi);
		for (group in [fi.imports].concat(fi.ambientImports.map(ambient -> ambient.imports))) for (imp in group) {
			final path: Null<String> = SymbolIndex.pathImportedBy(imp);
			if (path == null) continue;
			final wildcard: Bool = ImportBindings.isWildcard(path);
			final split: Null<ImportPath> = TypeNameBinding.splitPath(wildcard ? ImportBindings.wildcardBase(path) : path);
			if (split == null) continue;
			if (imp.alias != null) uses.aliases.add(imp.alias);
			if (wildcard || isUsing(imp)) {
				final span: Span = fi.imports.contains(imp) ? imp.span : new Span(0, 0);
				for (module in uses.index.refs.names.filesOfModule(split.module)) record(module.file, span);
			} else if (split.rest.length > 0) {
				uses.statics.add(imp.alias ?? split.rest[split.rest.length - 1]);
			}
		}
	}

	private static function walkUses(node: QueryNode, quotes: Array<Span>, visit: (QueryNode, String, Span) -> Void): Void {
		final at: Null<Span> = node.span;
		if (at != null && ReificationScan.insideAny(quotes, at)) return;
		final name: Null<String> = node.name;
		if (name != null && at != null) visit(node, name, at);
		for (child in node.children) walkUses(child, quotes, visit);
	}

	private static function valueFiles(uses: ModuleUses, node: QueryNode, name: String, at: Span): Array<String> {
		final shape: RefShape = uses.shape;
		if (node.kind == shape.identKind && (uses.names.exists(name) || uses.aliases.has(name) || uses.statics.has(name))) {
			if (TypeResolver.identBindingFrom(node, uses.tree, shape) != null) return [];
			final named: Array<String> = typeFiles(name, uses.file, at.from, uses.index);
			if (uses.statics.has(name))
				for (binding in uses.index.values.importedStatics(uses.file, name, at.from).statics)
					for (decl in binding.decls) named.push(decl.file.file);
			return named;
		}
		final fieldKind: Null<String> = shape.fieldAccessKind;
		if (fieldKind == null || node.kind != fieldKind || !uses.names.exists(name)) return [];
		final path: Null<Array<String>> = NominalTypes.pathOf(node, shape.identKind, fieldKind);
		return path == null ? [] : typeFiles(path.join('.'), uses.file, at.from, uses.index);
	}

}
