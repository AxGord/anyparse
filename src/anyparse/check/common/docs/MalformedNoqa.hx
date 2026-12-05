package anyparse.check.common.docs;

import anyparse.check.Check.NoAutofix;
import anyparse.check.Suppression.NoqaRead;
import anyparse.query.SymbolIndex;

/**
 * Flags a `noqa` comment that silences less than it says: a rule id no check owns (a typo, a renamed rule), text after
 * the rule list that is not a reason (a reason opens with a separator: ` — `, ` - `, `: ` or `(…)`), or a reason with
 * no rule id at all. Such a directive suppresses nothing it was written for, and nothing else tells its author.
 * `Warning`, report-only: which rule the author meant is theirs to say.
 *
 * ## Detection
 *
 * A comment-token scan over `Suppression.noqaComments`, the reader `Suppression` itself silences by, so the rule
 * and the suppression cannot disagree about what a directive means. A bare `noqa` and `noqa:` are well formed.
 */
@:nullSafety(Strict) final class MalformedNoqa extends RuleBase implements NoAutofix {

	public function new() {
		super('malformed-noqa', 'a noqa comment that names no known rule or carries text that is not a reason', RuleCategory.Docs);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final known: Array<String> = [ for (check in Linter.builtins()) check.id() ];
		return RunScan.gather(files, (entry, violations) -> {
			for (comment in Suppression.noqaComments(entry.source, plugin.lexicalRegions(entry.source))) {
				final problem: String = problemOf(comment.read, known) ?? continue;
				violations.push({
					file: entry.file,
					span: comment.span,
					rule: 'malformed-noqa',
					severity: Severity.Warning,
					message: problem
				});
			}
		});
	}

	public function fix(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<{ span: Span, text: String }> {
		return [];
	}

	/** Which rule a directive was meant for is the author's to say; a guess would silence the wrong one. */
	public function noAutofixReason(): String {
		return 'the rule a malformed noqa was meant for is known only to its author';
	}

	/** What is wrong with a read directive, or null when it is well formed and names only known rules. */
	private static function problemOf(read: NoqaRead, known: Array<String>): Null<String> {
		final malformed: Null<String> = read.malformed;
		if (malformed != null) return 'malformed noqa: $malformed';
		final unknown: Array<String> = [ for (id in read.rules ?? []) if (!known.contains(id)) id ];
		return unknown.length > 0 ? 'noqa names no known rule: ' + unknown.join(', ') : null;
	}

}
