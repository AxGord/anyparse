package anyparse.check.common.control;

import anyparse.query.CondDirectives;
import anyparse.query.CondFlagPair;
import anyparse.query.SymbolIndex;
import anyparse.runtime.Input;
import anyparse.runtime.StringInput;

using anyparse.util.Strings;

/** One flagged site: the pair of parentheses the fix replaces, and the text of the flag, negated or not, it replaces it with. */
private typedef FlagParens = { final pair: Span; final flag: String; };

/**
 * Flags the parentheses in a conditional-compilation condition that hold one flag and cannot change how it reads, and drops
 * them: `#if (sys)` is `#if sys`, `#if ((debug) && (!js))` is `#if (debug && !js)`. Cosmetic, hence `Info`.
 *
 * ## Scope
 *
 * Which pairs those are is the grammar's answer (`RefShape.conditionFlagPairs`): the pair around the whole condition when it is
 * one bare flag, and the pair around a flag, or a negated flag, that is an operand. A pair that groups an operator stays, the
 * outer one of a compound condition included, because the directive grammar accepts a single condition. A pair that holds a
 * comment or a line break beside its flag stays too.
 *
 * ## Why a rule of its own rather than an arm of `redundant-parens`
 *
 * `redundant-parens` walks the expression nodes of a parsed file and maps a finding back to its node. A directive's condition is
 * no node of that tree, and an arm there would inherit the parse gate and lose the unparseable files this rule reads.
 *
 * ## Detection and fix
 *
 * A source scan through `CondDirectives`, the shared directive reader, which excludes a `#if` written inside a comment, a
 * string or a regex and delimits the condition. A grammar declaring no opener scans to nothing.
 *
 * `fix` replaces the pair with its flag and touches nothing else. A separator is inserted when the parentheses were one:
 * before the flag when a keyword would weld to it (`#if(sys)` is `#if sys`, not `#ifsys`), after it when the grammar's own
 * condition reader (`RefShape.conditionEnd`) would read on into the code that follows (`#if (js).length` is
 * `#if js .length`, since `js.length` is one dotted define).
 *
 * A finding lands on a directive LINE, which the writer keeps as its own line — so a trailing `// noqa` is relocated off it
 * during canonicalisation and cannot suppress this rule. Use a `CHECKSTYLE:OFF` / `ON` region, or disable the rule in
 * `apq.json`.
 */
@:nullSafety(Strict) final class RedundantCondCompParens extends RuleBase {

	/** The rule id. */
	private static final ID: String = 'redundant-condcomp-parens';

	public function new() {
		super(ID, 'parentheses around a single conditional-compilation flag - #if (sys) parses as #if sys', RuleCategory.Control);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		return [ for (entry in files) for (site in sites(entry.source, plugin)) {
			file: entry.file,
			span: site.pair,
			rule: ID,
			severity: Severity.Info,
			message: 'redundant parentheses around the conditional-compilation flag `${site.flag}`'
		} ];
	}

	/**
	 * Replace each flagged pair with its flag, re-separated from its neighbours when the parentheses were the separator.
	 */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		if (violations.length == 0) return [];
		final flagged: Array<String> = RunScan.spanKeys(violations);
		final shape: RefShape = plugin.refShape();
		return [ for (site in sites(source, plugin)) if (flagged.contains('${site.pair.from}:${site.pair.to}')) {
			final lead: String = CondDirectives.isIdentCharAt(source, site.pair.from - 1) ? ' ' : '';
			final trail: String = readsOn(site.flag, source, site.pair.to, shape) ? ' ' : '';
			{ span: site.pair, text: '$lead${site.flag}$trail' };
		} ];
	}

	/** Every redundant pair of a condition in `source`, in source order. */
	private static function sites(source: String, plugin: GrammarPlugin): Array<FlagParens> {
		final shape: RefShape = plugin.refShape();
		final pairsOf: Null<(condition: String) -> Array<CondFlagPair>> = shape.conditionFlagPairs;
		return pairsOf == null ? [] : [
			for (directive in CondDirectives.scan(source, shape, plugin.lexicalRegions.bind(source)))
				for (site in sitesIn(source, directive.condition, pairsOf)) site
		];
	}

	/**
	 * The redundant pairs of one condition, at their place in `source`. A pair that holds a comment or a line break beside its
	 * flag is no site: dropping it would drop the comment, or a layout its author chose.
	 */
	private static function sitesIn(
		source: String, condition: Null<Span>, pairsOf: (condition: String) -> Array<CondFlagPair>
	): Array<FlagParens> {
		if (condition == null) return [];
		final text: String = source.substring(condition.from, condition.to);
		return [
			for (found in pairsOf(text))
				if (
					isInlineBlank(text, found.pair.from + 1, found.operand.from) && isInlineBlank(text, found.operand.to, found.pair.to - 1)
				)
					{
						pair: new Span(condition.from + found.pair.from, condition.from + found.pair.to),
						flag: text.substring(found.operand.from, found.operand.to)
					}
		];
	}

	/** Whether `text` holds nothing but blanks of one line from `from` to `to`. */
	private static function isInlineBlank(text: String, from: Int, to: Int): Bool {
		final gap: String = text.substring(from, to);
		return gap.indexOf('\n') == -1 && gap.isBlank();
	}

	/** Whether the grammar reads a condition ending in `flag` on into the text at `at` of `source`, were nothing between the two. */
	private static function readsOn(flag: String, source: String, at: Int, shape: RefShape): Bool {
		final conditionEnd: Null<(input: Input, at: Int) -> Int> = shape.conditionEnd;
		return conditionEnd != null && conditionEnd(new StringInput(flag + source.substring(at)), 0) > flag.length;
	}

}
