package anyparse.check.common.control;

import anyparse.check.scan.LeaveScan;
import anyparse.check.scan.SwitchChain;
import anyparse.query.SourceComments;
import anyparse.query.SymbolIndex;

/**
 * Flags a STATEMENT-position `if` / `else if` chain that tests one or more
 * expressions against constant values — `if (x == 'a') … else if (x == 'b') …`,
 * or `if (a == P && b == Q) … else if (a == R && b == S) …` — which reads more
 * clearly as a `switch`. Structural apart from the cross-file constant proof, so
 * it holds without a type-checker; `Info` — the code is correct, this is a
 * readability suggestion. `--fix` rewrites the chain to a `switch`.
 *
 * ## What is flagged
 *
 * The HEAD of a chain of `ifStatementKinds` (an `if` not reached as another
 * `if`'s else-slot, so an inner `else if` rung is never re-reported) that
 * `SwitchChain` accepts: at least two rungs, every rung's condition a
 * conjunction of equalities over the SAME call-free discriminant tuple, every
 * constant a valid `case` pattern with a proved value, no two rungs testing one
 * value, and the language's own `==`. The full gate catalogue, with the reason
 * for each gate and the two documented behaviour deltas, lives on `SwitchChain`
 * — this rule contributes the chain kinds, the else-less hosts and the report.
 *
 * A RUN of early-exit guards is flagged too: consecutive else-less `if (x == 'a') return …;`
 * statements over one discriminant, each body returning or throwing on every path. The tail after the
 * run stays where it is, behind an empty `case _:`. A run `prefer-if-expression-return` owns whole, guards
 * and one final `return` alone, is left to that rule, which is asked (`claimsCascade`); so is one whose
 * last guards it rewrites (`rewritesCascade`). Where it owns the last guards and leaves them as they are,
 * the run is flagged here.
 *
 * VALUE-position chains are NOT matched here: a value-position `if`
 * (`var y = if (…) …`) and a ternary are different node kinds, and rewriting
 * them needs a switch EXPRESSION with different exhaustiveness rules. They are
 * `prefer-switch-expression`'s subject, and the two rules match disjoint kinds
 * so one site is never reported twice.
 *
 * ## Autofix
 *
 * `--fix` replaces the chain span with `switch (D) { case P1: B1; …; case _: E }`
 * — a switch the grammar builds (`Constructs.matching`) of the discriminant, each rung's constant and its then-branch body
 * copied from the source, and the trailing `else` body as `case _`. A chain with NO trailing
 * `else` closes with an EMPTY `case _:` (it does nothing when no rung matches,
 * and neither does that arm) when it stands in a statement list and no
 * conditional region follows it — this rule is the one that hands `SwitchChain`
 * those hosts. The wildcard is never omitted: a waiver that left it out for an
 * open-looking subject type leaked non-compiling output (`SwitchChain` gate 7
 * carries the cases). A body copied without its terminator is given one by the construct: the
 * `;` before an `else` is elided, so `if (c) a else b;` hands over a bare
 * `a`, and the `;` after `b` belonged to the whole chain. The generated source is re-parsed and
 * reformatted by the canonical pipeline; a chain whose pieces resist a clean
 * rebuild, one carrying a comment (whose trivia the rebuild
 * would drop), a chain or a guard run whose switch
 * would drop a null narrowing (`SwitchChain` gate 11), or one in a
 * grammar that builds no switch statement is report-only.
 *
 * ## Grammar-agnostic
 *
 * Contributes `ifStatementKinds` (unset → no-op) and reads everything else
 * through `SwitchChain.seamsOf`. No language-specific kinds are named here.
 */
@:nullSafety(Strict) final class PreferSwitch extends RuleBase {

	public function new() {
		super(
			'prefer-switch',
			'an if/else-if chain or a run of early-exit guards testing one or more expressions against constants — clearer as a switch',
			RuleCategory.Control
		);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final seams: Null<ChainSeams> = seamsOf(plugin);
		return seams == null ? [] : SwitchChain.violationsOf(files, plugin, seams, anyHost, id(), messageFor);
	}

	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		final seams: Null<ChainSeams> = seamsOf(plugin);
		return seams == null ? [] : SwitchChain.editsOf(source, violations, plugin, seams, anyHost, index);
	}

	/** This rule's chain configuration: statement-position `if` kinds, the switch a statement the grammar builds. */
	private static function seamsOf(plugin: GrammarPlugin): Null<ChainSeams> {
		return SwitchChain.seamsOf(plugin, plugin.refShape().ifStatementKinds ?? [], false, true, guardRunsOf(plugin));
	}

	/** How this rule reads a run of guards; null when the grammar cannot prove that a body leaves the function. */
	private static function guardRunsOf(plugin: GrammarPlugin): Null<GuardRunSeams> {
		final leaves: Null<LeaveSeams> = LeaveScan.seamsOf(plugin);
		return leaves == null
			? null
			: {
				leaves: leaves,
				claimed: returnRunClaims.bind(_, _, _, _, plugin),
				message: subject -> 'run of early-exit guards testing `$subject` against constants — clearer as a switch'
			};
	}

	/**
	 * Whether `prefer-if-expression-return` decides the guards `list[first]` through `list[last]`: it owns them all, or it
	 * rewrites the last of them. Owning only the last ones and leaving them as statements decides nothing for the first.
	 */
	private static function returnRunClaims(list: Array<QueryNode>, first: Int, last: Int, source: String, plugin: GrammarPlugin): Bool {
		final shape: RefShape = plugin.refShape();
		final comments: Array<{ from: Int, to: Int, isLine: Bool }> = SourceComments.collectCommentTokens(plugin.lexicalRegions(source));
		final head: Int = PreferIfExpressionReturn.returnRunHead(list, last, shape);
		return head <= first
			? PreferIfExpressionReturn.claimsCascade(list, head, source, comments, shape)
			: PreferIfExpressionReturn.rewritesCascade(list, head, source, comments, shape);
	}

	/** A statement chain reads well as a switch wherever it stands, so every host is accepted. */
	private static function anyHost(parentKind: Null<String>): Bool {
		return true;
	}

	/** The finding text for a chain over `subject`. */
	private static function messageFor(subject: String): String {
		return 'if/else-if chain testing `$subject` against constants — clearer as a switch';
	}

}
