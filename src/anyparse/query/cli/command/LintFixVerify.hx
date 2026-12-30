package anyparse.query.cli.command;

import anyparse.check.Check;
import anyparse.check.FixVerifier;
import anyparse.check.LintConfig;
import anyparse.check.Linter;
import anyparse.core.EnvFlag;
import anyparse.query.CanonicalEdit;
import anyparse.query.Cli.RuleEdits;
import anyparse.query.Cli.RuleFixOutcome;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.LintFixSafePass;
import anyparse.query.ParseGate;
import anyparse.query.TypeSyntax.TypeSyntaxReader;
import anyparse.runtime.Span;
import anyparse.query.ExitCode.*;
import anyparse.query.OracleProvider;
import anyparse.util.Compare;
import anyparse.check.OracleRounds;
import anyparse.check.scan.BranchGatedOracle;

using anyparse.util.Arrays;
using anyparse.util.Groups;
using Lambda;

/**
 * The oracle batch's verdict: which files kept their annotations, which were rolled back, and WHY
 * the rollback happened — the three causes (a compiler rejection naming no candidate, an
 * unavailable oracle, a batch that did not converge) are different problems and used to print the
 * same line. `reason` is meaningful only when `reverted` is non-empty.
 */
typedef OracleBatchResult = { final applied: Array<String>; final reverted: Array<String>; final reason: String; };

/**
 * What the risky-fix phase did, in the shape `applyLintFixes` consumes: the summary tail,
 * this phase's contribution to the edit count, the per-file reverts and declines it names on
 * their own lines, and whether its rules reached the fix LEDGER at all.
 *
 * `ledgered` is what the ledger's footer turns on. A `RiskyFix` check is excluded from the
 * safe loop, so before `FixVerifier` carried tallies the per-rule "reported but got no edit"
 * block had to disclaim every risky rule unconditionally; it now disclaims only a phase that
 * genuinely never asked them — no oracle, an oracle that would not start, a tree that does not
 * typecheck, or a compiled set that could not be established.
 */
@:nullSafety(Strict) typedef RiskyFixOutcome = {

	var tail: String;
	var appliedCount: Int;
	var reverts: Array<FixVerifyRevert>;
	var declines: Array<FixVerifyDecline>;

	/**
	 * The configurations that could make no edit verifiable, each named with its cause — a red baseline (`OracleBaseline`),
	 * or an unknown compiled set (`OracleCoverage.usable`), which still verifies every
	 * candidate. The driver prints them, once per (configuration, cause) across every phase.
	 */
	var excluded: Array<OracleExclusion>;

	var ledgered: Bool;

	/**
	 * The compiled-set probes the risky phase paid for, one per JUDGING configuration it probed and
	 * paired with it, or empty when it never ran any. The oracle-assisted phase reuses a probe for
	 * the SAME configuration rather than spawning a second `-v` compile for it.
	 *
	 * It is taken BEFORE the risky phase writes and read after, which extends the
	 * within-run snapshot `FixVerifier` documents across a phase boundary. Defines cannot
	 * move (a fix does not change them), but MEMBERSHIP can: a risky fix that removes the
	 * last reference to a module drops it out of the compiled set, and the assisted phase
	 * would then permit an edit in a file the compile no longer reads. Re-probing costs a
	 * whole compile, which is the expense this hand-off exists to avoid.
	 */
	var coverage: Array<ConfigCoverage>;

};

/**
 * What the oracle-assisted phase did: the summary tail, its edit count, and the configurations it
 * judged nothing with — the last for the driver to name, once per run with the other phases'.
 */
typedef AssistedOutcome = { var tail: String; var appliedCount: Int; var excluded: Array<OracleExclusion>; }

/** The display server `LintFixVerify.displayOf` starts for `configs` on first need, and whether it was tried. */
private typedef DisplayHandle = {
	final compiler: OracleProvider;
	final configs: Array<OracleConfig>;
	final typeSyntax: TypeSyntaxReader;
	var server: Null<DisplayTypeOracle>;
	var tried: Bool;
}

/**
 * The compiler oracle's half of `apq lint --fix`.
 *
 * A risky fix is applied, compiled and kept only if the verdict allows it — and
 * an oracle-assisted batch is bisected when it does not. Split from
 * `LintFixDriver` because the pass loop runs with no oracle at all.
 */
@:nullSafety(Strict) final class LintFixVerify {

	/**
	 * Verify and apply the RiskyFix checks' fixes: a no-op with no risky check, report-only (no
	 * compile) with no oracle, else `FixVerifier`-gated — files whose risky fix survives fold into
	 * `changedFiles`. Returns the summary tail, this phase's edit count, and the reverts and
	 * declines the caller names on their own lines. Split out of `applyLintFixes` to keep that
	 * function under the complexity budget.
	 *
	 * It also fills the run's fix `ledger` for its own rules, on the one path where the phase
	 * actually ran them (`ledgerRiskyTallies`). Every other path answers `ledgered: false`, which
	 * is what lets the ledger block disclaim the risky set only when the disclaimer is true.
	 */
	public static function verifyRiskyFixes(
		files: Array<{ file: String, source: String }>, riskyChecks: Array<Check>, cached: GrammarPlugin, oracles: Array<OracleConfig>,
		optsByFile: Map<String, Null<String>>, changedFiles: Array<String>, ledger: Map<String, RuleFixOutcome>,
		resolveConfig: (String) -> LintConfig, applyEnablement: Bool, rounds: OracleRounds, ?narrow: (Array<Violation>) -> Array<Violation>
	): RiskyFixOutcome {
		if (riskyChecks.length == 0) return quietRisky('');
		if (oracles.length == 0)
			return quietRisky(', ${riskyChecks.length} risky-fix rule(s) left report-only (no compiler oracle for this run)');
		final verified: FixVerifyResult = FixVerifier.verify(
			files, riskyChecks, cached, oracles, CliIo.writeFile, optsByFile, null, resolveConfig, applyEnablement, narrow, rounds
		);
		switch verified.baseline {
			case Confirmed:
				final unknownCoverage: Null<String> = verified.coverageUnknown;
				// An oracle whose COMPILED SET could not be established can verify nothing, so the
				// phase declines whole — the same outcome, and nearly the same sentence, as a run
				// with no `compilerOracle` at all. Reported here rather than as N identical
				// per-file lines: it is one fact about the oracle, not one per candidate.
				if (unknownCoverage != null) return {
					tail: ', ${riskyChecks.length} risky-fix rule(s) left report-only'
						+ ' (the oracle\'s compiled set is unknown: $unknownCoverage)',
					appliedCount: 0,
					reverts: [],
					declines: [],
					excluded: verified.excluded,
					ledgered: false,
					coverage: verified.coverage
				};
				changedFiles.pushAllUnique(verified.applied);
				ledgerRiskyTallies(ledger, verified, [ for (c in riskyChecks) if (c is RiskyArm) c.id() ]);
				// The three clauses in a local, so the sentence above keeps the shape it had: the
				// declined / excluded / bisect tails are each empty on an ordinary run, and spelled
				// inline they push the segment past the line width.
				final declinedClause: String = declinedTail(verified.declined) + notCanonicalTail(verified.notCanonical ?? []);
				final clauses: String = '$declinedClause${excludedTail(verified.excluded)}${bisectTail(verified.partials)}';
				return {
					tail: ', risky-fix verified: ${verified.applied.length} file(s) applied, ${verified.reverted.length}'
						+ ' reverted to report-only$clauses',
					appliedCount: verified.appliedEdits,
					reverts: verified.reverted,
					declines: verified.declined,
					excluded: verified.excluded,
					ledgered: true,
					coverage: verified.coverage
				};
			case Unavailable(reason):
				return quietRisky(', risky-fix skipped (oracle unavailable: $reason)', verified.excluded);
			case Rejected(_):
				// NOT "the baseline is red": `FixVerifier` measures its baseline AFTER the safe
				// writes, so this arm is reached both by a tree that was already broken and by
				// one the safe pass broke. `reconcileSafePass` has already told the two apart
				// and reverted the second, so by here it can only be the first — say that. And it
				// takes EVERY configuration now: a single red one is excluded and the green ones
				// carry on, so reaching here means not one of them typechecks the tree.
				return quietRisky(', risky-fix skipped (no configured oracle typechecks the tree — see the note above)', verified.excluded);
		}
	}

	/**
	 * Fold one risky-fix phase's per-(rule, file) tallies into the run's fix ledger.
	 *
	 * `noteFixOutcome` in the risky path's own words: `reported` takes the findings, `edits`
	 * takes what landed, and a file where nothing landed contributes its findings to `declined`
	 * under whatever sentence the verifier already recorded for that (file, rule) pair. Until
	 * this existed the `RiskyFix` rules put edits into the run's summary count and never a
	 * finding into the block that says what got no edit — the two numbers a reader compares were
	 * measured over two different rule sets, and the block had to say so instead of answering.
	 *
	 * Reached only from a phase that actually RAN its checks. `declined` also stays a
	 * once-per-run count here, which is what keeps it comparable with `reported`; the risky phase
	 * runs once by construction, so it needs no equivalent of the safe loop's `countDeclines`.
	 *
	 * `armRules` are the `RiskyArm` rules among them, and their findings are NOT new to the ledger: such a rule ran in
	 * the safe loop too, which counted every one of its findings in `reported` and declined the ones its risky arm owns
	 * as hand-offs (`RuleFixOutcome.handedOff`). So an arm's tallies add no `reported`, and the hand-offs are taken back
	 * out of `declined` and `reasons` first — the arm's own verdict, landed or declined, is the one that stands. Adding
	 * both counted each such finding twice in `reported`, and twice in `declined` wherever the arm landed nothing.
	 */
	public static function ledgerRiskyTallies(
		ledger: Map<String, RuleFixOutcome>, verified: FixVerifyResult, armRules: Array<String>
	): Void {
		for (rule in armRules) {
			final entry: Null<RuleFixOutcome> = ledger[rule];
			if (entry == null) continue;
			entry.declined -= entry.handedOff;
			for (handed in entry.handedOffReasons) {
				final row: Null<{ text: String, count: Int }> = entry.reasons.find(r -> r.text == handed.text);
				if (row != null) row.count -= handed.count;
			}
			entry.reasons = entry.reasons.filter(r -> r.count > 0);
			entry.handedOff = 0;
			entry.handedOffReasons = [];
		}
		// Findings the run did report, on a file no fix was tried on: `reported` alone, so no decline row charges the rule.
		if (verified.notCanonical != null)
			for (row in verified.notCanonical)
				if (!armRules.contains(row.rule)) LintFixDriver.ledgerFor(ledger, row.rule).reported += row.findings;
		for (tally in verified.tallies) {
			final entry: RuleFixOutcome = LintFixDriver.ledgerFor(ledger, tally.rule);
			if (!armRules.contains(tally.rule)) entry.reported += tally.findings;
			entry.edits += tally.edits;
			// A file where the rule also landed an edit is a decline only for the findings the check itself spoke for:
			// the rest were fixed, and charging them would count a landed edit as a refusal.
			final landed: Bool = tally.edits != 0;
			if (!landed) entry.declined += tally.findings;
			// The check's OWN sentences first, per finding, because they answer a DIFFERENT question
			// than the verifier's: a finding the check declined never produced a candidate edit, so
			// "the oracle does not compile this file" is not why IT got no edit — it is why the
			// OTHER findings' edits were never written. Charging all of them to the verifier would
			// blame the compiler for work never offered to it; charging all of them to the check
			// would have it speak for findings it said nothing about.
			var spoken: Int = 0;
			for (own in tally.declineReasons) {
				LintFixDriver.bumpReason(entry.reasons, own.text, own.count);
				if (landed) entry.declined += own.count;
				spoken += own.count;
			}
			if (landed) continue;
			// The REMAINDER only — the findings the check left silent. `reasonLines` already reads a
			// reason total below `declined` as "the check spoke for some of these and not the rest",
			// so the split needs no new sentence form and cannot double-count.
			final rest: Int = tally.findings - spoken;
			if (rest <= 0) continue;
			final reason: Null<String> = riskyDeclineReason(verified, tally);
			if (reason != null) LintFixDriver.bumpReason(entry.reasons, reason, rest);
		}
	}

	/**
	 * The verifier's own sentence for a (file, rule) whose edits never landed, or null when the
	 * check simply answered no edit and there is nothing to quote.
	 *
	 * Looked up rather than carried on the tally: both lists are keyed by the same pair, and a
	 * copy on the tally would be a second `revertCauseText` living in `anyparse.check`.
	 */
	private static function riskyDeclineReason(verified: FixVerifyResult, tally: FixVerifyTally): Null<String> {
		final decline: Null<FixVerifyDecline> = verified.declined.find(d -> d.file == tally.file && d.rule == tally.rule);
		if (decline != null) return decline.reason;
		final revert: Null<FixVerifyRevert> = verified.reverted.find(r -> r.file == tally.file && r.rule == tally.rule);
		return revert != null ? revertCauseText(revert.cause) : null;
	}

	/**
	 * The one sentence naming WHY a risky edit set rolled back. Not the file, not
	 * the rule — those are already on the line; this is the half that used to be
	 * missing, and its absence let a writer refusal read as a compiler rejection.
	 */
	public static function revertCauseText(cause: FixRevertCause): String {
		return switch cause {
			case OracleRejected: 'the compiler rejected it';
			case OracleRecordedReject: 'the compiler rejected it (recorded verdict)';
			case OracleUnavailable(reason): 'the compiler oracle could not run ($reason)';
			case NotCanonical(message): 'nothing reached the compiler — $message';
		};
	}

	/**
	 * One-line summary of the per-edit (per-group, for a `GroupedFix` check) bisect activity
	 * across every partially-applied file, appended to the risky-fix tail. Empty when nothing
	 * was bisected. The counts are EDIT counts either way — `FixVerifyPartial` normalises the
	 * grouped case, so this line never has to say whether a rule grouped anything.
	 */
	private static function bisectTail(partials: Array<FixVerifyPartial>): String {
		if (partials.length == 0) return '';
		var kept: Int = 0;
		var reverted: Int = 0;
		var probes: Int = 0;
		for (partial in partials) {
			kept += partial.appliedEdits;
			reverted += partial.revertedEdits;
			probes += partial.oracleInvocations;
		}
		return ' (bisect: ${partials.length} file(s), $kept edit(s) kept, $reverted reverted, $probes oracle run(s))';
	}

	/**
	 * `, N oracle round(s) (candidate files per round: 40, 20x2, 1x5; by source: batch 1, alone 5, halving 2)` — how many
	 * typechecks the run spent on candidates, how many candidate files each judged at once (sizes descending) and how many
	 * each `OracleRoundSource` spent (first-spent order, the counts summing to N); empty when none was spent.
	 */
	public static function roundsTail(rounds: Array<OracleRound>): String {
		if (rounds.length == 0) return '';
		final sizes: Array<Int> = [];
		final counts: Map<Int, Int> = [];
		final sources: Array<OracleRoundSource> = [];
		final bySource: Map<String, Int> = [];
		for (round in rounds) {
			final seen: Null<Int> = counts[round.files];
			if (seen == null) sizes.push(round.files);
			counts[round.files] = (seen ?? 0) + 1;
			final spent: Null<Int> = bySource[round.source];
			if (spent == null) sources.push(round.source);
			bySource[round.source] = (spent ?? 0) + 1;
		}
		sizes.sort((a, b) -> Compare.compareInt(b, a));
		final parts: Array<String> = [ for (size in sizes) {
			final times: Int = counts[size] ?? 0;
			times == 1 ? '$size' : '${size}x$times';
		} ];
		final tags: Array<String> = sources.map(source -> '$source ${bySource[source] ?? 0}');
		return ', ${rounds.length} oracle round(s) (candidate files per round: ${parts.join(', ')}; by source: ${tags.join(', ')})';
	}

	/**
	 * One-line summary of the risky edit sets DECLINED for want of oracle coverage, appended to
	 * the risky-fix tail ahead of the bisect clause. Empty when nothing was declined, so a run
	 * over a fully-compiled tree keeps the bytes every gate and doc quotes.
	 *
	 * Kept OUT of the reverted count on purpose. A revert is the compiler having read a candidate
	 * and refused it; a decline is a candidate no compiler ever read. Adding them together would
	 * let a run that verified nothing read exactly like a run that verified and rejected.
	 */
	private static function declinedTail(declined: Array<FixVerifyDecline>): String {
		if (declined.length == 0) return '';
		var edits: Int = 0;
		// DISTINCT files, because the word on the line is "file(s)": `declined` holds one entry
		// per (file, RULE), so one uncovered file tripping several risky rules would otherwise read as several.
		final files: Array<String> = [];
		for (entry in declined) {
			edits += entry.edits;
			if (!files.contains(entry.file)) files.push(entry.file);
		}
		// "not typechecked by the oracle" rather than "outside the compiled set": since the
		// coverage answer went region-granular a decline is as often a `#if` branch of a file the
		// oracle DOES compile, and the old wording sent a reader looking at the hxml's `-cp` list
		// for a file that is already on it. The per-decline lines below carry which one it was.
		return ', ${files.length} file(s) DECLINED unverifiable ($edits edit(s) the oracle does not typecheck)';
	}

	/**
	 * A risky-fix outcome that verified NOTHING, carrying only `tail` and whatever configurations
	 * were excluded before the phase gave up — the five empty fields the three declining exits
	 * used to spell out one by one.
	 */
	private static function quietRisky(tail: String, ?excluded: Array<OracleExclusion>): RiskyFixOutcome {
		return {
			tail: tail,
			appliedCount: 0,
			reverts: [],
			declines: [],
			excluded: excluded ?? [],
			ledgered: false,
			coverage: []
		};
	}

	/**
	 * One-line summary of the configurations EXCLUDED before the phase judged anything, appended
	 * to the risky-fix tail. Empty when every configuration judged.
	 *
	 * Kept apart from the declined and reverted counts: an exclusion is a fact about a BUILD, not
	 * about a candidate, and folding it in would let a run whose android target is broken read
	 * like a run that verified and refused something.
	 */
	private static function excludedTail(excluded: Array<OracleExclusion>): String {
		return excluded.length == 0 ? '' : ', ${excluded.length} configuration(s) EXCLUDED (named above)';
	}

	/**
	 * `--no-oracle`: say plainly that the compiler was not asked, and never fail on
	 * it. Always null (no fail) — declining to run a gate can only ever weaken a
	 * verdict, so it must never be able to produce one. `unchecked` names the rules whose
	 * findings were kept with no build asked whether it sees the module their remedy names.
	 */
	public static function oracleSkippedNote(oracles: Array<OracleConfig>, unchecked: Array<String>): Null<Int> {
		if (oracles.length == 0) return null;
		CliIo.stderr('apq lint: compiler oracle SKIPPED (--no-oracle) — nullSafety trust unproved for this run\n');
		if (unchecked.length > 0)
			CliIo.stderr(
				'apq lint: --no-oracle compiles no build, so the findings of '
				+ unchecked.join(', ')
				+ ' are kept without asking whether each build that compiles their file sees the module their remedy names\n'
			);
		return null;
	}

	/**
	 * Report-mode compiler oracle: with a `compilerOracle` configured, typecheck the
	 * project and (a) return a non-null EXIT_RUNTIME with the compiler's errors when
	 * the build is rejected — failing the run; (b) print a `compiler-confirmed` note
	 * on a clean build (the prover's @:nullSafety trust, verdicts unchanged); (c)
	 * degrade to a skip note when the oracle can't run. Null = no fail. Split out of
	 * `runLint` to keep it under the complexity budget.
	 */
	public static function reportModeOracle(
		compiler: OracleProvider, oracles: Array<OracleConfig>, paths: Array<String>, warmServer: Bool
	): Null<Int> {
		if (oracles.length == 0) return null;
		final confirmed: Array<OracleConfig> = [];
		final outcomes: Array<OracleOutcome> = reportOracleVerdicts(compiler, oracles, paths, warmServer);
		for (i in 0...oracles.length) switch outcomes[i] {
			case Confirmed:
				confirmed.push(oracles[i]);
			case Unavailable(reason):
				CliIo.stderr('apq lint: compiler oracle unavailable for ${compiler.describeOracle(oracles[i])} — $reason (skipped)\n');
			case Rejected(errors):
				CliIo.stderr('apq lint: compiler oracle REJECTED ${compiler.describeOracle(oracles[i])} — build does not typecheck:\n');
				CliIo.stderr('$errors\n');
				return EXIT_RUNTIME;
		}
		if (confirmed.length > 0) CliIo.stderr(trustNote(compiler, confirmed, oracles.length));
		return null;
	}

	/**
	 * The nullSafety trust line, NAMING the configurations that confirmed.
	 *
	 * The qualifier is not hedging: what a compile confirms is the code it TYPECHECKED, and an
	 * hxml routinely reads a fraction of the lint scope while a `#if` branch its defines exclude
	 * is skipped inside a file it does read. Naming the configurations is the other half of the
	 * same honesty — a note that said "this hxml" while several were configured claimed a union
	 * of builds no compile ever ran, and one that named all of them while only some answered
	 * would repeat that in a smaller way.
	 */
	private static function trustNote(compiler: OracleProvider, confirmed: Array<OracleConfig>, configured: Int): String {
		final unanswered: Int = configured - confirmed.length;
		final partial: String = unanswered == 0 ? '' : ' ($unanswered configuration(s) could not be asked)';
		return 'apq lint: compiler oracle confirmed$partial — build typechecks (nullSafety trust: compiler-confirmed for the code'
			+ ' these configuration(s) compile: ${describeOracles(compiler, confirmed)} — not for a file none of them reads, nor for a #if'
			+ ' branch every one of their define sets excludes)\n';
	}

	/** Every configuration named for one diagnostic line, in declared order. */
	private static function describeOracles(compiler: OracleProvider, oracles: Array<OracleConfig>): String {
		return oracles.map(compiler.describeOracle).join(', ');
	}

	/**
	 * The report-mode oracle verdict of every configuration, in declared order, each through a
	 * CONTENT-ADDRESSED cache first. The key is a fingerprint of everything the compiler would read
	 * (`OracleCache`), so a hit is only ever taken on a byte-identical compile input — never on a
	 * modification time, never on "nothing looks changed". Every doubt yields no fingerprint or no
	 * record, and then the compiler itself decides, which is why the cache can only change what a
	 * verdict COSTS.
	 *
	 * The configurations the cache cannot answer are compiled together: overlapping cold compiles
	 * (`CompilerOracle.typecheckEach`), or one by one through the warm server when the project opted
	 * into it. Every one of them is asked even after a rejection — the report stops at the first, but
	 * a verdict observed is a verdict the next run does not pay for.
	 *
	 * `APQ_NO_ORACLE_CACHE` declines the cache process-wide. That is a weakening-only switch:
	 * declining a cache can cost time, never change a verdict.
	 *
	 * The `--fix` risky-fix verification never reaches here — `FixVerifier` calls
	 * `CompilerOracle` directly, so a post-write typecheck is always a real compiler run.
	 */
	private static function reportOracleVerdicts(
		compiler: OracleProvider, oracles: Array<OracleConfig>, paths: Array<String>, warmServer: Bool
	): Array<OracleOutcome> {
		final outcomes: Array<Null<OracleOutcome>> = [];
		final fingerprints: Array<Null<String>> = [];
		final compile: Array<Int> = [];
		// one read of each source across every configuration, before the compiles and again after them
		final before: Map<String, String> = [];
		final after: Map<String, String> = [];
		for (i in 0...oracles.length) {
			final oracle: OracleConfig = oracles[i];
			final unavailable: Null<String> = oracle.unavailable;
			final fingerprint: Null<String> = unavailable != null || EnvFlag.isSet('APQ_NO_ORACLE_CACHE')
				? null : compiler.fingerprint(oracle.hxml, oracle.dir, oracle.defines, before);
			fingerprints.push(fingerprint);
			final cached: Null<OracleOutcome> = fingerprint == null
				? null : compiler.lookupVerdict(oracle.hxml, oracle.dir, fingerprint, oracle.defines);
			if (cached != null)
				CliIo.stderr(
					'apq lint: compiler oracle verdict reused for ${compiler.describeOracle(oracle)} — the compile input hashes'
					+ ' identical to the last typecheck (no compile)\n'
				);
			outcomes.push(unavailable == null ? cached : Unavailable(unavailable));
			if (unavailable == null && cached == null) compile.push(i);
		}
		final pending: Array<OracleConfig> = compile.map(i -> oracles[i]);
		// the cold compiles print what they parse, so a verdict is kept only when each file it read is one the fingerprint hashed
		final compiled: Array<OracleReading> = !warmServer || EnvFlag.isSet('APQ_NO_ORACLE_SERVER')
			? compiler.typecheckEachReading(pending, false)
			: pending.map(oracle -> { outcome: compiledOracleVerdict(compiler, oracle, paths), parsed: null });
		for (k => i in compile) {
			final outcome: OracleOutcome = compiled[k].outcome ?? Unavailable('the typecheck was cancelled');
			outcomes[i] = outcome;
			final fingerprint: Null<String> = fingerprints[i];
			// stored only while the input still hashes as it did before the compile: a tree that moved meanwhile
			// produced a verdict about neither state
			if (fingerprint != null)
				compiler.storeVerdictIfUnchanged(
					oracles[i].hxml, oracles[i].dir, fingerprint, outcome, oracles[i].defines, after, compiled[k].parsed
				);
		}
		return outcomes.map(outcome -> outcome ?? Unavailable('no verdict was taken'));
	}

	/**
	 * The verdict an actual COMPILER produced through the project's shared WARM compilation server —
	 * the path `reportOracleVerdicts` takes only when the config opted in (`compilerOracleServer`) and
	 * the process did not decline it (`APQ_NO_ORACLE_SERVER`). Verdict-equivalent by construction — the
	 * warm path answers null for every condition it cannot decide under (no server, a dead one, a port
	 * that answers as something else), and a fresh `haxe <hxml> --no-output` takes over then. The
	 * `--fix` risky-fix verification never comes here either: a post-write typecheck is the one
	 * question a compilation server cannot answer honestly.
	 */
	private static function compiledOracleVerdict(compiler: OracleProvider, oracle: OracleConfig, paths: Array<String>): OracleOutcome {
		// A warm CONFIRM stands as it is; a warm REJECTION is re-run COLD before it is reported.
		// A compilation server can re-emit a stale null-safety diagnostic for a module it restored
		// from cache rather than recompiled — one such site made every cached recompile of this
		// project spuriously red while the cold compile was green. So a rejection always
		// carries the cold compiler's own verdict and error text, and the server can only ever
		// change what a verdict COSTS.
		return switch compiler.serverTypecheck(oracle.hxml, oracle.dir, paths, oracle.defines) {
			case Confirmed: Confirmed;
			case Rejected(_): coldAfterWarmRejection(compiler, oracle);
			case null, _: compiler.typecheck(oracle.hxml, oracle.dir, oracle.defines);
		};
	}

	/**
	 * The COLD verdict after the warm server rejected, plus a note when the two disagree. That
	 * disagreement is the only externally visible symptom of a stale cached diagnostic, and
	 * without the note the run silently costs a warm typecheck plus a cold one forever with
	 * nothing to point at.
	 */
	private static function coldAfterWarmRejection(compiler: OracleProvider, oracle: OracleConfig): OracleOutcome {
		final cold: OracleOutcome = compiler.typecheck(oracle.hxml, oracle.dir, oracle.defines);
		if (cold.match(Confirmed))
			CliIo.stderr(
				'apq lint: warm compiler server rejected a build the compiler accepts — stale cached diagnostic, cold verdict used\n'
			);
		return cold;
	}

	/**
	 * The OracleAssisted tail of `--fix`: for each oracle-assisted check, ask a warm Haxe
	 * display server for the compiler's inferred type of every finding the structural arm
	 * left, annotate it, then WRITE the edited files and VERIFY the project still typechecks
	 * with a FRESH `CompilerOracle.typecheck` — reverting any file the compiler rejects (the
	 * report-only fallback).
	 *
	 * Runs ONLY when a `compilerOracle` is configured and the baseline typechecks (so a
	 * failure is attributable to our annotation); otherwise a note and zero edits,
	 * byte-identical to a run without the key.
	 *
	 * And only where that compile actually TYPECHECKS the annotated code: the same
	 * `OracleCoverage` gate the risky phase has, taken on the probe that phase already paid
	 * for. "The build still passes" says nothing about a file the hxml never reads, nor about
	 * a `#if` branch its defines exclude — and this phase's verification is exactly that
	 * sentence.
	 *
	 * The display server is queried READ-ONLY (files unchanged since the warm) — verification
	 * is a fresh process because the server's mtime cache is stale within the same second (see
	 * `CompilerDisplayOracle`). Split from `applyLintFixes` for the complexity budget.
	 */
	public static function applyOracleAssistedFixes(
		files: Array<{ file: String, source: String }>, oracleChecks: Array<Check>, plugin: GrammarPlugin, oracles: Array<OracleConfig>,
		optsByFile: Map<String, Null<String>>, changedFiles: Array<String>, resolveConfig: (String) -> LintConfig, applyEnablement: Bool,
		coverage: Array<ConfigCoverage>, ledger: Map<String, RuleFixOutcome>, rounds: OracleRounds,
		?narrow: (Array<Violation>) -> Array<Violation>
	): AssistedOutcome {
		if (oracleChecks.length == 0) return { tail: '', appliedCount: 0, excluded: [] };
		if (oracles.length == 0)
			return {
				tail: ', ${oracleChecks.length} oracle-assisted rule(s) left report-only (no compiler oracle for this run)',
				appliedCount: 0,
				excluded: []
			};
		// Per configuration, and a RED one is dropped rather than allowed to stop the phase — the
		// same rule `FixVerifier` takes its baseline by, for the same reason: a configuration that
		// does not typecheck before any annotation can judge none, while a green sibling still can.
		final compiler: OracleProvider = OracleProviders.of(plugin);
		final measured: OracleBaseline = compiler.judging(oracles);

		// Grows when a judging configuration's compiled set turns out unknown — see below.
		final excluded: Array<OracleExclusion> = measured.excluded;
		if (!measured.verdict.match(Confirmed)) return { tail: assistedSkipTail(measured.verdict), appliedCount: 0, excluded: excluded };
		final declines: Array<{ file: String, reason: String, edits: Int }> = [];
		for (check in oracleChecks) if (check is ConfigAware) (cast check: ConfigAware).setConfigResolver(resolveConfig);
		final candidates: Array<{ file: String, before: String, after: String }> = [];
		// Per-file EDIT counts, so the run's "fixed N issue(s)" stays one unit: the safe loop
		// contributes edits, and a phase that reports FILES would silently shrink the total
		// (a few dozen files carrying hundreds of annotations once read as that many issues).
		final editsPerFile: Map<String, Int> = [];
		// One WHOLE-SET run per check, findings grouped per file — the same scope contract
		// as `FixVerifier.verify` and the safe loop's `fullScopeIds`: a per-file run
		// starves any cross-file resolution the check's gates or classifiers lean on.
		// Through `Linter.collect`, never `check.run` directly — the one gated entry every consumer
		// of a check's findings shares (see its doc; this path is one of the two that used to bypass).
		// KNOWINGLY NOT INDEPENDENTLY COVERED: no test can distinguish this line from a direct
		// `check.run`, because no `OracleAssisted` builtin can produce an edit inside a
		// quotation anyway — the display server has no typed AST for reified source, so `typeAt`
		// returns nothing there (with this line reverted, a quoted untyped local is still left
		// alone). What the suite does cover is the shared entry itself and the identical wiring
		// in `FixVerifier.verify`, which IS discriminating. Keep this line spelled the same as that
		// one so the two cannot drift apart unnoticed.
		final findingsByCheck: Array<{ check: Check, all: Array<Violation> }> = oracleChecks.map(check -> {
			check: check,
			all: {
				final found: Array<Violation> = Linter.collect(files, plugin, [check], resolveConfig, applyEnablement)
					.filter(v -> v.rule == check.id());
				narrow == null ? found : narrow(found);
			}
		});
		// Nothing to annotate costs nothing: no probe, no display server.
		if (!findingsByCheck.exists(byCheck -> byCheck.all.length > 0))
			return { tail: ', oracle-assisted: 0 applied${excludedTail(excluded)}', appliedCount: 0, excluded: excluded };
		// This phase writes annotations and then asks the SAME `haxe <hxml> --no-output`
		// whether the tree still builds — the very control `OracleCoverage` exists to keep
		// honest — and it was ungated: a file the hxml never compiles, or a `#if` branch its
		// defines exclude, got its annotation written and confirmed by a compile that could not
		// have refused it. `verifyRiskyFixes` hands over the probes it already paid for, each keyed
		// by its configuration. Settled BEFORE the display server starts, because the server must
		// be one of the configurations whose compiled set is known.
		final coverageMemo: OracleCoverageMemo = { probes: coverage.copy(), usable: null };
		final current: UsableCoverage = compiler.usableOnce(coverageMemo, measured.judging, excluded);
		final stop: Null<String> = current.stop;
		if (stop != null)
			return {
				tail: ', oracle-assisted skipped (the oracle\'s compiled set is unknown: $stop)',
				appliedCount: 0,
				excluded: excluded
			};
		final display: DisplayHandle = {
			compiler: compiler,
			configs: current.configs,
			typeSyntax: plugin.typeSyntax,
			server: null,
			tried: false
		};
		final oracle: Null<TypeOracle> = assistedOracle(plugin, display, files);
		if (oracle == null) return { tail: ', oracle-assisted skipped (display server unavailable)', appliedCount: 0, excluded: excluded };
		// The files whose edits the WRITER refused, in whole or in part — one line each, like a decline.
		final refusals: Array<{ file: String, reason: String, edits: Int }> = [];
		for (entry in files) {
			final groups: Array<RuleEdits> = assistedGroups(entry, findingsByCheck, plugin, oracle);
			final allEdits: Array<{ span: Span, text: String }> = [ for (group in groups) for (e in group.edits) e ];
			if (allEdits.length == 0) continue;
			final gap: Null<String> = assistedEditsAreVerifiable(current.coverages, excluded, entry, allEdits, plugin);
			if (gap != null) {
				declines.push({ file: entry.file, reason: gap, edits: allEdits.length });
				continue;
			}
			final blamed: Array<String> = [];
			final settled: Null<{ text: String, edits: Int }> = settleAssistedFile(
				entry.source, groups, plugin, optsByFile[entry.file], blamed,
				assistedSplitter(entry.source, findingsByCheck, plugin, oracle)
			);
			// A refusal used to fall through `case _:` and take the file's whole edit set with it, with no
			// line, no count and no ledger row: the findings simply stayed unfixed.
			assistedRefusal(entry.file, groups, blamed, ledger, refusals);
			if (settled == null) continue;
			editsPerFile[entry.file] = settled.edits;
			candidates.push({ file: entry.file, before: entry.source, after: settled.text });
		}
		display.server?.stop();
		for (line in assistedDeclineLines(findingsByCheck)) CliIo.stderr(line);
		// WHICH files, not just how many — the same reason the risky phase prints a line per
		// decline: a count leaves the reader to guess which of hundreds of files this hxml never
		// typechecks, which is the search those lines exist to remove. Capped for the same reason
		// too: on a partially-covered tree a decline is the common case, not the rare one.
		final declinedEdits: Int = printAssistedFileLines('DECLINED', 'decline', declines);
		final refusedEdits: Int = printAssistedFileLines('REFUSED', 'refusal', refusals);
		final refusedTail: String = refusals.length == 0
			? '' : ', ${refusals.length} file(s) REFUSED by the writer ($refusedEdits edit(s) left report-only)';
		final declinedTail: String = declines.length == 0
			? '' : ', ${declines.length} file(s) DECLINED unverifiable ($declinedEdits edit(s) the oracle does not typecheck)';
		// Verified over EVERY judging configuration, the unknown-coverage ones included: coverage
		// decided which candidates may be judged, and a green build that may compile an annotation
		// keeps its veto whether or not it could say so.
		final applied: { tail: String, appliedCount: Int } = candidates.length == 0
			? { tail: ', oracle-assisted: 0 applied', appliedCount: 0 }
			: commitAssisted(compiler, candidates, measured.judging, files, changedFiles, editsPerFile, rounds);
		return {
			tail: applied.tail + refusedTail + declinedTail + excludedTail(excluded),
			appliedCount: applied.appliedCount,
			excluded: excluded
		};
	}

	/**
	 * The oracle the phase asks: the compiler's typed facts whenever every configuration contributed to them
	 * (`CompilerFacts.dropped` empty — a configuration missing from the table could type a declaration differently, and
	 * agreement is what the facts oracle answers on), reading each of `files` as it is now; the display server of `display`
	 * is started only for a file whose facts cannot be placed in it, or alone when the run has no such facts. Null when
	 * neither is there. Either answer is a type of the builds that compiled, so it passes `BranchGatedOracle` first.
	 */
	private static function assistedOracle(
		plugin: GrammarPlugin, display: DisplayHandle, files: Array<{ file: String, source: String }>
	): Null<TypeOracle> {
		final facts: Null<TypeOracle> = OracleProviders.of(plugin).factsForFiles(plugin, files, displayOf.bind(display));
		final asked: Null<TypeOracle> = facts ?? displayOf(display);
		return asked == null ? null : new BranchGatedOracle(asked, plugin, files);
	}

	/** The display server of `handle`, started on the first call (`startDisplay`); null when none would start. */
	private static function displayOf(handle: DisplayHandle): Null<TypeOracle> {
		if (!handle.tried) {
			handle.tried = true;
			handle.server = startDisplay(handle.compiler, handle.configs, handle.typeSyntax);
		}
		return handle.server;
	}

	/**
	 * The oracle-assisted decline census: per rule, how many of its findings the phase declined and why — the reasons the
	 * checks recorded (`Violation.declineReason`), most frequent first, the rest summarised past the usual cap.
	 */
	private static function assistedDeclineLines(findingsByCheck: Array<{ check: Check, all: Array<Violation> }>): Array<String> {
		final lines: Array<String> = [];
		for (byCheck in findingsByCheck) {
			final counts: Map<String, Int> = [];
			var total: Int = 0;
			for (v in byCheck.all) {
				final reason: Null<String> = v.declineReason;
				if (reason == null) continue;
				counts[reason] = (counts[reason] ?? 0) + 1;
				total++;
			}
			if (total == 0) continue;
			final reasons: Array<String> = [ for (r in counts.keys()) r ];
			reasons.sort((a, b) -> (counts[b] ?? 0) != (counts[a] ?? 0) ? (counts[b] ?? 0) - (counts[a] ?? 0) : Reflect.compare(a, b));
			lines.push(
				'apq lint --fix: oracle-assisted ${byCheck.check.id()} DECLINED $total finding(s), ${reasons.length} distinct reason(s)\n'
			);
			for (r in reasons.slice(0, LintFixDriver.DECLINED_REASONS_SHOWN)) lines.push('      ${counts[r]}× $r\n');
			if (reasons.length > LintFixDriver.DECLINED_REASONS_SHOWN)
				lines.push('      … +${reasons.length - LintFixDriver.DECLINED_REASONS_SHOWN} more reason(s)\n');
		}
		return lines;
	}

	/**
	 * A display server for the first of `configs` that will start, or null when none will.
	 *
	 * `configs` are the judging configurations whose compiled set is KNOWN, in declared order — the
	 * ones the phase can show an annotation verifiable under. ONE of them, deliberately (see
	 * `CompilerDisplayOracle`), but not blindly the first: a server that will not come up for one
	 * build is no reason to skip the phase while its sibling's would.
	 */
	private static function startDisplay(
		compiler: OracleProvider, configs: Array<OracleConfig>, typeSyntax: TypeSyntaxReader
	): Null<DisplayTypeOracle> {
		for (config in configs) if (config.unavailable == null) {
			final display: Null<DisplayTypeOracle> = compiler.startDisplay(typeSyntax, config.hxml, config.dir, config.defines);
			if (display != null) return display;
		}
		return null;
	}

	/**
	 * Write the annotated candidates, reconcile them with a fresh typecheck (`verifyOracleBatch`),
	 * and turn the outcome into this phase's summary tail plus its edit count.
	 *
	 * The revert CAUSE is part of the verdict: a compiler rejection, an unavailable oracle and a
	 * non-convergent batch are three different things to act on, and used to print identically.
	 */
	private static function commitAssisted(
		compiler: OracleProvider, candidates: Array<{ file: String, before: String, after: String }>, oracles: Array<OracleConfig>,
		files: Array<{ file: String, source: String }>, changedFiles: Array<String>, editsPerFile: Map<String, Int>, rounds: OracleRounds
	): { tail: String, appliedCount: Int } {
		final result: OracleBatchResult = verifyOracleBatch(
			candidates, oracles, (configs, judged) -> rounds.judge(Assisted, judged, compiler.typecheckAll.bind(configs, false))
		);
		syncAppliedSources(files, candidates, result.applied);
		var edits: Int = 0;
		for (f in result.applied) {
			changedFiles.pushUnique(f);
			edits += editsPerFile[f] ?? 0;
		}
		final why: String = result.reverted.length == 0 ? '' : ' (${result.reason})';
		return {
			tail: ', oracle-assisted: ${result.applied.length} file(s) applied, ${result.reverted.length} reverted to report-only$why',
			appliedCount: edits
		};
	}

	/**
	 * Why the oracle-assisted phase cannot run at all — an oracle that will not launch, or a tree
	 * that does not typecheck — as the summary TAIL to print (leading separator and all), or null
	 * when it may proceed.
	 *
	 * Same wording caveat as `verifyRiskyFixes` for the rejection: this verdict is taken AFTER the
	 * safe writes, so "baseline" would name the wrong thing. `reconcileSafePass` has already
	 * reverted a tree the safe pass broke, so a rejection here is a pre-existing one.
	 */
	private static function assistedSkipTail(worst: OracleOutcome): String {
		return switch worst {
			case Confirmed: ', oracle-assisted skipped (no configuration to ask)';
			case Unavailable(reason): ', oracle-assisted skipped (oracle unavailable: $reason)';
			case Rejected(_): ', oracle-assisted skipped (no configured oracle typechecks the tree — see the note above)';
		};
	}

	/**
	 * Push to `into` the report row for one file's groups the writer-emit gate refused (nothing
	 * when it refused none), and hand each refusal to its rule's ledger row (`refusals`, edit
	 * sets), the block the safe loop's refusals land in. `blamed` names the parts the salvage could
	 * single out; a source the writer cannot round-trip blames none, and its one sentence speaks
	 * for the file.
	 */
	private static function assistedRefusal(
		file: String, groups: Array<RuleEdits>, blamed: Array<String>, ledger: Map<String, RuleFixOutcome>,
		into: Array<{ file: String, reason: String, edits: Int }>
	): Void {
		var edits: Int = 0;
		var first: Null<String> = null;
		for (group in groups) {
			final refusal: Null<String> = group.refusal;
			if (refusal == null) continue;
			first ??= refusal;
			edits += group.edits.length;
			LintFixDriver.bumpReason(LintFixDriver.ledgerFor(ledger, group.rule).refusals, refusal, 1);
		}
		if (first != null) into.push({ file: file, reason: blamed.length == 0 ? first : blamed.join('; '), edits: edits });
	}

	/**
	 * One line per file in `rows` under `verb` (`DECLINED` / `REFUSED`), capped by
	 * `DECLINE_LINES_SHOWN` with a count of the rest, and the edits the rows left report-only.
	 */
	private static function printAssistedFileLines(
		verb: String, noun: String, rows: Array<{ file: String, reason: String, edits: Int }>
	): Int {
		var edits: Int = 0;
		for (i in 0...rows.length) {
			edits += rows[i].edits;
			if (i >= LintFixDriver.DECLINE_LINES_SHOWN) continue;
			CliIo.stderr(
				'apq lint --fix: oracle-assisted $verb ${rows[i].file}: ${rows[i].reason} — ${rows[i].edits} edit(s) left report-only\n'
			);
		}
		if (rows.length > LintFixDriver.DECLINE_LINES_SHOWN)
			CliIo.stderr(
				'apq lint --fix: … and ${rows.length - LintFixDriver.DECLINE_LINES_SHOWN} more oracle-assisted $noun(s) not listed\n'
			);
		return edits;
	}

	/**
	 * Every annotation the oracle-assisted checks propose for ONE file, from findings already
	 * collected across the whole set — one group per check that has findings here, so a writer
	 * refusal can be attributed to a rule and the rest kept (`settleAssistedFile`).
	 */
	private static function assistedGroups(
		entry: FileText, findingsByCheck: Array<{ check: Check, all: Array<Violation> }>, plugin: GrammarPlugin, oracle: TypeOracle
	): Array<RuleEdits> {
		final out: Array<RuleEdits> = [];
		for (byCheck in findingsByCheck) {
			final own: Array<Violation> = byCheck.all.filter(v -> v.file == entry.file);
			if (own.length > 0) out.push(assistedGroup(byCheck.check, entry.source, own, plugin, oracle));
		}
		return out;
	}

	/** What `check`'s oracle seam answers for `own`, as the group the writer-emit salvage reads. */
	private static function assistedGroup(
		check: Check, source: String, own: Array<Violation>, plugin: GrammarPlugin, oracle: TypeOracle
	): RuleEdits {
		return {
			rule: check.id(),
			findings: own,
			edits: (cast check: OracleAssisted).fixWithOracle(source, own, plugin, oracle),
			carried: [],
			overlapped: false,
			refusal: null
		};
	}

	/**
	 * The assisted twin of `LintFixDriver.findingSplitter`: a refused group's check is re-asked ONE
	 * finding at a time through its oracle seam. Sound on the same contract — `fixWithOracle`, like
	 * `fix`, answers any subset of a file's findings, so one finding's edits stand alone.
	 */
	private static function assistedSplitter(
		source: String, findingsByCheck: Array<{ check: Check, all: Array<Violation> }>, plugin: GrammarPlugin, oracle: TypeOracle
	): (RuleEdits) -> Array<RuleEdits> {
		return group -> {
			final byCheck: Null<{ check: Check, all: Array<Violation> }> = findingsByCheck.find(b -> b.check.id() == group.rule);
			return byCheck == null ? [] : [ for (v in group.findings) assistedGroup(byCheck.check, source, [v], plugin, oracle) ];
		};
	}

	/**
	 * One file's oracle-assisted groups through the writer-emit gate: the text the batch should
	 * verify and the edit count it carries, or null when nothing here changes the file.
	 *
	 * The whole set is asked first, which is the one round trip a file nothing refuses pays. On a
	 * refusal the groups go through the safe loop's own salvage — a rule at a time, a refused rule a
	 * finding at a time (`split`) — so one un-writable annotation costs only itself. Every group the
	 * gate refused comes back with its sentence in `refusal`, and `blamed` names each one the salvage
	 * could single out; a source the writer cannot round-trip refuses every group and blames none.
	 */
	public static function settleAssistedFile(
		source: String, groups: Array<RuleEdits>, plugin: GrammarPlugin, optsJson: Null<String>, blamed: Array<String>,
		?split: (RuleEdits) -> Array<RuleEdits>
	): Null<{ text: String, edits: Int }> {
		final all: Array<{ span: Span, text: String }> = [ for (group in groups) for (e in group.edits) e ];
		switch CanonicalEdit.canonicalize(source, all, false, plugin, optsJson) {
			case Ok(text, _):
				return text == source ? null : { text: text, edits: all.length };
			case Err(why):
				final settled: Null<{ text: String, rewrites: Null<Int> }> = LintFixDriver.salvageFileLintEdits(
					source, groups, why, plugin, optsJson, blamed, split
				);
				if (settled == null || settled.text == source) return null;
				var edits: Int = 0;
				for (group in groups) if (group.refusal == null && !group.overlapped) edits += group.edits.length;
				return { text: settled.text, edits: edits };
		}
	}

	/**
	 * Why `edits` do NOT all land where the oracle's compile actually TYPECHECKS `entry`, or
	 * null when they do — the sentence a decline quotes.
	 *
	 * Every edit's whole SPAN, because the file is written and verified as ONE candidate: a
	 * single annotation in a `#if` branch nothing compiles makes the verdict on the rest
	 * unattributable, and one that straddles such a branch does it with both its ends in live
	 * code.
	 */
	private static function assistedEditsAreVerifiable(
		compiled: Array<CompiledSet>, excluded: Array<OracleExclusion>, entry: { file: String, source: String },
		edits: Array<{ span: Span, text: String }>, plugin: GrammarPlugin
	): Null<String> {
		final spans: Array<Span> = edits.map(edit -> edit.span);
		final regions: Array<LexRegion> = plugin.lexicalRegions(entry.source);
		final gaps: Array<String> = [];
		for (coverage in compiled) {
			final gap: Null<String> = coverage.uncovered(entry.file, entry.source, spans, plugin.refShape(), regions);
			// ONE configuration that typechecks the whole edit set is enough to make it verifiable:
			// the batch below is judged by every configuration, so a candidate this one reads has a
			// compile that could refuse it.
			if (gap == null) return null;
			gaps.push(gap);
		}
		// The EXCLUDED configurations join the gap list for the same reason they do in
		// `FixVerifier`: one of them may be the very build that would have typechecked this
		// annotation, and a decline naming only the judging configurations hides that.
		return OracleDeclines.gapSentence(gaps.concat(OracleDeclines.sentencesOf(excluded)));
	}

	/**
	 * Write every candidate's annotated source, then typecheck FRESH and REVERT any file
	 * the compiler blames — retrying until the build is clean, unattributable, or a pass
	 * budget is spent. A file whose annotation breaks the build is restored to `before`
	 * (report-only); the rest are kept. Batch-then-error-guided-revert keeps the verify
	 * to a FEW full compiles instead of one per file — the throughput the per-file spec
	 * degrades to at scale (a local's annotation errors in its OWN file, so the compiler
	 * names the culprits precisely). A pass-budget or unverifiable outcome reverts ALL
	 * remaining, never keeping an unverified edit.
	 */
	public static function verifyOracleBatch(
		candidates: Array<{ file: String, before: String, after: String }>, oracles: Array<OracleConfig>,
		verdict: (configs: Array<OracleConfig>, candidates: Int) -> OracleOutcome
	): OracleBatchResult {
		// The oracle arrives as a parameter for the same reason `TypeOracle` is an interface: the
		// three rollback CAUSES below are environment-shaped (a compiler that will not launch, an
		// error text naming no candidate, a batch that never settles) and a fixture cannot stage
		// them against a real haxe. A test supplies canned verdicts; production the grammar's oracle.
		CliIo.writeFiles(candidates.map(c -> { path: c.file, content: c.after }));
		final reverted: Array<String> = [];
		var confirmed: Bool = false;
		var reason: String = 'compiler rejected';
		var pass: Int = 0;
		final maxPasses: Int = 6;
		while (pass < maxPasses && !confirmed) {
			pass++;
			switch verdict(oracles, candidates.length - reverted.length) {
				case Confirmed:
					confirmed = true;
				case Unavailable(_):
					reason = 'oracle unavailable';
					revertRemaining(candidates, reverted);
					break;
				case Rejected(errors):
					final culprits: Array<String> = oracleErrorFiles(errors, candidates, reverted);
					if (culprits.length == 0) {
						reason = 'compiler rejected, no file named';
						revertRemaining(candidates, reverted);
						break;
					}
					for (f in culprits) {
						for (c in candidates) if (c.file == f) CliIo.writeFile(c.file, c.before);
						reverted.push(f);
					}
			}
		}
		if (!confirmed) {
			if (pass >= maxPasses) reason = 'not converged in $maxPasses passes';
			revertRemaining(candidates, reverted);
		}
		final applied: Array<String> = [ for (c in candidates) if (!reverted.contains(c.file)) c.file ];
		return { applied: applied, reverted: reverted, reason: reason };
	}

	/**
	 * Put the in-memory sources back in step with what `verifyOracleBatch` WROTE.
	 *
	 * The oracle-assisted phase used to be the last thing that touched the tree, so nothing read
	 * `entry.source` afterwards and the drift was invisible. `followUpRound` reads it: an unsynced
	 * file is re-linted from its PRE-annotation bytes and written back over the verified edit, so
	 * the annotation is silently lost and the round is blind to this phase besides: on a file
	 * taking both a risky `inline` and an oracle-assisted `:Int`, the `inline` survived, the
	 * return type did not, and `--fix` counted both. A REVERTED candidate is already back at
	 * `before` on disk, which is what `entry.source` still holds, so it is left alone.
	 */
	private static function syncAppliedSources(
		files: Array<{ file: String, source: String }>, candidates: Array<{ file: String, before: String, after: String }>,
		applied: Array<String>
	): Void {
		for (c in candidates) if (applied.contains(c.file)) for (entry in files) if (entry.file == c.file) entry.source = c.after;
	}

	/**
	 * Candidate files (not already reverted) the compiler error text blames — a local's
	 * bad annotation errors in its own file, so the error's `path:` names the culprit.
	 */
	private static function oracleErrorFiles(
		errors: String, candidates: Array<{ file: String, before: String, after: String }>, reverted: Array<String>
	): Array<String> {
		final out: Array<String> = [];
		for (c in candidates) if (!reverted.contains(c.file) && !out.contains(c.file) && LintFixSafePass.blames(errors, c.file))
			out.push(c.file);
		return out;
	}

	/** Restore every not-yet-reverted candidate to its pre-annotation bytes and mark it reverted. */
	private static function revertRemaining(
		candidates: Array<{ file: String, before: String, after: String }>, reverted: Array<String>
	): Void {
		// Whole set through one `writeFiles`, for the same reason `reconcileSafePass.restore` uses
		// it: a rollback stopped half way leaves a tree carrying some unverified annotations and
		// not others, which is the state this function exists to leave behind under no
		// circumstances. Per-CULPRIT reverts above stay individual — those are incremental by
		// construction, one round per oracle verdict.
		final undo: Array<{ file: String, before: String, after: String }> = candidates.filter(c -> !reverted.contains(c.file));
		CliIo.writeFiles(undo.map(c -> { path: c.file, content: c.before }));
		for (c in undo) reverted.push(c.file);
	}

	/**
	 * The files of this run the grammar could not read. Every one was parsed during the lint pass
	 * just before, so these are cache hits rather than a second parse of the tree.
	 */
	public static function unparseableFiles(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<String> {
		return [ for (entry in files) if (ParseGate.parseOrNull(plugin, entry.source) == null) entry.file ];
	}

	/**
	 * `oracles` as a `--fix` verification may ask them: one whose generation raced an input in this run (`raced`) is
	 * unavailable — it answers for the build the command saw, not for the tree the fixes are written into, and a veto from
	 * that build could revert a sound fix. Report mode keeps asking it, with the note that named the race.
	 */
	public static function verifiable(oracles: Array<OracleConfig>): Array<OracleConfig> {
		return [ for (oracle in oracles) {
			final raced: Null<String> = oracle.raced;
			if (raced == null || oracle.unavailable != null)
				oracle
			else
				{
					hxml: oracle.hxml,
					dir: oracle.dir,
					defines: oracle.defines,
					generate: oracle.generate,
					unavailable: 'not asked to verify fixes — $raced'
				};
		} ];
	}

	/** The clause for files no risky fix was attempted on because the writer would reformat them; empty when there are none. */
	private static function notCanonicalTail(rows: Array<{ file: String, rule: String, findings: Int }>): String {
		final files: Array<String> = rows.map(row -> row.file).distinct();
		return files.length == 0
			? '' : ', ${files.length} file(s) not writer-canonical so risky fixes not attempted there (e.g. ${files[0]}; run fmt first)';
	}

}
