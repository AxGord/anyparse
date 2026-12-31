package anyparse.query;

import anyparse.query.SymbolIndex.FileInfo;
import anyparse.query.SymbolIndex.ImportInfo;
import anyparse.query.SymbolIndex.ImportKind;
import anyparse.query.SymbolIndex.ResolvedType;
import anyparse.query.SymbolIndex.TypeDeclInfo;
import anyparse.query.TypeNameBinding.NameTarget;
import anyparse.query.TypeNameBinding.NameTargets;
import anyparse.query.TypeNameBinding.Tier;
import anyparse.query.TypeSyntax.TypeSyntaxReader;

using anyparse.util.Groups;
using Lambda;

/**
 * The name -> DECLARATION layer of the index: which files declare a simple name, and which declaration a written type reference denotes
 * when it is read from a given file's scope — the one answer to "which declaration does this written type reference denote from this file".
 * A SIMPLE name is bound by `names` (`TypeNameBinding`), the compiler's resolution order and the one implementation of it:
 * `resolveTypeRefAll` answers a simple reference through it, and `ImportBindings` lists an import line's names from its tables.
 * Every type a name may be on some build — what the call graph dispatches on — is `names.bindingsOf`,
 * and a bare VALUE name is `ValueNameBinding`'s (`SymbolIndex.values`); a consumer adding another
 * reading of import statements re-opens the package-blind match this layer exists to remove.
 *
 * Split out of `SymbolIndex`, which keeps the indexed DATA and hands a `TypeRefIndex` to each of
 * its query layers at construction. Those layers depend on reference RESOLUTION, not on the
 * index object, and saying so in the constructor is what lets every layer be built before the
 * index finishes initialising.
 *
 * The `seen`-set helpers live here for the same reason: a `ResolvedType` is what this layer
 * produces, so its identity is this layer's to define.
 */
@:nullSafety(Strict) @:allow(anyparse.query.MemberLookup) final class TypeRefIndex {

	/** What a simple type name written in a file binds to, tier by tier in the compiler's order — the one reading of a bare name. */
	public final names: TypeNameBinding;

	/** Simple name -> each file entry declaring it once, in index order (`declaringFiles`): built with `_byName`. */
	private final _filesByName: Map<String, Array<FileInfo>> = [];

	/** Every indexed file's `FileInfo`, handed over by the owning index. */
	private final _files: Array<FileInfo>;

	/** File path -> its `FileInfo` (`fileNamed`): built on first need. */
	private var _byFile: Null<Map<String, FileInfo>> = null;

	/** Every declaration by simple name, with its file, in index order (`named`): built on first need. */
	private var _byName: Null<Map<String, Array<ResolvedType>>> = null;

	/**
	 * Built once by the owning `SymbolIndex`, before any layer that resolves through it; `skipped` are the files it could
	 * not parse, `sources` the texts of those it did, `plugin` the grammar a std module outside the index is read with.
	 */
	public function new(files: Array<FileInfo>, skipped: Array<String>, sources: Map<String, String>, plugin: GrammarPlugin) {
		_files = files;
		names = new TypeNameBinding(files, skipped, sources, plugin);
	}

	/**
	 * Mark `cur`'s resolved `(file, name)` identity in `seen` and answer whether this is its FIRST
	 * visit — the cycle guard every supertype walk opens with. A re-entered node answers false, and
	 * the caller ends that branch with its own not-found value.
	 */
	public inline function markSeen(cur: ResolvedType, seen: Array<String>): Bool {
		final key: String = seenKey(cur);
		if (seen.contains(key)) return false;
		seen.push(key);
		return true;
	}

	/** The `seen`-set identity of a resolved type: its declaring file plus its name — see `markSeen`. */
	public inline function seenKey(cur: ResolvedType): String {
		return '${cur.file.file}#${cur.type.name}';
	}

	/**
	 * Files declaring a top-level type named `typeName`. Length 0 / 1 /
	 * many is the ambiguity signal a move-symbol op tests before
	 * proceeding.
	 */
	public function declaringFiles(typeName: String): Array<FileInfo> {
		named(typeName);
		return (_filesByName[typeName] ?? []).copy();
	}

	/**
	 * Whether the index holds a type of the simple name `typeName` in any package — the one answer to "is this name taken
	 * anywhere in the index", what a rename's collision and a fail-closed veto ask. It reads no file, so it says nothing of
	 * what a written name denotes (`mayDenote`, `resolveTypeRefAll`).
	 */
	public function declaresName(typeName: String): Bool {
		return named(typeName).length > 0;
	}

	/**
	 * The ONE declaration the index holds of the simple name `name`, null for none or several — the one answer to "is this name
	 * declared exactly once, and by what" where nothing is written in a file to read (`TypingService.resolve` when it is). Copies of
	 * one std module count as several here, `oneDeclaration` reads them as one.
	 */
	public function onlyDeclaration(name: String): Null<ResolvedType> {
		final decls: Array<ResolvedType> = named(name);
		return decls.length == 1 ? decls[0] : null;
	}

	/** The path of every file declaring a type of the simple name `typeName` — what a refusal names and counts, no file's content. */
	public function declaringPaths(typeName: String): Array<String> {
		return declaringFiles(typeName).map(f -> f.file);
	}

	/** Whether a file outside the auto-discovered std declares a type of the simple name `typeName`, which a written name may then mean. */
	public function declaredOutsideStd(typeName: String): Bool {
		return named(typeName).exists(r -> !StdResolver.isStdFile(r.file.file));
	}

	/** Every indexed type decl whose simple name is `name`, across all files. */
	public function declsNamed(name: String): Array<TypeDeclInfo> {
		return resolvedDeclsNamed(name).map(r -> r.type);
	}

	/**
	 * Every indexed decl named `typeName` (simple name), each paired with its declaring file.
	 */
	public function resolvedDeclsNamed(typeName: String): Array<ResolvedType> {
		return named(typeName).map(r -> { file: r.file, type: r.type });
	}

	/**
	 * The simple name of the type `name` stands for through its typedef alias hops (`typedef A = B`): each hop the ONE
	 * declaration of its name, its target resolved where that declaration writes it (`resolveTypeRef`). `name` itself when
	 * it aliases nothing (a typedef of a structure, one re-exporting a type of its own name); the target's written simple name
	 * when a hop leaves the index; the name reached when a hop is no single declaration, or loops.
	 */
	public function aliasedName(name: String): String {
		var at: String = name;
		final seen: Array<String> = [];
		while (!seen.contains(at)) {
			seen.push(at);
			final decls: Array<ResolvedType> = named(at);
			if (decls.length != 1) return at;
			final t: TypeDeclInfo = decls[0].type;
			final raw: Null<String> = t.aliasTargetRaw;
			if (raw == null || t.isAnonStruct || t.aliasTargetNominal == t.name) return at;
			final next: Null<ResolvedType> = resolveTypeRef(raw, decls[0].file, t.span.from);
			at = next == null ? SourceText.lastSegment(raw) : next.type.name;
		}
		return at;
	}

	/**
	 * The one answer to "which indexed file is this path": the first entry of the list, as a scan would find it, or null.
	 * Every layer of the owning index asks here instead of scanning `_files`.
	 */
	public function fileNamed(file: String): Null<FileInfo> {
		var byFile: Null<Map<String, FileInfo>> = _byFile;
		if (byFile == null) {
			final built: Map<String, FileInfo> = [];
			for (fi in _files) if (!built.exists(fi.file)) built[fi.file] = fi;
			_byFile = built;
			byFile = built;
		}
		return byFile[file];
	}

	/** The `{file, type}` for the type named `typeName` declared in `file`, or null. */
	public function findDeclaredType(file: String, typeName: String): Null<ResolvedType> {
		final fi: Null<FileInfo> = fileNamed(file);
		if (fi == null) return null;
		final host: FileInfo = fi;
		final t: Null<TypeDeclInfo> = host.types.find(td -> td.name == typeName);
		return t == null ? null : { file: host, type: t };
	}

	/**
	 * Resolve a written type reference `raw` (as it appears in `fromFile`) to the SINGLE in-set
	 * declaration it names, or null when nothing in the index provably is that declaration (an external
	 * type, a tier the index cannot bound) or the answer is AMBIGUOUS (two class paths holding one
	 * module). A simple `raw` is bound by `names`, the compiler's resolution order; a qualified one
	 * matches on import path. `at`, the offset `raw` is written at in `fromFile`, lets a
	 * `#if`-guarded import decide a use inside its own branch (`TypeNameBinding.tierOf`).
	 */
	public function resolveTypeRef(raw: String, fromFile: FileInfo, ?at: Int): Null<ResolvedType> {
		final matches: Array<ResolvedType> = resolveTypeRefAll(raw, fromFile, at);
		return matches.length == 1 ? matches[0] : null;
	}

	/**
	 * Every declaration `raw` resolves to from `fromFile` (see `resolveTypeRef`), written at offset `at` of it when the caller
	 * knows where, read in a type position: by `names`, the compiler's resolution order — `tierOf` for a simple name,
	 * `dottedTierOf` for a dotted one — empty wherever no tier provably answers.
	 */
	public function resolveTypeRefAll(raw: String, fromFile: FileInfo, ?at: Int): Array<ResolvedType> {
		final tier: Tier = raw.indexOf('.') < 0 ? names.tierOf(raw, fromFile, at) : names.dottedTierOf(raw, fromFile, false, at);
		return switch tier {
			case Bound(decls): decls;
			case Unknown, Free: [];
		};
	}

	/**
	 * The declarations the type name `raw`, written at offset `at` of `fromFile`, may denote — the one answer to "which
	 * declarations may this written name mean where one need not be pinned": what the file binds it to (`resolveTypeRefAll`),
	 * else every declaration of its simple name, the file unknown included. A veto or an every-copy-agrees walk reads this; a
	 * name that must mean ONE declaration asks `TypingService.resolve`, which reads the widened case as `Unknown`.
	 */
	public function mayDenote(raw: String, fromFile: Null<FileInfo>, ?at: Int): Array<ResolvedType> {
		final bound: Array<ResolvedType> = fromFile == null ? [] : resolveTypeRefAll(raw, fromFile, at);
		return bound.length > 0 ? bound : resolvedDeclsNamed(SourceText.lastSegment(raw));
	}

	/**
	 * The declarations whose text may ANSWER for the type name `raw`, written at offset `at` of `fromFile` — the one answer to
	 * "which declarations may a result be read from where one need not be pinned": `mayDenote`, except that a dotted path no tier
	 * holds names a type the index does not, so a namesake of its last segment says nothing about it. A veto keeps `mayDenote`:
	 * there the namesake is a reason to refuse.
	 */
	public function mayAnswerFor(raw: String, fromFile: Null<FileInfo>, ?at: Int): Array<ResolvedType> {
		final bound: Array<ResolvedType> = fromFile == null ? [] : resolveTypeRefAll(raw, fromFile, at);
		return bound.length > 0 || raw.indexOf('.') >= 0 ? bound : resolvedDeclsNamed(raw);
	}

	/**
	 * Every decl a QUALIFIED type reference names, matched on import path. Needs no referring
	 * file: a dotted path means the same thing from everywhere, which is what lets a caller
	 * holding a full module path (the `using`-conflict scan) resolve with no context at all.
	 * The dotted forms that DO depend on the referring file — the module-relative
	 * `Mod.Sub`, a `p.Sub` an import names — are `TypeNameBinding.dottedTierOf`'s.
	 */
	public function resolveQualifiedRefAll(raw: String): Array<ResolvedType> {
		final simple: String = SourceText.lastSegment(raw);
		final matches: Array<ResolvedType> = [];
		final seen: Array<String> = [];
		for (r in named(simple)) if (ModuleScan.pathOfDecl(r.file, r.type) == raw) {
			final key: String = '${r.file.file}#${r.type.name}';
			if (!seen.contains(key)) {
				seen.push(key);
				matches.push({ file: r.file, type: r.type });
			}
		}
		return matches;
	}

	/**
	 * The single decl `typeName` names, or null when it cannot be pinned to one. Three arms, in
	 * order of how much the caller knows:
	 *
	 *  - `fromFile` names an indexed file: resolve against THAT file's package + imports, so a
	 *    simple name several packages share means what the analysed file says it means. This is
	 *    the `implements` / receiver-type case. A name the file's scope does not reach is a
	 *    refusal, not a fall-through — the caller supplied the context, so it decides.
	 *  - `typeName` is a dotted path: `resolveQualifiedRefAll` matches it on import path, needing
	 *    no referring file. This is the `using`-conflict case, which holds a full module path.
	 *  - neither: the name must be globally unique among indexed decls — the original rule, kept
	 *    as the fallback so an out-of-index `fromFile` degrades to it instead of refusing.
	 */
	public function resolveStartType(typeName: String, fromFile: Null<String>, ?at: Int): Null<ResolvedType> {
		if (fromFile != null) {
			final host: Null<FileInfo> = fileNamed(fromFile);
			if (host != null) return resolveTypeRef(typeName, host, at);
		}
		if (typeName.indexOf('.') >= 0) {
			final qualified: Array<ResolvedType> = resolveQualifiedRefAll(typeName);
			return qualified.length == 1 ? qualified[0] : null;
		}
		final ds: Array<ResolvedType> = resolvedDeclsNamed(typeName);
		return ds.length == 1 ? ds[0] : null;
	}

	/**
	 * `resolveStartType`, or — the name reaching several declarations that are one std module each target's `_std`
	 * re-declares — the first of those copies (`oneDeclaration`), where a question the copies all answer alike may read one.
	 */
	public function resolveStartCopy(typeName: String, fromFile: Null<String>, ?at: Int): Null<ResolvedType> {
		final found: Null<ResolvedType> = resolveStartType(typeName, fromFile, at);
		if (found != null) return found;
		final host: Null<FileInfo> = fromFile == null ? null : fileNamed(fromFile);
		return oneDeclaration(
			if (host != null)
				resolveTypeRefAll(typeName, host, at)
			else if (typeName.indexOf('.') >= 0)
				resolveQualifiedRefAll(typeName)
			else
				resolvedDeclsNamed(typeName)
		);
	}

	/**
	 * Whether every type name the written type `text` spells resolves, read in the file `to`, to the declarations it resolves
	 * to read in `from` (`skip` the names that are no type there: type parameters) — whether a type written in one file may be
	 * carried into another as that one's own. A name neither file resolves is taken alike.
	 */
	public function readsAlike(text: String, from: FileInfo, to: FileInfo, skip: Array<String>, syntax: TypeSyntaxReader): Bool {
		if (from.file == to.file) return true;
		final written: Null<TypeSyntax> = syntax(text);
		if (written == null) return false;
		for (d in written.descendants()) switch d.shape {
			case Nominal(path, _) if (!skip.contains(path)):
				if (!nameReadsAlike(path, from, to)) return false;
			case _:
		}
		return true;
	}

	/**
	 * The written type `text`, read in the file `from`, spelled so the file `to` reads each of its type names as `from`
	 * does (`readsAlike`): a name `to` reads otherwise is written as the path of the one declaration it names in `from`
	 * (`TypeNameBinding.canonicalPath`), `skip` (the type parameters in scope) left alone. What a typed answer carries
	 * from the file declaring it into the file asking. Null when such a name cannot be spelled so: it names no single
	 * declaration of the index in `from`, a private one, or one whose path `to` reads as another.
	 */
	public function spelledIn(text: String, from: FileInfo, to: FileInfo, skip: Array<String>, syntax: TypeSyntaxReader): Null<String> {
		if (from.file == to.file) return text;
		final written: Null<TypeSyntax> = syntax(text);
		if (written == null) return null;
		final edits: Array<{ at: Int, length: Int, path: String }> = [];
		for (d in written.descendants()) switch d.shape {
			case Nominal(path, _) if (!skip.contains(path) && !nameReadsAlike(path, from, to)):
				final there: Array<ResolvedType> = resolveTypeRefAll(path, from);
				final named: Null<ResolvedType> = there.length == 1 && !there[0].type.isPrivate ? there[0] : null;
				final canonical: Null<String> = named == null ? null : TypeNameBinding.canonicalPath(named);
				if (named == null || canonical == null || !d.text.startsWith(path)) return null;
				final here: Array<ResolvedType> = resolveTypeRefAll(canonical, to);
				if (here.length != 1 || !AncestorTable.same(here[0], named)) return null;
				edits.push({ at: d.span.from, length: path.length, path: canonical });
			case _:
		}
		var out: String = text;
		edits.sort((a, b) -> b.at - a.at);
		for (e in edits) out = out.substr(0, e.at) + e.path + out.substr(e.at + e.length);
		return out;
	}

	/**
	 * Whether the written type `text` reads in the indexed file `to` as in each of the files `writers` writing it
	 * (`readsAlike`); true for a file the index does not hold, which no name of the index is read in.
	 */
	public function readsAlikeFromEach(
		text: String, writers: Array<FileInfo>, to: String, skip: Array<String>, syntax: TypeSyntaxReader
	): Bool {
		final reader: Null<FileInfo> = fileNamed(to);
		return reader == null || writers.foreach(w -> readsAlike(text, w, reader, skip, syntax));
	}

	/**
	 * Whether `simple`, read in `fi`, may bind another declaration in another build: an import or `using` binding it sits
	 * in a branch some builds leave out, and those bind the name to something else — another import, or what `fi` sees without
	 * it. `compiled` says whether the builds in question compile the import at a span: null when only some of them do.
	 */
	public function importVariesByBranch(simple: String, fi: FileInfo, compiled: (file: String, imp: ImportInfo) -> Null<Bool>): Bool {
		function pathOf(imp: ImportInfo): Null<String> {
			if (imp.kind != ImportKind.Wild) return SourceText.lastSegment(imp.raw) == simple ? SymbolIndex.pathImportedBy(imp) : null;
			final pkg: String = ImportBindings.wildcardBase(imp.raw);
			return declaringFiles(simple).exists(f -> f.pkg == pkg) ? '$pkg.$simple' : null;
		}
		final groups: Array<Array<{ imp: ImportInfo, certain: Bool }>> = [
			for (group in ImportBindings.groupsOf(fi))
				[
					for (imp in group.imports)
						if (pathOf(imp) != null && compiled(group.file, imp) != false)
							{ imp: imp, certain: compiled(group.file, imp) == true }
				]
		];
		// a group that imports the name itself in every build hides the farther ones
		final deciding: Int = groups.findIndex(group -> group.exists(i -> i.certain && i.imp.kind != ImportKind.Wild));
		final live: Array<{ imp: ImportInfo, certain: Bool }> = groups.slice(0, deciding < 0 ? groups.length : deciding + 1).flatten();
		return live.exists(i ->
			!i.certain
			&& (live.exists(other -> pathOf(other.imp) != pathOf(i.imp)) || names.tierOf(simple, fi, null, i.imp).match(Bound(_)))
		);
	}

	/**
	 * Whether the std type name `path`, spelled so in `writer`, may bind a type outside the std on some build: the one answer to
	 * "may a std name written in this file mean a project's namesake". A bare name is asked of `TypeNameBinding.bindingsOf`: every
	 * type it lists counts, a `#if`-guarded statement's and an unread wildcard's included, and so does an ambient chain the index
	 * could not bound; an import of a module the index does not hold counts only where it names the type. A qualified one is asked
	 * of `dottedTierOf`, never of what its last segment means alone: `x.Array` is the project's in a file whose `Array` is the
	 * std's. Every declaration of the name counts for an unknown `writer` (null).
	 */
	public function mayMeanNonStd(path: String, writer: Null<FileInfo>): Bool {
		if (!declaredOutsideStd(SourceText.lastSegment(path))) return false;
		if (writer == null || !writer.ambientImportsBounded) return true;
		// a static call's receiver is read so too: its path names a type
		if (SourceText.parentPath(path) != '') return switch names.dottedTierOf(path, writer, false) {
			case Bound(decls): isOutsideStd(InIndex(decls));
			case Unknown: true;
			case Free: isOutsideStd(OutOfIndex(path));
		};
		final found: NameTargets = names.bindingsOf(path, writer);
		return isOutsideStd(found.bound) || found.guarded.exists(isOutsideStd) || found.unlisted.exists(isOutsideStd);
	}

	/** Whether the type name `path` resolves in the file `to` to the declarations it resolves to in `from`. */
	private function nameReadsAlike(path: String, from: FileInfo, to: FileInfo): Bool {
		final there: Array<ResolvedType> = resolveTypeRefAll(path, from);
		final here: Array<ResolvedType> = resolveTypeRefAll(path, to);
		return there.length == here.length && there.foreach(r -> here.exists(h -> AncestorTable.same(r, h)));
	}

	/**
	 * The declarations named `name`, each with its file, in index order — what every lookup by simple name opened with
	 * as a scan of every type of every file. On a large project that scan, through `declaringFiles` alone, was a large share
	 * of a `--fix`. The files are the owning index's, which never changes them (`SymbolIndex.without` builds a new index), so
	 * the table is built once. Iterated, never handed out: a caller gets its own array.
	 */
	private function named(name: String): Array<ResolvedType> {
		var table: Null<Map<String, Array<ResolvedType>>> = _byName;
		if (table == null) {
			final built: Map<String, Array<ResolvedType>> = [];
			for (fi in _files) {
				final own: Array<String> = [];
				for (t in fi.types) {
					final list: Array<ResolvedType> = built[t.name] ?? [];
					list.push({ file: fi, type: t });
					built[t.name] = list;
					if (!own.contains(t.name)) own.push(t.name);
				}
				for (n in own) _filesByName.push(n, fi);
			}
			_byName = built;
			table = built;
		}
		return table[name] ?? [];
	}

	/**
	 * The one declaration `found` holds: its only one, or — every one a copy of one std module a target's `_std` re-declares
	 * (`std/Array.hx` beside `js/_std/Array.hx`) — the first by file. Null otherwise.
	 */
	public static function oneDeclaration(found: Array<ResolvedType>): Null<ResolvedType> {
		if (found.length < 2) return found.length == 1 ? found[0] : null;
		final module: String = ModuleScan.pathOfDecl(found[0].file, found[0].type);
		if (!found.foreach(r -> StdResolver.isStdFile(r.file.file) && ModuleScan.pathOfDecl(r.file, r.type) == module)) return null;
		final ordered: Array<ResolvedType> = found.copy();
		ordered.sort((a, b) -> Reflect.compare(a.file.file, b.file.file));
		return ordered[0];
	}

	/**
	 * ONE file's import-alias edges: the alias a `import pkg.Util as U;` statement binds -> the
	 * SIMPLE name of every path it points at. An ARRAY because a `#if` region may bind one
	 * alias name to a different target per branch. The import twin of `aliasEdges`, and per-FILE rather
	 * than project-wide because that is the scope such an alias actually has — a `U` bound in one
	 * module says nothing about a `U` written in another.
	 *
	 * `followGuarded` is the whole `#if` question, and it has OPPOSITE answers on the two sides of the
	 * subtype relation, so it is the caller's to give. Going DOWN (`subtypesOf`) the answer is a veto —
	 * offering both branch targets makes MORE types answer "something subtypes me", which is the
	 * withholding direction, and dropping either is what compile-proved a deleted private constructor.
	 * Going UP (`SupertypeWalk`, for a link nothing resolves) the answer is read AFFIRMATIVELY by two autofixes that DELETE —
	 * `unreachable-catch` removes a clause, `redundant-upcast` removes a cast — and offering both makes one
	 * type a subtype of two modules no single build agrees on: `#if cpp import pkg.A as U; #else import
	 * pkg.Bee as U; #end class Both extends U` reports the `catch (e:Both)` after `catch (e:A)` AND the one
	 * after `catch (e:Bee)` unreachable, and `--fix` deletes both clauses. So the upward walk refuses a
	 * guarded alias, which is also what `SymbolIndexBuilder.aliasTargetPathOf` already does for a guarded
	 * TYPEDEF — the two alias kinds fail closed together rather than one each way.
	 *
	 * Simple names on both sides: `supertypes` is already reduced that way, and so is every name
	 * `subtypesOf` is asked about. An alias whose path did not decode carries no edge; a
	 * self-alias (`import pkg.U as U`, which Haxe accepts) carries none either, since the walk
	 * already holds that name.
	 */
	public static function importAliasEdges(fi: FileInfo, followGuarded: Bool): Map<String, Array<String>> {
		final edges: Map<String, Array<String>> = [];
		// An alias bound by an AMBIENT source binds in this file too, and the map is already a
		// multi-valued union that every reader treats as "any of these may be meant" — so an ambient
		// target joins the bucket rather than replacing it, which is the withholding direction on both
		// sides of the subtype relation.
		inline function collect(imports: Array<ImportInfo>): Void {
			for (imp in imports) if (imp.kind == ImportKind.Alias && (followGuarded || !imp.guarded)) {
				final alias: Null<String> = imp.alias;
				final target: Null<String> = imp.aliasTarget;
				if (alias == null || target == null) continue;
				final simple: String = SourceText.lastSegment(target);
				if (simple == alias) continue;
				final bucket: Array<String> = edges[alias] ?? [];
				bucket.pushUnique(simple);
				edges[alias] = bucket;
			}
		}
		collect(fi.imports);
		for (group in fi.ambientImports) collect(group.imports);
		return edges;
	}

	/**
	 * The paths of the `using` statements `fi` receives from its AMBIENT chain (`import.hx`), nearest source first —
	 * the extensions in scope that the file itself does not spell. A guarded one included: the build that compiles it
	 * binds through it.
	 */
	public static function ambientUsings(fi: FileInfo): Array<String> {
		return [ for (group in fi.ambientImports) for (imp in group.imports) if (imp.kind == ImportKind.Using) imp.raw ];
	}

	/** The paths of the `using` statements `fi` itself writes, a guarded one included — the extensions it brings in by name. */
	public static function usings(fi: FileInfo): Array<String> {
		return [ for (imp in fi.imports) if (imp.kind == ImportKind.Using) imp.raw ];
	}

	/** The packages the file's package wildcards (`import p.*;`) name, the `.*` dropped. */
	public static function wildcardPackages(fi: FileInfo): Array<String> {
		return [ for (imp in fi.imports) if (imp.kind == ImportKind.Wild) imp.raw.substr(0, imp.raw.lastIndexOf('.')) ];
	}

	/** The dotted paths the file's alias imports (`import p.T as U;`) bind their aliases to, an undecodable one left out. */
	public static function aliasTargets(fi: FileInfo): Array<String> {
		final out: Array<String> = [];
		for (imp in fi.imports) if (imp.kind == ImportKind.Alias) {
			final target: Null<String> = imp.aliasTarget;
			if (target != null) out.push(target);
		}
		return out;
	}

	/**
	 * The paths of the plain `import` statements `fi` itself writes (no alias, no wildcard), a guarded one included — a
	 * static field import among them (`import pkg.Type.member;`).
	 */
	public static function plainImports(fi: FileInfo): Array<String> {
		return [ for (imp in fi.imports) if (imp.kind == ImportKind.Import) imp.raw ];
	}

	/**
	 * The path of a plain `import` statement of `fi` naming one of `members` of a type of the simple name `typeName`
	 * (`import pkg.Type.member;`), null for none. A read of the statements, not of what a name denotes: by simple name, so a
	 * namesake in another package answers too, the safe side for the op refusing on it.
	 */
	public static function memberImportOf(fi: FileInfo, typeName: String, members: Array<String>): Null<String> {
		return plainImports(fi).find(path -> members.exists(name -> path.endsWith('.$typeName.$name')));
	}

	/**
	 * The one path an UNGUARDED plain `import` of `fi` binds the simple name `simple` through (its last segment), or
	 * null when none does or two disagree.
	 */
	public static function plainImportPathOf(fi: FileInfo, simple: String): Null<String> {
		var found: Null<String> = null;
		for (imp in fi.imports) if (!imp.guarded && imp.kind == ImportKind.Import && SourceText.lastSegment(imp.raw) == simple) {
			if (found != null && found != imp.raw) return null;
			found = imp.raw;
		}
		return found;
	}

	/** The paths of the UNGUARDED `using` statements `fi` receives from its ambient chain — those that bind in every build. */
	public static function unguardedAmbientUsings(fi: FileInfo): Array<String> {
		return [ for (group in fi.ambientImports) for (imp in group.imports) if (imp.kind == ImportKind.Using && !imp.guarded) imp.raw ];
	}

	/** Whether `target` is a type outside the std: a declaration of a file that is no std one, or a path no std core module declares. */
	private static function isOutsideStd(target: Null<NameTarget>): Bool {
		return switch target {
			case null: false;
			case InIndex(decls): decls.exists(d -> !StdResolver.isStdFile(d.file.file));
			case OutOfIndex(path):
				// a main type sits at its module's path, a sub-type one segment below it
				final module: String = SourceText.parentPath(path);
				!TypeNameBinding.STD_TYPE_NAMES.contains(path)
					&& StdTypes.declaresModule(module, SourceText.lastSegment(path)) != true
					&& StdTypes.declaresModule(SourceText.parentPath(module), SourceText.lastSegment(module)) != true;
		};
	}

}
