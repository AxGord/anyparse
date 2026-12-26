package anyparse.check;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.FixEdit;
import anyparse.check.Check.GroupedEdit;
import anyparse.check.Check.GroupedFix;
import anyparse.check.Check.NameOracleAware;
import anyparse.check.Check.RiskyArm;
import anyparse.check.LintConfig.OracleConfig;
import anyparse.check.OracleRounds.OracleRound;
import anyparse.check.OracleRounds.OracleRoundSource;
import anyparse.query.CanonicalEdit;
import anyparse.query.IndexScope;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.LintFixSafePass;
import anyparse.query.OracleProvider;
import anyparse.query.OracleProviders;
import anyparse.query.SymbolIndex;
import anyparse.runtime.Span;
import anyparse.util.Compare;

using Lambda;
using anyparse.util.Groups;

/**
 * Outcome of a risky-fix verification pass. `baseline` is the typecheck of the
 * trusted (safe-only) state BEFORE any risky edit — verification proceeds only when it is
 * `Confirmed` over the judging subset, so a compile failure is always attributable to the
 * risky edit rather than to pre-existing breakage. `applied` lists the files
 * whose risky edit survived the compile (fully OR partially — a partially-applied
 * file changed on disk and belongs here); `reverted` names the (file, rule) pairs
 * whose risky edits were all rolled back to report-only. `partials` carries per-file detail
 * for every file whose full edit set failed and was bisected (see below).
 */
typedef FixVerifyResult = {

	var baseline: OracleOutcome;
	var applied: Array<String>;

	/** Total EDITS that survived verification — this phase's contribution to the run summary's edit count, unlike the FILE count. */
	var appliedEdits: Int;

	var reverted: Array<FixVerifyRevert>;
	var partials: Array<FixVerifyPartial>;

	/**
	 * The (file, rule) pairs whose risky edits were never WRITTEN, because the configured
	 * oracle does not compile that file — see `FixVerifyDecline`. Kept apart from
	 * `reverted`: a revert is a candidate the compiler read and refused, a decline is a
	 * candidate no compiler would ever have read.
	 */
	var declined: Array<FixVerifyDecline>;

	/**
	 * Why NO judging configuration's compiled set could be established, or null while at least one
	 * could. A non-null value means no risky fix was verified this run and every list above is
	 * empty — an oracle whose coverage is unknown proves nothing about any file. A configuration
	 * whose set is unknown while a sibling's is known is not this: it is named in `excluded`, and it
	 * still verifies every candidate.
	 */
	var coverageUnknown: Null<String>;

	/**
	 * The configurations that could make no edit verifiable, each named with its cause: a red or
	 * unrunnable baseline (`OracleBaseline`), which judges nothing, or a compiled set that could not
	 * be established (`OracleCoverage.usable`), which still verifies every candidate.
	 *
	 * They judged nothing this run, and the caller names them: a configuration silently absent
	 * from every verdict is indistinguishable from one that confirmed. Non-empty alongside a
	 * `Confirmed` baseline is the normal partial case — some configurations judge, these do not.
	 */
	var excluded: Array<OracleExclusion>;

	/**
	 * Every typecheck this phase spent on a candidate, in order, each with how many candidate files it judged and why:
	 * a check's whole candidate set first, then each probe of a rejected set and each file judged alone.
	 */
	var rounds: Array<OracleRound>;

	/**
	 * The compiled-set probes this run PAID FOR, one per JUDGING configuration it probed, each
	 * paired with that configuration — empty when it never needed them (no risky candidate ever
	 * existed, or the baseline was not `Confirmed`).
	 *
	 * Handed back so the caller's oracle-assisted phase can ask the same question without
	 * spawning a second `-v` compile per configuration — and, more to the point, so that it asks
	 * at all: it writes annotations and verifies them with the same typechecks, and was ungated.
	 * The pairing is what makes the reuse safe: that phase judges its OWN subset, and takes a probe
	 * only for the configuration it was taken for (`OracleCoverage.probedOnce`).
	 */
	var coverage: Array<ConfigCoverage>;

	/**
	 * What each risky check ACHIEVED, one row per (rule, file) it had findings in — see
	 * `FixVerifyTally`. The lists above answer per FILE and per EVENT, which is the wrong
	 * shape for the caller's per-RULE fix ledger, and so a `RiskyFix` rule used to add edits
	 * to the run's count and never a finding to the block that says what went unfixed.
	 */
	var tallies: Array<FixVerifyTally>;

	/**
	 * The findings that got no candidate because the source is not the writer's fixed point. Neither a decline
	 * nor a tally row (see `SourceNotCanonical`), so without this list the run would end in an unexplained zero.
	 */
	@:optional
	var notCanonical: Array<{ file: String, rule: String, findings: Int }>;

}

/**
 * What ONE risky check achieved in ONE file: the findings it reported there, and the edits that
 * LANDED for them.
 *
 * The shape the caller's fix ledger is keyed by, and the reason it exists: `Cli`'s ledger is filled
 * by the safe loop alone, so with a `compilerOracle` configured the `RiskyFix` rules contributed
 * EDITS to the run's summary count and never a FINDING to the per-rule block that says what got no
 * edit — the two numbers a reader compares were measured over two different rule sets.
 *
 * `edits == 0` is a decline, and WHY is in `reverted` / `declined` under the same (file, rule) pair
 * when the verifier has an answer; carrying that sentence a second time here would be a second copy
 * of `revertCauseText` in this package. It can legitimately be in NEITHER list — an edit set that
 * canonicalised back to the original source declines with nothing to quote. What never reaches a row
 * at all is `SourceNotCanonical`: that one is not the check's decline, it is the tree's formatting
 * state, and folding it in charged the rule for it.
 *
 * A row per FILE rather than per rule, because that is where the verdict is taken — a rule can be
 * applied in one file and reverted in the next, and one row per rule could state only one of them.
 */
typedef FixVerifyTally = {

	var rule: String;
	var file: String;

	/** Findings this check reported in this file — the `reported` half of a ledger row. */
	var findings: Int;

	/** Edits that survived to disk: the full set, the kept complement of a bisect, or 0. */
	var edits: Int;

	/**
	 * The sentences the CHECK ITSELF wrote onto the findings it declined in this file, one row
	 * per distinct sentence with the number of findings carrying it.
	 *
	 * CARRIED rather than looked up, unlike the verifier's own reason: `Violation.declineReason`
	 * is written onto the violation objects `verify` built HERE, through its own
	 * `Linter.collect`, and handed to `fix` — nothing outside this function can ever see them
	 * again. Until this field existed that channel was structurally dead for all 13 `RiskyFix`
	 * rules, and a check adding a reason changed no reported byte, which is how it stayed
	 * unnoticed: two checks were given reasons and both Pony ledgers came back byte-identical.
	 *
	 * The row count can be BELOW `findings`: a check speaks for the sites it declined and says
	 * nothing about the ones it fixed or silently skipped. The caller charges the remainder to
	 * the verifier's own answer, never these.
	 */
	var declineReasons: Array<{ text: String, count: Int }>;

}

/**
 * One rolled-back risky edit set: the FILE it targeted and the RULE that proposed it.
 *
 * The pair, not the count. A verifier that says only HOW MANY reverted leaves the reader with a
 * search rather than an answer — attributing three reverts on an 809-file tree took an md5 snapshot
 * of every file before and after a sweep, then eleven single-rule runs to name the rule, and STILL
 * left two of the three unattributed because they revert only when every rule runs together. The
 * rule id is already in hand at the moment of the revert (`verify` iterates the risky checks), so
 * carrying it costs nothing and turns that search into one line of output.
 *
 * A file appears once per RULE that reverted on it, which is the honest shape: two rules can each
 * propose a doomed edit set for the same file, and collapsing them would hide one.
 */
typedef FixVerifyRevert = {

	var file: String;
	var rule: String;

	/** Which of the two failures rolled it back — see `FixRevertCause`. */
	var cause: FixRevertCause;

}

/**
 * One risky edit set the verifier DECLINED without ever writing it: the FILE it
 * targeted, the RULE that proposed it, how many edits went unapplied, and the
 * coverage answer that refused them.
 *
 * A decline is not a revert, and the two must not be counted as one. A revert says
 * the compiler read a candidate and rejected it — the verdict a `compilerOracle`
 * exists to give. A decline says the compiler never reads this file at all, so no
 * candidate for it could ever have failed: an exit-0 typecheck after writing it is
 * a control that cannot fire, and the run has nothing to report but that.
 */
typedef FixVerifyDecline = {

	var file: String;
	var rule: String;
	var edits: Int;

	/** Why the oracle could say nothing about this file — ready for the summary line. */
	var reason: String;

}

/**
 * WHY a risky edit set was rolled back, and the whole point is that these are
 * NOT the same event.
 *
 * `OracleRejected` is the verdict a `compilerOracle` exists to give: a candidate
 * was written, the compiler read it, and it did not build. `NotCanonical` says
 * no candidate ever reached the compiler — the writer refused to canonicalise
 * the spliced source, so nothing was typechecked and nothing about the check's
 * edit was learned. `OracleUnavailable` is the third: the oracle could not run
 * at all.
 *
 * They were one answer until now, because every non-`Ok` from
 * `RefactorSupport.canonicalize` fell into a `case _: false` that the bisect
 * reads as "the compiler said no". Since `canonicalize` began refusing a source
 * the writer cannot settle on a fixed point, that arm carries a WRITER defect
 * wearing the compiler's name — and a reader chasing the recorded reason goes
 * looking in the check's edit for a type error that is not there.
 */
enum FixRevertCause {

	/** The candidate was written and the compiler rejected it. */
	OracleRejected;

	/** The compiler rejected this exact edit in an earlier run on inputs that have not changed since, so nothing was compiled now. */
	OracleRecordedReject;

	/** The oracle could not run; `reason` is its own diagnostic. */
	OracleUnavailable(reason: String);

	/** No candidate was produced: `RefactorSupport.canonicalize` refused with `message`. */
	NotCanonical(message: String);

}

/**
 * Per (risky-check, file) detail for a file whose full edit set failed the oracle
 * and was BISECTED: `appliedEdits` survived (the safe complement was written),
 * `revertedEdits` were reverted — the isolated failer(s) plus, for a `GroupedFix`
 * check, every edit sharing their group — or all of them on a budget / confirm
 * fallback (`appliedEdits == 0`). Both stay EDIT counts even when the bisect worked
 * in GROUPS, so a reader never has to know whether the rule grouped anything.
 * `oracleInvocations` is the total compiler SPAWNS spent verifying this
 * file: the initial full-set typecheck, the bisect probes that produced a
 * candidate, and the complement confirm when one ran. A probe the writer REFUSED never
 * reached a compiler and is not counted — it still costs the search BUDGET,
 * which is a different quantity and the one `spent` carries. Emitted
 * only for the bisect path and for a set the writer refused in part (`writerNarrowed`,
 * where the refused units count as reverted); a fully-applied file or a single-unit file
 * carries no entry.
 */
typedef FixVerifyPartial = {
	var file: String;
	var rule: String;
	var appliedEdits: Int;
	var revertedEdits: Int;
	var oracleInvocations: Int;
}

/**
 * The verdict `verifyEntry` returns for one (check, file) edit set: nothing
 * happened (`NoChange`), the whole set survived (`Applied`), the whole set was
 * rolled back (`Reverted`, carrying WHY), or the set was bisected into a kept complement and a reverted remainder (`Partial`, carrying
 * the kept / reverted counts, the oracle spawns spent, and why). The caller folds these into the `FixVerifyResult` lists.
 */
private enum EntryVerdict {

	NoChange;

	/**
	 * No candidate was produced because the SOURCE is not the writer's fixed point, so
	 * nothing was spliced and nothing whatever was learned about this check.
	 *
	 * Apart from `NoChange` because the caller's fix ledger must not read it as a decline. A
	 * decline is a fact about the RULE; this is a fact about the tree's formatting, on which
	 * the rule has no opinion — and on a tree nobody has run `fmt` over it is the common
	 * answer, not the exceptional one. Folded in as a decline it printed `its fix was called
	 * for these findings and returned no edit` against a check that was never asked.
	 */
	SourceNotCanonical;

	Applied;

	/**
	 * A candidate WAS produced and then not written, because no typecheck could have
	 * judged it: `reason` says whether the FILE sits outside the oracle's compiled set or
	 * the REGION the edits land in is a conditional branch no compiled arm makes live.
	 * Reached only after the canonicalise, which is what keeps the reported count honest —
	 * a rule whose edits the writer would have refused anyway is `NoChange`, not a decline.
	 */
	Declined(reason: String);

	Reverted(cause: FixRevertCause);
	Partial(appliedEdits: Int, revertedEdits: Int, oracleInvocations: Int, cause: FixRevertCause);

}

/**
 * A file the verifier judges: its path and the text it holds now, which the verifier moves to each decided text.
 */
typedef FileText = { var file: String; var source: String; }

/**
 * One file's risky edit set that the writer accepted and some configuration can judge: `fullText` is the file with
 * every edit applied, `verifying` the configurations that must all confirm it.
 */
private typedef EntryCandidate = {

	var entry: FileText;
	var edits: Array<GroupedEdit>;
	var opts: Null<String>;
	var fullText: String;
	var verifying: Array<OracleConfig>;

	/** The compiler's errors on the whole candidate judged alone in this run; null when no compile of it rejected it. */
	var rejection: Null<String>;

	/** The round count when its verdict was last reached: it was judged against what had been kept by then. */
	var settled: Int;

}

/** What `FixVerifier.prepareEntry` settles: a verdict reached without the candidate's own typecheck, or a candidate to judge. */
private enum EntryPrep {
	Settled(verdict: EntryVerdict);
	Ready(candidate: EntryCandidate);
}

/** One file a risky check reported in, with the edits it proposed and what preparing them settled — null `prep` for no edit. */
private typedef PendingEntry = {
	var entry: FileText;
	var own: Array<Violation>;
	var edits: Array<GroupedEdit>;
	var prep: Null<EntryPrep>;
}

/**
 * Fix-verification for `RiskyFix` checks: the machinery behind the `compilerOracle`
 * key's promise that a rewrite/deletion is applied ONLY if it still compiles. It
 * assumes the safe (non-risky) fixes are already applied on disk, then for each
 * risky check it applies that check's edits speculatively in every file, writes the
 * candidates, runs the compiler oracle once over all of them (`judgeBatch`), and KEEPS
 * them on `Confirmed` or reconciles otherwise — down to one file, then the report-only fallback.
 *
 * That promise carries a precondition the oracle cannot state for itself, and it is one question
 * PER CONFIGURATION: the file must be one the hxml actually COMPILES, and `compilerOracle` declares
 * a LIST because one hxml is one set of defines while a `#if` has two or more arms — an edit in code
 * only the android arm compiles is typechecked by nothing a macOS build runs. So `verify` asks every
 * configuration's `OracleCoverage` before it writes anything, DECLINES an edit set no configuration
 * typechecks (`FixVerifyDecline`) rather than spend compiles on a green verdict no edit could have
 * turned red, and then requires EVERY covering configuration to confirm — one confirmation out of
 * two is how a fix that compiled on mac and broke android was applied. A configuration whose compiled set cannot
 * be established vouches for no edit but still verifies every candidate, since its green baseline makes its
 * rejection attributable; the phase stops outright only when no configuration's set is known (`coverageUnknown`).
 *
 * Rollback granularity is PER-EDIT by default, and per-GROUP for a check that opts
 * into `GroupedFix`: when the full set fails, the edits are bisected
 * (`FailerBisect.isolateFailers` — binary-split group testing) so one unsafe edit among N no
 * longer reverts the safe others. The bisect walks UNITS rather than raw edits —
 * one unit per ungrouped edit, one per group — so edits a check declared
 * inseparable (an `import` and the rewrites that need it) are kept or dropped
 * WHOLE, and a probe can no longer strand half of them. `N` in the budget below is
 * therefore the UNIT count; with no grouping every unit is a singleton, and the
 * arithmetic, the probe sequence and the reported counts are what they always were.
 * Each probe re-canonicalises from the ORIGINAL source with a subset (spans are
 * original-source-relative, never stacked onto already-edited text); the isolated
 * safe complement is confirm-typechecked and written, only the failer(s) revert.
 * Search PROBES per file are capped at `2*ceil(log2(N))`, each of which may cost one compile per
 * covering configuration; beyond the cap the file falls back to a
 * whole-file revert. A `RiskyArm`'s CROSS-FILE edit sets (`riskyCrossFileFix`) are the one
 * multi-file unit: they are judged after its per-file arm, as wholes, by `FixVerifierCrossFile`.
 *
 * Stateless and free of global mutable state (the invariant): all state is the
 * caller's `files`/disk plus locals; `write` is the caller's own file sink so the
 * verifier does no IO of its own beyond the oracle spawn.
 */
@:nullSafety(Strict) final class FixVerifier {

	/**
	 * Verify `riskyChecks`' edits over `files` against `oracles` (see the type doc). A `NameOracleAware` check is handed a
	 * `CompilerNameProof` over the judging configurations and the run's warm servers for the duration of the pass.
	 */
	public static function verify(
		files: Array<FileText>, riskyChecks: Array<Check>, plugin: GrammarPlugin, oracles: Array<OracleConfig>,
		write: (String, String) -> Void, ?optsByFile: Map<String, Null<String>>, ?coverage: Array<ConfigCoverage>,
		?resolveConfig: (String) -> LintConfig, applyEnablement: Bool = true, ?narrow: (Array<Violation>) -> Array<Violation>,
		?rounds: OracleRounds
	): FixVerifyResult {
		final names: NameProof = OracleProviders.of(plugin).nameProof();
		final aware: Array<NameOracleAware> = [ for (check in riskyChecks) if (check is NameOracleAware) cast check ];
		for (check in aware) check.setNameOracle(names);
		final result: FixVerifyResult = verifyWith(
			names, files, riskyChecks, plugin, oracles, write, optsByFile, coverage, resolveConfig, applyEnablement, narrow,
			rounds ?? new OracleRounds()
		);
		for (check in aware) check.setNameOracle(null);
		return result;
	}

	private static function verifyWith(
		names: NameProof, files: Array<FileText>, riskyChecks: Array<Check>, plugin: GrammarPlugin, oracles: Array<OracleConfig>,
		write: (String, String) -> Void, optsByFile: Null<Map<String, Null<String>>>, coverage: Null<Array<ConfigCoverage>>,
		resolveConfig: Null<(String) -> LintConfig>, applyEnablement: Bool, narrow: Null<(Array<Violation>) -> Array<Violation>>,
		rounds: OracleRounds
	): FixVerifyResult {
		final applied: Array<String> = [];
		final reverted: Array<FixVerifyRevert> = [];
		final partials: Array<FixVerifyPartial> = [];
		final declined: Array<FixVerifyDecline> = [];
		// One row per (rule, file) the check reported in, filled at every exit from the
		// per-entry switch below — including the `continue` for a check that answered no edit
		// at all, which is a decline like any other and the one the caller could least see.
		final tallies: Array<FixVerifyTally> = [];
		final notCanonical: Array<{ file: String, rule: String, findings: Int }> = [];
		var appliedEdits: Int = 0;
		// the log may already hold the rounds an earlier phase of the run spent; the result reports only this phase's
		final roundsBefore: Int = rounds.spent.length;
		// EVERY configuration's own baseline, and a RED one is dropped rather than allowed to stop
		// the phase: a configuration that does not typecheck before any edit was never a working
		// gate, since a failure there afterwards is unattributable — where a green sibling still
		// judges what it compiles perfectly well. Only when NOTHING judges does the phase decline,
		// which is exactly what one red oracle always did.
		final oracle: OracleProvider = OracleProviders.of(plugin);
		final measured: OracleBaseline = oracle.judging(oracles);
		final judging: Array<OracleConfig> = measured.judging;
		// Grows when a judging configuration's compiled set turns out unknown — see below.
		final excluded: Array<OracleExclusion> = measured.excluded;
		final baseline: OracleOutcome = measured.verdict;
		switch baseline {
			case Confirmed:
			case Rejected(_), Unavailable(_):
				return {
					baseline: baseline,
					applied: applied,
					appliedEdits: appliedEdits,
					reverted: reverted,
					partials: partials,
					declined: declined,
					coverageUnknown: null,
					coverage: [],
					excluded: excluded,
					rounds: rounds.spent.slice(roundsBefore),
					tallies: tallies
				};
		}
		// LAZY on purpose: the probe is a compile per JUDGING configuration, and a run whose risky
		// checks find nothing must not pay for any. They are asked the moment the FIRST candidate
		// edit set exists, which is also the first moment an answer could matter.
		//
		// One probe per configuration per RUN, so MEMBERSHIP is a snapshot even though knownness is not: a fix
		// that removes the last reference to a module can drop it out of the compiled set
		// afterwards, and a later candidate there would then be judged by a compile that no
		// longer reads it. The common direction is the safe one — a fix that ADDS a reference
		// only leaves the snapshot conservative — and re-probing per file would cost one
		// compile each, which is the whole expense this gate exists to avoid.
		final coverageMemo: OracleCoverageMemo = { probes: (coverage ?? []).copy(), usable: null };
		// The same memoised answer the candidates are judged by: a check asking about a site before its first candidate
		// exists settles the probe here, and the loop below reads it back.
		names.answerFor(oracle.usableOnce.bind(coverageMemo, judging, excluded), plugin);
		final index: SymbolIndex = IndexScope.report(files, plugin);
		// One WHOLE-SET run per check, findings then grouped per file: a risky check's
		// soundness gates can be whole-project (prefer-inline's subtype-override /
		// value-reference scans), and a per-file run starves them — the safe loop routes
		// such rules through `fullScopeIds` (`Cli.applyLintFixes`), and the oracle cannot
		// compensate when the vetoing declaration (a test-tree subtype, in the motivating
		// incident) is outside the hxml's compiled set. A finding for entry k is computed
		// before entries < k had their fixes applied — harmless while risky fixes are
		// same-file insertions.
		// The run's memoised resolver, installed the way `LintFixVerify.applyOracleAssistedFixes` installs it for its own
		// checks: a `ConfigAware` risky check left without one re-discovers its file's config chain for every file it reads.
		if (resolveConfig != null)
			for (check in riskyChecks)
				if (check is ConfigAware) (cast check: ConfigAware).setConfigResolver(resolveConfig);
		for (check in riskyChecks) {
			// Through `Linter.collect`, never `check.run` directly: that is what applies the central
			// reification and inline-suppression gates here. The oracle below cannot stand in for
			// either — a risky rewrite inside a `macro …` quotation still typechecks, and so does one
			// on a line whose `// noqa` says the rule is wrong there.
			final found: Array<Violation> = Linter.collect(files, plugin, [check], resolveConfig, applyEnablement)
				.filter(v -> v.rule == check.id());
			// `narrow` is the caller's window (`--range` / `--changed-since`): a finding outside it is no fix's business.
			final collected: Array<Violation> = narrow == null ? found : narrow(found);
			// A `RiskyArm` check is verified for its risky arm's findings ONLY: the rest belong to its safe
			// arm, which the safe loop has already run, and tallying them here would report them as risky
			// declines.
			final all: Array<Violation> = check is RiskyArm ? (cast check: RiskyArm).riskyArmFindings(collected) : collected;
			// Every file's candidate is prepared first and the whole set judged together (`judgeBatch`); the verdicts are then
			// folded in file order, so the lists and tallies read as a file-by-file pass leaves them.
			final pending: Array<PendingEntry> = [];
			for (entry in files) {
				final own: Array<Violation> = all.filter(v -> v.file == entry.file);
				if (own.length == 0) continue;
				final edits: Array<GroupedEdit> = editsFor(check, entry.source, own, plugin, index);
				if (edits.length == 0) {
					pending.push({
						entry: entry,
						own: own,
						edits: edits,
						prep: null
					});
					continue;
				}
				// The coverage question, asked BEFORE anything is written, and settled at the first
				// candidate, so the stop below can only ever be the first answer and can never abandon
				// an already-applied candidate.
				//
				// A configuration that cannot say what it compiles vouches for no edit, but its
				// baseline is green, so it still VERIFIES every candidate (`current.unknown`): it may
				// compile the edited code, and a rejection from it is attributable. The phase stops
				// only when no configuration's compiled set is known.
				final current: UsableCoverage = oracle.usableOnce(coverageMemo, judging, excluded);
				final unknown: Null<String> = current.stop;
				if (unknown != null) return {
					baseline: baseline,
					applied: applied,
					appliedEdits: appliedEdits,
					reverted: reverted,
					partials: partials,
					declined: declined,
					coverageUnknown: unknown,
					rounds: rounds.spent.slice(roundsBefore),
					coverage: coverageMemo.probes,
					excluded: excluded,
					// Emptied to keep the contract `coverageUnknown` states: every list above is
					// empty here, because an oracle whose compiled set cannot be established proves
					// nothing about any file. The rows a check produced before the unknown answer
					// arrived are the only ones that could be non-empty, and a partial ledger reads
					// as "these rules declined here" about a phase that stopped. The caller gates on
					// `coverageUnknown` and never folds these, so this is the value agreeing with
					// the contract rather than a second gate.
					tallies: []
				};
				final opts: Null<String> = optsByFile == null ? null : optsByFile[entry.file];
				pending.push({
					entry: entry,
					own: own,
					edits: edits,
					prep: prepareEntry(entry, edits, plugin, opts, current, excluded, write, rounds)
				});
			}
			final verdicts: Array<Null<EntryVerdict>> = judgePending(pending, plugin, write, rounds);
			for (k => p in pending) {
				final entry: FileText = p.entry;
				final edits: Array<GroupedEdit> = p.edits;
				final own: Array<Violation> = p.own;
				final verdict: Null<EntryVerdict> = verdicts[k];
				if (verdict == null) {
					// The check was asked for these findings and answered nothing — a decline, and
					// the only one no other list in this result records.
					tallies.push({
						rule: check.id(),
						file: entry.file,
						findings: own.length,
						edits: 0,
						declineReasons: checkReasons(own)
					});
					continue;
				}
				// The verdict answers HOW MANY of this check's edits reached disk, because that
				// is the one thing the caller's ledger row turns on: zero is a decline whatever
				// the reason, and the reason is already in `declined` / `reverted` under the same
				// (file, rule) pair.
				final landed: Int = switch verdict {
					case NoChange: 0;
					case SourceNotCanonical:
						notCanonical.push({ file: entry.file, rule: check.id(), findings: own.length });
						0;
					case Declined(reason):
						// The whole point of this class: code the oracle never typechecks cannot be
						// typechecked into safety. Writing the candidate would spend a full compile to
						// obtain an exit 0 that no edit could have changed, and then report it as
						// `verified`. Say which file, which rule, and how much went unapplied instead.
						declined.push({
							file: entry.file,
							rule: check.id(),
							edits: edits.length,
							reason: reason
						});
						0;
					case Applied:
						applied.push(entry.file);
						appliedEdits += edits.length;
						edits.length;
					case Reverted(cause):
						reverted.push({ file: entry.file, rule: check.id(), cause: cause });
						0;
					case Partial(keptEdits, revertedEdits, probes, cause):
						appliedEdits += keptEdits;
						if (keptEdits > 0)
							applied.push(entry.file)
						else
							reverted.push({ file: entry.file, rule: check.id(), cause: cause });
						partials.push({
							file: entry.file,
							rule: check.id(),
							appliedEdits: keptEdits,
							revertedEdits: revertedEdits,
							oracleInvocations: probes
						});
						keptEdits;
				};
				// NOT for `SourceNotCanonical`. Every other verdict is something the check
				// answered — a candidate applied, reverted, declined, or an edit set that
				// changed nothing — and a row with `edits == 0` is read downstream as a
				// decline. That one is the tree's formatting state, on which the check was
				// never asked, and folding it in charged the rule for it.
				if (!verdict.match(SourceNotCanonical)) tallies.push({
					rule: check.id(),
					file: entry.file,
					findings: own.length,
					edits: landed,
					declineReasons: checkReasons(own)
				});
			}
		}
		// The CROSS-FILE arms, after every per-file one: their edit sets span several files, so they are judged as
		// wholes, over the sources the per-file arms left (`FixVerifierCrossFile.extend`).
		return FixVerifierCrossFile.extend(
			{
				baseline: baseline,
				applied: applied,
				appliedEdits: appliedEdits,
				reverted: reverted,
				partials: partials,
				declined: declined,
				coverageUnknown: null,
				coverage: coverageMemo.probes,
				excluded: excluded,
				rounds: rounds.spent.slice(roundsBefore),
				tallies: tallies,
				notCanonical: notCanonical
			},
			{
				checks: riskyChecks,
				plugin: plugin,
				opts: optsByFile,
				memo: coverageMemo,
				judging: judging,
				write: write,
				resolveConfig: resolveConfig,
				applyEnablement: applyEnablement
			},
			files
		);
	}

	/**
	 * The decline sentences `own`'s findings carry IN THE CHECK'S OWN WORDS, one row per distinct
	 * sentence with the number of findings carrying it.
	 *
	 * Read AFTER `fix` has been called, because that is the second of the two places a check writes
	 * one: `run` sets it when a whole-scope gate closes before any edit is computed, `fix` when the
	 * gate is per-site — and `fix` is handed these very objects. Reading it earlier would see only
	 * half the channel.
	 *
	 * Aggregated here rather than shipped raw so a 470-finding file costs one row per sentence, and
	 * so the caller folds it with the same `{text, count}` shape its own reason list already uses.
	 */
	private static function checkReasons(own: Array<Violation>): Array<{ text: String, count: Int }> {
		// First-appearance order, kept explicitly: the caller folds these into a list the reporter
		// SORTS by count, but a stable order still makes a fixture assertable.
		final order: Array<String> = [];
		final counts: Map<String, Int> = [];
		for (violation in own) {
			final reason: Null<String> = violation.declineReason;
			if (reason == null) continue;
			final seen: Null<Int> = counts[reason];
			if (seen == null) order.push(reason);
			counts[reason] = (seen ?? 0) + 1;
		}
		return order.map(text -> { text: text, count: counts[text] ?? 0 });
	}

	/**
	 * Speculatively apply `edits` to one file and reconcile with the oracle, judging it ALONE: `prepareEntry`, then
	 * `judgeAlone` for the candidate it builds. `writerNarrowed` re-enters here with the writable part of a refused set.
	 *
	 * Mutates `entry.source` and the disk (`write`) to the final decided text.
	 */
	private static function verifyEntry(
		entry: FileText, edits: Array<GroupedEdit>, plugin: GrammarPlugin, opts: Null<String>, usable: UsableCoverage,
		excluded: Array<OracleExclusion>, write: (String, String) -> Void, rounds: OracleRounds
	): EntryVerdict {
		return switch prepareEntry(entry, edits, plugin, opts, usable, excluded, write, rounds) {
			case Settled(verdict): verdict;
			case Ready(candidate): judgeAlone(candidate, plugin, write, rounds, WriterNarrowed);
		};
	}

	/**
	 * What one file's edit set settles before its own typecheck: the writer's splice, and WHICH configurations
	 * could judge the result.
	 *
	 * A candidate NO configuration typechecks — its file outside every compiled set, or its edits
	 * inside a conditional branch no compiled arm of any configuration makes live — is `Declined` the
	 * moment it exists, carrying each configuration's own reason; asked after the canonicalise so the
	 * verdict distinguishes "no candidate" from "a candidate nothing can judge". A set the writer refuses
	 * on a canonical source is narrowed at once (`writerNarrowed`, which judges what it keeps alone). Every
	 * other candidate is `Ready`, nothing written yet, with the configurations that must all confirm it.
	 */
	private static function prepareEntry(
		entry: FileText, edits: Array<GroupedEdit>, plugin: GrammarPlugin, opts: Null<String>, usable: UsableCoverage,
		excluded: Array<OracleExclusion>, write: (String, String) -> Void, rounds: OracleRounds
	): EntryPrep {
		final before: String = entry.source;
		final full: Array<{ span: Span, text: String }> = edits.map(e -> { span: e.span, text: e.text });
		// Three outcomes, not two: an `Err` here is the WRITER declining the spliced
		// source, which is not the same event as a check that proposed nothing — and
		// `case _: return NoChange` recorded both as the latter, so a refused edit set
		// left no trace at all.
		//
		// But only ONE of the two `Err` origins belongs to this check. With
		// `reformat = false`, `canonicalize` first REFUSES a source that is not already
		// the writer's fixed point: nothing was spliced, nothing was learned, and on a
		// tree nobody has formatted that is the common case, not the exceptional one.
		// Charging the check for the TREE's state would put a `risky-fix REVERTED` line
		// and a +1 on the reverted count under every risky rule on every drifted file.
		// Re-asking the gate costs one round trip on an error path that is rare.
		final fullText: String = switch CanonicalEdit.canonicalize(before, full, false, plugin, opts) {
			case Ok(text) if (text != before): text;
			case Ok(_): return Settled(NoChange);
			case Err(message):
				return Settled(
					CanonicalEdit.isWriterCanonical(before, plugin, opts)
						? writerNarrowed(entry, edits, message, plugin, opts, usable, excluded, write, rounds) : SourceNotCanonical
				);
		};
		// The candidate exists; WHICH configurations could ever judge it is a separate question,
		// and it is asked here rather than earlier so that the decline count means what it says:
		// an edit set the writer would have refused is `NoChange` above, never a decline.
		// EVERY edit's whole span, because the set is written and judged as ONE candidate: one edit
		// landing where nothing is compiled makes the verdict on the rest unattributable, and a
		// single edit STRADDLING such a region is the same thing with both its ends in live code.
		final spans: Array<Span> = edits.map(edit -> edit.span);
		final regions: Array<LexRegion> = plugin.lexicalRegions(before);
		final covering: Array<OracleConfig> = [];
		final gaps: Array<String> = [];
		for (i in 0...usable.configs.length) {
			final gap: Null<String> = usable.coverages[i].uncovered(entry.file, before, spans, plugin.refShape(), regions);
			if (gap == null)
				covering.push(usable.configs[i])
			else
				gaps.push(gap);
		}
		// A decline names the EXCLUDED configurations too, since one of them may be the very build that would
		// have typechecked this edit and was dropped as red. A candidate is verified by every green configuration
		// that may compile it — the covering ones and every one whose compiled set is unknown: dropping the latter
		// is how an edit that compiles on mac and breaks an android build whose `-v` probe failed was applied.
		return covering.length == 0
			? Settled(Declined(OracleDeclines.gapSentence(gaps.concat(OracleDeclines.sentencesOf(excluded)))))
			: Ready({
				entry: entry,
				edits: edits,
				opts: opts,
				fullText: fullText,
				verifying: covering.concat(usable.unknown),
				rejection: null,
				settled: 0
			});
	}

	/**
	 * ONE file's candidate judged by itself.
	 *
	 * The full set is written and typechecked by every verifying configuration first:
	 * `Confirmed` from all of them keeps it (`Applied`); `Unavailable` (an oracle cannot run) or a
	 * `Rejected` with fewer than two UNITS reverts the whole file (`Reverted`). A multi-unit `Rejected` is
	 * BISECTED — `FailerBisect.isolateFailers` isolates the failing UNITS by binary search (each
	 * probe re-canonicalises from the ORIGINAL `before` with that subset's edits),
	 * the safe complement is confirm-typechecked and written, and only the failing
	 * units revert (`Partial`).
	 *
	 * A UNIT is one edit, unless the check implements `GroupedFix` and tied several
	 * edits into one group — `unitsOf` is the whole of the difference, and an
	 * ungrouped edit set makes every unit a singleton, i.e. exactly the per-edit
	 * bisect this always did. The `Partial` counts stay EDIT counts either way.
	 *
	 * A budget overrun or an unexpectedly-failing complement falls back to a
	 * whole-file revert, still reported as `Partial` with `appliedEdits == 0`.
	 *
	 * A probe whose subset the WRITER refused counts as a failing subset — that is
	 * the honest answer to "can this subset be applied and still build?" — and the
	 * search runs on. The refusal decides the reported cause at exactly one seat: the
	 * budget/blame-everything exit, which reaches no complement. Every later seat saw
	 * a complement of its own and answers from that.
	 *
	 * Mutates `entry.source` and the disk (`write`) to the final decided text.
	 */
	private static function judgeAlone(
		candidate: EntryCandidate, plugin: GrammarPlugin, write: (String, String) -> Void, rounds: OracleRounds, source: OracleRoundSource,
		?suspect: OracleConfig
	): EntryVerdict {
		final entry: FileText = candidate.entry;
		final edits: Array<GroupedEdit> = candidate.edits;
		final opts: Null<String> = candidate.opts;
		final verifying: Array<OracleConfig> = candidate.verifying;
		final before: String = entry.source;
		// SPAWNS, counted per CONFIGURATION, because one candidate now costs a compile in each of
		// them. `CompilerOracle.invocations` is the process-wide spawn counter this package
		// already keeps, and reading it around the ask is what keeps the reported number exact
		// without every layer between here and the spawn carrying a count.
		final spawns: Array<Int> = [0];
		function askCovering(from: OracleRoundSource): OracleOutcome {
			final oracle: OracleProvider = OracleProviders.of(plugin);
			final spentBefore: Int = oracle.invocations();
			final outcome: OracleOutcome = rounds.judge(from, 1, rejectingFirst.bind(oracle, verifying, suspect));
			spawns[0] += oracle.invocations() - spentBefore;
			return outcome;
		}
		// A candidate an earlier run saw the compiler reject, on inputs that have not moved, is answered from the ledger
		// without being written or compiled; a rejection observed here is recorded for the next run. Nothing else is: an
		// acceptance changes the bytes, and an unavailable oracle says nothing about the candidate.
		// A revert claims the compiler judged it only when some answer of THIS run came from it.
		var compiled: Bool = false;
		// Every rejection this call compiled: the full set's, the probes' and the complement's. A subset's errors can name a
		// file the full set's never reached, since the compiler stops a module or a configuration at its first error.
		final observed: Array<String> = [];
		function rejection(): FixRevertCause {
			return compiled ? OracleRejected : OracleRecordedReject;
		}
		function ask(text: String, from: OracleRoundSource): OracleOutcome {
			final oracle: OracleProvider = OracleProviders.of(plugin);
			if (oracle.recordedReject(verifying, entry.file, before, text, false)) return Rejected('');
			compiled = true;
			write(entry.file, text);
			final outcome: OracleOutcome = askCovering(from);
			final errors: Null<String> = rejectionErrors(outcome);
			if (errors != null) observed.push(errors);
			recordRejection(plugin, verifying, entry.file, before, text, errors, false);
			return outcome;
		}
		// A bisect that keeps nothing is recorded as a whole, so a later run on the same inputs answers it without the
		// probes the ledger cannot answer: the ones that compiled. It depends on every file any of those rejections named,
		// so repairing the file a probe broke brings the probes back.
		function recordWhole(): Void {
			if (observed.length > 0) recordRejection(plugin, verifying, entry.file, before, candidate.fullText, observed.join('\n'), true);
		}
		// ALL of them, and the first REJECTION decides: an edit that compiles on one configuration
		// and breaks another is exactly the incident this list exists to catch, so a single
		// confirmation is not a verdict. `typecheckAll` stops at that first rejection, which is why
		// the worst case of one compile per configuration is only ever paid for a GOOD edit.
		final whole: OracleOutcome = ask(candidate.fullText, source);
		candidate.settled = rounds.spent.length;
		switch whole {
			case Confirmed:
				entry.source = candidate.fullText;
				return Applied;
			case Unavailable(reason):
				entry.source = before;
				write(entry.file, before);
				return Reverted(OracleUnavailable(reason));
			case Rejected(errors):
				if (compiled) candidate.rejection = errors;
		}
		final units: Array<Array<Int>> = unitsOf(edits);
		final n: Int = units.length;
		if (n < 2) {
			entry.source = before;
			write(entry.file, before);
			return Reverted(rejection());
		}
		if (!compiled && OracleProviders.of(plugin).recordedReject(verifying, entry.file, before, candidate.fullText, true))
			return Partial(0, edits.length, 0, rejection());
		// Cap the bisect SEARCH at 2*ceil(log2(n)) probes: a single failing UNIT needs at most
		// that, so the search never spuriously falls back. PROBES and not spawns, because one
		// probe costs a compile in each covering configuration — `spent` is the budget counter
		// and every attempt costs one, including a probe the writer refused before any compiler
		// ran, while `spawns` counts only what a compiler was launched for and is what
		// `oracleInvocations` reports.
		final searchBudget: Int = FailerBisect.searchBudget(n);
		final spent: Array<Int> = [0];
		// `FailerBisect.isolateFailers` reads a BOOLEAN oracle, and a probe that could not build a
		// candidate still has an honest answer for the question the bisect asks — "can this
		// subset be applied and still build?" — which is no. So it counts as a failure and
		// the search CONTINUES: the complement it settles on is confirm-typechecked before
		// anything is KEPT (a probe writes its candidate to disk to typecheck it — every
		// exit below then writes back either `before` or a confirmed text), so a
		// mis-attributed unit can cost applied edits and never correctness. Abandoning here
		// instead would cost the whole file, complement included, where the search still
		// applies the confirmed half. What the refusal is kept for is the REPORTED cause at
		// the ONE seat that reaches no complement — see below.
		var uncanonical: Null<String> = null;
		final failers: Null<Array<Int>> = FailerBisect.isolateFailers(n, searchBudget, (indices: Array<Int>) -> {
			final subset: Array<{ span: Span, text: String }> = editsOfUnits(edits, units, indices);
			return switch CanonicalEdit.canonicalize(before, subset, false, plugin, opts) {
				case Ok(text): ask(text, BisectProbe).match(Confirmed);
				case Err(message):
					if (uncanonical == null) uncanonical = message;
					false;
			};
		}, spent);
		final refusal: Null<String> = uncanonical;
		// The full-set typecheck plus every probe that produced a candidate, across every covering
		// configuration — read HERE because the confirm below spends more, and only the seats that
		// reach it may report them.
		final spawnsBeforeConfirm: Int = spawns[0];
		if (failers == null || failers.length >= n) {
			entry.source = before;
			write(entry.file, before);
			if (refusal == null) recordWhole();
			// The ONE seat where a refusal decides the cause, and the seat the abandoned bisect
			// used to reach directly: no complement was ever built, so nothing here was
			// compiler-judged and `NotCanonical` names the writer honestly. Every seat BELOW
			// knows more than this one and must answer from what IT saw — a hoisted cause put
			// `NotCanonical` on a complement the compiler had read and rejected, which is the
			// mirror of the defect the split of `FixRevertCause` exists to prevent.
			return Partial(0, edits.length, spawnsBeforeConfirm, refusal == null ? rejection() : NotCanonical(refusal));
		}
		final failerUnits: Array<Int> = failers;
		final keptUnits: Array<Int> = [ for (u in 0...n) if (!failerUnits.contains(u)) u ];
		final safe: Array<{ span: Span, text: String }> = editsOfUnits(edits, units, keptUnits);
		return switch CanonicalEdit.canonicalize(before, safe, false, plugin, opts) {
			case Ok(safeText) if (safeText != before):
				switch ask(safeText, Complement) {
					case Confirmed:
						entry.source = safeText;
						candidate.settled = rounds.spent.length;
						// `OracleRejected` explicitly, not by defaulting: the cause is REQUIRED so
						// that a future `Partial` cannot silently claim the compiler refused
						// something it never saw. Here it is the truth — the full set was
						// compiler-rejected, which is how the bisect was reached at all.
						Partial(safe.length, edits.length - safe.length, spawns[0], rejection());
					case Rejected(_):
						recordWhole();
						entry.source = before;
						write(entry.file, before);
						Partial(0, edits.length, spawns[0], rejection());
					case _:
						entry.source = before;
						write(entry.file, before);
						// The compiler READ this complement and refused it — `OracleRejected` whatever
						// happened earlier in the search. A refusal upstream says nothing about a
						// candidate the compiler judged for itself.
						Partial(0, edits.length, spawns[0], rejection());
				}
			case Ok(_):
				entry.source = before;
				write(entry.file, before);
				// The complement canonicalises back to the input, so nothing new was judged — but
				// the FULL SET was, and its rejection is what put us here.
				Partial(0, edits.length, spawnsBeforeConfirm, rejection());
			case Err(message):
				entry.source = before;
				write(entry.file, before);
				Partial(0, edits.length, spawnsBeforeConfirm, NotCanonical(message));
		};
	}

	/**
	 * The verdict on each of one check's `pending` files, in order: the one `prepareEntry` settled, a `judgeBatch` verdict
	 * for every `Ready` candidate, and null for a file the check answered no edit for.
	 */
	private static function judgePending(
		pending: Array<PendingEntry>, plugin: GrammarPlugin, write: (String, String) -> Void, rounds: OracleRounds
	): Array<Null<EntryVerdict>> {
		final candidates: Array<EntryCandidate> = [];
		for (p in pending) switch p.prep {
			case Ready(candidate):
				candidates.push(candidate);
			case _:
		}
		final judged: Array<EntryVerdict> = judgeBatch(candidates, plugin, write, rounds, Batch);
		judgeCoupled(candidates, judged, plugin, write, rounds);
		var next: Int = 0;
		return [ for (p in pending) {
			final prep: Null<EntryPrep> = p.prep;
			if (prep == null)
				null
			else switch prep {
				case Settled(settled): settled;
				case Ready(_): judged[next++];
			};
		} ];
	}

	/**
	 * One check's candidates judged TOGETHER, one verdict per candidate in order: written at once and typechecked by
	 * the union of their verifying configurations, so a check whose edits all build costs one round, not one per file.
	 *
	 * A rejected set is put back at its own texts and judged by what the compiler blames (`judgeRejected`), or as its two
	 * halves (`judgeHalves`) when the errors attribute nothing — each file judged alone on top of what the files before it
	 * kept, as a file-by-file pass would judge it. An
	 * unavailable oracle leaves every file to `judgeAlone` — exactly that file-by-file pass.
	 */
	private static function judgeBatch(
		candidates: Array<EntryCandidate>, plugin: GrammarPlugin, write: (String, String) -> Void, rounds: OracleRounds,
		source: OracleRoundSource
	): Array<EntryVerdict> {
		final n: Int = candidates.length;
		if (n < 2) return candidates.map(candidate -> judgeAlone(candidate, plugin, write, rounds, source));
		// A candidate the compiler already rejected in an earlier run is set aside before the batch is formed: it would
		// fail the whole round and be blamed again, a compile spent to re-learn a recorded verdict.
		final oracle: OracleProvider = OracleProviders.of(plugin);
		final known: Array<Bool> = candidates.map(c -> oracle.recordedReject(c.verifying, c.entry.file, c.entry.source, c.fullText, false));
		if (known.contains(true)) {
			final open: Array<EntryCandidate> = [ for (i => c in candidates) if (!known[i]) c ];
			final settled: Array<EntryVerdict> = judgeBatch(open, plugin, write, rounds, source);
			var nextSettled: Int = 0;
			return [ for (i => c in candidates) known[i] ? judgeAlone(c, plugin, write, rounds, Alone) : settled[nextSettled++] ];
		}
		final configs: Array<OracleConfig> = [];
		for (candidate in candidates) {
			write(candidate.entry.file, candidate.fullText);
			configs.pushAllUnique(candidate.verifying);
		}
		final decision: OracleDecision = rounds.judge(source, n, OracleProviders.of(plugin).typecheckDeciding.bind(configs, false));
		final outcome: OracleOutcome = decision.outcome;
		if (outcome.match(Confirmed)) {
			for (candidate in candidates) {
				candidate.entry.source = candidate.fullText;
				candidate.settled = rounds.spent.length;
			}
			return [ for (_ in candidates) Applied ];
		}
		// every file is back at its own text before any is judged again, else a later confirm would read a tree still
		// carrying another file's unkept candidate
		for (candidate in candidates) write(candidate.entry.file, candidate.entry.source);
		return switch outcome {
			case Rejected(errors): judgeRejected(candidates, errors, decision.decidedBy, decision.confirmed, plugin, write, rounds);
			case _: candidates.map(candidate -> judgeAlone(candidate, plugin, write, rounds, Alone));
		};
	}

	/**
	 * A rejected set judged by what the compiler's errors blame: the candidates the errors name are judged alone, the
	 * rest as one batch of their own — so a few failers among many files cost one round for the files that build plus one
	 * per failer, not a descent through the halves. The batch of the unblamed is its own typecheck, so an error that hid
	 * behind another (the compiler stops a module, or a configuration, at the first) is found by it and blamed again.
	 *
	 * Errors that name no candidate (the broken thing is a caller nobody edited) attribute nothing: the set is judged in
	 * halves. A set whose every candidate is blamed has an empty rest, so each file is judged alone.
	 */
	private static function judgeRejected(
		candidates: Array<EntryCandidate>, errors: String, rejectedBy: Null<OracleConfig>, confirmed: Array<OracleConfig>,
		plugin: GrammarPlugin, write: (String, String) -> Void, rounds: OracleRounds
	): Array<EntryVerdict> {
		final blamed: Array<String> = LintFixSafePass.implicated(errors, candidates.map(candidate -> candidate.entry.file), []);
		if (blamed.length == 0) return judgeHalves(candidates, plugin, write, rounds);
		final clear: Array<EntryVerdict> = judgeBatch(
			candidates.filter(c -> !blamed.contains(c.entry.file)), plugin, write, rounds, Cleared
		);
		// One blamed file beside a rest kept whole stands in the very tree the batch was rejected in, so that rejection is
		// its own; with more blamed files the tree differs and a compile must decide.
		final settled: Bool = blamed.length == 1 && clear.foreach(verdict -> verdict.match(Applied));
		final accused: Array<EntryVerdict> = [
			for (candidate in candidates)
				if (blamed.contains(candidate.entry.file))
					judgeAccused(candidate, errors, rejectedBy, confirmed, settled, plugin, write, rounds)
		];
		var nextClear: Int = 0;
		var nextAccused: Int = 0;
		return candidates.map(candidate -> blamed.contains(candidate.entry.file) ? accused[nextAccused++] : clear[nextClear++]);
	}

	/**
	 * A rejected set judged as its two halves in order, each again as one batch, so the halves holding no failing
	 * file are kept whole and only the ones holding one are split further.
	 */
	private static function judgeHalves(
		candidates: Array<EntryCandidate>, plugin: GrammarPlugin, write: (String, String) -> Void, rounds: OracleRounds
	): Array<EntryVerdict> {
		final half: Int = candidates.length >> 1;
		final left: Array<EntryVerdict> = judgeBatch(candidates.slice(0, half), plugin, write, rounds, Halving);
		return left.concat(judgeBatch(candidates.slice(half), plugin, write, rounds, Halving));
	}

	/**
	 * The full set was refused by the WRITER on a canonical source, so no candidate exists to
	 * typecheck and no compile has been spent. Before this the set was reverted whole
	 * (`NotCanonical`), so one un-writable unit cost every writable one beside it.
	 *
	 * The refused units are found by the writer alone — a unit is kept when the units kept before it
	 * still canonicalise with it, the safe loop's salvage order — and the kept set then takes the
	 * ordinary path: one typecheck when it builds, the compile bisect when it does not. So a file
	 * the writer accepts pays nothing here, and a refused one pays writer round trips plus exactly
	 * what its writable part would have cost on its own. Not the compile bisect: there every
	 * probe that canonicalises is a compile, spent to find what a round trip answers for free.
	 *
	 * Anything that lands nothing answers as before (`NotCanonical`); an unavailable oracle keeps
	 * its own cause, because it says nothing about the writer.
	 */
	private static function writerNarrowed(
		entry: FileText, edits: Array<GroupedEdit>, message: String, plugin: GrammarPlugin, opts: Null<String>, usable: UsableCoverage,
		excluded: Array<OracleExclusion>, write: (String, String) -> Void, rounds: OracleRounds
	): EntryVerdict {
		final whole: EntryVerdict = Reverted(NotCanonical(message));
		final units: Array<Array<Int>> = unitsOf(edits);
		final kept: Array<Int> = [];
		for (u in 0...units.length) {
			kept.push(u);
			if (!CanonicalEdit.canonicalize(entry.source, editsOfUnits(edits, units, kept), false, plugin, opts).match(Ok(_))) kept.pop();
		}
		if (kept.length == 0 || kept.length == units.length) return whole;
		final flat: Array<Int> = [ for (u in kept) for (i in units[u]) i ];
		flat.sort(Compare.compareInt);
		final keptEdits: Array<GroupedEdit> = flat.map(i -> edits[i]);
		final refused: Int = edits.length - keptEdits.length;
		final oracle: OracleProvider = OracleProviders.of(plugin);
		final spentBefore: Int = oracle.invocations();
		final inner: EntryVerdict = verifyEntry(entry, keptEdits, plugin, opts, usable, excluded, write, rounds);
		return switch inner {
			case Applied: Partial(keptEdits.length, refused, oracle.invocations() - spentBefore, NotCanonical(message));
			case Partial(landed, dropped, spawns, cause) if (landed > 0): Partial(landed, dropped + refused, spawns, cause);
			case Reverted(OracleUnavailable(reason)): Reverted(OracleUnavailable(reason));
			case _: whole;
		};
	}

	/**
	 * The bisect's UNITS: one per distinct non-null `group`, in FIRST-APPEARANCE order,
	 * plus a singleton for every ungrouped edit at its own position. Each unit is the
	 * ascending edit indices it holds, and the bisect keeps or drops a unit WHOLE — which
	 * is what makes an `import` and the rewrites depending on it inseparable. An all-null
	 * input yields `[[0], [1], ...]`, so a check that does not implement `GroupedFix` is
	 * bisected per edit byte-for-byte as before.
	 */
	private static function unitsOf(edits: Array<GroupedEdit>): Array<Array<Int>> {
		final units: Array<Array<Int>> = [];
		final byGroup: Map<Int, Array<Int>> = [];
		for (i in 0...edits.length) {
			final group: Null<Int> = edits[i].group;
			if (group == null) {
				units.push([i]);
				continue;
			}
			final unit: Null<Array<Int>> = byGroup[group];
			if (unit == null) {
				final fresh: Array<Int> = [i];
				byGroup[group] = fresh;
				units.push(fresh);
			} else {
				unit.push(i);
			}
		}
		return units;
	}

	/**
	 * The plain `{span, text}` edits held by the UNITS `unitIndices` names, in ascending
	 * EDIT order — which is exactly what the ungrouped path produced before, and what keeps
	 * the splice reproducible: `RefactorSupport.applyEdits` orders by DESCENDING
	 * `span.from`, so two edits sharing a `from` (two zero-width insertions at one anchor)
	 * still resolve by input order.
	 */
	private static function editsOfUnits(edits: Array<GroupedEdit>, units: Array<Array<Int>>, unitIndices: Array<Int>): Array<FixEdit> {
		final flat: Array<Int> = [ for (u in unitIndices) for (i in units[u]) i ];
		flat.sort(Compare.compareInt);
		return flat.map(i -> { span: edits[i].span, text: edits[i].text });
	}

	/**
	 * The edits `check` proposes for the findings of `own` a fix may act on (`NarrowingGate`) in `source`: a `GroupedFix` names which
	 * of its edits are inseparable, an `import` and the rewrites that need it; every other check, a `RiskyArm` through its risky arm,
	 * keeps the flat contract, and its all-null groups bisect per edit.
	 */
	private static function editsFor(
		check: Check, source: String, own: Array<Violation>, plugin: GrammarPlugin, index: SymbolIndex
	): Array<GroupedEdit> {
		final asked: Array<Violation> = NarrowingGate.fixable(own, plugin);
		if (check is GroupedFix) return (cast check: GroupedFix).fixGrouped(source, asked, plugin, index);
		final flat: Array<FixEdit> = check is RiskyArm
			? (cast check: RiskyArm).riskyFix(source, asked, plugin, index)
			: check.fix(source, asked, plugin, index);
		return flat.map(e -> { span: e.span, text: e.text, group: null });
	}

	/** The compiler's errors when `outcome` is a rejection; null for anything that says nothing about the candidate. */
	private static function rejectionErrors(outcome: OracleOutcome): Null<String> {
		return switch outcome {
			case Rejected(errors): errors;
			case _: null;
		};
	}

	/** Records the edit from `before` to `after` as rejected with `errors`, when there are errors to record it by. */
	private static function recordRejection(
		plugin: GrammarPlugin, verifying: Array<OracleConfig>, file: String, before: String, after: String, errors: Null<String>,
		whole: Bool
	): Void {
		if (errors != null) OracleProviders.of(plugin).recordReject(verifying, file, before, after, errors, whole);
	}

	/**
	 * Candidates that compile only beside another candidate of the same check, judged again together: one the compiler
	 * rejected alone whose errors named the file of another candidate — kept since it was judged, or rejected as well — is
	 * written with every rejected candidate it names, transitively, and the set is kept whole when it typechecks. A set is
	 * tried once, so a pair that fails together costs one round and stays reverted; a kept set may unblock the next.
	 */
	private static function judgeCoupled(
		candidates: Array<EntryCandidate>, verdicts: Array<EntryVerdict>, plugin: GrammarPlugin, write: (String, String) -> Void,
		rounds: OracleRounds
	): Void {
		final tried: Array<Bool> = [ for (_ in candidates) false ];
		var progress: Bool = true;
		while (progress) {
			progress = false;
			final open: Array<Int> = [ for (i => c in candidates) if (!tried[i] && c.rejection != null && keptNothing(verdicts[i])) i ];
			final named: Array<Array<Int>> = [ for (i => c in candidates) open.contains(i) ? namedBy(c, candidates) : [] ];
			for (i in open) if (
				!tried[i] && named[i].exists(j -> (open.contains(j) && !tried[j]) || keptSince(candidates[j], verdicts[j], candidates[i]))
			) {
				final group: Array<Int> = closure(i, named, j -> open.contains(j) && !tried[j]);
				for (member in group) tried[member] = true;
				if (judgeGroup(group.map(member -> candidates[member]), plugin, write, rounds)) {
					for (member in group) verdicts[member] = Applied;
					progress = true;
				}
			}
		}
	}

	/** The indices of the other candidates whose files the compiler's rejection of `candidate` named. */
	private static function namedBy(candidate: EntryCandidate, candidates: Array<EntryCandidate>): Array<Int> {
		final errors: Null<String> = candidate.rejection;
		return errors == null
			? []
			: [ for (j => other in candidates) if (other != candidate && LintFixSafePass.blames(errors, other.entry.file)) j ];
	}

	/** Whether a verdict left the file as it was: nothing of its candidate was kept. */
	private static function keptNothing(verdict: EntryVerdict): Bool {
		return switch verdict {
			case Reverted(_): true;
			case Partial(applied, _, _, _): applied == 0;
			case _: false;
		};
	}

	/** Whether `candidate` was kept after `rejected` was judged, so the rejection saw the file before it changed. */
	private static function keptSince(candidate: EntryCandidate, verdict: EntryVerdict, rejected: EntryCandidate): Bool {
		return candidate.settled > rejected.settled && switch verdict {
			case Applied: true;
			case Partial(applied, _, _, _): applied > 0;
			case _: false;
		};
	}

	/** Candidates written and typechecked as one: kept together when every configuration of any of them confirms, else put back. */
	private static function judgeGroup(
		group: Array<EntryCandidate>, plugin: GrammarPlugin, write: (String, String) -> Void, rounds: OracleRounds
	): Bool {
		final configs: Array<OracleConfig> = [];
		for (c in group) {
			write(c.entry.file, c.fullText);
			configs.pushAllUnique(c.verifying);
		}
		final confirmed: Bool = rounds.judge(Coupled, group.length, OracleProviders.of(plugin).typecheckAll.bind(configs, false))
			.match(Confirmed);
		for (c in group) {
			if (confirmed) {
				c.entry.source = c.fullText;
				c.settled = rounds.spent.length;
			} else {
				write(c.entry.file, c.entry.source);
			}
		}
		return confirmed;
	}

	/** `first` and every index `named` reaches from it, transitively, through indices `admits` lets in. */
	private static function closure(first: Int, named: Array<Array<Int>>, admits: Int -> Bool): Array<Int> {
		final group: Array<Int> = [first];
		var next: Int = 0;
		while (next < group.length) for (j in named[group[next++]]) if (admits(j) && !group.contains(j)) group.push(j);
		return group;
	}

	/**
	 * The covering verdict, asked first of the configurations up to the one that rejected the batch this file was blamed in,
	 * in their order: any answer but a confirmation there is the very verdict and diagnostic the whole list gives, the one
	 * the coupled-edit recovery reads, and only a confirmation pays for the configurations after it.
	 */
	private static function rejectingFirst(
		oracle: OracleProvider, verifying: Array<OracleConfig>, suspect: Null<OracleConfig>
	): OracleOutcome {
		final last: Int = suspect == null ? -1 : verifying.indexOf(suspect);
		if (last < 0 || last == verifying.length - 1) return oracle.typecheckAll(verifying, false);
		final head: OracleOutcome = oracle.typecheckAll(verifying.slice(0, last + 1), false);
		return head.match(Confirmed) ? oracle.typecheckAll(verifying.slice(last + 1), false) : head;
	}

	/**
	 * Judge one file a rejected batch blamed. The blame counts only through a configuration that covers the file, since
	 * another one's rejection says nothing of it. Through one that does, a file standing in the batch's own tree (`settled`)
	 * with a single edit unit takes the batch's rejection without a compile when every configuration it lists before that
	 * one confirmed in the batch's ask (`confirmed`), as its own ordered ask would have found them; any other is asked again
	 * of its configurations up to that one, in its own order (`rejectingFirst`), so the diagnostic is the first it gives.
	 */
	private static function judgeAccused(
		candidate: EntryCandidate, errors: String, rejectedBy: Null<OracleConfig>, confirmed: Array<OracleConfig>, settled: Bool,
		plugin: GrammarPlugin, write: (String, String) -> Void, rounds: OracleRounds
	): EntryVerdict {
		if (rejectedBy == null || !candidate.verifying.contains(rejectedBy)) return judgeAlone(candidate, plugin, write, rounds, Alone);
		if (!settled || unitsOf(candidate.edits).length > 1) return judgeAlone(candidate, plugin, write, rounds, Alone, rejectedBy);
		// a kept sibling's coverage can order the batch's ask unlike this file's list, so a configuration this file lists
		// first may have gone unasked there, and its diagnostic is the one the coupled-edit recovery reads
		final ahead: Array<OracleConfig> = candidate.verifying.slice(0, candidate.verifying.indexOf(rejectedBy));
		if (!ahead.foreach(config -> confirmed.contains(config))) return judgeAlone(candidate, plugin, write, rounds, Alone, rejectedBy);
		final entry: FileText = candidate.entry;
		recordRejection(plugin, candidate.verifying, entry.file, entry.source, candidate.fullText, errors, false);
		candidate.rejection = errors;
		candidate.settled = rounds.spent.length;
		return Reverted(OracleRejected);
	}

}
