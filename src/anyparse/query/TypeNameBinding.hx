package anyparse.query;

import anyparse.query.CondBranchPath.CondBranchIndex;
import anyparse.query.CondBranchPath.CondFrame;
import anyparse.query.ImportBindings.ImportFilter;
import anyparse.query.SymbolIndex.FileInfo;
import anyparse.query.SymbolIndex.ImportInfo;
import anyparse.query.SymbolIndex.ImportKind;
import anyparse.query.SymbolIndex.ResolvedType;
import anyparse.query.SymbolIndex.TypeDeclInfo;
import anyparse.util.Compare;
import haxe.io.Path;
import sys.FileSystem;

using anyparse.util.Strings;
using Lambda;

/** What one resolution tier says about a name — and, from `TypeNameBinding.tierOf`, what the whole order says. */
enum Tier {

	/** The tier binds the name, to these declarations. */
	Bound(decls: Array<ResolvedType>);

	/**
	 * The tier COULD bind the name but what it binds to is not in the index, so no lower tier may answer. What it may bind,
	 * when each candidate is read, is `TypeNameBinding.unknownCandidates`.
	 */
	Unknown;

	/**
	 * The tier provably does not bind the name; the next one is asked. From
	 * `tierOf`: it binds a built-in the index does not hold, or nothing at all.
	 */
	Free;

}

/** An import path as the compiler reads it (`TypeNameBinding.splitPath`): its module, then what follows it — a type, then a field. */
typedef ImportPath = { final module: String; final rest: Array<String>; }

/** One type a name may bind to (`TypeNameBinding.bindingsOf`): declarations of the index, or the path of a type outside it. */
enum NameTarget {
	InIndex(decls: Array<ResolvedType>);
	OutOfIndex(path: String);
}

/**
 * Every type a name may bind to on some build (`TypeNameBinding.bindingsOf`): `bound` wherever the order reads it,
 * null where nothing readable binds it; `guarded` on the builds a `#if`-guarded statement holds; `unlisted` where a
 * package wildcard the order cannot list may supply it.
 */
typedef NameTargets = {
	var bound: Null<NameTarget>;
	final guarded: Array<NameTarget>;
	final unlisted: Array<NameTarget>;
	var ?unreadable: Bool;
}

/**
 * The explicit statements and the package wildcards of a file and its ambient chain, each in the order the
 * compiler asks them: the file's own last to first, then each ambient source nearest first, last to first.
 */
private typedef StatementOrder = {

	final explicit: Array<ImportInfo>;
	final wildcards: Array<ImportInfo>;

	/** The `#if` branch the name is used in, null when the caller gave no offset. */
	final use: Null<Array<CondFrame>>;

}

/** The index's files by module and by package, and the std's own `StdTypes` files among them (`StdResolver.isStdFile`). */
private typedef Tables = {
	final modules: Map<String, Array<FileInfo>>;
	final packages: Map<String, Array<FileInfo>>;
	final stdTypes: Array<FileInfo>;
}

/** What one tier, or the order from one statement on, says about a name inside `TypeNameBinding`. */
private enum Answer {

	/** The tier does not bind the name; the next one is asked. */
	Pass;

	/** It binds the name to these declarations of the index. */
	Decls(decls: Array<ResolvedType>);

	/** It binds the name to a declaration the index does not hold — a built-in, a std or library type — at `path`. */
	Outside(path: String);

	/** It binds the name to one of `targets` on different builds — a `#if`-guarded statement's against the rest's — each read. */
	Either(targets: Array<NameTarget>);

	/**
	 * It may bind the name to something nothing here can read, so no lower tier may answer: at `path` when the statement
	 * or the package names one.
	 */
	Unreadable(path: Null<String>);

}

/** One file's `tierOf` answers by name and offset; `file` is the `FileInfo` they were read for, so another one of the path reads none. */
private typedef FileTiers = { final file: FileInfo; final answers: Map<String, Tier>; }

/**
 * What one `TypeNameBinding` has answered so far, so a run resolves each question once. Instance state of the run that built the index —
 * never shared across runs (docs/design-principles.md § 2).
 */
@:nullSafety(Strict) private final class NameMemos {

	/** File path -> its `#if` directive marks (`CondBranchPath.scan`), read on the first question about the file. */
	public final branches: Map<String, CondBranchIndex> = [];

	/**
	 * `splitPath` per import path, null included: `statementAnswer` reads every import of a file once per NAME the
	 * file asks about, and split the same path anew each time.
	 */
	public final importPaths: Map<String, Null<ImportPath>> = [];

	/** File path -> the `tierOf` answers read for it. */
	public final tiers: Map<String, FileTiers> = [];

	/** `packageAnswer` per package, name and mode. */
	public final packages: Map<String, Answer> = [];

	public function new() {}

}

/**
 * THE meaning of a SIMPLE type name written in a file, the one answer to "which declaration
 * does this simple type name bind" — the one implementation every reader of a bare
 * type name asks, through `TypeRefIndex.names` (`TypeRefIndex.resolveTypeRefAll` answers a simple
 * reference here too). Tier by tier, in the order the Haxe compiler resolves it (each tier probed on
 * 4.3.7, `docs/decisions.md`):
 *
 *  1. the module's own types, a private one included;
 *  2. the file's explicit imports — `import`, `using`, an alias by its alias name — the LAST statement
 *     binding the name winning: a module import binds the module's non-private types, `pkg.Mod.Sub` the
 *     one type, a static-field import none;
 *  3. the ambient `import.hx` chain's explicit imports, nearest source first, the last statement winning
 *     inside each;
 *  4. the types of the std module `StdTypes`, which the compiler imports into every module;
 *  5. the package wildcards — the file's own, then the chain's nearest first, the last statement first
 *     inside each — each binding its package's non-private MAIN types only;
 *  6. the file's package and then each parent package, then the toplevel one: non-private main types.
 *
 * A whitelist, not a search: a tier that could bind the name but whose target the index does not hold
 * — an import of an unindexed module (which may carry the name as a sub-type), an alias or an import of
 * an unindexed path, a wildcard over an unindexed package, a `#if`-guarded statement that binds it, an
 * ambient chain the index could not bound, a skipped file that could be the module — answers `Unknown`,
 * and no lower tier is asked. Answering from a lower tier there is how a same-package class shadowed a
 * `Null<…>` alias the compiler actually picked.
 *
 * The module and package tables built here once are the facts `ImportBindings` lists an import line's
 * names from (`importedTypes`, `wildcardTypes`), so the line ranks and the binding read one table.
 */
@:nullSafety(Strict) final class TypeNameBinding {

	/** The module the compiler imports into every module ahead of any wildcard, package or toplevel type. */
	public static final STD_TYPES_MODULE: String = 'StdTypes';

	/**
	 * Every name `StdTypes` declares on Haxe 4.3 — what its tier binds when neither the index nor the std
	 * listing (`StdTypes.moduleTypes`) can read the std's own `StdTypes.hx`. Such a name binds a built-in,
	 * never a project type the compiler does not pick; `TypeNameBindingTest` pins the list against the std.
	 */
	public static final STD_TYPE_NAMES: Array<String> = [
		'Void',
		'Float',
		'Int',
		'Single',
		'Null',
		'Bool',
		'Dynamic',
		'Iterator',
		'Iterable',
		'KeyValueIterator',
		'KeyValueIterable',
		'ArrayAccess'
	];

	/** The answers given so far in this run (`NameMemos`). */
	private final _memos: NameMemos = new NameMemos();

	/** Every indexed file, handed over by the owning `TypeRefIndex`. */
	private final _files: Array<FileInfo>;

	/** The files the index could not parse — each may be the module a package tier asks for. */
	private final _skipped: Array<String>;

	/** The grammar a module outside the index is read with (`StdTypes.moduleTypes`), and the run host when it is one. */
	private final _plugin: GrammarPlugin;

	/** The indexed files' texts, by path — where a use site's `#if` branch is read (`branchPathAt`). */
	private final _sources: Map<String, String>;

	/** The tables `tables` builds on the first question. */
	private var _tables: Null<Tables> = null;

	/**
	 * Built by the owning `TypeRefIndex` over the same files; `sources` are their texts, read for a use site's `#if` branch.
	 */
	public function new(files: Array<FileInfo>, skipped: Array<String>, sources: Map<String, String>, plugin: GrammarPlugin) {
		_files = files;
		_skipped = skipped;
		_sources = sources;
		_plugin = plugin;
	}

	/**
	 * Null when no tier provably answers; otherwise the declarations of the first tier that binds `name` — written at offset
	 * `at` of `fi` when the caller knows where (see `tierOf`).
	 */
	public function bind(name: String, fi: FileInfo, ?at: Int): Null<Array<ResolvedType>> {
		return switch tierOf(name, fi, at) {
			case Bound(decls): decls;
			case Unknown, Free: null;
		};
	}

	/**
	 * The whole resolution order's answer for `name` written in `fi` — at offset `at` when the caller knows where: `Bound` by
	 * the first tier that binds it to declarations of the index, `Unknown` when a tier could bind it to something the index
	 * cannot read, `Free` when it binds a declaration outside the index (a built-in, a std or library type) or nothing at all.
	 * The offset decides a `#if`-guarded statement: a use inside the statement's own branch is compiled only by the builds
	 * that hold the statement (`coGuarded`); without one, the other builds are asked too (`bothBuilds`).
	 *
	 * With `without`, one of the file's own statements, the order is asked as if it were deleted — what a rule removing a
	 * statement as redundant asks: the deletion changes no name exactly where both readings bind the same declarations.
	 */
	public function tierOf(name: String, fi: FileInfo, ?at: Int, ?without: ImportInfo): Tier {
		var answers: Null<Map<String, Tier>> = null;
		final key: String = at == null ? name : '$name@$at';
		if (without == null) {
			var entry: Null<FileTiers> = _memos.tiers[fi.file];
			if (entry == null || entry.file != fi) {
				entry = { file: fi, answers: [] };
				_memos.tiers[fi.file] = entry;
			}
			answers = entry.answers;
			final known: Null<Tier> = answers[key];
			if (known != null) return known;
		}
		final own: Array<TypeDeclInfo> = fi.types.filter(t -> t.name == name);
		final answered: Tier = if (own.length > 0) {
			Bound(own.map(t -> { file: fi, type: t }));
		} else {
			final order: StatementOrder = orderOf(fi, at);
			final asked: StatementOrder = without == null
				? order
				: {
					explicit: order.explicit.filter(o -> o != without),
					wildcards: order.wildcards.filter(o -> o != without),
					use: order.use
				};
			switch explicitFrom(name, fi, asked, 0, false) {
				case Decls(decls): Bound(decls);
				case Unreadable(_), Either(_): Unknown;
				case Outside(_), Pass: Free;
			}
		}
		if (answers != null) answers[key] = answered;
		return answered;
	}

	/**
	 * The resolution order's answer for the DOTTED type path `raw` written in `fi` (at offset `at` when the caller knows
	 * where), read in a type position or, `asValue`, as the head of an expression (`Mod.Sub.f()`). Each reading was compiled
	 * first on 4.3.7 (the resolution traps, `ResolveTrapsTest`):
	 *
	 *  - led by a package (`p.Mod`, `p.Mod.Sub`): the module the path names, and its type; a `p.Sub` no module is named by
	 *    binds a type an import of the file brings whose package is `p` and whose name is `Sub`, ahead of a module `p.Sub`;
	 *  - led by a module (`Mod.Sub`, `moduleRelative`): the modules named `Mod` in the order the compiler asks them, never the
	 *    file's own types nor an import of `Mod`.
	 */
	public function dottedTierOf(raw: String, fi: FileInfo, asValue: Bool, ?at: Int): Tier {
		final split: Null<ImportPath> = splitPath(raw);
		if (split == null || split.rest.length > 1) return Free;
		final rest: Array<String> = split.rest;
		if (split.module.indexOf('.') < 0) return rest.length == 1 ? moduleRelative(split.module, rest[0], fi, asValue, at) : Free;
		final files: Array<FileInfo> = tables().modules[split.module] ?? [];
		return rest.length == 1
			? tierIn(files, rest[0], fi, split.module)
			: importedByPackage(split.module, fi, at) ?? tierIn(files, SourceText.lastSegment(split.module), fi, split.module);
	}

	/**
	 * Whether the simple type name `name`, written in `fi` at offset `at`, binds the std's own declaration of it — what a
	 * rewrite asks before it trades a spelled std type for something the compiler resolves to the std directly: every
	 * declaration the order binds is the std's (`isOwn`, by default a std file), or it binds none the index holds; and no module
	 * of the name sits on disk in the file's package or a parent one (`shadowedOnDisk`), which a narrow run never indexed and
	 * the compiler reads ahead of the std's, whichever tier answered. An `Unknown` order answers false.
	 */
	public function bindsStdDeclaration(name: String, fi: FileInfo, at: Int, ?isOwn: (ResolvedType) -> Bool): Bool {
		final own: (ResolvedType) -> Bool = isOwn ?? r -> StdResolver.isStdFile(r.file.file);
		final decls: Array<ResolvedType> = switch tierOf(name, fi, at) {
			case Bound(found): found;
			case Free: [];
			case Unknown: return false;
		};
		return decls.foreach(own) && !shadowedOnDisk(name, fi.pkg, fi.file);
	}

	/**
	 * Whether the simple type name `name`, written in `fi` at offset `at`, provably binds NOTHING — the one answer to "is this
	 * written type name declared nowhere it can see": no tier of the order binds a declaration of the index or a path outside it
	 * (`bindingsOf`), the std declares no module or `StdTypes` type of the name at the toplevel or in
	 * the file's package chain, and no module of the name sits on disk in the file's package or a parent
	 * one. An `Unknown` order and a machine whose std cannot be found answer false: the first may bind
	 * what the index cannot read, the second would make every std name read as bound to nothing.
	 */
	public function bindsNothing(name: String, fi: FileInfo, at: Int): Bool {
		if (StdResolver.stdDir() == null || !tierOf(name, fi, at).match(Free)) return false;
		if (StdTypes.toplevelPath(name) != null || StdTypes.declaresToplevel(_plugin, name)) return false;
		final found: NameTargets = bindingsOf(name, fi, at);
		if (found.bound != null || found.guarded.length > 0 || found.unlisted.length > 0) return false;
		// `bindingsOf` lists only the std packages the index globs (`StdResolver.resolutionSpecs`); the file's own package chain may
		// sit in any other std package (`js.html`, `hl.uv`) and bind a module of the name from there.
		var scope: String = fi.pkg;
		while (scope != '') {
			if (StdTypes.moduleTypes(_plugin, '$scope.$name')?.exists(t -> t.name == name) == true) return false;
			scope = SourceText.parentPath(scope);
		}
		return !shadowedOnDisk(name, fi.pkg, fi.file);
	}

	/**
	 * The types the file's own `statement` brings into simple-name scope, when deleting it changes what none of them binds in
	 * `fi`: the order read with and `without` it binds each name to the same declarations, and where the binding comes from
	 * the file's package or a parent one, no nearer package holds a same-named module on disk the index did not read. Null
	 * when the statement brings no type the index lists, or any reading differs or is not known.
	 */
	public function keptWithout(statement: ImportInfo, fi: FileInfo): Null<Array<ResolvedType>> {
		final types: Null<Array<ResolvedType>> = statement.kind == ImportKind.Import ? importedTypes(statement.raw) : null;
		if (types == null || types.length == 0) return null;
		for (t in types) {
			final name: String = t.type.name;
			final kept: Array<ResolvedType> = switch tierOf(name, fi, null, statement) {
				case Bound(decls): decls;
				case Unknown, Free: return null;
			};
			if (!sameDecls(kept, types.filter(o -> o.type.name == name))) return null;
			final pkg: String = kept[0].file.pkg;
			final enclosing: Bool = pkg == '' || fi.pkg == pkg || fi.pkg.startsWith('$pkg.');
			final below: Int = pkg == '' ? 1 : pkg.split('.').length + 1;
			if (enclosing && shadowedOnDisk(name, fi.pkg, fi.file, below)) return null;
		}
		return types;
	}

	/**
	 * The types `name`, written in `fi` (at offset `at` when the caller knows where), may bind to where `tierOf` answers
	 * `Unknown` and every one of them is read: a `#if`-guarded statement's binding beside what the order binds on the builds
	 * without it, a build that binds nothing adding none (`bothBuilds`). Null when the order may bind something nothing here
	 * reads — an import of a module outside the index, a skipped file, an unbounded ambient chain — and for a name `tierOf`
	 * answers `Bound` or `Free`.
	 */
	public function unknownCandidates(name: String, fi: FileInfo, ?at: Int): Null<Array<NameTarget>> {
		if (fi.types.exists(t -> t.name == name)) return null;
		return switch explicitFrom(name, fi, orderOf(fi, at), 0, false) {
			case Either(targets): targets;
			case _: null;
		};
	}

	/**
	 * Every type `name`, written in `fi` (at offset `at` when the caller knows where), may be on some build — what a
	 * caller dispatching on each one asks, where `tierOf` answers one or none: `bound`, what the order binds it to wherever
	 * it can read the binding (null where nothing readable binds it); `guarded`, what it binds instead on the builds a
	 * `#if`-guarded statement holds; `unlisted`, what a package wildcard the order cannot list may supply. A binding is a
	 * declaration set of the index or the path of a type outside it (`InIndex`, `OutOfIndex`). The package tier reads the
	 * std core's modules beside the index's, package by package, as the compiler finds either
	 * on its class paths. `fileOnly` reads the module's own types and the file's own statements
	 * alone — what a fresh import of the file competes with, since it outranks every later tier.
	 */
	public function bindingsOf(name: String, fi: FileInfo, ?at: Int, fileOnly: Bool = false, ?keep: ImportFilter): NameTargets {
		final out: NameTargets = { bound: null, guarded: [], unlisted: [] };
		final own: Array<TypeDeclInfo> = fi.types.filter(t -> t.name == name);
		if (own.length > 0) {
			out.bound = InIndex(own.map(t -> { file: fi, type: t }));
			return out;
		}
		final order: StatementOrder = orderOf(fi, at, keep, fileOnly);
		for (imp in order.explicit) {
			final answer: Answer = statementAnswer(name, imp);
			// a module the order cannot read may hold the name as a sub-type, which no reading lists: a binding only of the
			// type the statement itself names
			if (answer.match(Pass) || (answer.match(Unreadable(_)) && !namesItsType(imp, answer))) continue;
			final binding: Null<NameTarget> = bindingOf(answer);
			if (answer.match(Unreadable(_))) out.unreadable = true;
			if (!imp.guarded || coGuarded(imp, fi, order.use)) {
				out.bound = binding;
				return out;
			}
			if (binding != null) out.guarded.push(binding);
		}
		if (fileOnly || !fi.ambientImportsBounded) return out;
		final std: Answer = stdTypesAnswer(name);
		if (!std.match(Pass)) {
			out.bound = bindingOf(std);
			return out;
		}
		for (w in order.wildcards) {
			final answer: Answer = wildcardAnswer(name, SourceText.parentPath(w.raw));
			final binding: Null<NameTarget> = bindingOf(answer);
			if (binding == null) continue;
			if (answer.match(Unreadable(_))) {
				out.unlisted.push(binding);
			} else if (w.guarded && !coGuarded(w, fi, order.use)) {
				out.guarded.push(binding);
			} else {
				out.bound = binding;
				return out;
			}
		}
		out.bound = bindingOf(memoisedPackageAnswer(name, fi.pkg, false, true));
		return out;
	}

	/**
	 * The declarations of the index whose canonical path (`canonicalPath`) is `path`: a module's main type at the module's
	 * path, a sub-type at the module's path and its own name.
	 */
	public function declsAt(path: String): Array<ResolvedType> {
		final last: String = SourceText.lastSegment(path);
		final mains: Array<ResolvedType> = [
			for (f in tables().modules[path] ?? []) for (t in f.types) if (t.isMain && t.name == last) { file: f, type: t }
		];
		return mains.length > 0 || path.indexOf('.') < 0 ? mains : [
			for (f in tables().modules[SourceText.parentPath(path)] ?? [])
				for (t in f.types)
					if (!t.isMain && t.name == last) { file: f, type: t }
		];
	}

	/** The indexed files of module `module` (`pkg.Mod`, a root module by its bare name), in index order. */
	public function filesOfModule(module: String): Array<FileInfo> {
		return (tables().modules[module] ?? []).copy();
	}

	/** The indexed std files of the module every module of the language imports without a statement (`StdTypes`). */
	public function implicitImportFiles(): Array<FileInfo> {
		return tables().stdTypes.copy();
	}

	/**
	 * The types an explicit `import` or `using` of `path` puts in simple-name scope: every non-private type of
	 * a module, the one type `pkg.Mod.Sub` names, none for a static-field import (`pkg.Mod.field`,
	 * `pkg.Mod.Type.field`). Null when the index does not hold the module, which may carry any sub-type.
	 */
	public function importedTypes(path: String, ?from: FileInfo): Null<Array<ResolvedType>> {
		final split: Null<ImportPath> = splitPath(path);
		if (split == null) return null;
		if (split.rest.length > 1) return [];
		final files: Array<FileInfo> = tables().modules[split.module] ?? [];
		final subtype: Null<String> = split.rest.length == 0 ? null : split.rest[0];
		if (files.length > 0) return typesIn(files, subtype, false);
		if (from == null || shadowedOnDisk(split.module.split('.').join('/'), from.pkg, from.file)) return null;
		final name: String = subtype ?? SourceText.lastSegment(split.module);
		if (_skipped.exists(f -> Path.withoutDirectory(f) == '${SourceText.lastSegment(split.module)}.hx')) return null;
		final host: Null<SymbolIndexHost> = _plugin is SymbolIndexHost ? cast _plugin : null;
		if (host != null && host.hasAnyResolutionScope() && host.moduleTypesInScope(split.module, name) != null) return null;
		final std: Null<FileInfo> = StdTypes.moduleFile(_plugin, split.module);
		return std == null ? null : typesIn([std], subtype, false);
	}

	/**
	 * The types a package wildcard `import pkg.*;` puts in simple-name scope: the non-private MAIN type of each
	 * module of `pkg`, never a sub-type. Null when the index holds no module of `pkg`.
	 */
	public function wildcardTypes(pkg: String): Null<Array<ResolvedType>> {
		final files: Array<FileInfo> = tables().packages[pkg] ?? [];
		return files.length == 0 ? null : typesIn(files, null, true);
	}

	/** The `#if` regions and branches open at offset `at` of `fi` (`CondBranchPath`), its directives read once per file. */
	public function branchPathAt(fi: FileInfo, at: Int): Array<CondFrame> {
		var index: Null<CondBranchIndex> = _memos.branches[fi.file];
		if (index == null) {
			final source: Null<String> = _sources[fi.file];
			final read: CondBranchIndex = source == null
				? [] : CondBranchPath.scan(source, _plugin.refShape(), _plugin.lexicalRegions(source));
			_memos.branches[fi.file] = read;
			index = read;
		}
		return CondBranchPath.pathAt(index, at);
	}

	/**
	 * The explicit statements and the package wildcards of `fi` and its ambient chain in the order the compiler asks them,
	 * and the `#if` branch of a use at `at`.
	 */
	private function orderOf(fi: FileInfo, at: Null<Int>, ?keep: ImportFilter, fileOnly: Bool = false): StatementOrder {
		final explicit: Array<ImportInfo> = [];
		final wildcards: Array<ImportInfo> = [];
		final groups: Array<Array<ImportInfo>> = fileOnly
			? [fi.imports] : [fi.imports].concat(fi.ambientImports.map(group -> group.imports));
		for (imports in groups) {
			final lastFirst: Array<ImportInfo> = imports.copy();
			lastFirst.reverse();
			for (imp in lastFirst) if (keep == null || keep(imp)) (imp.kind == ImportKind.Wild ? wildcards : explicit).push(imp);
		}
		return { explicit: explicit, wildcards: wildcards, use: at == null ? null : branchPathAt(fi, at) };
	}

	/**
	 * The answer of the order from explicit statement `at` on: each explicit statement, the LAST of a list first
	 * and the file's own list before the ambient chain's (nearest source first); then the chain's bound, the
	 * `StdTypes` tier and the wildcards. `strict` is set inside a `#if`-guarded statement's other build (`bothBuilds`).
	 */
	private function explicitFrom(name: String, fi: FileInfo, order: StatementOrder, at: Int, strict: Bool): Answer {
		for (i in at ... order.explicit.length) {
			final imp: ImportInfo = order.explicit[i];
			final guarded: Bool = imp.guarded && !coGuarded(imp, fi, order.use);
			switch statementAnswer(name, imp) {
				case Pass:
				case answer if (guarded):
					return bothBuilds(answer, explicitFrom(name, fi, order, i + 1, true));
				case answer:
					return answer;
			}
		}
		if (!fi.ambientImportsBounded) return Unreadable(null);
		return switch stdTypesAnswer(name) {
			case Pass: wildcardFrom(name, fi, order, 0, strict);
			case answer: answer;
		};
	}

	/**
	 * The answer of the order from wildcard `at` on: each package wildcard in the order the compiler asks them —
	 * the file's own last to first, then each ambient source nearest first — then the package tiers.
	 */
	private function wildcardFrom(name: String, fi: FileInfo, order: StatementOrder, at: Int, strict: Bool): Answer {
		for (i in at ... order.wildcards.length) {
			final w: ImportInfo = order.wildcards[i];
			final guarded: Bool = w.guarded && !coGuarded(w, fi, order.use);
			switch wildcardAnswer(name, SourceText.parentPath(w.raw)) {
				case Pass:
				case answer if (guarded):
					return bothBuilds(answer, wildcardFrom(name, fi, order, i + 1, true));
				case answer:
					return answer;
			}
		}
		return memoisedPackageAnswer(name, fi.pkg, strict);
	}

	/**
	 * What one explicit statement says about `name`: an alias binds only its alias name, to the type its path
	 * names; an `import` / `using` binds what `importedTypes` lists, and a module outside the index binds what
	 * `outsideTypes` reads of it.
	 */
	private function statementAnswer(name: String, imp: ImportInfo): Answer {
		final aliased: Bool = imp.kind == ImportKind.Alias;
		if (aliased && imp.alias != name) return Pass;
		final path: Null<String> = aliased ? imp.aliasTarget : imp.raw;
		final split: Null<ImportPath> = path == null ? null : importPathOf(path);
		if (split == null) return Unreadable(null);
		if (split.rest.length > 1 || (!aliased && split.rest.length == 1 && split.rest[0] != name)) return Pass;
		final wanted: String = if (split.rest.length == 1)
			split.rest[0]
		else if (aliased)
			SourceText.lastSegment(split.module)
		else
			name;
		// An alias of a module names its main type, and one whose module declares none names nothing that is known.
		final missing: Answer = aliased && split.rest.length == 0 ? Unreadable(null) : Pass;
		final files: Array<FileInfo> = tables().modules[split.module] ?? [];
		if (files.length > 0) {
			final decls: Array<ResolvedType> = typesIn(files, wanted, false);
			return decls.length > 0 ? Decls(decls) : missing;
		}
		final outside: Null<Array<TypeDeclInfo>> = outsideTypes(split.module, wanted);
		final bound: String = pathIn(split.module, wanted);
		return if (outside == null)
			Unreadable(bound)
		else if (outside.exists(t -> t.name == wanted && !t.isPrivate))
			Outside(bound)
		else
			missing;
	}

	/**
	 * The `StdTypes` tier: its declaration of `name` when the index holds the std's `StdTypes`, `Outside` for a
	 * name it declares that the index does not hold (a built-in), `Pass` for any other name.
	 */
	private function stdTypesAnswer(name: String): Answer {
		final std: Array<FileInfo> = tables().stdTypes;
		if (std.length > 0) {
			final decls: Array<ResolvedType> = typesIn(std, name, false);
			return decls.length > 0 ? Decls(decls) : Pass;
		}
		final outside: Null<Array<TypeDeclInfo>> = StdTypes.moduleTypes(_plugin, STD_TYPES_MODULE);
		final declared: Bool = outside == null ? STD_TYPE_NAMES.contains(name) : outside.exists(t -> t.name == name && !t.isPrivate);
		return declared ? Outside(name) : Pass;
	}

	/**
	 * What the package wildcard over `pkg` says about `name`: the non-private main type of module `pkg.name`. A
	 * field wildcard (`pkg.Mod.*`) imports statics, never a type; a package the index does not hold is read
	 * through `outsideTypes` only for a std core package, whose module list the std listing knows.
	 */
	private function wildcardAnswer(name: String, pkg: String): Answer {
		if (splitPath(pkg) != null) return Pass;
		final mains: Null<Array<ResolvedType>> = wildcardTypes(pkg);
		if (mains == null) return switch StdTypes.declaresModule(pkg, name) {
			case false: Pass;
			case true: declaresMain(outsideTypes('$pkg.$name', name), name, '$pkg.$name') ?? Unreadable('$pkg.$name');
			case null: Unreadable('$pkg.$name');
		};
		final named: Array<ResolvedType> = mains.filter(m -> m.type.name == name);
		return named.length > 0 ? Decls(named) : Pass;
	}

	/**
	 * The file's package, then each parent package, then the toplevel one: the non-private main type of a
	 * module named `name`. A file the parser skipped that could be that module makes the tier unreadable. A
	 * module outside the index is asked about only in a guarded statement's other build (`strict`), where binding
	 * one is an answer of its own rather than nothing; with `listed`, each package past the index also holds the std core
	 * modules the std listing knows (`StdTypes.declaresModule`) — the toplevel's none — found there before a farther package's.
	 */
	private function memoisedPackageAnswer(name: String, pkg: String, strict: Bool, listed: Bool = false): Answer {
		final key: String = '${strict ? 's' : 'l'}${listed ? 'L' : '.'}$pkg:$name';
		final known: Null<Answer> = _memos.packages[key];
		if (known != null) return known;
		final answered: Answer = packageAnswer(name, pkg, strict, listed);
		_memos.packages[key] = answered;
		return answered;
	}

	/** The walk `memoisedPackageAnswer` memoises; asked only through it. */
	private function packageAnswer(name: String, pkg: String, strict: Bool, listed: Bool): Answer {
		if (_skipped.exists(f -> f == '$name.hx' || f.endsWith('/$name.hx'))) return Unreadable(null);
		final packages: Map<String, Array<FileInfo>> = tables().packages;
		final chain: Array<String> = [];
		var p: String = pkg;
		while (p != '') {
			chain.push(p);
			p = SourceText.parentPath(p);
		}
		chain.push('');
		for (scope in chain) {
			final mains: Array<ResolvedType> = typesIn(packages[scope] ?? [], name, true);
			if (mains.length > 0) return Decls(mains);
			// In a guarded statement's other build a module nothing here can read is unknown, never taken as absent — but in a
			// package of the project, when no declared build can read it either: a library may share the package, as the std and
			// every library share the toplevel. One the index holds was read above.
			final module: String = scope == '' ? name : '$scope.$name';
			if (listed && scope != '' && StdTypes.declaresModule(scope, name) == true) return Outside(module);
			final outside: Null<Answer> = strict && !tables().modules.exists(module)
				? declaresMain(outsideTypes(module, name), name, module) ?? (
					scope != '' && packages.exists(scope) && RefactorSupport.moduleIsAbsent(_plugin, module) ? Pass : Unreadable(module)
				)
				: null;
			if (outside != null && !outside.match(Pass)) return outside;
		}
		return Pass;
	}

	/**
	 * The types named `name` the module `module`, which the index does not hold, declares — as the run's resolution scope
	 * reads it (`SymbolIndexHost.moduleTypesInScope`), else the std listing (`StdTypes.moduleTypes`); null when neither does.
	 */
	private function outsideTypes(module: String, name: String): Null<Array<TypeDeclInfo>> {
		final host: Null<SymbolIndexHost> = _plugin is SymbolIndexHost ? cast _plugin : null;
		final scoped: Null<Array<TypeDeclInfo>> = host != null && host.hasAnyResolutionScope()
			? host.moduleTypesInScope(module, name) : null;
		if (scoped != null) return scoped;
		final std: Null<Array<TypeDeclInfo>> = StdTypes.moduleTypes(_plugin, module);
		return std?.filter(t -> t.name == name);
	}

	/**
	 * The module, package and std `StdTypes` tables over the indexed files, built once.
	 */
	private function tables(): Tables {
		final known: Null<Tables> = _tables;
		if (known != null) return known;
		final built: Tables = { modules: [], packages: [], stdTypes: [] };
		for (f in _files) {
			final files: Array<FileInfo> = built.modules[f.module] ?? [];
			files.push(f);
			built.modules[f.module] = files;
			final siblings: Array<FileInfo> = built.packages[f.pkg] ?? [];
			siblings.push(f);
			built.packages[f.pkg] = siblings;
			if (f.module == STD_TYPES_MODULE && StdResolver.isStdFile(f.file)) built.stdTypes.push(f);
		}
		_tables = built;
		return built;
	}

	/**
	 * Whether the use at the `#if` branch `use` is compiled ONLY by builds that hold the file's own guarded statement `imp`:
	 * the use sits in the statement's branch, or in one of the same spelled condition chain (`CondBranchPath.within`). The
	 * other builds then compile no use of the name, so what it would bind there does not matter. An ambient source's
	 * statement is in another file and guards nothing here.
	 */
	private function coGuarded(imp: ImportInfo, fi: FileInfo, use: Null<Array<CondFrame>>): Bool {
		return use != null && fi.imports.contains(imp) && CondBranchPath.within(use, branchPathAt(fi, imp.span.from));
	}

	/** `splitPath(path)`, memoised for this binding (`_importPaths`). */
	private function importPathOf(path: String): Null<ImportPath> {
		if (_memos.importPaths.exists(path)) return _memos.importPaths[path];
		final split: Null<ImportPath> = splitPath(path);
		_memos.importPaths[path] = split;
		return split;
	}

	/**
	 * `Mod.Sub` written in `fi`: the first module named `module` that declares a visible `sub`, asked in the compiler's order —
	 * the package wildcards (the file's own last first, then the ambient chain's), the file's package, each parent, the
	 * toplevel. In a type position a module declaring no visible `sub` hands the question on; read as a value (`asValue`)
	 * the first module found ends it — where the head itself reads no member `sub`, which `TypingService.resolve` asks
	 * first. `Unknown` where a module the order asks may be one nothing here reads: a skipped file, a module of a
	 * package the index does not list, a `#if`-guarded wildcard the use is not inside.
	 */
	private function moduleRelative(module: String, sub: String, fi: FileInfo, asValue: Bool, at: Null<Int>): Tier {
		if (_skipped.exists(f -> f == '$module.hx' || f.endsWith('/$module.hx'))) return Unknown;
		final order: StatementOrder = orderOf(fi, at);
		final asked: Array<{ path: String, guarded: Bool, listed: Bool }> = [ for (w in order.wildcards) {
			final pkg: String = SourceText.parentPath(w.raw);
			{ path: '$pkg.$module', guarded: w.guarded && !coGuarded(w, fi, order.use), listed: tables().packages.exists(pkg) }
		} ];
		var scope: String = fi.pkg;
		while (true) {
			asked.push({ path: scope == '' ? module : '$scope.$module', guarded: false, listed: true });
			if (scope == '') break;
			scope = SourceText.parentPath(scope);
		}
		for (m in asked) {
			final files: Array<FileInfo> = tables().modules[m.path] ?? [];
			if (files.length == 0) {
				// a module the std holds, or a package nothing here lists may, which may declare `sub`
				final std: Null<Bool> = StdTypes.declaresModule(SourceText.parentPath(m.path), module);
				if (std == true || (std == null && !m.listed)) return Unknown;
				continue;
			}
			if (m.guarded) return Unknown;
			final found: Tier = tierIn(files, sub, fi, m.path);
			if (asValue || found.match(Bound(_))) return found;
		}
		return Free;
	}

	/**
	 * The type named `name` the module `module`, whose indexed files are `files`, declares where `fi` may name it: a non-private
	 * one, a private one only from the module itself. `Unknown` for a module the index does not hold that a skipped file may be.
	 */
	private function tierIn(files: Array<FileInfo>, name: String, fi: FileInfo, module: String): Tier {
		if (files.length == 0) return _skipped.exists(f -> f.endsWith('/${module.split('.').join('/')}.hx')) ? Unknown : Free;
		final decls: Array<ResolvedType> = [
			for (f in files) for (t in f.types) if (t.name == name && (!t.isPrivate || f.module == fi.module)) { file: f, type: t }
		];
		return decls.length > 0 ? Bound(decls) : Free;
	}

	/**
	 * What `p.Sub` binds through the file's imports (4.3.7 matches an imported type by its package and name, so an import of
	 * `p.M` or of `p.M.Sub` makes `p.Sub` name the sub-type `Sub` of `p.M`): `Bound` to the type an explicit import or `using`
	 * of `fi` or its ambient chain brings, `Unknown` where one may bring it unread (a module the index does not hold in
	 * package `p`, a `#if`-guarded statement the use is not inside); null when none does.
	 */
	private function importedByPackage(path: String, fi: FileInfo, at: Null<Int>): Null<Tier> {
		final pkg: String = SourceText.parentPath(path);
		final name: String = SourceText.lastSegment(path);
		final order: StatementOrder = orderOf(fi, at);
		for (imp in order.explicit) if (imp.kind != ImportKind.Alias) {
			final split: Null<ImportPath> = importPathOf(imp.raw);
			if (split == null || SourceText.parentPath(split.module) != pkg) continue;
			final types: Null<Array<ResolvedType>> = importedTypes(imp.raw);
			if (types == null) return Unknown;
			final named: Array<ResolvedType> = types.filter(t -> t.type.name == name);
			if (named.length == 0) continue;
			return imp.guarded && !coGuarded(imp, fi, order.use) ? Unknown : Bound(named);
		}
		return null;
	}

	/**
	 * The path the compiler names a declaration by: a module's main type by the module's path, a sub-type by the module's
	 * path and its own name.
	 */
	public static inline function canonicalPath(decl: ResolvedType): String {
		return ModuleScan.pathOfDecl(decl.file, decl.type);
	}

	/**
	 * Every dotted path that names `decl`, each once: its module's path and its name (`pkg.Mod.Name`), a main type's module
	 * path alone (`pkg.Mod`, which is also its package and its name), and a sub-type's package and its name — its runtime
	 * path (`Type.getClassName`), which no source can write for it, but a declaration of the classes made from a computed
	 * name spells.
	 */
	public static function namingPaths(decl: ResolvedType): Array<String> {
		final name: String = decl.type.name;
		final inModule: String = '${decl.file.module}.$name';
		final inPackage: String = decl.file.pkg == '' ? name : '${decl.file.pkg}.$name';
		return decl.type.isMain ? [decl.file.module, inModule] : [inModule, inPackage];
	}

	/**
	 * `path` split the way the compiler reads an import path: every leading segment that starts lower-case
	 * (after any underscores) is a package, the first that does not is the MODULE — a module name must start
	 * upper-case, the compiler refuses to import any other — and what follows names a type of it and then a
	 * static field. Null when no segment is a module: a package path.
	 */
	public static function splitPath(path: String): Null<ImportPath> {
		final segments: Array<String> = path.split('.');
		for (i in 0...segments.length) if (!isPackageSegment(segments[i]))
			return { module: segments.slice(0, i + 1).join('.'), rest: segments.slice(i + 1) };
		return null;
	}

	/**
	 * Whether a module named `typeName` may sit in the package of `file` or a parent one, where the compiler reads it ahead
	 * of the std's toplevel type and where a run that did not read it cannot see it. A name the always-imported std module
	 * declares (`TypeNameBinding.STD_TYPE_NAMES`) is bound before any package is asked. A file whose directory does not end
	 * in its package's path places no source root, and counts as shadowed. `fromDepth` skips the packages above that many
	 * segments — a caller holding the binding in one of them asks only the nearer ones.
	 */
	public static function shadowedOnDisk(typeName: String, pkg: String, file: String, fromDepth: Int = 0): Bool {
		if (TypeNameBinding.STD_TYPE_NAMES.contains(typeName)) return false;
		final segments: Array<String> = pkg == '' ? [] : pkg.split('.');
		final dirs: Array<String> = Path.normalize(Path.directory(file)).split('/');
		final rootLength: Int = dirs.length - segments.length;
		if (rootLength < 0 || dirs.slice(rootLength).join('/') != segments.join('/')) return true;
		final root: String = dirs.slice(0, rootLength).join('/');
		final moduleFile: String = '$typeName.${Path.extension(file)}';
		for (depth in fromDepth ... segments.length + 1)
			if (FileSystem.exists(Path.join([root].concat(segments.slice(0, depth)).concat([moduleFile])))) return true;
		return false;
	}

	/** Whether two answers name the same declarations, as files and spans. */
	public static function sameDecls(a: Array<ResolvedType>, b: Array<ResolvedType>): Bool {
		inline function keys(decls: Array<ResolvedType>): Array<String> {
			final out: Array<String> = decls.map(d -> '${d.file.file}#${d.type.span.from}');
			out.sort(Compare.compareString);
			return out;
		}
		return keys(a).join('|') == keys(b).join('|');
	}

	/** The path an import of module `module` names its type `name` by: the module's own for its main type. */
	private static inline function pathIn(module: String, name: String): String {
		return name == SourceText.lastSegment(module) ? module : '$module.$name';
	}

	/** Whether the statement `imp` names the type `answer` binds by its own path — the path written, or an alias's target. */
	private static function namesItsType(imp: ImportInfo, answer: Answer): Bool {
		final written: Null<String> = imp.kind == ImportKind.Alias ? imp.aliasTarget : imp.raw;
		return switch answer {
			case Unreadable(path), Outside(path):
				path != null && path == written;
			case _: false;
		};
	}

	/** What one tier's answer binds a name to: none for `Pass`, nor for an unreadable tier that names no path. */
	private static function bindingOf(answer: Answer): Null<NameTarget> {
		return switch answer {
			case Decls(decls): InIndex(decls);
			case Outside(path): OutOfIndex(path);
			case Unreadable(path): path == null ? null : OutOfIndex(path);
			// an `Either` is made only by a guarded statement against the rest of the order, and no tier read here is one
			case Either(_), Pass: null;
		};
	}

	/** Whether `segment` names a package: lower-case after any leading underscores, as the compiler tells one. */
	private static function isPackageSegment(segment: String): Bool {
		var i: Int = 0;
		while (i < segment.length && segment.fastCodeAt(i) == '_'.code) i++;
		if (i == segment.length) return true;
		final c: Int = segment.fastCodeAt(i);
		return c.isLower();
	}

	/**
	 * A `#if`-guarded statement answers `guarded` in the builds that compile it; `rest` is what the order answers in the
	 * builds that do not. One binding only when the statement binds declarations and the other builds bind the same ones or
	 * nothing at all — a build in which the name binds nothing does not compile a use of it; otherwise the bindings of both
	 * (`Either`), or `Unreadable` when either may be something nothing here reads.
	 */
	private static function bothBuilds(guarded: Answer, rest: Answer): Answer {
		switch [guarded, rest] {
			case [Decls(_), Pass]:
				return guarded;
			case [Decls(decls), Decls(other)] if (sameDecls(decls, other)):
				return guarded;
			case _:
		}
		final mine: Null<Array<NameTarget>> = targetsOf(guarded);
		final theirs: Null<Array<NameTarget>> = targetsOf(rest);
		return mine == null || theirs == null ? Unreadable(null) : Either(mine.concat(theirs));
	}

	/** Every type `answer` binds the name to, each read; none for `Pass`; null when it may be something nothing here reads. */
	private static function targetsOf(answer: Answer): Null<Array<NameTarget>> {
		return switch answer {
			case Pass: [];
			case Decls(decls): [InIndex(decls)];
			case Outside(path): [OutOfIndex(path)];
			case Either(targets): targets;
			case Unreadable(_): null;
		};
	}

	/**
	 * `Outside` at `path` when `types`, a module outside the index, declares a non-private main type `name`; `Pass` when
	 * not; null unread.
	 */
	private static function declaresMain(types: Null<Array<TypeDeclInfo>>, name: String, path: String): Null<Answer> {
		return if (types == null)
			null
		else if (types.exists(t -> t.name == name && t.isMain && !t.isPrivate))
			Outside(path)
		else
			Pass;
	}

	/** The non-private types `files` declare — named `name` unless it is null, main types only when `mainOnly`. */
	private static function typesIn(files: Array<FileInfo>, name: Null<String>, mainOnly: Bool): Array<ResolvedType> {
		return [
			for (f in files)
				for (t in f.types)
					if ((name == null || t.name == name) && (!mainOnly || t.isMain) && !t.isPrivate) { file: f, type: t }
		];
	}

}
