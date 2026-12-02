package anyparse.check.common.nullsafety;

import anyparse.check.Check.RiskyFix;
import anyparse.check.Check.VersionGated;
import anyparse.check.common.control.BranchChain;
import anyparse.query.BoolExprShape;
import anyparse.query.MemberKinds;
import anyparse.query.NodeShape;
import anyparse.query.ParenGuard;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoProvider;

/** The resolved seams `PreferNullCoalescing` reads in both `run` and `fix`. */
private typedef Seams = {
	final ternaryKind: String;
	final eqKind: String;
	final notEqKind: String;
	final nullKind: String;
	final unsafeKinds: Array<String>;
};

/**
 * Flags a null-guarding ternary that the null-coalescing operator `??` replaces —
 * `x != null ? x : y` / `null != x ? x : y` / `x == null ? y : x` / `null == x ? y : x`
 * all collapse to `x ?? y` — and to `x` alone when `y` is the `null` literal, which `??` could only spell as
 * the no-op `x ?? null`. `Severity.Info` (a modernization cleanup), with a RISKY autofix — applied only under a
 * configured `compilerOracle`, which typechecks it and reverts what breaks.
 *
 * Risky because `??` is NOT a drop-in for the ternary when the two branches only agree
 * through the EXPECTED type. A ternary types each branch against the expected type; `??`
 * needs a common type from the branches themselves. `taskDataLength = len == null ? 0 : len`
 * with `len:Null<Int64>` compiles and `len ?? 0` does not; an abstract with `@:from Float`
 * and `@:from String` unifies `it.min` with `Math.NEGATIVE_INFINITY` under the ternary and
 * has no common type without it. Neither is visible in the tree, so the oracle is the gate.
 *
 * Two safety constraints:
 *
 * - The guarded value is evaluated TWICE by the ternary but only ONCE by `??`, so a
 *   guarded value whose subtree mutates a binding — a call (`RefShape.callKind`), a
 *   construction (`RefShape.newExprKind`) or an assignment / increment
 *   (`RefShape.writeParentKinds`) — is left alone; collapsing the two evaluations to one
 *   could be observable (`f() ?? y`, `new B() ?? y`, `i++ ?? y`). The gate is shared with
 *   `prefer-safe-nav-comparison` as `CheckScan.mutationKinds`, and is SYNTACTIC: it sees
 *   an explicit call or `new`, not a property getter behind a plain field read.
 * - An operand that would bind across `??` bare keeps its meaning through parentheses: the
 *   rewrite goes through `ParenGuard`, which asks the parser rather than a precedence table, so
 *   a ternary, an assignment, a comparison or a `&&` / `||` fallback is wrapped
 *   (`x ?? (a == b)`, `x ?? (y = f())`) and nothing else is.
 *
 * ## Grammar-agnostic
 *
 * Driven by four optional `RefShape` kinds — `ternaryKind`, `nullLiteralKind`, `eqKind`,
 * `notEqKind` (any unset → no-op) — plus the always-present `writeParentKinds` and optional
 * `callKind` / `newExprKind` for the mutation guard. The operator must be known exactly
 * (`==` vs `!=`) to tell which branch holds the guarded value, so the equality kinds are read
 * individually rather than as the `equalityKinds` set. The outermost matching ternary is
 * flagged and not descended into; a nested one is caught on the next `--fix` pass (which
 * iterates to a fixed point).
 */
@:nullSafety(Strict)
final class PreferNullCoalescing extends RuleBase implements RiskyFix implements VersionGated {

	public function new() {
		super(
			'prefer-null-coalescing', 'a null-guard ternary (x != null ? x : y) replaceable with the null-coalescing operator (x ?? y)',
			RuleCategory.NullSafety
		);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final shape: RefShape = plugin.refShape();
		final typed: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
		return RunScan.collectWith(files, plugin, seamsOf(shape), (entry, tree, seams, violations) -> {
			final declaredTypes: Null<Map<Int, String>> = typed?.declaredTypes(entry.source);
			walk(violations, entry.file, entry.source, tree, tree, shape, declaredTypes, seams);
		});
	}

	/** Rewrite each flagged null-guard ternary to `<guarded> ?? <fallback>`. */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		final shape: RefShape = plugin.refShape();
		final typed: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
		return RunScan.editsWith(plugin, source, seamsOf(shape), (rootNode, seams) -> {
			final declaredTypes: Null<Map<Int, String>> = typed?.declaredTypes(source);
			final guarded: Array<GuardedEdit> = [];
			CheckScan.applyBySpan(plugin, source, violations, [seams.ternaryKind], (node, span) -> {
				final m: Null<{ guarded: QueryNode, fallback: QueryNode }> = match(node, source, rootNode, shape, declaredTypes, seams);
				if (m == null) return null;
				final guardedSpan: Null<Span> = m.guarded.span;
				final fallbackSpan: Null<Span> = m.fallback.span;
				if (guardedSpan == null || fallbackSpan == null) return null;
				final guardedSrc: String = source.substring(guardedSpan.from, guardedSpan.to);
				final fallbackSrc: String = source.substring(fallbackSpan.from, fallbackSpan.to);
				guarded.push(
					m.fallback.kind == seams.nullKind
						? { span: span, text: guardedSrc, holes: [] }
						: ParenGuard.binaryEdit(span, guardedSrc, '??', fallbackSrc)
				);
				return null;
			});
			return ParenGuard.guard(source, guarded, plugin);
		});
	}

	/** `??` and `?.` are Haxe 4.3; a project declaring an older `languageVersion` does not get this rewrite. */
	public function minLanguageVersion(): String {
		return '4.3';
	}

	/**
	 * The guarded value of a null-guard ternary `cond ? thenBranch : elseBranch` whose fallback is the
	 * `null` literal — `x != null ? x : null` / `x == null ? null : x` and the reversed comparisons — or
	 * null when it is not one. Such a ternary IS its guarded value: both yield `x` when `x` is non-null
	 * and `null` when it is null, and `??` would only spell that as the pointless `x ?? null`. A guarded
	 * value that mutates a binding is refused, as for the `??` rewrite (two evaluations become one).
	 *
	 * Shared with `prefer-ternary-assignment`, whose decl arm builds exactly this ternary from
	 * `var k:T = null; if (x != null) k = x;` and so writes `var k:T = x;` instead.
	 */
	public static function nullPassThrough(
		cond: QueryNode, thenBranch: QueryNode, elseBranch: QueryNode, source: String, shape: RefShape
	): Null<QueryNode> {
		final seams: Null<Seams> = seamsOf(shape);
		if (seams == null) return null;
		final res: Null<{ guarded: QueryNode, fallback: QueryNode }> = guardOf(cond, thenBranch, elseBranch, source, seams);
		return res != null && res.fallback.kind == seams.nullKind ? res.guarded : null;
	}

	/**
	 * Whether `cond ? thenBranch : elseBranch`, standing at `site`, is a null guard this rule rewrites to
	 * `??` — every gate `run` applies, so the answer to "does `??` take this" is the one this rule gives.
	 * `prefer-ternary-return` asks it of an `if (x != null) return x; return <statement-like>;` pair before
	 * it exempts that pair from its statement-like refusal.
	 */
	public static function foldsGuard(
		cond: QueryNode, thenBranch: QueryNode, elseBranch: QueryNode, source: String, root: QueryNode, site: Span, shape: RefShape,
		declaredTypes: Null<Map<Int, String>>
	): Bool {
		final seams: Null<Seams> = seamsOf(shape);
		if (seams == null) return false;
		final res: Null<{ guarded: QueryNode, fallback: QueryNode }> = guardOf(cond, thenBranch, elseBranch, source, seams);
		return res != null && !declines(res.fallback, site, root, shape, declaredTypes);
	}

	/**
	 * Walk `node`; flag the outermost null-guard ternary and STOP — a nested one inside it
	 * would yield an overlapping fix, and is caught on the next `--fix` iteration once the
	 * outer rewrite has re-parsed.
	 */
	private static function walk(
		out: Array<Violation>, file: String, source: String, node: QueryNode, root: QueryNode, shape: RefShape,
		declaredTypes: Null<Map<Int, String>>, seams: Seams
	): Void {
		if (node.kind == seams.ternaryKind) {
			final span: Null<Span> = node.span;
			final m: Null<{ guarded: QueryNode, fallback: QueryNode }> = span == null
				? null
				: match(node, source, root, shape, declaredTypes, seams);
			if (span != null && m != null) {
				out.push({
					file: file,
					span: span,
					rule: 'prefer-null-coalescing',
					severity: Severity.Info,
					message: m.fallback.kind == seams.nullKind
						? 'this null-guard ternary falls back to null, so it is just its guarded value'
						: ('this null-guard ternary can be the null-coalescing operator (?' + '?)')
				});
				return;
			}
		}
		for (c in node.children) walk(out, file, source, c, root, shape, declaredTypes, seams);
	}

	/**
	 * If `ternary` is a null guard that `??` replaces, return its guarded value and fallback
	 * branch; else null. Matches all four shapes (`x != null ? x : y`, `null != x ? x : y`,
	 * `x == null ? y : x`, `null == x ? y : x`); rejects a guarded value that mutates a binding,
	 * and (when the grammar exposes declared types) an INFERENCE-FRAGILE guard — one whose
	 * fallback is a field access on an inference-open receiver inside an active `@:nullSafety`
	 * scope, where the `??` rewrite would flip the fallback's inferred constraint to `Null<…>`
	 * and break null-safety downstream (`TypeResolver.isInferenceFragileNullGuard`).
	 */
	private static function match(
		ternary: QueryNode, source: String, root: QueryNode, shape: RefShape, declaredTypes: Null<Map<Int, String>>, seams: Seams
	): Null<{ guarded: QueryNode, fallback: QueryNode }> {
		if (!BranchChain.hasElse(ternary)) return null;
		final res: Null<{ guarded: QueryNode, fallback: QueryNode }> = guardOf(
			BranchChain.condOf(ternary), BranchChain.thenOf(ternary), BranchChain.elseBranch(ternary), source, seams
		);
		if (res == null) return null;
		final span: Null<Span> = ternary.span;
		return span == null || !declines(res.fallback, span, root, shape, declaredTypes) ? res : null;
	}

	/** Whether `??` over `fallback` at `site` is refused: null safety would reject it, or its inferred type would flip. */
	private static function declines(
		fallback: QueryNode, site: Span, root: QueryNode, shape: RefShape, declaredTypes: Null<Map<Int, String>>
	): Bool {
		return strictRejectsCoalescing(fallback, site, root, shape)
			|| (declaredTypes != null && TypeResolver.isInferenceFragileNullGuard(fallback, site, root, shape, declaredTypes));
	}

	/**
	 * Whether `??` over `fallback` at `site` would be rejected by strict null safety: a `switch` with two or
	 * more non-catch-all patterns as the operand makes the compiler read the whole `??` as nullable, while the
	 * ternary it replaces is accepted.
	 */
	private static function strictRejectsCoalescing(fallback: QueryNode, site: Span, root: QueryNode, shape: RefShape): Bool {
		final switchKinds: Null<Array<String>> = shape.switchKinds;
		final metaName: Null<String> = shape.nullSafetyMetaName;
		final subject: QueryNode = BoolExprShape.unwrapParens(fallback, shape.parenKind);
		if (switchKinds == null || metaName == null || !switchKinds.contains(subject.kind)) return false;
		var patterns: Int = 0;
		for (arm in subject.children) if (arm.kind == shape.caseBranchKind) for (p in arm.children) {
			if (p.kind == shape.plainCasePatternKind && !isWildcardPattern(p, shape)) patterns++;
		}
		return patterns >= 2 && TypeResolver.nullSafetyActiveAt(root, site, metaName, shape.nullSafetyDisableArg);
	}

	private static function isWildcardPattern(pattern: QueryNode, shape: RefShape): Bool {
		return switch pattern.children {
			case [only]:
				only.kind == shape.identKind && only.name == shape.wildcardPatternName;
			case _: false;
		};
	}

	/** Whether `node`'s subtree contains any of `unsafeKinds` (a binding-write or a call). */
	private static function subtreeMutates(node: QueryNode, unsafeKinds: Array<String>): Bool {
		return unsafeKinds.exists(k -> MemberKinds.subtreeContainsKind(node, k));
	}

	/**
	 * Resolve the ternary / equality / null seam kinds plus the mutation-unsafe kinds, or null when any required kind is unset.
	 *
	 */
	private static function seamsOf(shape: RefShape): Null<Seams> {
		final ternaryKind: Null<String> = shape.ternaryKind;
		if (ternaryKind == null) return null;
		final eqKind: Null<String> = shape.eqKind;
		if (eqKind == null) return null;
		final notEqKind: Null<String> = shape.notEqKind;
		if (notEqKind == null) return null;
		final nullKind: Null<String> = shape.nullLiteralKind;
		if (nullKind == null) return null;
		final unsafeKinds: Array<String> = CheckScan.mutationKinds(shape);
		return {
			ternaryKind: ternaryKind,
			eqKind: eqKind,
			notEqKind: notEqKind,
			nullKind: nullKind,
			unsafeKinds: unsafeKinds
		};
	}

	/**
	 * The guarded value and the fallback of the null guard `cond ? thenBranch : elseBranch` in any of
	 * its four spellings, or null when it is not one or its guarded value mutates a binding.
	 */
	private static function guardOf(
		cond: QueryNode, thenBranch: QueryNode, elseBranch: QueryNode, source: String, seams: Seams
	): Null<{ guarded: QueryNode, fallback: QueryNode }> {
		final guarded: Null<QueryNode> = NodeShape.nullComparedSide(cond, seams.nullKind);
		if (guarded == null || subtreeMutates(guarded, seams.unsafeKinds)) return null;
		return if (cond.kind == seams.notEqKind && MemberKinds.sameSource(guarded, thenBranch, source))
			{ guarded: guarded, fallback: elseBranch };
		else if (cond.kind == seams.eqKind && MemberKinds.sameSource(guarded, elseBranch, source))
			{ guarded: guarded, fallback: thenBranch };
		else
			null;
	}

}
