package anyparse.query;

import anyparse.query.Refs.RefKind;
import anyparse.query.SymbolIndex.AmbientImportGroup;
import anyparse.query.SymbolIndex.FileInfo;
import anyparse.query.SymbolIndex.ResolvedType;
import anyparse.query.TypeNameBinding.NameTarget;
import anyparse.query.TypeNameBinding.Tier;
import anyparse.query.TypingService.HeadReading;
import anyparse.runtime.Span;
import anyparse.util.Compare;

using anyparse.util.Strings;
using Lambda;

/** The simple names one file's meaning is compared on, and where the file lives before and after the relocation. */
typedef BindingProbe = { final before: String; final after: String; final names: Array<String>; }

/** One simple name whose meaning a relocation changed in one file. */
typedef BindingDrift = {

	final file: String;
	final name: String;
	final before: String;
	final after: String;

	/** The import path that gives the name its old meaning back (`pkg.Mod` / `pkg.Mod.Sub`), or null when none can. */
	final repair: Null<String>;

	/**
	 * Where the name is written inside a metadata argument (offsets in the text after the move), when this drift is of
	 * those sites; empty for a drift of code. The macro reads such an argument in another module, so an import of the
	 * file does not reach it and `repair` is written in full at each site instead.
	 */
	final metaAt: Array<Int>;

	/** Where those same sites were written before the move, in step with `metaAt`. */
	final metaWas: Array<Int>;

}

/** One qualified sub-type spelling (`Mod.Sub`) whose module-path reading a relocation changed in one file. */
typedef QualifiedDrift = {

	final file: String;
	final spelling: String;

	/** Where the spelling's first name starts in the file's text after the relocation. */
	final at: Int;

	final head: String;
	final before: String;
	final after: String;

	/** The module path that, written in place of the first name, reads as before (`pkg.Mod`), or null when none does. */
	final qualified: Null<String>;

}

/** One qualified sub-type spelling written in code: the module name it starts with, the sub-type, and where it starts. */
private typedef SubTypeSpelling = { final head: String; final sub: String; final at: Int; }

/**
 * The two indexes a qualified spelling is read through, the relocated module paths (old -> new), the grammar, and the
 * project's type names (`projectTypeModules`).
 */
private typedef QualifiedSides = {
	final pre: SymbolIndex;
	final post: SymbolIndex;
	final renamed: Map<String, String>;
	final plugin: GrammarPlugin;
	final projectTypes: Map<String, String>;
}

/** One file as a qualified spelling is read in it: its index records and its type-reference trees before and after. */
private typedef FileSides = {
	final before: FileInfo;
	final after: FileInfo;
	final preTree: QueryNode;
	final postTree: QueryNode;
}

/** What a simple name means in one file: a comparable key, and the one declaration it binds when it binds exactly one. */
private typedef Meaning = { final key: String; final single: Null<ResolvedType>; }

/** The two indexes and the two files a name's meaning is compared between, with the relocated module paths (old -> new). */
private typedef MeaningSides = {
	final pre: SymbolIndex;
	final post: SymbolIndex;
	final before: FileInfo;
	final after: FileInfo;
	final mapped: (String) -> String;
	final projectTypes: Map<String, String>;
}

/** One written occurrence of a probed name: the name and where it starts. */
private typedef Occurrence = { name: String, at: Int }

/**
 * The proof a module relocation owes: every simple type name a moved module or one of its readers writes MEANS the same
 * declaration after the move as before — read through the resolution index's own reading of a bare name
 * (`TypeNameBinding.tierOf`), with each declaration of a relocated module identified by its NEW module path. A name whose
 * meaning drifted is reported with the import that restores it when one does, so the caller can write it and ask again.
 */
@:nullSafety(Strict)
final class ModuleMoveBindings {

	/** The key of a name the index cannot read — never the same meaning as anything, itself included. */
	public static inline final UNKNOWN: String = 'unknown';

	/** What a qualified spelling reads where the index places it nowhere. */
	private static final NOWHERE: String = 'nothing the analysed set holds';

	/**
	 * Give every indexed module that is NOT on disk the ambient chain its path would have, read from the analysed set
	 * itself — a relocated module's new path does not exist yet, so the grammar's chain walk (which reads the disk) finds
	 * nothing there. A chain position the set does not hold but the disk does leaves the chain unbounded, which the
	 * resolution reads as a name it cannot answer.
	 */
	public static function attachVirtualAmbient(index: SymbolIndex, plugin: GrammarPlugin): Void {
		final files: Array<FileInfo> = index.allFiles();
		final byFile: Map<String, FileInfo> = [ for (fi in files) fi.file => fi ];
		for (fi in files) if (!ConfigFinder.fileExists(fi.file)) {
			final groups: Array<AmbientImportGroup> = [];
			var bounded: Bool = true;
			for (site in plugin.ambientImportSites(fi.file, fi.pkg)) if (site != fi.file) {
				final member: Null<FileInfo> = byFile[site];
				if (member != null)
					groups.push({ file: site, imports: member.imports });
				else if (ConfigFinder.fileExists(site))
					bounded = false;
			}
			fi.ambientImports = groups;
			fi.ambientImportsBounded = bounded;
		}
	}

	/**
	 * Every name of `probes` whose meaning differs between `pre` (the tree before) and `post` (after), each declaration of
	 * `pre` read under its relocated module path (`renamed`: old module path -> new). Every occurrence is asked where it is
	 * written (`textBefore` / `textAfter` by path), so a statement inside a conditional region decides a use inside it; the
	 * rewrite changes no bare name, so the n-th occurrence before IS the n-th after.
	 */
	public static function drifts(
		pre: SymbolIndex, post: SymbolIndex, probes: Array<BindingProbe>, renamed: Map<String, String>, plugin: GrammarPlugin,
		textBefore: Map<String, String>, textAfter: Map<String, String>, respelled: Map<String, Array<Int>>
	): Array<BindingDrift> {
		final preFiles: Map<String, FileInfo> = [ for (fi in pre.allFiles()) fi.file => fi ];
		final postFiles: Map<String, FileInfo> = [ for (fi in post.allFiles()) fi.file => fi ];
		final mapped: (String) -> String = module -> renamed[module] ?? module;
		final projectTypes: Map<String, String> = projectTypeModules(pre);
		final out: Array<BindingDrift> = [];
		for (probe in probes) {
			final before: Null<FileInfo> = preFiles[probe.before];
			final after: Null<FileInfo> = postFiles[probe.after];
			final metaBefore: Array<Span> = metaArgSpans(textBefore[probe.before], plugin);
			final metaAfter: Array<Span> = metaArgSpans(textAfter[probe.after], plugin);
			final wasAll: Array<Occurrence> = occurrencesIn(textBefore[probe.before], probe.names, plugin);
			final nowAll: Array<Occurrence> = occurrencesIn(textAfter[probe.after], probe.names, plugin);
			final was: Array<Occurrence> = wasAll.filter(o -> !within(o.at, metaBefore));
			final now: Array<Occurrence> = nowAll.filter(o -> !within(o.at, metaAfter));
			if (before == null || after == null || was.length != now.length) {
				out.push(unaligned(probe.after, 'its names'));
				continue;
			}
			final seen: Array<String> = [];
			final byPath: Array<Int> = modulePathSites(pre, before, textBefore[probe.before], plugin);
			final asValue: Array<Int> = valueBoundSites(textBefore[probe.before], probe.names, plugin);
			final sides: MeaningSides = meaningSides(pre, post, before, after, mapped, projectTypes);
			for (i => use in was) if (!byPath.contains(use.at) && !asValue.contains(use.at)) {
				final d: Null<BindingDrift> = changedMeaning(sides, probe.after, use, now[i].at);
				if (d == null || seen.contains(use.name)) continue;
				seen.push(use.name);
				out.push(d);
			}
			final written: Array<Int> = respelled[probe.after] ?? [];
			final wasMeta: Array<Occurrence> = wasAll.filter(o -> within(o.at, metaBefore) && !written.contains(o.at));
			final nowMeta: Array<Occurrence> = nowAll.filter(o -> within(o.at, metaAfter));
			for (d in metaDrifts(sides, probe.after, wasMeta, nowMeta, byPath.concat(asValue))) out.push(d);
		}
		return out;
	}

	/**
	 * Every qualified sub-type spelling (`Mod.Sub`, under `RefShape.qualifiedSubTypeByModulePath`) that reads by module path
	 * before the move (`headReading`) and does not name the same type after it, per file of `files` (old and new path): in a
	 * relocated module every such spelling, in another module those whose first name is a relocated module's (`relocated`) —
	 * no other spelling's reading can change. A spelling whose head comes to bind a type declaring the sub-type's name reads
	 * as a member access after the move, a drift too; and one the index places on either side whose reading it cannot decide
	 * before the move is one as well: nothing shows it still resolves.
	 */
	public static function qualifiedDrifts(
		pre: SymbolIndex, post: SymbolIndex, files: Array<{ before: String, after: String }>, renamed: Map<String, String>,
		relocated: Array<String>, plugin: GrammarPlugin, textBefore: Map<String, String>, textAfter: Map<String, String>
	): Array<QualifiedDrift> {
		final out: Array<QualifiedDrift> = [];
		if (plugin.refShape().qualifiedSubTypeByModulePath != true) return out;
		final sides: QualifiedSides = {
			pre: pre,
			post: post,
			renamed: renamed,
			plugin: plugin,
			projectTypes: projectTypeModules(pre)
		};
		final preFiles: Map<String, FileInfo> = [ for (fi in pre.allFiles()) fi.file => fi ];
		final postFiles: Map<String, FileInfo> = [ for (fi in post.allFiles()) fi.file => fi ];
		for (f in files) {
			final moved: Bool = f.before != f.after;
			final kept: (SubTypeSpelling) -> Bool = s -> moved || relocated.contains(s.head);
			final was: Array<SubTypeSpelling> = spellingsIn(textBefore[f.before], plugin).filter(kept);
			final now: Array<SubTypeSpelling> = spellingsIn(textAfter[f.after], plugin).filter(kept);
			final before: Null<FileInfo> = preFiles[f.before];
			final after: Null<FileInfo> = postFiles[f.after];
			if (was.length == 0 && now.length == 0) continue;
			if (before == null || after == null || was.length != now.length) {
				out.push({
					file: f.after,
					spelling: '',
					at: 0,
					head: '',
					before: 'its qualified names',
					after: 'a text this check cannot line up',
					qualified: null
				});
				continue;
			}
			final trees: FileSides = fileSides(before, after, textBefore[f.before], textAfter[f.after], plugin);
			final typed: Array<Span> = typeRefSpans(trees.postTree, plugin);
			// a head the file itself binds as a value keeps that binding wherever the file lives
			final ownValues: Array<Int> = valueBoundSites(textBefore[f.before], was.map(s -> s.head), plugin);
			for (i => s in was) if (!ownValues.contains(s.at)) {
				final at: Int = now[i].at;
				final asValue: Bool = !typed.exists(span -> span.from <= at && at < span.to);
				final drift: Null<QualifiedDrift> = spellingDrift(f.after, s, at, trees, sides, asValue);
				if (drift != null) out.push(drift);
			}
		}
		return out;
	}

	/** One file's records and type-reference trees on both sides of the relocation (`FileSides`). */
	private static function fileSides(
		before: FileInfo, after: FileInfo, textBefore: Null<String>, textAfter: Null<String>, plugin: GrammarPlugin
	): FileSides {
		return {
			before: before,
			after: after,
			preTree: plugin.parseFileTypeRefs(textBefore ?? ''),
			postTree: plugin.parseFileTypeRefs(textAfter ?? '')
		};
	}

	/**
	 * Per type name an analysed module of the project declares (a library's excluded), one module declaring it. A name the
	 * index cannot read on either side keeps its meaning only when no such type could be the one it binds: the library types
	 * it may bind do not move, and a project type it may bind could be one the move takes out of reach.
	 */
	private static function projectTypeModules(index: SymbolIndex): Map<String, String> {
		final out: Map<String, String> = [];
		for (fi in index.allFiles()) if (!index.isThirdParty(fi.file)) for (t in fi.types) out[t.name] = fi.module;
		return out;
	}

	/**
	 * The drift of the spelling `s` of `file` (its first name at `at` after the move; `trees` the file's records and trees on
	 * both sides), or null when it keeps its reading: a member access before the move is the bare name's to compare (`drifts`),
	 * and a spelling the index places nowhere on either side is no sub-type it knows; a module-path reading must name the same
	 * type after the move (`readingOf`: in a type position or, `asValue`, as an expression's head), by module path still. A
	 * reading the index cannot decide is never the same as another, itself included, unless no project type bears the head's
	 * name (the library modules it may read do not move). Its full path is the module of the one type it named before (under
	 * its new path), when the index after the move finds the sub-type there.
	 */
	private static function spellingDrift(
		file: String, s: SubTypeSpelling, at: Int, trees: FileSides, sides: QualifiedSides, asValue: Bool
	): Null<QualifiedDrift> {
		final written: String = '${s.head}.${s.sub}';
		final was: Tier = readingOf(sides.pre, trees.before, written, s.at, asValue, sides.plugin, trees.preTree);
		final now: Tier = readingOf(sides.post, trees.after, written, at, asValue, sides.plugin, trees.postTree);
		final unread: Bool = was.match(Unknown) || now.match(Unknown);
		if (unread ? was.match(Unknown) && now.match(Unknown) && !sides.projectTypes.exists(s.head) : was.match(Free) && now.match(Free))
			return null;
		final mapped: (String) -> String = module -> sides.renamed[module] ?? module;
		final wasKey: String = tierKey(was, mapped);
		final single: Null<ResolvedType> = switch was {
			case Bound(decls) if (decls.length == 1): decls[0];
			case _: null;
		};
		final target: Null<String> = single == null ? null : mapped(single.file.module);
		final full: Null<String> = target != null && sides.post.refs.resolveQualifiedRefAll('$target.${s.sub}').length > 0 ? target : null;
		final drift: (String, String, Null<String>) -> QualifiedDrift = (then, there, qualified) -> {
			file: file,
			spelling: written,
			at: at,
			head: s.head,
			before: then,
			after: there,
			qualified: qualified
		};
		// a type position reads by module path whatever the head binds; a value's reading after the move asks the head itself
		return switch asValue ? sides.pre.typing.headReading(trees.before, s.head, s.sub, s.at) : ByModulePath {
			case AsMember: null;
			case Unreadable: drift('a member of what "${s.head}" binds or a module path, which the index cannot tell', NOWHERE, null);
			case ByModulePath if (!unread && wasKey == tierKey(now, module -> module)): null;
			case ByModulePath: drift(wasKey, tierKey(now, module -> module), full);
		};
	}

	/** The offsets of the heads of `text`'s qualified spellings that read by module path before the move (`headReading`). */
	private static function modulePathSites(index: SymbolIndex, info: FileInfo, text: Null<String>, plugin: GrammarPlugin): Array<Int> {
		return plugin.refShape().qualifiedSubTypeByModulePath != true
			? []
			: [ for (s in spellingsIn(text, plugin)) if (index.typing.headReading(info, s.head, s.sub, s.at) == ByModulePath) s.at ];
	}

	/**
	 * The name `o` qualifies when `o` starts a qualified spelling `o.name.Sub` of `text` — `Sub` an identifier right after the
	 * dot, upper-initial under a grammar whose type names are (`upper`) — else ''.
	 */
	private static function subTypeAfter(text: String, o: Occurrence, upper: Bool): String {
		final dot: Int = o.at + o.name.length;
		if (dot >= text.length || text.fastCodeAt(dot) != '.'.code) return '';
		var end: Int = dot + 1;
		while (end < text.length && text.fastCodeAt(end).isIdentChar()) end++;
		final sub: String = text.substring(dot + 1, end);
		final initial: Int = sub.length == 0 ? 0 : sub.fastCodeAt(0);
		return sub.isIdentifier() && (!upper || (initial >= 'A'.code && initial <= 'Z'.code)) ? sub : '';
	}

	/** Every qualified spelling `Head.Sub` written in code in `text` — interpolation holes included — read by its shape alone. */
	private static function spellingsIn(text: Null<String>, plugin: GrammarPlugin): Array<SubTypeSpelling> {
		if (text == null) return [];
		final source: String = text;
		final upper: Bool = plugin.refShape().typeNamesUpperInitial == true;
		final out: Array<SubTypeSpelling> = [];
		for (o in ModulePathTokens.bareNames(source, ModulePathTokens.inertSpans(source, plugin), upper)) {
			final sub: String = subTypeAfter(source, o, upper);
			if (sub != '') out.push({ head: o.name, sub: sub, at: o.at });
		}
		return out;
	}

	/**
	 * What `name` means in `info`: `Bound` declarations by `module#Type` (module through `mapped`); a name `#if`-guarded
	 * statements decide by the declarations it may bind on each build, in the order the binding lists them; else `free`, or
	 * `UNKNOWN` where a statement the index cannot read may bind it.
	 */
	private static function meaning(index: SymbolIndex, info: FileInfo, name: String, at: Int, mapped: (String) -> String): Meaning {
		return switch index.refs.names.tierOf(name, info, at) {
			case Bound(decls): { key: declsKey(decls, mapped), single: decls.length == 1 ? decls[0] : null };
			case Unknown:
				final candidates: Null<Array<NameTarget>> = index.refs.names.unknownCandidates(name, info, at);
				{ key: candidates == null ? UNKNOWN : 'either ${candidates.map(c -> targetKey(c, mapped)).join(' | ')}', single: null };
			case Free: { key: 'free', single: null };
		};
	}

	/** One declaration set as a comparable key: each `module#Type` (module through `mapped`), sorted. */
	private static function declsKey(decls: Array<ResolvedType>, mapped: (String) -> String): String {
		final keys: Array<String> = decls.map(d -> '${mapped(d.file.module)}#${d.type.name}');
		keys.sort(Compare.compareString);
		return keys.join(',');
	}

	/** One tier of a qualified spelling as a comparable key (`declsKey` of what it binds, module through `mapped`). */
	private static function tierKey(tier: Tier, mapped: (String) -> String): String {
		return switch tier {
			case Bound(decls): declsKey(decls, mapped);
			case Free: NOWHERE;
			case Unknown: 'a reading the index cannot decide';
		};
	}

	/** One type a guarded name may bind as a comparable key. */
	private static function targetKey(target: NameTarget, mapped: (String) -> String): String {
		return switch target {
			case InIndex(decls): declsKey(decls, mapped);
			case OutOfIndex(path): path;
		};
	}

	/** The import path naming `decl` after the relocation, or null when it cannot be imported (none, or module-private). */
	private static function repairOf(decl: Null<ResolvedType>, mapped: (String) -> String): Null<String> {
		if (decl == null || decl.type.isPrivate) return null;
		final module: String = mapped(decl.file.module);
		return decl.type.isMain ? module : '$module.${decl.type.name}';
	}

	/** The occurrences of `names` written bare in code — interpolation holes included — in `text` (none for a missing text). */
	private static function occurrencesIn(text: Null<String>, names: Array<String>, plugin: GrammarPlugin): Array<Occurrence> {
		if (text == null) return [];
		final upper: Bool = plugin.refShape().typeNamesUpperInitial == true;
		return ModulePathTokens.bareNames(text, ModulePathTokens.inertSpans(text, plugin), upper).filter(o -> names.contains(o.name));
	}

	/**
	 * Where a name of `names` is written in `text` as a value the file itself declares or binds — a local, a parameter, a
	 * member, an `enum abstract` value, and each such declaration's own name: a value binding shadows a type of that name, so
	 * no relocation changes what the name means there.
	 */
	private static function valueBoundSites(text: Null<String>, names: Array<String>, plugin: GrammarPlugin): Array<Int> {
		if (text == null) return [];
		final source: String = text;
		final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, source);
		return tree == null ? [] : [
			for (name => hits in Refs.findMulti(names, tree, plugin.refShape()))
				for (h in hits)
					if (h.kind == RefKind.Decl || h.bindingSpan != null) SourceText.identTokenOffset(source, h.span, name)
		];
	}

	/**
	 * The tier `written` (`Mod.Sub`), at offset `at` of `info`, binds: in a type position the resolution's reading
	 * (`TypingService.typeReading`); read as an expression's head (`asValue`), `TypingService.readingAt` at its sub-type's
	 * name in `tree` — the first module the order finds ends the search, and a head that may bind a value is `Unknown`.
	 */
	private static function readingOf(
		index: SymbolIndex, info: FileInfo, written: String, at: Int, asValue: Bool, plugin: GrammarPlugin, tree: QueryNode
	): Tier {
		return asValue
			? TypingService.readingAt(index, plugin, info.file, at + written.indexOf('.') + 1, tree)
			: index.typing.typeReading(info, written, at);
	}

	/** The spans of `tree`'s type references (`TypeRefShape.typeRefKinds`): where a spelling is read in a type position. */
	private static function typeRefSpans(tree: QueryNode, plugin: GrammarPlugin): Array<Span> {
		final out: Array<Span> = [];
		final kinds: Array<String> = plugin.typeRefShape().typeRefKinds;
		function walk(node: QueryNode): Void {
			final span: Null<Span> = node.span;
			if (span != null && kinds.contains(node.kind)) out.push(span);
			for (c in node.children) walk(c);
		}
		walk(tree);
		return out;
	}

	/**
	 * The drift of `use` (written at `nowAt` after the move) when its name binds something else there than before, or when
	 * the index cannot read it before and a moved project type could be the one it binds; null when its meaning is kept.
	 */
	private static function changedMeaning(sides: MeaningSides, file: String, use: Occurrence, nowAt: Int): Null<BindingDrift> {
		final then: Meaning = meaning(sides.pre, sides.before, use.name, use.at, sides.mapped);
		final nowMeaning: Meaning = meaning(sides.post, sides.after, use.name, nowAt, module -> module);
		final readable: Bool = then.key != UNKNOWN || !sides.projectTypes.exists(use.name);
		return then.key == nowMeaning.key && readable ? null : {
			file: file,
			name: use.name,
			before: then.key,
			after: nowMeaning.key,
			repair: repairOf(then.single, sides.mapped),
			metaAt: [],
			metaWas: []
		};
	}

	/**
	 * The span of every argument of a metadata node in `text` — where a name is read by a macro in another module, so an
	 * import of the file does not give it a meaning there.
	 */
	private static function metaArgSpans(text: Null<String>, plugin: GrammarPlugin): Array<Span> {
		final tree: Null<QueryNode> = text == null ? null : ParseGate.parseOrNull(plugin, text);
		final kinds: Array<String> = plugin.metaShape().metaKinds;
		final out: Array<Span> = [];
		if (tree == null) return out;
		final stack: Array<QueryNode> = [tree];
		while (stack.length > 0) {
			final node: QueryNode = stack.pop() ?? tree;
			for (c in node.children) stack.push(c);
			if (!kinds.contains(node.kind)) continue;
			for (c in node.children) {
				final span: Null<Span> = c.span;
				if (span != null) out.push(span);
			}
		}
		return out;
	}

	private static function within(at: Int, spans: Array<Span>): Bool {
		return spans.exists(s -> at >= s.from && at < s.to);
	}

	private static function meaningSides(
		pre: SymbolIndex, post: SymbolIndex, before: FileInfo, after: FileInfo, mapped: (String) -> String,
		projectTypes: Map<String, String>
	): MeaningSides {
		return {
			pre: pre,
			post: post,
			before: before,
			after: after,
			mapped: mapped,
			projectTypes: projectTypes
		};
	}

	private static function unaligned(file: String, names: String): BindingDrift {
		return {
			file: file,
			name: '',
			before: names,
			after: 'a text this check cannot line up',
			repair: null,
			metaAt: [],
			metaWas: []
		};
	}

	/**
	 * The drifts of the names written inside metadata arguments, one per name, each with every site it drifted at
	 * (`unread` are the sites a name is not read at). `was` omits the sites an earlier round respelled in full, so what is
	 * left in it lines up with `now` and keeps being asked after a repair; a count that differs refuses.
	 */
	private static function metaDrifts(
		sides: MeaningSides, file: String, was: Array<Occurrence>, now: Array<Occurrence>, unread: Array<Int>
	): Array<BindingDrift> {
		if (was.length != now.length) return [unaligned(file, 'its names in metadata arguments')];
		final out: Array<BindingDrift> = [];
		final byName: Map<String, BindingDrift> = [];
		for (i => use in was) if (!unread.contains(use.at)) {
			final d: Null<BindingDrift> = changedMeaning(sides, file, use, now[i].at);
			if (d == null) continue;
			final known: BindingDrift = byName[use.name] ?? d;
			known.metaAt.push(now[i].at);
			known.metaWas.push(use.at);
			if (known == d) {
				byName[use.name] = d;
				out.push(d);
			}
		}
		return out;
	}

}
