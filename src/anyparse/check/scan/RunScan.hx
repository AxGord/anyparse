package anyparse.check.scan;

import anyparse.check.Check.FixEdit;
import anyparse.query.AccessorClause;
import anyparse.query.CanonicalEdit;
import anyparse.query.IndexScope;
import anyparse.query.ParseGate;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoProvider;
import haxe.Exception;

/** What a grouped fix works over: the violations with a span, the parsed source, its one file and that file's lazy index. */
typedef FixScope = {
	final sites: Array<Violation>;
	final tree: QueryNode;
	final file: String;
	final scope: () -> Null<SymbolIndex>;
}

/**
 * The entry loops every check's `run` and `fix` share: parse each file or skip it, gate on the seams a
 * check resolved from the grammar, and gather what the per-file body produces. Pure statics over the
 * `(files, plugin)` / `(source, plugin)` a check already holds, like `CheckScan`; a sibling module
 * rather than more members of it, so the helper home stays under the type-size ratchet.
 */
@:nullSafety(Strict) final class RunScan {

	/**
	 * `run` over every file the grammar parses, in the caller's order: `body` sees the entry, its tree and
	 * the one output array, and a file that does not parse is skipped. `parse` overrides the projection
	 * (`CheckScan.parseBranchAwareOrNull` for a branch-aware check).
	 */
	public static function collect(
		files: Array<{ file: String, source: String }>, plugin: GrammarPlugin,
		body: (entry: { file: String, source: String }, tree: QueryNode, out: Array<Violation>) -> Void,
		?parse: (plugin: GrammarPlugin, source: String) -> Null<QueryNode>
	): Array<Violation> {
		final parseOrNull: (plugin: GrammarPlugin, source: String) -> Null<QueryNode> = parse ?? ParseGate.parseOrNull;
		final out: Array<Violation> = [];
		for (entry in files) {
			final tree: Null<QueryNode> = parseOrNull(plugin, entry.source);
			if (tree != null) body(entry, tree, out);
		}
		return out;
	}

	/**
	 * `collect` gated on a resolved seam bundle: a null `seams` is the grammar lacking the construct, so the
	 * answer is no findings and no file is parsed; otherwise `body` sees the bundle non-null. The loop is
	 * restated rather than routed through `collect`: a generic helper that hands the caller's callback to a
	 * closure of its own makes strict null safety drop every narrowing inside that callback at the call site.
	 */
	public static function collectWith<S>(
		files: Array<{ file: String, source: String }>, plugin: GrammarPlugin, seams: Null<S>,
		body: (entry: { file: String, source: String }, tree: QueryNode, seams: S, out: Array<Violation>) -> Void,
		?parse: (plugin: GrammarPlugin, source: String) -> Null<QueryNode>
	): Array<Violation> {
		if (seams == null) return [];
		final parseOrNull: (plugin: GrammarPlugin, source: String) -> Null<QueryNode> = parse ?? ParseGate.parseOrNull;
		final out: Array<Violation> = [];
		for (entry in files) {
			final tree: Null<QueryNode> = parseOrNull(plugin, entry.source);
			if (tree != null) body(entry, tree, seams, out);
		}
		return out;
	}

	/**
	 * `collect` gated on the grammar's type information and run over the files' symbol index: a plugin that is
	 * no `TypeInfoProvider` yields no findings and builds no index, so the gate precedes the build, and `body`
	 * sees both non-null. Restated rather than routed through `collect`, for the reason `collectWith` gives.
	 */
	public static function collectTyped(
		files: Array<{ file: String, source: String }>, plugin: GrammarPlugin,
		body: (
			entry: { file: String, source: String }, tree: QueryNode, typed: TypeInfoProvider, index: SymbolIndex, out: Array<Violation>
		) -> Void
	): Array<Violation> {
		final typed: Null<TypeInfoProvider> = typeInfoOf(plugin);
		if (typed == null) return [];
		final index: SymbolIndex = IndexScope.project(files, plugin);
		final out: Array<Violation> = [];
		for (entry in files) {
			final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, entry.source);
			if (tree != null) body(entry, tree, typed, index, out);
		}
		return out;
	}

	/**
	 * `fix` over ONE source: `body` sees the parsed tree and answers the edits; a source that does not parse
	 * yields none. `parse` overrides the projection as in `collect`.
	 */
	public static function edits(
		plugin: GrammarPlugin, source: String, body: (tree: QueryNode) -> Array<FixEdit>,
		?parse: (plugin: GrammarPlugin, source: String) -> Null<QueryNode>
	): Array<FixEdit> {
		final parseOrNull: (plugin: GrammarPlugin, source: String) -> Null<QueryNode> = parse ?? ParseGate.parseOrNull;
		final tree: Null<QueryNode> = parseOrNull(plugin, source);
		return tree == null ? [] : body(tree);
	}

	/**
	 * `edits` gated on a resolved seam bundle: a null `seams` yields no edits without parsing; otherwise
	 * `body` sees the tree and the bundle non-null. Restated rather than routed through `edits`, for the
	 * reason `collectWith` gives.
	 */
	public static function editsWith<S>(
		plugin: GrammarPlugin, source: String, seams: Null<S>, body: (tree: QueryNode, seams: S) -> Array<FixEdit>,
		?parse: (plugin: GrammarPlugin, source: String) -> Null<QueryNode>
	): Array<FixEdit> {
		if (seams == null) return [];
		final parseOrNull: (plugin: GrammarPlugin, source: String) -> Null<QueryNode> = parse ?? ParseGate.parseOrNull;
		final tree: Null<QueryNode> = parseOrNull(plugin, source);
		return tree == null ? [] : body(tree, seams);
	}

	/**
	 * `run` over every file WITHOUT a parse — the loop of a lexical check that reads comment units or
	 * regions straight off the source; `body` sees the entry and the one output array.
	 */
	public static function gather(
		files: Array<{ file: String, source: String }>, body: (entry: { file: String, source: String }, out: Array<Violation>) -> Void
	): Array<Violation> {
		final out: Array<Violation> = [];
		for (entry in files) body(entry, out);
		return out;
	}

	/**
	 * The `from:to` key of every spanned violation, in report order — the set a fix walk matches its
	 * candidates against, spelled as `CheckScan.collectSpanEdits` spells its lookup key.
	 */
	public static function spanKeys(violations: Array<Violation>): Array<String> {
		final keys: Array<String> = [];
		for (v in violations) {
			final span: Null<Span> = v.span;
			if (span != null) keys.push('${span.from}:${span.to}');
		}
		return keys;
	}

	/** Every spanned violation under its `spanKeys` key — the lookup a fix walk that writes back onto a finding keeps. */
	public static function findingsBySpan(violations: Array<Violation>): Map<String, Violation> {
		final byKey: Map<String, Violation> = [];
		for (v in violations) {
			final span: Null<Span> = v.span;
			if (span != null) byKey['${span.from}:${span.to}'] = v;
		}
		return byKey;
	}

	/** The start offset of every spanned violation, in report order — `spanKeys` for a fix keyed on position alone. */
	public static function spanStarts(violations: Array<Violation>): Array<Int> {
		final starts: Array<Int> = [];
		for (v in violations) {
			final span: Null<Span> = v.span;
			if (span != null) starts.push(span.from);
		}
		return starts;
	}

	/** The plugin as a `TypeInfoProvider`, or null when the grammar offers no type information. */
	public static function typeInfoOf(plugin: GrammarPlugin): Null<TypeInfoProvider> {
		return plugin is TypeInfoProvider ? cast plugin : null;
	}

	/**
	 * The accessor clauses of `source` keyed by the declaring member's span `from` (`TypeInfoProvider.accessorClauses`,
	 * through the plugin's own memo), or none for a grammar with no type info.
	 */
	public static function accessorClausesOf(plugin: GrammarPlugin, source: String): Map<Int, AccessorClause> {
		final provider: Null<TypeInfoProvider> = typeInfoOf(plugin);
		return provider == null ? [] : provider.accessorClauses(source);
	}

	/** Each declaration's type-parameter names in `source` (`TypeInfoProvider.typeParamNames`), none for a grammar without type info. */
	public static function typeParamNamesOf(plugin: GrammarPlugin, source: String): Map<Int, Array<String>> {
		return typeInfoOf(plugin)?.typeParamNames(source) ?? [];
	}

	/**
	 * Runs `body` for every spanned violation whose `from:to` key resolves in `byKey`, in report order — the
	 * match loop of a fix that answers more than one edit per finding; `CheckScan.collectSpanEdits` is the
	 * one-edit form.
	 */
	public static function eachMatched<T>(violations: Array<Violation>, byKey: Map<String, T>, body: (match: T, span: Span) -> Void): Void {
		for (v in violations) {
			final span: Null<Span> = v.span;
			if (span == null) continue;
			final match: Null<T> = byKey['${span.from}:${span.to}'];
			if (match != null) body(match, span);
		}
	}

	/**
	 * One edit per spanned violation, in report order, skipping the ones `edit` declines with null — the
	 * shape of a fix whose every edit is derived from the finding's own span.
	 */
	public static function spanEdits(
		violations: Array<Violation>, edit: (violation: Violation, span: Span) -> Null<FixEdit>
	): Array<FixEdit> {
		final edits: Array<FixEdit> = [];
		for (v in violations) {
			final span: Null<Span> = v.span;
			if (span == null) continue;
			final produced: Null<FixEdit> = edit(v, span);
			if (produced != null) edits.push(produced);
		}
		return edits;
	}

	/**
	 * The guard behind `oneFile`, for a fix that needs the assurance and not the name: `Check.fix` takes
	 * ONE file's findings, so an empty list or a mix is the caller's defect and throws under `ruleId`.
	 */
	public static function assertOneFile(violations: Array<Violation>, ruleId: String): Void {
		if (violations.length == 0) throw new Exception('$ruleId: fix() takes ONE file\'s violations, got none');
		final file: String = violations[0].file;
		for (violation in violations) if (violation.file != file)
			throw new Exception('$ruleId: fix() takes ONE file\'s violations, got $file and ${violation.file}');
	}

	/** The one file a `fix` call's violations belong to, after `assertOneFile`'s guard. */
	public static function oneFile(violations: Array<Violation>, ruleId: String): String {
		assertOneFile(violations, ruleId);
		return violations[0].file;
	}

	/**
	 * The edit set of a check whose `fix` is a TYPED, span-keyed tree walk: parse, resolve the
	 * declared types, key the caller's OWN violations by span, walk once, and drop any edit
	 * another edit contains. Four lines that several checks wrote identically, so the keying and
	 * the containment filter now have one definition rather than a copy per rule.
	 */
	public static function walkedEdits<S>(
		plugin: GrammarPlugin, source: String, seams: Null<S>, violations: Array<Violation>,
		walk: (tree: QueryNode, types: Null<Map<Int, String>>, seams: S, wanted: Array<String>, out: Array<FixEdit>) -> Void
	): Array<FixEdit> {
		return editsWith(plugin, source, seams, (tree, s) -> {
			final types: Null<Map<Int, String>> = typeInfoOf(plugin)?.declaredTypeSources(source);
			final out: Array<FixEdit> = [];
			walk(tree, types, s, spanKeys(violations), out);
			return CanonicalEdit.dropContainedEdits(out);
		});
	}

	/** Each declaration's written type in `source` by start offset, none for a grammar without type info. */
	public static function declaredTypesOf(plugin: GrammarPlugin, source: String): Map<Int, String> {
		return typeInfoOf(plugin)?.declaredTypes(source) ?? [];
	}

	/**
	 * The edits of the matches a fix finds again in `source`: `find` re-reads every match (with the lazily built
	 * `SymbolIndex` of this one file and its name), each violation is paired with the match at its span, and `edits`
	 * gives that match's edits; contained edits are dropped. For a check whose `run` and `fix` share one scan.
	 */
	public static function matchedEdits<S, M: { var span: Span; }>(
		plugin: GrammarPlugin, source: String, seams: Null<S>, violations: Array<Violation>, index: Null<SymbolIndex>,
		find: (tree: QueryNode, seams: S, symbols: () -> Null<SymbolIndex>, file: String) -> Array<M>, edits: (match: M) -> Array<FixEdit>
	): Array<FixEdit> {
		return editsWith(plugin, source, seams, (tree, s) -> {
			final file: String = violations.length == 0 ? '' : violations[0].file;
			final symbols: () -> Null<SymbolIndex> = IndexScope.lazySymbolIndex([{ file: file, source: source }], plugin, index);
			final byKey: Map<String, M> = [];
			for (m in find(tree, s, symbols, file)) byKey['${m.span.from}:${m.span.to}'] = m;
			final out: Array<FixEdit> = [];
			eachMatched(violations, byKey, (m, span) -> for (e in edits(m)) out.push(e));
			return CanonicalEdit.dropContainedEdits(out);
		});
	}

	/** `edits` with every span that overlaps an earlier one dropped — the loser refires next pass. */
	public static function disjoint<T: { span: Span }>(edits: Array<T>): Array<T> {
		final sorted: Array<T> = edits.copy();
		sorted.sort((a, b) -> a.span.from - b.span.from);
		final kept: Array<T> = [];
		var lastTo: Int = -1;
		for (edit in sorted) if (edit.span.from >= lastTo) {
			kept.push(edit);
			lastTo = edit.span.to;
		}
		return kept;
	}

	/**
	 * The scope a grouped fix of `violations` works over, or null when no violation has a span or `source` does not parse.
	 * A configuration error has no site to fix, so its message becomes its decline reason: `--fix` lists no finding for it
	 * and would never mention it otherwise.
	 */
	public static function fixScope(
		plugin: GrammarPlugin, source: String, violations: Array<Violation>, ruleId: String, ?index: SymbolIndex
	): Null<FixScope> {
		for (v in violations) if (v.span == null) v.declineReason = v.message;
		final sites: Array<Violation> = violations.filter(v -> v.span != null);
		final tree: Null<QueryNode> = sites.length == 0 ? null : ParseGate.parseOrNull(plugin, source);
		if (tree == null) return null;
		final file: String = oneFile(sites, ruleId);
		return {
			sites: sites,
			tree: tree,
			file: file,
			scope: IndexScope.lazySymbolIndex([{ file: file, source: source }], plugin, index)
		};
	}

	/** The types the declarations of `source` are written with, by name and as written; none without type information. */
	public static function bindingTypesOf(plugin: GrammarPlugin, source: String): BindingTypes {
		final provider: Null<TypeInfoProvider> = typeInfoOf(plugin);
		return provider == null
			? { nominals: [], sources: [] }
			: { nominals: provider.declaredTypes(source), sources: provider.declaredTypeSources(source) };
	}

	/** The simple names the plain imports of `file`, whose text is `source`, bind, to their paths; none without type information. */
	public static function importMapOf(plugin: GrammarPlugin, source: String, file: String): Map<String, String> {
		final provider: Null<TypeInfoProvider> = typeInfoOf(plugin);
		return provider == null ? [] : provider.importMap(source, file);
	}

}
