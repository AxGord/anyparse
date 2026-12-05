package anyparse.check.common.nullsafety;

import anyparse.query.Constructs;
import anyparse.query.DeclaredNullity;
import anyparse.query.MemberKinds;
import anyparse.query.SymbolIndex;

/**
 * Flags a null-safe field access (`a?.b`) whose receiver is provably non-null, so
 * the `?.` guard cannot ever short-circuit — a plain `.` access is equivalent.
 *
 * ## Type-aware, conservative
 *
 * The receiver is proven non-null only when it is a plain identifier whose declared
 * type is recovered via `TypeInfoProvider.declaredTypes` AND is either a value type
 * the language can never null (`RefShape.nonNullableTypeNames`), or any non-`Null<…>`
 * nominal type while the enclosing type is null-checked (`RefShape.nullSafetyMetaName`).
 * Everything else — an unannotated local, a `Null<…>` / `Dynamic` operand, an optional
 * parameter, or a non-identifier receiver (a chained `a.b?.c` / `a()?.c`) — keeps the
 * conservative default and is NOT flagged. The shared prover is
 * `TypeResolver.isProvablyNonNull`, also used by `unnecessary-null-check` and
 * `redundant-null-coalescing`. Macro-reification subtrees (`RefShape.opaqueKinds`) are
 * not descended into.
 *
 * Unlike `unnecessary-null-check`, the rewrite is unambiguous: dropping the `?` from a
 * provably non-null `?.` preserves semantics exactly, so `fix` rewrites `?.` to `.`.
 * `Severity.Info`.
 */
@:nullSafety(Strict) final class UnnecessarySafeNav extends RuleBase {

	public function new() {
		super('unnecessary-safe-nav', 'a null-safe access (?.) whose receiver is provably non-null', RuleCategory.NullSafety);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final shape: RefShape = plugin.refShape();
		final safeNavKind: Null<String> = shape.nullSafeAccessKind;
		if (safeNavKind == null) return [];
		final kind: String = safeNavKind;
		final opaqueKinds: Array<String> = shape.opaqueKinds ?? [];
		final index: () -> Null<SymbolIndex> = IndexScope.lazySymbolIndex(files, plugin);
		return RunScan.collectWith(files, plugin, RunScan.typeInfoOf(plugin), (entry, tree, typed, violations) -> {
			final root: QueryNode = tree;
			final types: DeclaredNullity = DeclaredNullity.of(entry.file, root, entry.source, shape, typed, plugin.typeSyntax, index);
			function walk(node: QueryNode): Void {
				if (opaqueKinds.contains(node.kind)) return;
				if (node.kind == kind && node.children.length == 1) {
					final span: Null<Span> = node.span;
					final receiver: QueryNode = node.children[0];
					if (span != null && TypeResolver.isProvablyNonNull(receiver, root, shape, types)) violations.push({
						file: entry.file,
						span: span,
						rule: 'unnecessary-safe-nav',
						severity: Severity.Info,
						message: 'null-safe access is redundant — receiver is never null'
					});
				}
				for (c in node.children) walk(c);
			}
			walk(tree);
		});
	}

	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return plainAccessEdits(source, violations, plugin);
	}

	/**
	 * The edit turning each null-safe access `violations` names into a plain one, as the grammar's `Constructs` writes it:
	 * the fix of every rule proving a null-safe receiver non-null. None where the grammar builds no plain access.
	 */
	public static function plainAccessEdits(source: String, violations: Array<Violation>, plugin: GrammarPlugin): Array<FixEdit> {
		final kind: Null<String> = plugin.refShape().nullSafeAccessKind;
		final build: Null<Constructs> = plugin.constructs();
		if (kind == null || build == null) return [];
		final accessKinds: Array<String> = [kind];
		final constructs: Constructs = build;
		return RunScan.edits(plugin, source, tree -> {
			final byKey: Map<String, QueryNode> = [];
			MemberKinds.indexNodesByKind(tree, accessKinds, byKey);
			final edits: Array<FixEdit> = [];
			RunScan.eachMatched(violations, byKey, (access, _) -> {
				final edit: Null<FixEdit> = constructs.plainAccess(access);
				if (edit != null) edits.push(edit);
			});
			return edits;
		});
	}

}
