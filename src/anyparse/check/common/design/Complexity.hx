package anyparse.check.common.design;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.NoAutofix;
import anyparse.check.Check.OptionKeyed;
import anyparse.check.Check.VolatileMessage;
import anyparse.query.ShapeVocab;
import anyparse.query.SymbolIndex;

/**
 * Resolved kind config for the complexity walk, built once per run so the
 * recursion threads one struct. `functionKinds` is the MEASURED set (member
 * functions — recursion stops at them; nested local functions fold into the
 * enclosing measured function). `switchKinds` empty ⇒ per-`case` fallback.
 */
private typedef ComplexityCfg = {
	final functionKinds: Array<String>;
	final branchKinds: Array<String>;
	final armKinds: Array<String>;
	final switchKinds: Array<String>;
};

/**
 * Flags functions whose cyclomatic complexity exceeds a threshold — a metric
 * the formatter cannot fix, surfacing refactor hotspots. The first METRIC check
 * (every other check flags a defect to delete or rename); report-only, so `fix`
 * produces no edits.
 *
 * ## The metric
 *
 * Cyclomatic complexity = 1 + the number of decision points in a function. A
 * decision point is any node whose kind the grammar lists in
 * `RefShape.branchKinds` — for Haxe: `if` / `else-if`, `while` / `do-while`,
 * `for` (incl. comprehensions), each `switch` (counted once, not per-case), each `catch`, the boolean
 * `&&` / `||`, the ternary `?:`, and `??`. (`&&` / `||` are counted, matching
 * checkstyle's `CyclomaticComplexity`; a `switch` counts once — which arm is taken — not once per case, so
 * a flat dispatcher / arg-parser is not inflated; branches inside case bodies still count (see `countIn`).)
 *
 * Each function unit (`RefShape.functionKinds`) is measured independently: when
 * counting a function's branches the walk descends through nested local functions and
 * lambdas, counting their branches toward the enclosing function. Only
 * top-level and member functions are measured on their own, so a block
 * cannot evade the metric by being wrapped in a local function.
 *
 * ## Grammar-agnostic
 *
 * Both kind-sets come from the plugin; a grammar that declares neither
 * (`functionKinds` empty) makes the check a no-op.
 * The threshold is the built-in default unless a discovered
 * `checkstyle.json` configures `CyclomaticComplexity`, read via the
 * grammar plugin maxComplexity seam.
 */
@:nullSafety(Strict)
final class Complexity extends RuleBase implements ConfigAware implements NoAutofix implements VolatileMessage implements OptionKeyed {

	/**
	 * The complexity above which a function is flagged — the conventional checkstyle
	 * onset, raised above McCabe's stricter 10 since a parser / codegen codebase legitimately
	 * exceeds it; used unless a `checkstyle.json` configures a different `CyclomaticComplexity` max.
	 */
	private static inline final DEFAULT_MAX_COMPLEXITY: Int = 20;

	private static final MAX_KEY: String = 'max';

	/**
	 * The fragment that precedes the SCORE in a message, shared by the builder and by
	 * `messageIdentity` so the mask anchor cannot drift from the wording it points at. The
	 * `(max N)` threshold beside it stays unmasked — a configuration change IS a change.
	 */
	private static final SCORE_LEAD: String = ' has cyclomatic complexity ';

	/** The linter's memoised per-file config resolver; null when run outside it (falls back to `LintConfig.discover`). */
	private var _resolveConfig: Null<(String) -> LintConfig> = null;

	public function new() {
		super('complexity', 'function cyclomatic complexity exceeds the threshold', RuleCategory.Design);
	}

	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void {
		_resolveConfig = resolve;
	}

	public function messageIdentity(message: String): String {
		return MessageMask.maskAfter(message, SCORE_LEAD);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final shape: RefShape = plugin.refShape();
		final functionKinds: Array<String> = shape.functionKinds ?? [];
		final localFunctionKinds: Array<String> = shape.localFunctionKinds ?? [];
		// A nested local function is NOT an independent complexity unit: its branches
		// count toward the enclosing measured function. Otherwise a block could be
		// hidden from the metric by wrapping it in a local function. Only top-level /
		// member functions are measured (and reported) on their own.
		final measured: Array<String> = [ for (k in functionKinds) if (!localFunctionKinds.contains(k)) k ];
		if (measured.length == 0) return [];
		final cfg: ComplexityCfg = {
			functionKinds: measured,
			branchKinds: shape.branchKinds ?? [],
			armKinds: ShapeVocab.switchArmKinds(shape),
			switchKinds: shape.switchKinds ?? []
		};
		return RunScan.collect(files, plugin, (entry, tree, violations) -> {
			final max: Int = LintConfig.resolveWith(_resolveConfig, entry.file).intOption('complexity', MAX_KEY)
				?? plugin.maxComplexity(entry.file) ?? DEFAULT_MAX_COMPLEXITY;
			walk(violations, entry.file, tree, cfg, max);
		});
	}

	/** Complexity has no mechanical autofix — report-only. */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return [];
	}

	/**
	 * The metric names a shape to restructure, never the restructuring. A mechanical split moves
	 * the branches into a helper and leaves the same decision count spread over two functions.
	 */
	public function noAutofixReason(): String {
		return 'the metric names a shape to restructure, never the restructuring — which decomposition is right is a human call';
	}

	public function acceptedOptions(): Array<String> {
		return [MAX_KEY];
	}

	/**
	 * Walk `node`; for every function-unit descendant emit a `Warning` when its
	 * cyclomatic score exceeds the threshold. The whole tree is walked so nested
	 * functions are each reached and measured on their own.
	 */
	private static function walk(out: Array<Violation>, file: String, node: QueryNode, cfg: ComplexityCfg, max: Int): Void {
		if (cfg.functionKinds.contains(node.kind)) checkFunction(out, file, node, cfg, max);
		for (c in node.children) walk(out, file, c, cfg, max);
	}

	/**
	 * Append a `Warning` if `fn`'s cyclomatic score exceeds the threshold. Bails
	 * (no finding) when the function node has no span to report.
	 */
	private static function checkFunction(out: Array<Violation>, file: String, fn: QueryNode, cfg: ComplexityCfg, max: Int): Void {
		final span: Null<Span> = fn.span;
		if (span == null) return;
		final score: Int = 1 + countBranches(fn, cfg);
		if (score <= max) return;
		final name: String = fn.name ?? '<anonymous>';
		out.push({
			file: file,
			span: span,
			rule: 'complexity',
			severity: Severity.Warning,
			message: 'function \'$name\'$SCORE_LEAD$score (max $max)'
		});
	}

	/**
	 * The number of decision points in `fn`'s body — every descendant whose kind
	 * is a branch, NOT descending into a nested function unit (which is measured on
	 * its own). Counts the function node's descendants, not the node.
	 */
	private static function countBranches(fn: QueryNode, cfg: ComplexityCfg): Int {
		var count: Int = 0;
		for (child in fn.children) count += countIn(child, cfg);
		return count;
	}

	/**
	 * Branch count of the subtree rooted at `node`, stopping at nested function units.
	 * A `switch` (a node whose kind is in `cfg.switchKinds`) counts as ONE decision —
	 * which arm is taken — not one per case: counting each case inflated a flat
	 * dispatcher / arg-parser into a false hotspot. Identifying the switch BY KIND (not
	 * "has a case child") is what keeps an `#if`-guarded case run — wrapped in a
	 * conditional node that also holds `CaseBranch` children — from counting a second
	 * time. The `case` nodes themselves are excluded from the per-branch +1; branches
	 * nested inside case BODIES still count via the recursion, so a switch whose arms do
	 * real work stays flagged. `cfg.switchKinds` empty ⇒ per-`case` cyclomatic fallback.
	 */
	private static function countIn(node: QueryNode, cfg: ComplexityCfg): Int {
		if (cfg.functionKinds.contains(node.kind)) return 0;
		final cognitive: Bool = cfg.switchKinds.length > 0;
		var count: Int = 0;
		if (cognitive && cfg.switchKinds.contains(node.kind))
			count++;
		else if (cfg.branchKinds.contains(node.kind) && !(cognitive && cfg.armKinds.contains(node.kind)))
			count++;
		for (child in node.children) count += countIn(child, cfg);
		return count;
	}

}
