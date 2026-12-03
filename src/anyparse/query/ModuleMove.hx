package anyparse.query;

import anyparse.check.scan.UsingSites;
import anyparse.query.DeclaredSortedLists.SortedListPart;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.ImportOrder.ImportAnchor;
import anyparse.query.ImportOrder.ImportLine;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.ModuleMoveBindings.BindingDrift;
import anyparse.query.ModuleMoveBindings.BindingProbe;
import anyparse.query.ModulePathTokens.ModuleRename;
import anyparse.query.ModulePathTokens.TextEdit;
import anyparse.query.MoveSymbol.MoveChange;
import anyparse.query.PackageDocumentCarry.CarriedDocuments;
import anyparse.query.PackageDocumentCarry.RegistryDocument;
import anyparse.query.SymbolIndex.AmbientImportGroup;
import anyparse.query.SymbolIndex.FileInfo;
import anyparse.query.SymbolIndex.ImportInfo;
import anyparse.query.SymbolIndex.ImportKind;
import anyparse.query.TypePathRegistries.TypePathMove;
import anyparse.query.TypePathRegistries.TypePathRegistry;
import anyparse.runtime.Span;
import anyparse.util.Compare;
import haxe.Exception;
import haxe.ds.ArraySort;
import haxe.ds.Either;
import haxe.io.Path;

using anyparse.util.Groups;
using anyparse.util.Strings;
using Lambda;

/** One module to relocate: the file it is and the file it becomes (same name, another directory). */
typedef ModuleRelocation = { final from: String; final to: String; }

/**
 * A declared test layout: a module under `source` has its tests under `test` at the same relative directory, named
 * after the module plus one of `suffixes`. A relocated module's test relocates with it.
 */
typedef TestMirror = { final source: String; final test: String; final suffixes: Array<String>; }

/** Everything one relocation reads: the modules to move, the analysed modules, and the declared non-module texts. */
typedef ModuleMoveRequest = {

	final moves: Array<ModuleRelocation>;
	final scopeFiles: Array<{ file: String, source: String }>;

	/**
	 * The library sources a name may resolve to (the project's declared libraries and the std): read to place every name,
	 * never rewritten.
	 */
	final libraryFiles: Array<{ file: String, source: String }>;

	final textFiles: Array<{ file: String, source: String }>;
	final registries: Array<TypePathRegistry>;
	final sortedLists: Array<Array<SortedListPart>>;
	final mirrors: Array<TestMirror>;

}

/**
 * A performed relocation: every changed file under its NEW path (a relocated module's text included), the paths that stop
 * existing, every relocation (mirrored tests included), the module renames, and the imports written to keep a name's
 * meaning.
 */
typedef ModuleMoveOutcome = {
	final changes: Array<MoveChange>;
	final removed: Array<String>;
	final moves: Array<ModuleRelocation>;
	final renames: Array<ModuleRename>;
	final imports: Array<String>;
	final modules: Array<String>;
}

/**
 * The relocation's outcome: `Moved`, or `Refused` with every reason found, not only the first.
 */
enum ModuleMoveResult {
	Moved(outcome: ModuleMoveOutcome);
	Refused(reasons: Array<String>);
}

/** One validated relocation: the move, the module rename it performs, and the types it carries. */
private typedef PlannedMove = {
	final move: ModuleRelocation;
	final rename: ModuleRename;
	final oldPackage: String;
	final info: FileInfo;
}

/** A module's `using` statements in Haxe's ranking order: its ambient chain's, outermost first, then its own. */
private typedef UsingOrder = { final chain: Array<String>; final own: Array<String>; }

/** The relocations one request plans: the modules, and the ambient sources that travel with the modules they govern. */
private typedef PlannedSet = { final modules: Array<PlannedMove>; final sources: Array<ModuleRelocation>; }

/**
 * Relocate whole MODULES to another package — every type of the module, its module-private ones included, travels with
 * the file — and rewrite every reference so that each name means what it meant before.
 *
 * ALL OR NOTHING. The relocation either returns every rewrite it owes or refuses with every reason it found; it never
 * returns a partial rewrite. Three proofs stand behind a `Moved`:
 *
 *  - every SPELLING of a relocated module's path — an import, a `using`, an access grant, a qualified code reference, a
 *    string, a comment, a declared text file or registry — is a bounded token rewritten in place (`ModulePathTokens`); a
 *    spelling no token rewrite can follow (a path composed from its package at run time, a registry glob whose reach
 *    would change, a qualified path whose first segment a local name shadows) is a refusal;
 *  - every simple type NAME a relocated module or one of its readers writes binds the same declaration after the move as
 *    before (`ModuleMoveBindings`); a name that would drift gets the import that restores it, and a name no import
 *    restores is a refusal;
 *  - every rewritten module parses.
 *
 * An import run that was sorted stays sorted, and a declared sorted list stays sorted (`DeclaredSortedLists`). A directory's
 * ambient source (`import.hx`) is relocated with the modules it governs, never alone. The op is PURE: the caller reads
 * every file and decides whether to write, delete and create.
 */
@:nullSafety(Strict)
final class ModuleMove {

	/** The relocation `request` describes, read through `plugin`. */
	public static function run(request: ModuleMoveRequest, plugin: GrammarPlugin): ModuleMoveResult {
		final sourceOf: Map<String, String> = [ for (e in request.scopeFiles) e.file => e.source ];
		final pre: SymbolIndex = indexWith(request.scopeFiles, request.libraryFiles, plugin);
		final skipped: Null<String> = ScopeFiles.unparsedRefusal('move', pre.skippedFiles().filter(f -> sourceOf.exists(f)));
		if (skipped != null) return Refused([skipped]);
		final set: PlannedSet = switch planAll(withMirrors(request.moves, request.mirrors, sourceOf), pre, sourceOf, plugin) {
			case Left(reasons): return Refused(reasons);
			case Right(p): p;
		};
		final planned: Array<PlannedMove> = set.modules;
		final renames: Array<ModuleRename> = planned.map(p -> p.rename);
		final newPathOf: Map<String, String> = [ for (p in planned) p.move.from => p.move.to ];
		final travelled: Map<String, String> = newPathOf.copy();
		for (s in set.sources) travelled[s.from] = s.to;
		// Phase 1: every spelling rewritten, the package statements, sorted import runs and declared lists kept sorted.
		final texts: Map<String, String> = switch rewriteAll(request, planned, pre, plugin) {
			case Left(reasons): return Refused(reasons);
			case Right(t): t;
		};
		// Phase 2: every bare name keeps its meaning — repaired by an import where one restores it, refused where none does.
		// Then a qualified sub-type spelling read by module path, which no import changes, is written in full where the move
		// changes its reading — last, so it reads the imports phase 2 wrote, which could turn its head into a member access.
		final probes: Array<BindingProbe> = bindingProbes(request.scopeFiles, planned, newPathOf, plugin);
		final imports: Array<String> = [];
		switch repairBindings(request.scopeFiles, request.libraryFiles, texts, planned, travelled, probes, pre, plugin, imports) {
			case Left(found):
				return Refused(found);
			case Right(_):
		}
		final unqualified: Array<String> = qualifySpellings(
			request.scopeFiles, request.libraryFiles, texts, planned, travelled, pre, plugin
		);
		if (unqualified.length > 0) return Refused(unqualified);
		// Phase 3: the result parses, and the declared texts follow.
		return switch changesOf(request, texts, travelled, renames, plugin) {
			case Left(reasons): Refused(reasons);
			case Right(placeRegistries(request, _) => Left(reasons)): Refused(reasons);
			case Right(placeRegistries(request, _) => Right(placed)): Moved({
				changes: placed.changes,
				removed: set.sources.map(s -> s.from).concat(planned.map(p -> p.move.from)).concat(placed.removed),
				moves: set.sources.concat(planned.map(p -> p.move)),
				renames: renames,
				imports: imports,
				modules: modulesAfter(planned, pre)
			});
		};
	}

	/**
	 * The declared test companions of the module at `file` that exist (`exists`): the files each `mirrors` layout names for it,
	 * which a relocation carries along and a deletion only names.
	 */
	public static function companionsOf(file: String, mirrors: Array<TestMirror>, exists: String -> Bool): Array<String> {
		final out: Array<String> = [];
		final dir: String = Path.directory(file);
		final module: String = Path.withoutExtension(Path.withoutDirectory(file));
		for (mirror in mirrors) {
			final rel: Null<String> = relativeTo(dir, mirror.source);
			if (rel == null) continue;
			for (suffix in mirror.suffixes) {
				final companion: String = companionPath(mirror, rel, module, suffix, Path.extension(file));
				if (exists(companion)) out.push(companion);
			}
		}
		return out;
	}

	/** The source root `dir` sits in when its trailing directories spell `pkg`, else null. */
	public static function sourceRootOf(dir: String, pkg: String): Null<String> {
		var at: String = Path.removeTrailingSlashes(dir);
		final segments: Array<String> = pkg.split('.');
		var i: Int = segments.length - 1;
		while (i >= 0) {
			if (Path.withoutDirectory(at) != segments[i]) return null;
			final up: String = Path.removeTrailingSlashes(Path.directory(at));
			if (up == at) return null;
			at = up;
			i--;
		}
		return at;
	}

	/** Whether the package `pkg` holds the module path `module` (directly or in a sub-package). */
	private static inline function covers(pkg: String, module: String): Bool {
		return module.startsWith('$pkg.');
	}

	/** The companion of module `module` under `mirror`, at the directory `rel` of the layout's source root, for one `suffix`. */
	private static inline function companionPath(mirror: TestMirror, rel: String, module: String, suffix: String, ext: String): String {
		return Path.join([mirror.test, rel, '$module$suffix.$ext']);
	}

	/** `moves` plus, for each declared mirror, the moved module's own test when the analysed set holds it. */
	private static function withMirrors(
		moves: Array<ModuleRelocation>, mirrors: Array<TestMirror>, sourceOf: Map<String, String>
	): Array<ModuleRelocation> {
		final out: Array<ModuleRelocation> = moves.copy();
		for (m in moves) for (mirror in mirrors) {
			final fromRel: Null<String> = relativeTo(Path.directory(m.from), mirror.source);
			final toRel: Null<String> = relativeTo(Path.directory(m.to), mirror.source);
			if (fromRel == null || toRel == null) continue;
			final module: String = Path.withoutExtension(Path.withoutDirectory(m.from));
			final ext: String = Path.extension(m.from);
			for (suffix in mirror.suffixes) {
				final testFrom: String = companionPath(mirror, fromRel, module, suffix, ext);
				if (!sourceOf.exists(testFrom) || out.exists(o -> o.from == testFrom)) continue;
				out.push({ from: testFrom, to: companionPath(mirror, toRel, module, suffix, ext) });
			}
		}
		return out;
	}

	/** `dir` relative to `root` (`''` for `root` itself), or null when `dir` is not under it. */
	private static function relativeTo(dir: String, root: String): Null<String> {
		final d: String = Path.removeTrailingSlashes(dir);
		final r: String = Path.removeTrailingSlashes(root);
		if (d == r) return '';
		return d.startsWith('$r/') ? d.substr(r.length + 1) : null;
	}

	/** One relocation checked against the analysed set, or the reason it cannot be made. */
	private static function plan(
		m: ModuleRelocation, moves: Array<ModuleRelocation>, infoOf: Map<String, FileInfo>, sourceOf: Map<String, String>,
		plugin: GrammarPlugin
	): Either<String, PlannedMove> {
		final found: Null<FileInfo> = infoOf[m.from];
		if (found == null) return Left('${m.from} is not a parsed module under the scope');
		final info: FileInfo = found;

		if (Path.withoutDirectory(m.from) != Path.withoutDirectory(m.to))
			return Left('${m.from} -> ${m.to}: a relocation keeps the module name; renaming a module is a different change');
		if (info.pkg == '') return Left('${m.from} is in the root package, where its path is its bare name — not supported');
		final root: Null<String> = sourceRootOf(Path.directory(m.from), info.pkg);
		if (root == null) return Left('${m.from}: its directory does not spell its package "${info.pkg}"');
		final toDir: String = Path.directory(m.to);
		final toRoot: Null<String> = relativeTo(toDir, root) != null ? root : spelledRootOf(toDir, infoOf, plugin);
		final rel: Null<String> = toRoot == null ? null : relativeTo(toDir, toRoot);
		if (toRoot == null || rel == null || rel == '')
			return Left('${m.to} is not in a package under the source root $root, nor under one a module in or above its directory spells');
		final pkg: String = rel.split('/').join('.');
		if (!isPackagePath(pkg, plugin.refShape())) return Left('${m.to}: "$pkg" is not a package path');
		if (pkg == info.pkg) return Left('${m.from} is already in package $pkg');
		if (sourceOf.exists(m.to) || moves.count(o -> o.to == m.to) > 1) return Left('${m.to} already exists');
		final module: String = Path.withoutExtension(Path.withoutDirectory(m.from));
		return Right({
			move: m,
			rename: toRoot == root
				? { oldPath: info.module, newPath: '$pkg.$module' }
				: ModulePathTokens.crossRootRename(info.module, '$pkg.$module', root, toRoot),
			oldPackage: info.pkg,
			info: info
		});
	}

	/**
	 * `source` (the module at `file`) with every relocated path rewritten, each sorted import run it rewrote kept sorted,
	 * and — when the module itself moves — its package statement naming the new package; or every reason the rewrite
	 * cannot be proven.
	 */
	private static function rewriteModule(
		file: String, source: String, renames: Array<ModuleRename>, mover: Null<PlannedMove>, plugin: GrammarPlugin, declared: Array<Span>
	): Either<Array<String>, String> {
		final tokens: Array<TextEdit> = ModulePathTokens.edits(source, renames);
		if (tokens.length == 0 && mover == null) return Right(source);
		final tree: QueryNode = switch ParseGate.parse(plugin, source, file) {
			case Parsed(t): t;
			case Unparsed(message): return Left([message]);
		};
		final regions: Array<LexRegion> = plugin.lexicalRegions(source);
		final binders: Array<String> = binderNames(tree, plugin.refShape().declHostKinds);
		final reasons: Array<String> = [];
		for (e in tokens) if (!ModulePathTokens.inNonCode(e.span.from, regions)) {
			final head: String = source.substring(e.span.from, e.span.to).split('.')[0];
			if (binders.contains(head))
				reasons.push(
					'$file:${source.lineOf(e.span.from)} spells ${source.substring(e.span.from, e.span.to)} in code, and "$head'
					+ '" is also a name this file declares — the path may read as a member access on it; qualify it differently first'
				);
		}
		for (r in unsortedListRefusals(file, source, tree, renames, declared, plugin)) reasons.push(r);
		final runs: Array<TextEdit> = resortedRuns(source, tree, renames, plugin);
		final edits: Array<TextEdit> = tokens.filter(e -> !runs.exists(r -> e.span.from >= r.span.from && e.span.to <= r.span.to));
		for (r in runs) edits.push(r);
		if (mover != null) switch packageEdit(source, tree, mover, plugin) {
			case Left(message):
				reasons.push(message);
			case Right(edit):
				edits.push(edit);
		}
		return reasons.length > 0 ? Left(reasons) : Right(ModulePathTokens.apply(source, sorted(edits)));
	}

	/** The edit renaming the package statement of a relocated module, or why its statement cannot be found. */
	private static function packageEdit(
		source: String, tree: QueryNode, mover: PlannedMove, plugin: GrammarPlugin
	): Either<String, TextEdit> {
		final kind: Null<String> = plugin.refShape().packageDeclKind;
		final decl: Null<QueryNode> = kind == null ? null : tree.children.find(c -> c.kind == kind);
		final span: Null<Span> = decl?.span;
		if (span == null) return Left('${mover.move.from}: no package statement to rename');
		final text: String = source.substring(span.from, span.to);
		final at: Array<Int> = ModulePathTokens.occurrences(text, mover.oldPackage, true);
		if (at.length != 1) return Left('${mover.move.from}: its package statement does not spell "${mover.oldPackage}" once');
		final from: Int = span.from + at[0];
		final newPackage: String = mover.rename.newPath.substring(0, mover.rename.newPath.lastIndexOf('.'));
		return Right({ span: new Span(from, from + mover.oldPackage.length), text: newPackage });
	}

	/**
	 * One edit per import run the rename leaves out of the order it carried: the run's lines, rewritten, in that order
	 * again — so a run that was sorted is never handed back unsorted.
	 */
	private static function resortedRuns(
		source: String, tree: QueryNode, renames: Array<ModuleRename>, plugin: GrammarPlugin
	): Array<TextEdit> {
		final out: Array<TextEdit> = [];
		final header: QueryNode = ImportOrder.headerRootOf(tree, source, plugin);
		for (run in ImportOrder.runsOf(source, ImportOrder.slotsOf(header))) {
			final paths: Array<String> = [ for (line in run) line.path ];
			final order: Int = ImportOrder.orderOf(paths);
			if (order < 0) continue;
			final mapped: Array<String> = paths.map(ModulePathTokens.rewrite.bind(_, renames));
			if (mapped.join('\n') == paths.join('\n') || ImportOrder.sortedUnder(mapped, order)) continue;
			final idx: Array<Int> = [ for (i in 0...run.length) i ];
			ArraySort.sort(idx, (a, b) -> ImportOrder.compare(order, mapped[a], mapped[b]));
			final lines: Array<ImportLine> = idx.map(i -> run[i]);
			out.push({
				span: new Span(run[0].chunkFrom, run[run.length - 1].chunkTo),
				text: lines.map(l -> ModulePathTokens.rewrite(source.substring(l.chunkFrom, l.chunkTo), renames)).join('')
			});
		}
		return out;
	}

	/** The names `tree` declares on a node of one of `kinds` — what a qualified path's first segment could read as. */
	private static function binderNames(tree: QueryNode, kinds: Array<String>): Array<String> {
		final out: Array<String> = [];
		final stack: Array<QueryNode> = [tree];
		while (stack.length > 0) {
			final node: QueryNode = stack.pop() ?? tree;
			final name: Null<String> = node.name;
			if (name != null && kinds.contains(node.kind) && !out.contains(name)) out.push(name);
			for (c in node.children) stack.push(c);
		}
		return out;
	}

	/**
	 * A string literal that ends with the OLD package of a relocated module (`'pkg.sub.'`, `'pkg/sub/'`), or that IS that
	 * package held as a value (`'pkg.sub'`, `'….sub'`), composes a module path at run time, which the relocation cannot
	 * follow when the move EMPTIES that package — one refusal per such literal. A package that keeps a module (or receives
	 * one) still answers the composition.
	 */
	private static function compositionRefusals(
		files: Array<{ file: String, source: String }>, planned: Array<PlannedMove>, pre: SymbolIndex, plugin: GrammarPlugin
	): Array<String> {
		final packages: Array<String> = emptiedPackages(planned, pre);
		final prefixes: Array<String> = [ for (pkg in packages) for (prefix in ['$pkg.', '${ModulePathTokens.slashPath(pkg)}/']) prefix ];
		final lastSegments: Array<String> = packages.map(pkg -> pkg.substr(pkg.lastIndexOf('.') + 1));
		final out: Array<String> = [];
		for (e in files) if (lastSegments.exists(s -> e.source.indexOf(s) >= 0)) {
			final regions: Array<LexRegion> = plugin.lexicalRegions(e.source);
			final at: Array<{ offset: Int, what: String }> = [
				for (prefix in prefixes)
					for (o in ModulePathTokens.stringsEndingWith(e.source, regions, prefix)) { offset: o, what: prefix }
			];
			for (pkg in packages) for (o in ModulePathTokens.stringsNamingPackage(e.source, regions, pkg))
				at.push({ offset: o, what: pkg });
			for (a in at)
				out.push(
					'${e.file}:${Strings.lineOf(e.source, a.offset)} composes a path from "${a.what}" at run time — a module leaving '
					+ 'that package is not followed by it; spell the full path or move the composition first'
				);
		}
		return out;
	}

	/** Every declared registry's refusal: unreadable, or a glob whose reach over a relocated type flips. */
	private static function registryRefusals(
		registries: Array<TypePathRegistry>, textOf: Map<String, String>, planned: Array<PlannedMove>
	): Array<String> {
		final moved: Array<TypePathMove> = [ for (p in planned) for (t in p.info.types) if (!t.isPrivate) {
			final suffix: String = t.isMain ? '' : '.${t.name}';
			{ oldPath: p.rename.oldPath + suffix, newPath: p.rename.newPath + suffix };
		} ];
		final out: Array<String> = [];
		for (registry in registries) {
			final json: Null<String> = textOf[registry.file];
			if (json == null) {
				out.push('declared type-path registry ${registry.file} was not read');
				continue;
			}
			for (r in TypePathRegistries.globRefusals(registry, json, moved)) out.push(r);
		}
		return out;
	}

	/**
	 * The names whose meaning each file's relocation may change: in a relocated module every bare upper-initial name it
	 * writes, in any other module the names the relocated modules declare visibly that it writes — a private type is seen
	 * by its own module only, so no other module's reading of its name can drift.
	 */
	private static function bindingProbes(
		files: Array<{ file: String, source: String }>, planned: Array<PlannedMove>, newPathOf: Map<String, String>, plugin: GrammarPlugin
	): Array<BindingProbe> {
		final upper: Bool = plugin.refShape().typeNamesUpperInitial == true;
		final declared: Array<String> = [];
		for (p in planned) for (t in p.info.types) if (!t.isPrivate && !declared.contains(t.name)) declared.push(t.name);
		final out: Array<BindingProbe> = [];
		for (e in files) {
			final moved: Bool = newPathOf.exists(e.file);
			if (!moved && !declared.exists(name -> e.source.indexOf(name) >= 0)) continue;
			final names: Array<String> = [];
			for (o in ModulePathTokens.bareNames(e.source, ModulePathTokens.inertSpans(e.source, plugin), upper))
				if ((moved || declared.contains(o.name)) && !names.contains(o.name)) names.push(o.name);
			if (names.length > 0) out.push({ before: e.file, after: newPathOf[e.file] ?? e.file, names: names });
		}
		return out;
	}

	/**
	 * Write in full (`pkg.Mod.Sub`), in `texts`, every qualified sub-type spelling whose module-path reading the move changes
	 * (`ModuleMoveBindings.qualifiedDrifts`) — the one spelling of it no import affects. Every spelling no full path reads as
	 * before, and every full path whose first segment a name of the file would shadow, is a refusal.
	 */
	private static function qualifySpellings(
		files: Array<{ file: String, source: String }>, library: Array<{ file: String, source: String }>, texts: Map<String, String>,
		planned: Array<PlannedMove>, travelled: Map<String, String>, pre: SymbolIndex, plugin: GrammarPlugin
	): Array<String> {
		final shape: RefShape = plugin.refShape();
		final reasons: Array<String> = [];
		if (shape.qualifiedSubTypeByModulePath != true) return reasons;
		final newPathOf: Map<String, String> = [ for (p in planned) p.move.from => p.move.to ];
		final oldPathOf: Map<String, String> = [ for (p in planned) p.move.to => p.move.from ];
		final relocated: Array<String> = planned.map(p -> SourceText.lastSegment(p.rename.oldPath));
		final scanned: Array<{ before: String, after: String }> = spellingReaders(files, newPathOf, relocated);
		if (scanned.length == 0) return reasons;
		final edits: Map<String, Array<TextEdit>> = [];
		for (d in ModuleMoveBindings.qualifiedDrifts(
			pre, postIndex(files, library, texts, travelled, plugin), scanned, [ for (p in planned) p.rename.oldPath => p.rename.newPath ],
			relocated, plugin,
			[ for (e in files) e.file => e.source ], [ for (e in files) travelled[e.file] ?? e.file => texts[e.file] ?? e.source ]
		)) {
			final full: String = d.qualified ?? '';
			if (full == '') {
				reasons.push(
					'${d.file}: ${d.spelling} reads ${d.before} before the move and ${d.after} after it, and no full path gives it back'
				);
				continue;
			}
			final key: String = oldPathOf[d.file] ?? d.file;
			final list: Array<TextEdit> = edits[key] ?? [];
			list.push({ span: new Span(d.at, d.at + d.head.length), text: full });
			edits[key] = list;
		}
		for (file => list in edits) for (r in writeFullPaths(file, list, texts, plugin)) reasons.push(r);
		return reasons;
	}

	/**
	 * The modules whose qualified sub-type spellings a relocation may change, under their old and new paths: every relocated
	 * one, and every other one writing a relocated module's name before a dot.
	 */
	private static function spellingReaders(
		files: Array<{ file: String, source: String }>, newPathOf: Map<String, String>, relocated: Array<String>
	): Array<{ before: String, after: String }> {
		final out: Array<{ before: String, after: String }> = [];
		for (e in files) {
			final moved: Null<String> = newPathOf[e.file];
			if (moved != null || relocated.exists(r -> e.source.indexOf('$r.') >= 0)) out.push({ before: e.file, after: moved ?? e.file });
		}
		return out;
	}

	/**
	 * Apply `edits` — first names replaced by full module paths — to `file`'s text in `texts`; one refusal per full path whose
	 * first segment is also a name the file declares, where it may read as a member access.
	 */
	private static function writeFullPaths(
		file: String, edits: Array<TextEdit>, texts: Map<String, String>, plugin: GrammarPlugin
	): Array<String> {
		final text: String = texts[file] ?? '';
		final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, text);
		final binders: Array<String> = tree == null ? [] : binderNames(tree, plugin.refShape().declHostKinds);
		final reasons: Array<String> = [];
		for (e in edits) {
			final head: String = e.text.split('.')[0];
			if (binders.contains(head))
				reasons.push(
					'$file:${text.lineOf(e.span.from)} needs ${e.text} written in full, and "$head'
					+ '" is also a name this file declares — the full path may read as a member access on it; qualify it differently first'
				);
		}
		texts[file] = ModulePathTokens.apply(text, sorted(edits));
		return reasons;
	}

	/**
	 * Compare every probed name before and after, and every relocated module's `using` set; write the import each drifted
	 * name's old meaning needs (`exactRepair`, each at its sorted place) and the `using` each
	 * relocated module lost, compare again, and answer every difference that remains — `Right` when none does. `imports`
	 * collects what was written.
	 */
	private static function repairBindings(
		files: Array<{ file: String, source: String }>, library: Array<{ file: String, source: String }>, texts: Map<String, String>,
		planned: Array<PlannedMove>, newPathOf: Map<String, String>, probes: Array<BindingProbe>, pre: SymbolIndex, plugin: GrammarPlugin,
		imports: Array<String>
	): Either<Array<String>, Bool> {
		final renamed: Map<String, String> = [ for (p in planned) p.rename.oldPath => p.rename.newPath ];
		final before: Map<String, String> = [ for (e in files) e.file => e.source ];
		final post: SymbolIndex = postIndex(files, library, texts, newPathOf, plugin);
		final first: Array<BindingDrift> = driftsIn(post, files, texts, newPathOf, probes, pre, renamed, plugin, before, []);
		final reasons: Array<String> = [ for (d in first) if (d.repair == null) describeDrift(d) ];
		final lost: Map<String, Array<String>> = [];
		for (r in usingRefusals(planned, pre, post, lost, texts, plugin)) reasons.push(r);
		if (reasons.length > 0) return Left(reasons);
		if (first.length == 0 && !lost.keys().hasNext()) return Right(true);
		final inMeta: Array<String> = writeMetaPaths(texts, first, newPathOf, plugin);
		if (inMeta.length > 0) return Left(inMeta);
		final unwritten: Null<String> = writeRepairs(texts, repairsByFile(first), lost, newPathOf, post, plugin, imports);
		if (unwritten != null) return Left([unwritten]);
		final again: SymbolIndex = postIndex(files, library, texts, newPathOf, plugin);
		final second: Array<String> = driftsIn(again, files, texts, newPathOf, probes, pre, renamed, plugin, before, respelledSites(first))
			.map(describeDrift);
		for (r in usingRefusals(planned, pre, again, [], texts, plugin)) second.push(r);
		return second.length == 0 ? Right(true) : Left(second);
	}

	/** The index of the tree after the relocation: every module under its new path, with its rewritten text. */
	private static function postIndex(
		files: Array<{ file: String, source: String }>, library: Array<{ file: String, source: String }>, texts: Map<String, String>,
		newPathOf: Map<String, String>, plugin: GrammarPlugin
	): SymbolIndex {
		return indexWith(files.map(e -> { file: newPathOf[e.file] ?? e.file, source: texts[e.file] ?? e.source }), library, plugin);
	}

	/**
	 * The index over `files` read with `library` (resolution only,
	 * `ModuleMoveRequest.libraryFiles`), its virtual ambient chains attached.
	 */
	private static function indexWith(
		files: Array<{ file: String, source: String }>, library: Array<{ file: String, source: String }>, plugin: GrammarPlugin
	): SymbolIndex {
		final index: SymbolIndex = IndexScope.over(files.concat(library), plugin, library.map(e -> e.file));
		ModuleMoveBindings.attachVirtualAmbient(index, plugin);
		return index;
	}

	/** One drift as a refusal line. */
	private static function describeDrift(d: BindingDrift): String {
		return d.before == ModuleMoveBindings.UNKNOWN || d.after == ModuleMoveBindings.UNKNOWN
			? '${d.file}: what "${d.name}" means cannot be read ${d.before == ModuleMoveBindings.UNKNOWN ? 'before' : 'after'} the '
				+ 'move — an import or ambient source the analysed set does not hold may bind it; analyse that module too'
			: '${d.file}: "${d.name}" means ${d.before} before the move and ${d.after} after it'
				+ (d.repair == null ? ', and no import gives it back' : ' even with import ${d.repair}');
	}

	/** `edits` in ascending order of their start. */
	private static function sorted(edits: Array<TextEdit>): Array<TextEdit> {
		final out: Array<TextEdit> = edits.copy();
		ArraySort.sort(out, (a, b) -> Compare.compareInt(a.span.from, b.span.from));
		return out;
	}

	/** The drifts of `probes` between `pre` and `post`, the index of the tree `texts` describe now. */
	private static function driftsIn(
		post: SymbolIndex, files: Array<{ file: String, source: String }>, texts: Map<String, String>, newPathOf: Map<String, String>,
		probes: Array<BindingProbe>, pre: SymbolIndex, renamed: Map<String, String>, plugin: GrammarPlugin, before: Map<String, String>,
		respelled: Map<String, Array<Int>>
	): Array<BindingDrift> {
		final after: Map<String, String> = [ for (e in files) newPathOf[e.file] ?? e.file => texts[e.file] ?? e.source ];
		return ModuleMoveBindings.drifts(pre, post, probes, renamed, plugin, before, after, respelled);
	}

	/**
	 * Whether `path` imports a sub-type of the module `module` — `module.Sub` — which `import module;` binds; under a grammar
	 * whose type names are upper-initial (`shape.typeNamesUpperInitial`), `Sub` must be one.
	 */
	private static function isSubTypeOf(path: String, module: String, shape: RefShape): Bool {
		if (!path.startsWith('$module.')) return false;
		final rest: String = path.substr(module.length + 1);
		if (rest.length == 0 || rest.indexOf('.') >= 0 || !rest.isIdentifier()) return false;
		final initial: Int = rest.fastCodeAt(0);
		return shape.typeNamesUpperInitial != true || (initial >= 'A'.code && initial <= 'Z'.code);
	}

	/** Every relocation of `moves` planned against the analysed set `pre`, or every reason one cannot be. */
	private static function planAll(
		moves: Array<ModuleRelocation>, pre: SymbolIndex, sourceOf: Map<String, String>, plugin: GrammarPlugin
	): Either<Array<String>, PlannedSet> {
		final infoOf: Map<String, FileInfo> = [ for (fi in pre.allFiles()) fi.file => fi ];
		final reasons: Array<String> = [];
		final planned: Array<PlannedMove> = [];
		final sources: Array<ModuleRelocation> = [];
		for (m in moves) {
			final found: Null<FileInfo> = infoOf[m.from];
			if (
				found != null && plugin.ambientImportSites(m.from, found.pkg).contains(m.from)
			) switch planSource(m, moves, infoOf, sourceOf, plugin) {
				case Left(message):
					reasons.push(message);
				case Right(s):
					sources.push(s);
			} else switch plan(m, moves, infoOf, sourceOf, plugin) {
				case Left(message):
					reasons.push(message);
				case Right(p):
					planned.push(p);
			}
		}
		return reasons.length > 0 ? Left(reasons) : Right({ modules: planned, sources: sources });
	}

	/**
	 * One ambient source's relocation (`import.hx`: no package, no module path), or the reason it cannot be made. The chain it
	 * holds governs every module under its directory, so it travels only with ALL of them, each landing at the same place
	 * relative to it — and into a directory no other module stays in, since it would govern those too. Then every module
	 * keeps the chain it had.
	 */
	private static function planSource(
		m: ModuleRelocation, moves: Array<ModuleRelocation>, infoOf: Map<String, FileInfo>, sourceOf: Map<String, String>,
		plugin: GrammarPlugin
	): Either<String, ModuleRelocation> {
		if (Path.withoutDirectory(m.from) != Path.withoutDirectory(m.to))
			return Left('${m.from} -> ${m.to}: a relocation keeps the file name; renaming an ambient source is a different change');
		if (sourceOf.exists(m.to) || moves.count(o -> o.to == m.to) > 1) return Left('${m.to} already exists');
		final fromDir: String = Path.directory(m.from);
		final toDir: String = Path.directory(m.to);
		for (file => info in infoOf) {
			final rel: Null<String> = relativeTo(Path.directory(file), fromDir);
			if (rel == null || file == m.from || !plugin.ambientImportSites(file, info.pkg).contains(m.from)) continue;
			final moving: Null<ModuleRelocation> = moves.find(o -> o.from == file);
			if (moving == null || relativeTo(Path.directory(moving.to), toDir) != rel)
				return Left(
					'${m.from} governs $file, which does not move with it to $toDir — move every module under $fromDir to the same '
					+ 'place relative to its ambient source, or leave the source where it is'
				);
		}
		final stationary: Array<String> = [
			for (file in sourceOf.keys()) if (relativeTo(Path.directory(file), toDir) != null && !moves.exists(o -> o.from == file)) file
		];
		return stationary.length > 0
			? Left(
				'${m.from} would govern ${stationary.join(', ')} under $toDir, which stay where they are — their names would resolve '
				+ 'through a chain they never had; move the source to a directory no module stays in'
			)
			: Right(m);
	}

	/**
	 * Every module of the request with each relocated path rewritten (and a relocated module's package statement), keyed by
	 * its OLD path, the declared sorted lists put back in order; or every reason the rewrite cannot be proven.
	 */
	private static function rewriteAll(
		request: ModuleMoveRequest, planned: Array<PlannedMove>, pre: SymbolIndex, plugin: GrammarPlugin
	): Either<Array<String>, Map<String, String>> {
		final renames: Array<ModuleRename> = planned.map(p -> p.rename);
		final reasons: Array<String> = [];
		final texts: Map<String, String> = [];
		final declared: Map<String, Array<Span>> = declaredListSpans(request, plugin);
		for (e in request.scopeFiles) switch rewriteModule(
			e.file, e.source, renames, planned.find(p -> p.move.from == e.file), plugin, declared[e.file] ?? []
		) {
			case Left(found):
				for (r in found) reasons.push(r);
			case Right(text):
				texts[e.file] = text;
		}
		for (r in compositionRefusals(request.scopeFiles, planned, pre, plugin)) reasons.push(r);
		for (r in grantRefusals(request.scopeFiles, planned, plugin)) reasons.push(r);
		final textOf: Map<String, String> = [ for (e in request.textFiles) e.file => e.source ];
		for (r in registryRefusals(request.registries, textOf, planned)) reasons.push(r);
		if (reasons.length > 0) return Left(reasons);
		final sourceOf: Map<String, String> = [ for (e in request.scopeFiles) e.file => e.source ];
		for (parts in request.sortedLists) switch DeclaredSortedLists.resort(parts, sourceOf, texts, plugin) {
			case Left(message):
				reasons.push(message);
			case Right(edits):
				for (file => list in edits) texts[file] = ModulePathTokens.apply(texts[file] ?? '', sorted(list));
		}
		return reasons.length > 0 ? Left(reasons) : Right(texts);
	}

	/** Every changed file under its new path — each rewritten module re-parsed — and every declared text rewritten. */
	private static function changesOf(
		request: ModuleMoveRequest, texts: Map<String, String>, newPathOf: Map<String, String>, renames: Array<ModuleRename>,
		plugin: GrammarPlugin
	): Either<Array<String>, Array<MoveChange>> {
		final reasons: Array<String> = [];
		final changes: Array<MoveChange> = [];
		for (e in request.scopeFiles) {
			final text: String = texts[e.file] ?? e.source;
			final target: String = newPathOf[e.file] ?? e.file;
			if (text == e.source && target == e.file) continue;
			final refusal: Null<String> = ParseGate.refusal(plugin, text, 'rewritten $target');
			if (refusal != null) reasons.push(refusal);
			changes.push({ file: target, newSource: text });
		}
		for (e in request.textFiles) {
			final text: String = ModulePathTokens.rewrite(e.source, renames);
			if (text != e.source) changes.push({ file: e.file, newSource: text });
		}
		return reasons.length > 0 ? Left(reasons) : Right(changes);
	}

	/**
	 * `text` with `importLines` (importing `paths`, one each) written each at its sorted place in the import run that orders
	 * it (`MoveSymbol.importAnchor`), the rest where `MoveSymbol.carriedImportEdit` seats them, and `usingLines` written
	 * directly above the module's own first `using` — where they rank below it, as the ambient chain they replace did.
	 */
	private static function withImports(
		text: String, paths: Array<String>, importLines: Array<String>, usingLines: Array<String>, plugin: GrammarPlugin
	): String {
		var imported: String = text;
		final unplaced: Array<String> = [];
		for (i => line in importLines) {
			final anchor: ImportAnchor = MoveSymbol.importAnchor(imported, plugin, paths[i]);
			if (anchor.order < 0)
				unplaced.push(line);
			else
				imported = CanonicalEdit.applyEdits(imported, [{
					span: new Span(anchor.offset, anchor.offset),
					text: '${anchor.lead}$line\n${anchor.trail}'
				}]);
		}
		final insert: Null<{ span: Span, text: String }> = MoveSymbol.carriedImportEdit(imported, unplaced, plugin);
		if (insert != null) imported = CanonicalEdit.applyEdits(imported, [insert]);
		if (usingLines.length == 0) return imported;
		final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, imported);
		final own: Null<Array<ImportLine>> = tree == null
			? null
			: ImportOrder.usingLinesOf(imported, ImportOrder.headerRootOf(tree, imported, plugin));
		if (own == null || own.length == 0) {
			final append: Null<{ span: Span, text: String }> = MoveSymbol.carriedImportEdit(imported, usingLines, plugin);
			return append == null ? imported : CanonicalEdit.applyEdits(imported, [append]);
		}
		final at: Int = imported.lastIndexOf('\n', own[0].chunkFrom - 1) + 1;
		return (imported.substring(0, at) + usingLines.join('\n')) + '\n${imported.substring(at)}';
	}

	/** Whether `pkg` is a dotted package path the grammar accepts — each segment an identifier matching `packageSegmentPattern`. */
	private static function isPackagePath(pkg: String, shape: RefShape): Bool {
		final pattern: Null<String> = shape.packageSegmentPattern;
		final segment: Null<EReg> = pattern == null ? null : new EReg(pattern, '');
		return pkg.split('.').foreach(s -> Strings.isIdentifier(s) && (segment == null || segment.match(s)));
	}

	/**
	 * One refusal per relocated module whose ORDERED `using` list — the ambient chain's outermost first, then its own, each
	 * relocated path read under its new name — the move changes beyond repair: a gained module that could take over a call
	 * (`takeOvers`; one outranked wherever it offers is admitted), or a lost one that written just above the module's own
	 * `using`s would not stand where it stood (the later `using` wins a method two of them define). A repairable loss is
	 * recorded in `lost` under the module's new path.
	 */
	private static function usingRefusals(
		planned: Array<PlannedMove>, pre: SymbolIndex, post: SymbolIndex, lost: Map<String, Array<String>>, texts: Map<String, String>,
		plugin: GrammarPlugin
	): Array<String> {
		final renames: Array<ModuleRename> = planned.map(p -> p.rename);
		final methodsOf: (String) -> Null<Array<String>> = UsingSites.methodsOfModules(plugin, post);
		final out: Array<String> = [];
		for (p in planned) {
			final was: Null<FileInfo> = pre.fileInfo(p.move.from);
			final now: Null<FileInfo> = post.fileInfo(p.move.to);
			if (was == null || now == null) continue;
			final b: UsingOrder = usingsOf(was, path -> ModulePathTokens.rewrite(path, renames));
			final a: UsingOrder = usingsOf(now, path -> path);
			final before: Array<String> = lastWins(b.chain.concat(b.own));
			final after: Array<String> = lastWins(a.chain.concat(a.own));
			if (before.join('\n') == after.join('\n')) continue;
			final target: String = p.move.to;
			final gained: Array<String> = after.filter(u -> !before.contains(u));
			final source: Null<String> = texts[p.move.from];
			final taking: Array<String> = takeOvers(
				after, gained, source == null ? null : new UsingSites(source, plugin, target, post), methodsOf
			);
			if (taking.length > 0) {
				out.push(
					'$target gains `using ${taking.join(', ')}` through its new ambient chain — its extensions could take over a call '
					+ 'the module makes; move it where the chain does not change, or drop that `using` from the chain first'
				);
				continue;
			}
			final missing: Array<String> = before.filter(u -> !after.contains(u));
			final carried: Array<String> = lastWins(a.chain.concat(missing).concat(a.own)).filter(u -> !gained.contains(u));
			if (missing.exists(u -> u.startsWith('#')) || carried.join('\n') != before.join('\n'))
				out.push(
					'$target loses `using ${missing.join(', ')}`, and written into the module it would not keep its order among the '
					+ '`using`s still in force — the later one wins a method both define; move it where its ambient chain is kept'
				);
			else if (missing.length > 0)
				lost[target] = missing;
		}
		return out;
	}

	/**
	 * The `gained` statements of `after` (every `using` in force, lowest rank first) that could take a call over. One outranks
	 * only the statements ranked below it, so it takes a call over only where one of those may offer the same access
	 * (`UsingSites.contested`); a gained `using` with no such rival below it leaves every call where it was. No `sites` (the
	 * module's text is unknown) leaves every rival contesting.
	 */
	private static function takeOvers(
		after: Array<String>, gained: Array<String>, sites: Null<UsingSites>, methodsOf: (String) -> Null<Array<String>>
	): Array<String> {
		return gained.filter(
			g -> after.slice(0, after.indexOf(g)).exists(r -> sites == null || sites.contested(unguarded(g), unguarded(r), methodsOf))
		);
	}

	/** The module path of an entry of a `UsingOrder`, without the `#` that marks a guarded statement. */
	private static function unguarded(entry: String): String {
		return entry.startsWith('#') ? entry.substr(1) : entry;
	}

	/**
	 * The `using` statements in force in `info`, in the order Haxe ranks them — its ambient chain outermost first, then its
	 * own in source order — paths through `mapped`, a guarded one `#`-marked; `chain` and `own` apart.
	 */
	private static function usingsOf(info: FileInfo, mapped: (String) -> String): UsingOrder {
		final keyOf: (ImportInfo) -> String = imp -> (imp.guarded ? '#' : '') + mapped(imp.raw);
		final groups: Array<AmbientImportGroup> = info.ambientImports.copy();
		groups.reverse();
		return {
			chain: [ for (g in groups) for (imp in g.imports) if (imp.kind == ImportKind.Using) keyOf(imp) ],
			own: [ for (imp in info.imports) if (imp.kind == ImportKind.Using) keyOf(imp) ]
		};
	}

	/** The statements importing `imports` and bringing `usings` into scope, or the first path the grammar cannot spell one for. */
	private static function repairLines(
		imports: Array<String>, usings: Array<String>, plugin: GrammarPlugin
	): Either<String, Array<String>> {
		final out: Array<String> = [];
		for (pair in [{ paths: imports, isUsing: false }, { paths: usings, isUsing: true }]) for (p in pair.paths) {
			final line: Null<String> = ImportSpelling.statementOf(plugin.constructs(), p, pair.isUsing);
			if (line == null) return Left(p);
			out.push(line);
		}
		return Right(out);
	}

	/**
	 * One refusal per array literal of `tree` whose string entries were in an order before the rename and are not after it
	 * — a sorted list the project did not declare (`move.sortedLists`), which a rewrite in place would leave unsorted. A
	 * declared one (`declared`, its spans in this file) is re-sorted instead.
	 */
	private static function unsortedListRefusals(
		file: String, source: String, tree: QueryNode, renames: Array<ModuleRename>, declared: Array<Span>, plugin: GrammarPlugin
	): Array<String> {
		final kind: Null<String> = plugin.refShape().arrayLiteralKind;
		final out: Array<String> = [];
		if (kind == null) return out;
		final stack: Array<QueryNode> = [tree];
		while (stack.length > 0) {
			final node: QueryNode = stack.pop() ?? tree;
			for (c in node.children) stack.push(c);
			final found: Null<Span> = node.span;
			if (node.kind != kind || found == null || node.children.length < 2) continue;
			final span: Span = found;
			if (declared.exists(d -> d.from == span.from && d.to == span.to)) continue;
			final entries: Array<String> = [];
			for (c in node.children) {
				final cs: Null<Span> = c.span;
				final content: Null<String> = cs == null ? null : DeclaredSortedLists.plainContent(source.substring(cs.from, cs.to));
				if (content == null) break;
				entries.push(content);
			}
			if (entries.length != node.children.length) continue;
			final order: Int = ImportOrder.orderOf(entries);
			if (order >= 0 && !ImportOrder.sortedUnder(entries.map(ModulePathTokens.rewrite.bind(_, renames)), order))
				out.push(
					'$file:${source.lineOf(span.from)} holds a sorted list the move would leave unsorted — declare it in the '
					+ '"move" section\'s "sortedLists" so it is re-sorted'
				);
		}
		return out;
	}

	/** Per file, the spans of the declared sorted-list parts it holds, read off its text before the move. */
	private static function declaredListSpans(request: ModuleMoveRequest, plugin: GrammarPlugin): Map<String, Array<Span>> {
		final sourceOf: Map<String, String> = [ for (e in request.scopeFiles) e.file => e.source ];
		final out: Map<String, Array<Span>> = [];
		for (parts in request.sortedLists) for (part in parts) {
			final source: Null<String> = sourceOf[part.file];
			final tree: Null<QueryNode> = source == null ? null : ParseGate.parseOrNull(plugin, source);
			if (source == null || tree == null) continue;
			switch Address.resolve(tree, source, plugin, { select: part.select }) {
				case Ok(_, node) if (node?.span != null):
					final spans: Array<Span> = out[part.file] ?? [];
					spans.push(node?.span ?? new Span(0, 0));
					out[part.file] = spans;
				case _:
			}
		}
		return out;
	}

	/**
	 * One refusal per private-access grant (`RefShape.takesPrivateAccessMetaName` / `grantsPrivateAccessMetaName`) that names
	 * a PACKAGE holding a relocated module's old path and not its new one — the module leaves the grant's reach, which no
	 * rewrite of its path restores.
	 */
	private static function grantRefusals(
		files: Array<{ file: String, source: String }>, planned: Array<PlannedMove>, plugin: GrammarPlugin
	): Array<String> {
		final shape: RefShape = plugin.refShape();
		final tags: Array<String> = [ for (t in [shape.takesPrivateAccessMetaName, shape.grantsPrivateAccessMetaName]) if (t != null) t ];
		final metaKinds: Array<String> = plugin.metaShape().metaKinds;
		final out: Array<String> = [];
		for (e in files) if (tags.exists(t -> e.source.indexOf(t) >= 0)) {
			final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, e.source);
			if (tree != null)
				for (grant in grantedPaths(tree, e.source, tags, metaKinds))
					for (p in planned)
						if (
							isPackagePath(grant.path, shape)
							&& covers(grant.path, p.rename.oldPath)
							&& !covers(grant.path, p.rename.newPath)
						)
							out.push(
								'${e.file}:${Strings.lineOf(e.source, grant.at)} grants package ${grant.path} private access, and '
								+ '${p.rename.oldPath} leaves it for ${p.rename.newPath}'
								+ ' — the grant would no longer reach it; name the module in it first'
							);
		}
		return out;
	}

	/** Every argument path of a grant metadata (`tags`, on a node of `metaKinds`) in `tree`, with where it is written. */
	private static function grantedPaths(
		tree: QueryNode, source: String, tags: Array<String>, metaKinds: Array<String>
	): Array<{ path: String, at: Int }> {
		final out: Array<{ path: String, at: Int }> = [];
		final stack: Array<QueryNode> = [tree];
		while (stack.length > 0) {
			final node: QueryNode = stack.pop() ?? tree;
			for (c in node.children) stack.push(c);
			final name: Null<String> = node.name;
			if (name == null || !metaKinds.contains(node.kind) || !tags.contains(name)) continue;
			for (c in node.children) {
				final span: Null<Span> = c.span;
				if (span != null) out.push({ path: source.substring(span.from, span.to).trim(), at: span.from });
			}
		}
		return out;
	}

	/** The repair imports of `drifts`, per file, each once. */
	private static function repairsByFile(drifts: Array<BindingDrift>): Map<String, Array<String>> {
		final out: Map<String, Array<String>> = [];
		for (d in drifts) if (d.metaAt.length == 0) {
			final paths: Array<String> = out[d.file] ?? [];
			final repair: String = d.repair ?? '';
			paths.pushUnique(repair);
			out[d.file] = paths;
		}
		return out;
	}

	/**
	 * Write into `texts` (keyed by OLD path) each file's repair imports (`byFile`) and lost `using` statements (`lost`), both
	 * keyed by NEW path; `imports` collects the lines. The refusal when the grammar spells no such statement, else null.
	 */
	private static function writeRepairs(
		texts: Map<String, String>, byFile: Map<String, Array<String>>, lost: Map<String, Array<String>>, newPathOf: Map<String, String>,
		post: SymbolIndex, plugin: GrammarPlugin, imports: Array<String>
	): Null<String> {
		final oldPathOf: Map<String, String> = [ for (old => now in newPathOf) now => old ];
		final infoOf: Map<String, FileInfo> = [ for (fi in post.allFiles()) fi.file => fi ];
		for (file in [ for (f in byFile.keys()) f ].concat([ for (f in lost.keys()) if (!byFile.exists(f)) f ])) {
			final paths: Array<String> = [ for (p in byFile[file] ?? []) exactRepair(p, infoOf[file], post, plugin.refShape()) ];
			final importLines: Array<String> = switch repairLines(paths, [], plugin) {
				case Left(path): return '$file: the grammar declares no statement spelling to write $path';
				case Right(l): l;
			};
			final usingLines: Array<String> = switch repairLines([], lost[file] ?? [], plugin) {
				case Left(path): return '$file: the grammar declares no statement spelling to write $path';
				case Right(l): l;
			};
			final key: String = oldPathOf[file] ?? file;
			texts[key] = withImports(texts[key] ?? '', paths, importLines, usingLines, plugin);
			for (line in importLines.concat(usingLines)) imports.push('$file: $line');
		}
		return null;
	}

	/**
	 * The import path restoring a drifted name: `repair` itself, except that a module's MAIN type (`repair` naming a module of
	 * `post`) is imported by its own sub-type path (`pkg.Mod.Mod`) where the file (`info`) already imports that module's types
	 * one by one — a plain module import would bind every other type of it too.
	 */
	private static function exactRepair(repair: String, info: Null<FileInfo>, post: SymbolIndex, shape: RefShape): String {
		if (info == null || !post.allFiles().exists(fi -> fi.module == repair)) return repair;
		final oneByOne: Bool = info.imports.exists(
			imp -> !imp.guarded && imp.kind == ImportKind.Import && imp.alias == null && isSubTypeOf(imp.raw, repair, shape)
		);
		return oneByOne ? '$repair.${SourceText.lastSegment(repair)}' : repair;
	}

	/**
	 * The change set with the records of every package-keyed registry carried to the document of their new package: the
	 * documents emptied by it are removed, the ones it creates are written.
	 */
	private static function placeRegistries(
		request: ModuleMoveRequest, changes: Array<MoveChange>
	): Either<Array<String>, { changes: Array<MoveChange>, removed: Array<String> }> {
		var current: Array<MoveChange> = changes.copy();
		final removed: Array<String> = [];
		final placed: Array<TypePathRegistry> = request.registries.filter(r -> r.byPackage == true);
		final directories: Array<String> = [];
		for (registry in placed) if (!directories.contains(Path.directory(registry.file))) directories.push(Path.directory(registry.file));
		for (directory in directories) {
			final members: Array<TypePathRegistry> = placed.filter(r -> Path.directory(r.file) == directory);
			final documents: Array<RegistryDocument> = [
				for (r in members)
					for (e in request.textFiles)
						if (e.file == r.file) { file: e.file, source: current.find(c -> c.file == e.file)?.newSource ?? e.source }
			];
			final carried: CarriedDocuments = try
				PackageDocumentCarry.carry(documents, members[0].keys)
			catch (exception: Exception)
				return Left(['a "byPackage" registry cannot be carried: ${exception.message}']);
			for (emptied in carried.emptied) {
				current = current.filter(c -> c.file != emptied);
				removed.push(emptied);
			}
			for (written in carried.written) {
				current = current.filter(c -> c.file != written.file);
				current.push({ file: written.file, newSource: written.source });
			}
		}
		return Right({ changes: current, removed: removed });
	}

	/** `usings` with each path kept only at its last place: a `using` repeated further in is the same ranking as the later one alone. */
	private static function lastWins(usings: Array<String>): Array<String> {
		return [ for (i => u in usings) if (usings.lastIndexOf(u) == i) u ];
	}

	/**
	 * The old packages of `planned` the relocation EMPTIES — no module of `pre` stays in one and no relocation lands in it. A
	 * package that only keeps sub-packages counts as emptied: a composition under it can still reach a module that left.
	 */
	private static function emptiedPackages(planned: Array<PlannedMove>, pre: SymbolIndex): Array<String> {
		final leaving: Array<String> = planned.map(p -> p.move.from);
		final kept: Array<String> = [ for (fi in pre.allFiles()) if (!leaving.contains(fi.file)) fi.pkg ];
		for (p in planned) {
			final path: String = p.rename.newPath;
			kept.push(path.substr(0, path.lastIndexOf('.')));
		}
		final out: Array<String> = [];
		for (p in planned) if (!kept.contains(p.oldPackage) && !out.contains(p.oldPackage)) out.push(p.oldPackage);
		return out;
	}

	/** Every module path the project holds once `planned` ran: each unmoved module as indexed, each moved one under its new path. */
	private static function modulesAfter(planned: Array<PlannedMove>, pre: SymbolIndex): Array<String> {
		final leaving: Array<String> = planned.map(p -> p.move.from);
		final out: Array<String> = [ for (fi in pre.allFiles()) if (!leaving.contains(fi.file)) fi.module ];
		for (p in planned) out.push(p.rename.newPath);
		return out;
	}

	/**
	 * Writes each name that drifted inside a metadata argument in full (`BindingDrift.repair`) at every such site, and
	 * gives the file no import for it: the macro reads the argument where the generated code is built, in another module.
	 * Returns the reasons a file's own declarations make the full path unreadable.
	 */
	private static function writeMetaPaths(
		texts: Map<String, String>, drifts: Array<BindingDrift>, newPathOf: Map<String, String>, plugin: GrammarPlugin
	): Array<String> {
		final oldPathOf: Map<String, String> = [ for (old => now in newPathOf) now => old ];
		final edits: Map<String, Array<TextEdit>> = [];
		for (d in drifts) {
			final key: String = oldPathOf[d.file] ?? d.file;
			final list: Array<TextEdit> = edits[key] ?? [];
			for (at in d.metaAt) list.push({ span: new Span(at, at + d.name.length), text: d.repair ?? '' });
			edits[key] = list;
		}
		return [ for (file => list in edits) if (list.length > 0) for (r in writeFullPaths(file, list, texts, plugin)) r ];
	}

	/** Where each file (by its new path) had a name written in full in a metadata argument, as it was spelled before the move. */
	private static function respelledSites(drifts: Array<BindingDrift>): Map<String, Array<Int>> {
		final out: Map<String, Array<Int>> = [];
		for (d in drifts) out[d.file] = (out[d.file] ?? []).concat(d.metaWas);
		return out;
	}

	/**
	 * The source root that the nearest analysed module at or above `dir` spells (its directory less its package), so a
	 * relocation may cross into another source root of the project; null when no module there spells one. An ambient
	 * import source spells no package, so it never names a root.
	 */
	private static function spelledRootOf(dir: String, infoOf: Map<String, FileInfo>, plugin: GrammarPlugin): Null<String> {
		var nearest: Null<String> = null;
		var found: Null<String> = null;
		for (file => info in infoOf) {
			final home: String = Path.directory(file);
			if (relativeTo(dir, home) == null || (nearest != null && home.length <= nearest.length)) continue;
			if (plugin.ambientImportSites(file, info.pkg).contains(file)) continue;
			final root: Null<String> = info.pkg == '' ? home : sourceRootOf(home, info.pkg);
			if (root == null) continue;
			nearest = home;
			found = root;
		}
		return found;
	}

}
