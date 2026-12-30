package anyparse.query.cli.command;

import anyparse.check.Check;
import anyparse.check.ConfigNotes;
import anyparse.check.FixVerifier;
import anyparse.check.LintConfig;
import anyparse.check.Linter;
import anyparse.check.NarrowingGate;
import anyparse.check.OracleRounds;
import anyparse.check.scan.DefiniteAssignmentGuard;
import anyparse.core.PhaseTimings;
import anyparse.query.CachingGrammarPlugin.ResolutionScope;
import anyparse.query.CanonicalEdit;
import anyparse.query.Cli.RuleEdits;
import anyparse.query.Cli.RuleFixOutcome;
import anyparse.query.EditJournal;
import anyparse.query.ExitCode.*;
import anyparse.query.LineDiff;
import anyparse.query.LintDiff;
import anyparse.query.LintFixSafePass;
import anyparse.query.OracleProvider;
import anyparse.query.cli.WriteJournal.JournalState;
import anyparse.query.cli.command.LintCommand.CheckPartition;
import anyparse.query.cli.command.LintCommand.LintWindowOf;
import anyparse.query.cli.command.LintFixVerify.AssistedOutcome;
import anyparse.query.cli.command.LintFixVerify.RiskyFixOutcome;
import anyparse.query.format.LintFormat;
import anyparse.query.format.Text;
import anyparse.runtime.LineIndex;
import anyparse.runtime.Span;
import anyparse.util.Arrays;

using anyparse.util.Groups;
using Lambda;

/**
 * The outcome of one `lint --fix` pass over the active file set: `nextActive` is the file set (with
 * rewritten sources) to feed the next fixpoint pass, and `fixedDelta` how many findings that pass resolved.
 */
typedef LintPassResult = { final nextActive: Array<{ file: String, source: String }>; final fixedDelta: Int; };

/**
 * The pass loop behind `apq lint --fix`.
 *
 * A fix run is not one rewrite: it is a pass over the reported violations, a
 * safe / risky partition, a per-file edit ledger, and a follow-up round for what
 * the first pass unblocked. `LintCommand` owns the report; this owns the loop
 * that changes files, `LintFixVerify` the oracle that judges a risky batch, and
 * `LintFixLedger` the account of what was NOT fixed.
 */
@:nullSafety(Strict) final class LintFixDriver {

	/**
	 * Cap on the per-file DECLINE lines a `--fix` phase prints. A decline is the common case
	 * on a partially-covered tree, not the rare one a revert is, so an uncapped list buries
	 * the summary it belongs to.
	 */
	public static inline final DECLINE_LINES_SHOWN: Int = 20;

	/** How many rule ids `unfixedFixLedger` names before it summarises the rest as a count. */
	public static inline final DECLINED_RULES_SHOWN: Int = 6;

	/**
	 * How many distinct decline reasons ONE rule's row spells out before it summarises the rest.
	 * Smaller than the rule cap on purpose: a reason is a full sentence, and the row it hangs
	 * under is already the answer to "which rule" — three covers every real case
	 * (`unused-import`'s four arms are the widest, and the fourth is rare).
	 */
	public static inline final DECLINED_REASONS_SHOWN: Int = 3;

	private static function applyLintFixes(
		files: Array<{ file: String, source: String }>, checks: Array<Check>, plugin: GrammarPlugin, resolveConfig: (String) -> LintConfig,
		applyEnablement: Bool, windowOf: Null<LintWindowOf>, verbose: Bool, oracles: Array<OracleConfig>, probeCap: Int,
		reviewBudget: Null<Int>, reach: ImportReach, said: RunLedger, ?resolution: ResolutionScope
	): Int {
		final oracleConfigured: Bool = oracles.length > 0;
		final split: CheckPartition = LintArgs.partitionChecks(checks, oracleConfigured);
		for (c in split.risky) if (c is OracleRelaxable) (cast c: OracleRelaxable).setOracleRelaxed(true);
		final maxPasses: Int = 10;
		// Parse each file once and reuse the tree across the SymbolIndex build, every
		// check, and every fix — keyed by source content, so an unchanged file is
		// reused across passes and only a rewritten one re-parses on its new content.
		final cached: CachingGrammarPlugin = LintCommand.wrapResolution(plugin, resolution);
		final oracle: OracleProvider = OracleProviders.of(cached);
		// the oracle-assisted phase places the compiler's facts of a file's run-start text through the edits the run applied
		if (oracleConfigured) cached.editJournal = new EditJournal();
		// hxformat.json is on disk and source-independent — discover once per file.
		final optsByFile: Map<String, Null<String>> = [];
		for (entry in files) optsByFile[entry.file] = CliArgs.discoverFormatConfig(entry.file, said);
		// What each safe round wrote, rule by rule, so a round the compiler rejects can be cut down to the edits it rejects —
		// and what the net took back, so no later round of this run applies it again.
		final trail: LintFixSafeTrail = new LintFixSafeTrail((file, base, groups) -> {
			switch CanonicalEdit.canonicalize(base, contributedEdits(groups), false, cached, optsByFile[file], contributedCarried(groups)) {
				case Ok(text, _): text;
				case Err(_): null;
			}
		}, probeCap);

		// The pre-fix bytes of every file, kept so a safe pass that breaks a build which
		// was GREEN can be undone. The passes mutate `entry.source` in place and only the
		// single write loop below touches disk, so this one snapshot covers the whole run.
		final originalOf: Map<String, String> = [];
		for (entry in files) originalOf[entry.file] = entry.source;
		// Files eligible next pass: pass 1 = all; later passes = only the ones a
		// prior pass changed (a same-file fix exposes findings only where it edited; a cross-file fix would need a re-run).
		var active: Array<{ file: String, source: String }> = files.copy();
		final noted: Array<String> = [];
		// SEPARATE from `noted`, which the summary counts as `N file(s) skipped`: a file that
		// merely tripped the writer-rewrites note was fixed, not skipped, and sharing the set
		// would inflate that count the first time the note ever fires.
		final notedRewrites: Array<String> = [];
		final changedFiles: Array<String> = [];
		// File sets a cross-file fix committed as ONE unit — the safe-pass revert reverts them
		// whole or not at all (`LintFixSafePass.implicated`).
		final coupled: Array<Array<String>> = [];
		// Files a cross-file fix CREATED. Reverting one means DELETING it, not restoring bytes it
		// never had, and `originalOf` has no entry to restore from — so the set travels separately.
		final created: Array<String> = [];
		// The oracle's verdict on the tree before this run wrote ANYTHING. Taken lazily, the first
		// time a create is about to reach disk: a creating fix writes during the pass, so a baseline
		// measured after that would report the run's own file as a pre-existing condition — the
		// mistake the post-safe-write baseline below already cost once.
		final preWrite: { taken: Bool, baseline: Null<OracleBaseline> } = { taken: false, baseline: null };
		function baselineBeforeCreate(): Void {
			if (preWrite.taken) return;
			preWrite.taken = true;
			// the first write of the run: the facts compiles must have read every file before it lands
			cached.compilerFactsSettled();
			if (oracleConfigured) preWrite.baseline = oracle.judging(oracles);
		}
		var fixedCount: Int = 0;
		var passes: Int = 0;
		var hitCap: Bool = false;
		// What each rule's fix DID this run — the measurement that replaces the guess
		// `fixed N issue(s)` used to leave the reader to make.
		final ledger: Map<String, RuleFixOutcome> = [];
		// The edits each file took in the CURRENT safe round, so a round the net rolls back can take its own edits off
		// the count — and only its own: the follow-up round clears it, since its revert restores the verified bytes.
		final safeEditsOf: Map<String, Int> = [];
		// Every typecheck the run spends on a candidate tree, tagged with why: the safe nets, the risky and the assisted phase.
		final rounds: OracleRounds = new OracleRounds();

		// The safe fixed-point loop, as a closure, because it runs TWICE: the risky and
		// oracle-assisted phases below write AFTER it has finished, so without a second round
		// every finding their edits EXPOSE is left standing by the very run that created it.
		// The motivating pair: `prefer-inline` marks a method `inline` (risky, oracle-verified),
		// which moves that method under `member-order`'s within-rank sub-order (inline leads its
		// rank) — and the loop that would have re-sorted it had already converged. `--fix` then
		// reported success while leaving a finding it had just introduced, and a second invocation
		// of the identical command fixed it. Four workers read that as two checks demanding an
		// impossible arrangement; it is one missing round. Each round gets its OWN `maxPasses`
		// budget: sharing one would let a tree that spends the whole budget converging the safe
		// checks silently skip the follow-up round entirely.
		function converge(budget: Int): Void {
			final limit: Int = passes + budget;
			while (active.length > 0) {
				if (passes >= limit) {
					hitCap = true;
					break;
				}
				passes++;
				final pass: LintPassResult = PhaseTimings.measure(
					'fix pass',
					() ->
						applyLintPass(
							active, files, cached, split.activeScope, split.fullScope, split.safe, resolveConfig, applyEnablement,
							optsByFile, passes, noted, notedRewrites, changedFiles, ledger, coupled, windowOf, said, created,
							baselineBeforeCreate, originalOf, safeEditsOf, trail, reach
						)
				);
				fixedCount += pass.fixedDelta;
				active = pass.nextActive;
			}
		}
		converge(maxPasses);

		// The safe pass is applied under a NET when an oracle is configured: typecheck the
		// tree BEFORE writing, write, then typecheck again. A green-then-red transition is
		// the safe fixes' own doing: the files the compiler blames are rolled back (the whole
		// pass when it cannot attribute), and the run goes on over the green tree that leaves.
		//
		// Without this the run reported `risky-fix skipped (oracle baseline does not
		// typecheck)` — a message about the wrong thing entirely. `FixVerifier`'s baseline
		// is measured AFTER the safe writes, so it was reporting damage the safe pass had
		// just done as a pre-existing condition, and left the tree un-typecheckable with no
		// hint that `--fix` was the cause. The insurance was disabled at exactly the moment
		// it was needed.
		// no disk write before this one but a create, which settled the facts compiles already
		cached.compilerFactsSettled();
		final safePass: SafePassOutcome = PhaseTimings.measure(
			'fix safe writes',
			() -> commitSafeWrites(files, changedFiles, originalOf, coupled, oracle, oracles, created, trail, rounds, preWrite.baseline)
		);
		// WHICH configurations judged nothing, and why — named by every phase, and once per run:
		// see `nameExclusions`. Printed as each phase learns them, so an aborting run names them
		// too, and ahead of the summary line whose tails point back at them.
		final named: Array<String> = [];
		nameExclusions(named, safePass.excluded, oracle);
		fixedCount -= settleRevert(safePass, safeEditsOf, changedFiles, files, originalOf, true);

		// The bytes the SAFE loop settled on, so the follow-up round below can name exactly the
		// files the two verified phases went on to rewrite. Their own applied/reverted lists do
		// not answer that: a file already in `changedFiles` is not pushed twice, and a reverted
		// candidate leaves the file byte-identical to this snapshot.
		final settledOf: Map<String, String> = sourceSnapshot(files);
		// The two verified phases take the safe pass's own window, measured on the bytes the safe loop settled.
		final narrow: (Array<Violation>) -> Array<Violation> = found ->
			LintReport.withinRange(found, f -> fileSourceOf(files, f), windowOf);

		// RiskyFix checks: applied ONLY when a compiler oracle is configured — each
		// candidate is typechecked and reverted if it breaks the build (FixVerifier);
		// otherwise left report-only. With no risky check present this block is a
		// no-op, so a real run (no risky builtin) is byte-identical to before the key.
		final risky: RiskyFixOutcome = PhaseTimings.measure(
			'fix risky',
			() ->
				Linter.sayingConfigNotes(
					split.risky, said, CliIo.stderr,
					() ->
						LintFixVerify.verifyRiskyFixes(
							files, split.risky, cached, oracles, optsByFile, changedFiles, ledger, resolveConfig, applyEnablement, rounds,
							narrow
						)
				)
		);
		fixedCount += risky.appliedCount;
		// The phase below resolves names through the resolution index, which the last safe pass built before these edits.
		if (risky.appliedCount > 0) refreshResolutionIndex(cached);
		nameExclusions(named, risky.excluded, oracle);
		final riskyTail: String = risky.tail;

		// OracleAssisted checks (explicit-local-type's inference tail, explicit-type's return types,
		// parameters and fields): applied ONLY with a compilerOracle — each finding's type is read off
		// the compiler facts (the display server only when the run has none), the edited files are
		// re-typechecked, and any that break the build are reverted to report-only
		// (verifyOracleBatch). No oracle / no such check → inert.
		final oracleAssisted: Array<Check> = [ for (c in checks) if (c is OracleAssisted) c ];
		final oa: AssistedOutcome = PhaseTimings.measure(
			'fix oracle-assisted',
			() ->
				Linter.sayingConfigNotes(
					oracleAssisted, said, CliIo.stderr,
					() ->
						LintFixVerify.applyOracleAssistedFixes(
							files, oracleAssisted, cached, oracles, optsByFile, changedFiles, resolveConfig, applyEnablement,
							risky.coverage, ledger, rounds, narrow
						)
				)
		);
		fixedCount += oa.appliedCount;
		nameExclusions(named, oa.excluded, oracle);
		final oracleTail: String = oa.tail;

		// The follow-up convergence round: `followUpRound` re-enters the loop over whatever the two
		// verified phases above rewrote, since both of them write AFTER it has already converged.
		final followUp: SafePassOutcome = PhaseTimings.measure(
			'fix follow-up',
			() -> followUpRound(files, settledOf, list -> {
				final before: Int = fixedCount;
				safeEditsOf.clear();
				trail.startRound();
				active = list;
				converge(maxPasses);
				return fixedCount - before;
			}, coupled, changedFiles, oracle, oracles, created, safeEditsOf, trail, rounds)
		);
		nameExclusions(named, followUp.excluded, oracle);
		fixedCount -= settleRevert(followUp, safeEditsOf, changedFiles, files, originalOf, false);

		final baselineTail: String = safePass.tail;
		final skipTail: String = LintFixLedger.skippedTail(noted, changedFiles);
		// Names the per-ROUND budget, not the run total: `passes` spans both rounds now, so the old wording paired the run total with
		// the round budget in one parenthesis — a line that reads as a contradiction rather than as the two budgets it actually reports.
		final capTail: String = hitCap ? ' (a round stopped at its $maxPasses-pass budget — re-run if more remain)' : '';
		CliIo.stderr(
			'${LintFixLedger.lintFixSummary(fixedCount, changedFiles.length, passes, reviewBudget)}$skipTail$capTail$baselineTail'
			+ '$riskyTail$oracleTail${followUp.tail}${LintFixVerify.roundsTail(rounds.spent)}\n'
		);
		// What the run did NOT fix, per rule. Its own block, not a tail on the line above, which is
		// what every gate and doc quotes and stays one sentence. It also prints on a PRODUCTIVE
		// run, which the tail it replaces did not — `fixed 0` was the only trigger, so a run that
		// fixed hundreds said nothing whatever about the findings it declined, and a productive
		// run is exactly where the misreading lands.
		LintFixLedger.printUnfixedLedger(ledger, checks, split.risky, oracleAssisted, risky.ledgered, fixedCount, verbose);

		// The summary says HOW MANY reverted; these say WHICH, and by which rule. One line per
		// revert, nothing else: attributing them on a large tree otherwise costs
		// an md5 snapshot before and after plus one run per candidate rule.
		for (r in risky.reverts)
			CliIo.stderr('apq lint --fix: risky-fix REVERTED ${r.file} (${r.rule}): ${LintFixVerify.revertCauseText(r.cause)}\n');
		// And WHICH code the oracle cannot speak for at all. The count alone would leave the
		// reader to guess which of hundreds of files this hxml never typechecks — the same search
		// the revert lines above exist to remove. Capped by `DECLINE_LINES_SHOWN`, unlike the
		// reverts above: a revert is rare by construction, a decline is not.
		for (i in 0...risky.declines.length) {
			final d: FixVerifyDecline = risky.declines[i];
			if (i >= DECLINE_LINES_SHOWN) {
				CliIo.stderr('apq lint --fix: … and ${risky.declines.length - DECLINE_LINES_SHOWN} more risky-fix decline(s) not listed\n');
				break;
			}
			CliIo.stderr('apq lint --fix: risky-fix DECLINED ${d.file} (${d.rule}): ${d.reason} — ${d.edits} edit(s) left report-only\n');
		}
		// A revert is a fixer defect even when the run recovered from it, so the run still fails — after doing everything else.
		return safePass.reverted || followUp.reverted
			? EXIT_RUNTIME
			: PhaseTimings.measure(
				'fix residue',
				() -> reportResidue(files, originalOf, checks, split.activeScope, cached, resolveConfig, applyEnablement, said)
			);
	}

	/**
	 * Run one --fix pass: rebuild the SymbolIndex over the current (mutated)
	 * sources, lint the active subset (active-scope checks) plus the full
	 * set (cross-file checks), then per active file collect + canonicalize
	 * its fixes. Returns the files changed this pass (eligible next pass)
	 * and the count of edits applied. Mutates `changedFiles`, `noted` (the
	 * SKIPPED-file set the run summary counts) and `notedRewrites` (the
	 * writer-rewrites note's own once-per-file set).
	 */
	public static function applyLintPass(
		active: Array<{ file: String, source: String }>, files: Array<{ file: String, source: String }>, cached: CachingGrammarPlugin,
		activeScopeChecks: Array<Check>, fullScopeChecks: Array<Check>, checks: Array<Check>, resolveConfig: (String) -> LintConfig,
		applyEnablement: Bool, optsByFile: Map<String, Null<String>>, passes: Int, noted: Array<String>, notedRewrites: Array<String>,
		changedFiles: Array<String>, ledger: Map<String, RuleFixOutcome>, coupled: Array<Array<String>>, windowOf: Null<LintWindowOf>,
		said: RunLedger, ?created: Array<String>, ?baselineBeforeCreate: () -> Void, ?originals: Map<String, String>,
		?editsOf: Map<String, Int>, ?trail: LintFixSafeTrail, ?reach: ImportReach
	): LintPassResult {
		// Every memo whose answer depends on an ambient source's TEXT is dropped at the head of each
		// pass: a previous pass may have created or rewritten one, and a memo taken before that
		// answers a tree that no longer exists — while the plugin behind the decorator reads the
		// chain from disk fresh, so the stale memo is a SECOND answer for the same file.
		cached.invalidateAmbientChain();
		// Only this pass's texts may be asked about again; every superseded version, and every
		// speculative text an earlier pass parsed to judge one check's edits, would otherwise stay
		// memoised for the rest of the run.
		cached.retainSources(passSources(files, []));
		// a file an earlier pass rewrote no longer holds the text the compile's facts describe
		cached.compilerFactsEdited(changedFiles, originals);
		// The `index` PASSED to each check's `fix` is REPORT-scoped (the mutated report sources
		// only): a fix's report-scope gates — naming's confinement / reflection-string / rtti proofs,
		// prefer-final-field's confinement — reason about what a REPORT file can reach, and a
		// library file that skip-parses (openfl / lime carry a few) must not poison them. The
		// resolution-scoped index (report UNION library) rides the HOST instead, so a check's
		// resolution gate (naming's inherited-member proof) resolves a library supertype through
		// `SymbolIndexHost.resolutionIndex()`. Both rebuild per pass over this pass's sources.
		final index: SymbolIndex = PhaseTimings.measure('pass report index', IndexScope.report.bind(files, cached));
		final resolutionFiles: Null<Array<{ file: String, source: String }>> = PhaseTimings.measure(
			'pass resolution files', cached.resolutionFiles
		);
		if (resolutionFiles != null) PhaseTimings.time('pass resolution index', () -> cached.rebuildResolutionIndex(resolutionFiles));
		// The `--range` window is applied HERE, on the pass's own sources, and nowhere else in
		// the fix path: one filter point is what keeps the flag from meaning different things to
		// the report and to the fixer. Re-measured every pass, because a pass rewrites the file
		// it reads — see `LintRange` for the drift that buys and why it is bounded.
		final narrow: FindingNarrow = {
			window: LintReport.findingWindow(windowOf),
			keep: all -> LintReport.withinRange(all, f -> fileSourceOf(files, f), windowOf)
		};
		final ruleNotes: Array<ConfigNote> = [];
		final found: Array<Violation> = PhaseTimings.measure(
			'pass lint active', Linter.run.bind(active, cached, activeScopeChecks, resolveConfig, applyEnablement, narrow, ruleNotes, true)
		);
		final whole: Array<Violation> = PhaseTimings.measure(
			'pass lint full-scope', Linter.run.bind(files, cached, fullScopeChecks, resolveConfig, applyEnablement, narrow, ruleNotes, true)
		);
		// Said now, kept attached: the pass's `fix` calls below read config too, and say theirs at the end of the pass.
		ConfigNotes.say(said, ruleNotes, CliIo.stderr);
		for (v in whole) found.push(v);
		// The two scopes lint in two runs, so the cross-rule supersession `Linter.collect` applies inside each
		// one is asked again over their union: an underscore-prefixed local is `no-underscore-prefix`'s in
		// the active set and `naming`'s in the full one, and the fixer should see it once, as the report does.
		final violations: Array<Violation> = Linter.withoutSuperseded(found, checks);
		// A rule whose edits in a file the safe-pass net took back earlier in this run is not offered that file again: the
		// follow-up round would re-apply the very edit, and its own net would have to revert it a second time.
		LintFixSafeTrail.dropBanned(trail, violations);
		// The FIRST pass's report is the one a reader compares `fixed N` against: later passes see
		// only what an earlier edit exposed. Recorded here so the run can say WHICH rules reported
		// and — through the decline half of the same ledger, filled in below where each `fix` is
		// actually called — which of them answered with no edit.
		if (passes == 1) for (v in violations) ledgerFor(ledger, v.rule).reported++;
		final nextActive: Array<{ file: String, source: String }> = [];
		var fixedDelta: Int = 0;
		// Cross-file fixes (naming's non-confined private / public member rename) run FIRST, against this
		// pass's pristine sources so every slice matches the index. Renames that share a target file
		// are grouped into one component and committed together (all its files canonicalize or none)
		// — so a mega-class's many field renames all land in ONE pass instead of serialising across
		// passes. A committed file joins `touchedThisPass`, so the per-file loop skips it this pass.
		final touchedThisPass: Array<String> = [];
		final crossRenames: Array<Array<CrossFileEdits>> = [];
		final crossRules: Array<String> = [];
		var withheld: Array<Violation> = [];
		for (check in checks) if (check is CrossFileFix) {
			final reported: Array<Violation> = violations.filter(v -> v.rule == check.id());
			final own: Array<Violation> = NarrowingGate.fixable(reported, cached);
			withheld = withheld.concat(reported.filter(v -> !own.contains(v)));
			// A cross-file fix is offered nowhere a revert banned its rule: its finding sits in one file, its edits in others.
			for (rename in LintFixSafeTrail.unbanned(
				trail, (cast check: CrossFileFix).crossFileFix(files, own, cached, index), check.id()
			)) {
				crossRenames.push(rename);
				crossRules.push(check.id());
				// The ledger's "produced N edit(s) elsewhere" arm is a claim about the WHOLE rule, so it
				// has to see this path too. `naming` fixes a non-confined member ONLY here, and a ledger
				// blind to it would report the one rule that renames across files as having answered
				// nothing at all — the exact shape of claim this whole block exists to stop making.
				// A created or deleted file is one edit, as `applyCrossFileRenames` counts it.
				for (slice in rename)
					ledgerFor(ledger, check.id()).edits += slice.edits.length + (slice.create != null || slice.remove == true ? 1 : 0);
				LintFixSafeTrail.noteSlices(trail, rename, check.id());
			}
		}
		fixedDelta += applyCrossFileRenames(
			crossRenames, files, optsByFile, cached, touchedThisPass, changedFiles, nextActive, coupled, created ?? [],
			baselineBeforeCreate, editsOf, said, rename -> crossRules[crossRenames.indexOf(rename)]
		);
		ledgerWithheld(ledger, withheld.filter(v -> touchedThisPass.contains(v.file)), passes == 1, checks);
		for (entry in active) if (!touchedThisPass.contains(entry.file)) {
			final fileViolations: Array<Violation> = violations.filter(v -> v.file == entry.file);
			if (fileViolations.length == 0) continue;
			// The previous file's speculative parses go before this one makes its own: within one
			// pass they are what grows, one edit set per check per file.
			cached.retainSources(passSources(files, active));
			final groups: Array<RuleEdits> = collectFileLintEdits(entry.source, fileViolations, checks, cached, index, said, reach);
			if (contributedEdits(groups).length == 0) {
				ledgerFileLintEdits(ledger, groups, passes == 1, checks);
				continue;
			}
			var settled: Null<{ text: String, rewrites: Null<Int> }> = null;
			switch CanonicalEdit.canonicalize(
				entry.source, contributedEdits(groups), false, cached, optsByFile[entry.file], contributedCarried(groups)
			) {
				case Ok(text, rewrites):
					settled = { text: text, rewrites: rewrites };
				case Err(message):
					// PER-EDIT, not per-FILE. The gate round-trips the whole spliced file, so one
					// check's un-writable fix used to discard every other check's edits for this
					// file — on every pass, since each pass recomputes the same set and is refused
					// again: one refused edit set (`modifier-order` reordering across a `/*inline*/`,
					// `cond-region-merge` emitting text that does not re-parse) cost every landable
					// edit from every other rule in the file. The salvage runs ONLY here, so a file
					// nothing refuses pays exactly the one round trip it always did.
					final blamed: Array<String> = [];
					settled = salvageFileLintEdits(
						entry.source, groups, message, cached, optsByFile[entry.file], blamed,
						findingSplitter(entry.source, checks, cached, index, said, reach)
					);
					// EVERY pass, not just the first: `noted` already dedupes per file, so the
					// `passes == 1` this used to also carry bought nothing and cost the one place a
					// slot emptied BETWEEN two checks can land — a per-check look cannot see that
					// pair, so this backstop is its only report, and it was muted exactly where the
					// backstop is the whole point. It is also what the run summary counts as
					// `N file(s) skipped`, so a later-pass refusal used to leave the file unwritten
					// AND uncounted (`skippedTail` says `partly fixed first, then refused` when the
					// salvage did land the rest).
					if (!noted.contains(entry.file)) {
						CliIo.stderr('apq lint --fix: ${entry.file}: ${blamed.length == 0 ? message : blamed.join('; ')}\n');
						noted.push(entry.file);
					}
			}
			// AFTER the gate, never during collection: a check whose edits the writer refuses achieved
			// nothing, and counting them as `edits` there claimed the rule had fixed those findings.
			ledgerFileLintEdits(ledger, groups, passes == 1, checks);
			if (settled != null) {
				final base: String = entry.source;
				final landed: Int = commitLintPassFile(entry, groups, settled, notedRewrites, changedFiles, nextActive);
				LintFixSafeTrail.noteLanded(trail, entry.file, base, groups, landed);
				countEdits(editsOf, entry.file, landed);
				fixedDelta += landed;
			}
		}
		writeAmbientSources(nextActive, cached, baselineBeforeCreate);
		Linter.sayConfigNotes(activeScopeChecks.concat(fullScopeChecks), ruleNotes, said, CliIo.stderr);
		return { nextActive: nextActive, fixedDelta: fixedDelta };
	}

	/**
	 * Commit every cross-file `rename` this pass. Renames that share a target file are grouped into
	 * one component and committed together: the component's per-file edits are unioned (distinct
	 * fields → pairwise-disjoint spans) and each file canonicalized once — all files or none, so any
	 * one file's canonicalization failure reverts the whole component. Components touch disjoint
	 * files, so every commit-able one lands in this pass (no serialisation across passes). A
	 * committed file is written back into `files` and marked touched / changed / active. Returns the
	 * number of edits applied.
	 */
	private static function applyCrossFileRenames(
		renames: Array<Array<CrossFileEdits>>, files: Array<{ file: String, source: String }>, optsByFile: Map<String, Null<String>>,
		cached: GrammarPlugin, touchedThisPass: Array<String>, changedFiles: Array<String>,
		nextActive: Array<{ file: String, source: String }>, coupled: Array<Array<String>>, created: Array<String>,
		beforeCreate: Null<() -> Void>, editsOf: Null<Map<String, Int>>, said: RunLedger, ruleOf: (Array<CrossFileEdits>) -> String
	): Int {
		var total: Int = 0;
		for (component in crossFileComponents(renames)) {
			final slices: Array<{ file: String, edits: Array<{ span: Span, text: String }> }> = [];
			final creates: Array<{ file: String, text: String }> = [];
			final removes: Array<String> = [];
			splitComponent(component, slices, creates, removes);
			// A component the staging seat refuses writes nothing, and a fix that vanishes without a word reads as "no
			// finding" — so each refusal is said once per run, with the rule, the file and the reason.
			final ruleIds: Array<String> = Arrays.distinct(component.map(ruleOf));
			final rules: String = ruleIds.join(', ');
			final refuse: (String, String) -> Void = (file, reason) -> if (said.first('cross-file-refused', '$rules\n$file\n$reason'))
				CliIo.stderr('apq lint --fix: cross-file fix ($rules) not written, $file: $reason\n');
			if (!removesHold(removes, slices, creates, files)) {
				refuse(removes.join(', '), 'a file it removes is not held by this run, or another slice of the fix writes it');
				continue;
			}
			final clash: Null<String> = overlappingFile(slices);
			if (clash != null) {
				CliIo.stderr('apq lint --fix: two cross-file fixes edit one span of $clash — their component is skipped this pass\n');
				continue;
			}
			// Validated BEFORE anything is edited, and refused when the path is already there: the
			// removals a hoisting fix makes only compile beside the file it creates, so the create is
			// the half that must be known good first.
			final made: Null<Array<{ file: String, source: String }>> = CanonicalEdit.stageCrossFileCreates(
				creates, file -> fileSourceOf(files, file) != null || ConfigFinder.fileExists(file),
				(file, text) -> NewFile.createRaw(text, cached, CliArgs.discoverFormatConfig(file, said)), refuse
			);
			if (made == null) continue;
			// Re-bound: strict null-safety does not carry a narrowed local into a comprehension.
			final createdNow: Array<{ file: String, source: String }> = made;
			// A component that only deletes stages no edit, which the staging seat reads as nothing to commit.
			final staged: Null<Array<{ file: String, source: String }>> = slices.length == 0 && removes.length > 0
				? []
				: CanonicalEdit.stageCrossFileRename(
					slices, file -> fileSourceOf(files, file),
					(file, source, edits) -> CanonicalEdit.canonicalize(source, edits, false, cached, optsByFile[file]), refuse
				);
			if (staged == null) continue;
			// On DISK inside the pass, not with the wave at the end, because an ambient source is read
			// from disk by the very resolution the next pass runs — a file this pass created and only
			// held in memory would leave every later pass answering from the chain that was.
			if (createdNow.length + removes.length > 0 && beforeCreate != null) beforeCreate();
			commitCreates(createdNow, files, optsByFile, created, touchedThisPass, changedFiles, nextActive, said);
			final removed: Array<String> = commitRemoves(removes, files, touchedThisPass, changedFiles, nextActive, editsOf);
			commitStaged(staged, files, touchedThisPass, changedFiles, nextActive);
			// A component is committed whole, so the safe-pass revert must roll it back whole:
			// reverting half a rename leaves the tree worse off than reverting all of it, and
			// reverting the removals without the created file leaves a tree that does not compile.
			final unit: Array<String> = createdNow.map(m -> m.file).concat(removed).concat(staged.map(s -> s.file));
			if (unit.length > 1) coupled.push(unit);
			for (m in createdNow) countEdits(editsOf, m.file, 1);
			for (slice in slices) countEdits(editsOf, slice.file, slice.edits.length);
			total += createdNow.length + removed.length;
			for (slice in slices) total += slice.edits.length;
		}
		return total;
	}

	/**
	 * Split one component's slices into the per-file EDIT sets (unioned, since distinct slices of one
	 * component touch distinct spans), the whole-file CREATES and the whole-file REMOVES. A create or a
	 * remove carries no edits, so neither meets an edit in one slice; a path named twice is taken once.
	 */
	private static function splitComponent(
		component: Array<Array<CrossFileEdits>>, slices: Array<{ file: String, edits: Array<{ span: Span, text: String }> }>,
		creates: Array<{ file: String, text: String }>, removes: Array<String>
	): Void {
		final byFile: Map<String, Array<{ span: Span, text: String }>> = [];
		for (rename in component) for (slice in rename) {
			final whole: Null<String> = slice.create;
			if (whole != null) {
				if (!creates.exists(c -> c.file == slice.file)) creates.push({ file: slice.file, text: whole });
				continue;
			}
			if (slice.remove == true) {
				if (!removes.contains(slice.file)) removes.push(slice.file);
				continue;
			}
			var edits: Null<Array<{ span: Span, text: String }>> = byFile[slice.file];
			if (edits == null) {
				edits = [];
				byFile[slice.file] = edits;
				slices.push({ file: slice.file, edits: edits });
			}
			for (e in slice.edits) edits.push(e);
		}
	}

	/**
	 * Whether every path a component removes is a file the run HOLDS and no other slice of the component
	 * writes: an edit or a create beside a delete of the same path is a component that contradicts itself.
	 */
	private static function removesHold(
		removes: Array<String>, slices: Array<{ file: String, edits: Array<{ span: Span, text: String }> }>,
		creates: Array<{ file: String, text: String }>, files: Array<{ file: String, source: String }>
	): Bool {
		return removes.foreach(
			path -> fileSourceOf(files, path) != null && !slices.exists(s -> s.file == path) && !creates.exists(c -> c.file == path)
		);
	}

	/**
	 * The first file two of a component's edits overlap in, or null. The edits of one file come from every
	 * slice of the component — several rules' — and `CanonicalEdit.applyEdits` trusts them not to overlap, so a
	 * whole-file edit beside a rename would silently swallow the rename. Two edits starting at one offset
	 * overlap too, since which goes first is then nobody's decision — an identical pair included, since both would be applied.
	 */
	private static function overlappingFile(slices: Array<{ file: String, edits: Array<{ span: Span, text: String }> }>): Null<String> {
		for (slice in slices) {
			final sorted: Array<FixEdit> = slice.edits.copy();
			sorted.sort((a, b) -> a.span.from != b.span.from ? a.span.from - b.span.from : a.span.to - b.span.to);
			for (i in 1...sorted.length) {
				final prev: Span = sorted[i - 1].span;
				final next: Span = sorted[i].span;
				final start: Int = next.from;
				if (start < prev.to || start == prev.from) return slice.file;
			}
		}
		return null;
	}

	/**
	 * Write each staged create to disk and enrol it in the run: an ordinary member of `files` from
	 * here on, active next pass, and listed in `created` so the safe-pass revert DELETES it instead
	 * of restoring bytes it never had.
	 */
	private static function commitCreates(
		made: Array<{ file: String, source: String }>, files: Array<{ file: String, source: String }>,
		optsByFile: Map<String, Null<String>>, created: Array<String>, touchedThisPass: Array<String>, changedFiles: Array<String>,
		nextActive: Array<{ file: String, source: String }>, said: RunLedger
	): Void {
		for (m in made) {
			CliIo.writeFile(m.file, m.source);
			files.push(m);
			optsByFile[m.file] = CliArgs.discoverFormatConfig(m.file, said);
			created.push(m.file);
			if (!touchedThisPass.contains(m.file)) touchedThisPass.push(m.file);
			if (!changedFiles.contains(m.file)) changedFiles.push(m.file);
			if (!containsFile(nextActive, m.file)) nextActive.push(m);
		}
	}

	/**
	 * Delete each file a slice removes and drop it from the run, answering the paths that went. A path the
	 * run started with and no longer holds is one it DELETED, so the safe-pass revert finds it by the
	 * snapshot alone and writes those bytes back. A path the filesystem refuses to delete stays held.
	 */
	private static function commitRemoves(
		removes: Array<String>, files: Array<{ file: String, source: String }>, touchedThisPass: Array<String>, changedFiles: Array<String>,
		nextActive: Array<{ file: String, source: String }>, editsOf: Null<Map<String, Int>>
	): Array<String> {
		final removed: Array<String> = [];
		for (path in removes) if (CliIo.deletePath(path)) {
			final held: Null<{ file: String, source: String }> = files.find(entry -> entry.file == path);
			if (held != null) files.remove(held);
			final queued: Null<{ file: String, source: String }> = nextActive.find(entry -> entry.file == path);
			if (queued != null) nextActive.remove(queued);
			touchedThisPass.pushUnique(path);
			changedFiles.pushUnique(path);
			countEdits(editsOf, path, 1);
			removed.push(path);
		}
		return removed;
	}

	/** Take each staged rewrite into the run: its file's source, and the pass's touched, changed and next-active sets. */
	private static function commitStaged(
		staged: Array<{ file: String, source: String }>, files: Array<{ file: String, source: String }>, touchedThisPass: Array<String>,
		changedFiles: Array<String>, nextActive: Array<{ file: String, source: String }>
	): Void {
		for (s in staged) for (entry in files) if (entry.file == s.file) {
			entry.source = s.source;
			if (!touchedThisPass.contains(s.file)) touchedThisPass.push(s.file);
			if (!changedFiles.contains(s.file)) changedFiles.push(s.file);
			if (!containsFile(nextActive, s.file)) nextActive.push(entry);
			break;
		}
	}

	/**
	 * Put every AMBIENT source this pass rewrote on disk now, as a created one already is: the next pass
	 * resolves the chain from disk, and a rewrite held in memory only would answer every later pass from
	 * statements the source no longer carries. The safe-pass revert restores them from the snapshot.
	 */
	private static function writeAmbientSources(
		changed: Array<{ file: String, source: String }>, plugin: CachingGrammarPlugin, beforeWrite: Null<() -> Void>
	): Void {
		final ambient: Array<{ path: String, content: String }> = [
			for (entry in changed) if (plugin.ambientImportGovernedFiles(entry.file) != null) { path: entry.file, content: entry.source }
		];
		if (ambient.length == 0) return;
		if (beforeWrite != null) beforeWrite();
		CliIo.writeFiles(ambient);
	}

	/**
	 * Partition `renames` into connected components — two renames join when they share any target
	 * file — via union-find. Different components touch disjoint files, so each can be committed
	 * independently and atomically in the same pass. Preserves discovery order within and across
	 * components.
	 */
	private static function crossFileComponents(renames: Array<Array<CrossFileEdits>>): Array<Array<Array<CrossFileEdits>>> {
		final n: Int = renames.length;
		final parent: Array<Int> = [ for (i in 0...n) i ];
		function find(x: Int): Int {
			var r: Int = x;
			while (parent[r] != r) r = parent[r];
			while (parent[x] != r) {
				final next: Int = parent[x];
				parent[x] = r;
				x = next;
			}
			return r;
		}
		final fileOwner: Map<String, Int> = [];
		for (i in 0...n) for (slice in renames[i]) {
			final owner: Null<Int> = fileOwner[slice.file];
			if (owner == null) {
				fileOwner[slice.file] = i;
			} else {
				final ra: Int = find(i);
				final rb: Int = find(owner);
				if (ra != rb) parent[ra] = rb;
			}
		}
		final groups: Map<Int, Array<Array<CrossFileEdits>>> = [];
		final out: Array<Array<Array<CrossFileEdits>>> = [];
		for (i in 0...n) {
			final root: Int = find(i);
			var g: Null<Array<Array<CrossFileEdits>>> = groups[root];
			if (g == null) {
				g = [];
				groups[root] = g;
				out.push(g);
			}
			g.push(renames[i]);
		}
		return out;
	}

	/** The in-memory source of `name` in `files`, or null when absent. */
	private static function fileSourceOf(files: Array<{ file: String, source: String }>, name: String): Null<String> {
		for (entry in files) if (entry.file == name) return entry.source;
		return null;
	}

	/** Whether `list` already holds an entry for `name`. */
	private static function containsFile(list: Array<{ file: String, source: String }>, name: String): Bool {
		return list.exists(e -> e.file == name);
	}

	/**
	 * Ask every check for its fix edits over one file's violations, returning ONE GROUP PER CHECK
	 * (one per FINDING for a check a guard refused, so the refusal costs only the finding it names) —
	 * the edits, the findings they answer, whether an earlier check this pass already claimed an
	 * overlapping region, and the sentence of any gate that refused them.
	 *
	 * Grouped rather than flattened because the writer-emit gate's verdict is per FILE: without the
	 * attribution the driver could neither say which check's edits it would not write nor keep the
	 * others. `contributedEdits` flattens the survivors into the disjoint set the gate is handed.
	 */
	public static function collectFileLintEdits(
		source: String, fileViolations: Array<Violation>, checks: Array<Check>, cached: GrammarPlugin, index: SymbolIndex, said: RunLedger,
		?reach: ImportReach
	): Array<RuleEdits> {
		final groups: Array<RuleEdits> = [];
		final edits: Array<{ span: Span, text: String }> = [];
		function accept(group: RuleEdits): Void {
			if (contributes(group)) for (e in group.edits) edits.push(e);
			groups.push(group);
		}
		for (check in checks) {
			final own: Array<Violation> = fileViolations.filter(v -> v.rule == check.id());
			if (own.length == 0) continue;
			final whole: RuleEdits = ruleEditsFor(check, source, own, cached, index, edits, said, reach);
			// A guard refusal is a fact about SOME of the check's edits, and one finding's
			// emptied slot used to cost the check every other finding in the file. Re-asked one
			// finding at a time, so only the finding the guard names is refused — the same
			// per-finding split `salvageFileLintEdits` makes for a writer refusal, and sound for
			// the same reason (see `findingSplitter`).
			if (whole.refusal == null || own.length < 2)
				accept(whole)
			else
				for (v in own) accept(ruleEditsFor(check, source, [v], cached, index, edits, said, reach));
		}
		return groups;
	}

	/**
	 * One check's group over `own`: its edits, the carry they declare, the guard sentence that refused
	 * them, and whether they overlap an edit already in `accepted`.
	 */
	private static function ruleEditsFor(
		check: Check, source: String, own: Array<Violation>, cached: GrammarPlugin, index: SymbolIndex,
		accepted: Array<{ span: Span, text: String }>, said: RunLedger, ?reach: ImportReach
	): RuleEdits {
		// A `CarryingFix` is asked ONCE, through the richer seam, and its `fix` is the pure
		// projection of what comes back — asking both would run the same analysis twice and let
		// the two answers disagree, which is exactly what that interface's contract forbids.
		final asked: Array<Violation> = NarrowingGate.fixable(own, cached);
		final carrying: Array<CarryingEdit> = check is CarryingFix
			? (cast check: CarryingFix).fixCarrying(source, asked, cached, index) : [];
		final checkEdits: Array<{ span: Span, text: String }> = if (asked.length == 0)
			[]
		else if (check is CarryingFix)
			carrying.map(edit -> { span: edit.span, text: edit.text })
		else if (check is NotedFix)
			askNoted(cast check, check.id(), source, asked, cached, index, said)
		else
			check.fix(source, asked, cached, index);
		// The guard runs BEFORE the ledger, because the ledger's subject is what the check
		// ACHIEVED and a refused edit set achieves nothing. Counting it as `edits` claimed the rule
		// had fixed these findings, so the run reported no decline for them at all — and the one
		// sentence anyone had about why, the guard's own message, was computed right here and
		// thrown away against `null`. A refusal is now the row's verdict, in the guard's words.
		//
		// It also now runs for an edit set the overlap test below would have short-circuited past.
		// That is the point: an overlap is temporary and the deferred check fires cleanly next
		// pass, while a gate refusal is a standing fact about those edits, so recording the
		// refusal rather than "1 edit produced" is the truer of the two readings.
		final refused: Null<String> = checkEdits.length > 0
			? BodySlotGuard.emptiedSlot(source, checkEdits, cached)
				?? DefiniteAssignmentGuard.unassignedRead(source, checkEdits, cached)
				?? reach?.unreached(own[0].file, source, checkEdits, cached)
			: null;
		// Accept a check's edits only when none overlaps an edit already accepted from
		// an earlier check this pass — applying a subset would break an atomic fix
		// (e.g. unused-parameter's signature edit without its call-site arg edit, when
		// prefer-ternary-return rewrites the enclosing region). A deferred check fires
		// cleanly on the next fixed-point pass.
		// Drop a check's edits when they would empty a brace-less construct's body slot,
		// the same way an overlap does. `canonicalize` refuses the same shape for the whole
		// file; that stays the backstop for a slot two checks empty between them, which no
		// per-check look can see — and `salvageFileLintEdits` asks it per check when it fires.
		return {
			rule: check.id(),
			findings: own,
			edits: checkEdits,
			// Only a NON-EMPTY carry is worth passing on: an edit that quotes nothing cannot have
			// moved anything across it, and the guard's first test is the array length.
			carried: [ for (edit in carrying) if (edit.carried.length > 0) { edit: edit.span, spans: edit.carried } ],
			overlapped: checkEdits.length > 0 && refused == null && CanonicalEdit.editsOverlapAny(checkEdits, accepted),
			refusal: refused
		};
	}

	/**
	 * Re-ask a refused group's check ONE FINDING at a time: the splitter `salvageFileLintEdits` takes,
	 * over this file's `source`.
	 *
	 * Sound without any new contract, because the one it leans on is already load-bearing: `--range`
	 * hands `Check.fix` an arbitrary subset of a file's findings, so every check's answer for ONE
	 * finding is an edit set that stands on its own — inseparable edits (a signature and its call
	 * sites, an `import` and the rewrite needing it) belong to one finding and travel inside it. What
	 * the split can NOT do is separate the edits OF one finding, and it does not try: a single finding
	 * the gate refuses is refused whole. A rule this cannot find (none of `checks` answers to it)
	 * splits into nothing, which leaves the group refused whole, as before the split existed.
	 */
	public static function findingSplitter(
		source: String, checks: Array<Check>, cached: GrammarPlugin, index: SymbolIndex, said: RunLedger, ?reach: ImportReach
	): (RuleEdits) -> Array<RuleEdits> {
		return group -> {
			final check: Null<Check> = checks.find(c -> c.id() == group.rule);
			return check == null ? [] : [ for (v in group.findings) ruleEditsFor(check, source, [v], cached, index, [], said, reach) ];
		};
	}

	/**
	 * Write one file's settled text back into the in-memory set and mark it for the next pass,
	 * answering how many edits that commits. Split out of `applyLintPass` to keep that function
	 * under the complexity budget.
	 */
	private static function commitLintPassFile(
		entry: { file: String, source: String }, groups: Array<RuleEdits>, settled: { text: String, rewrites: Null<Int> },
		notedRewrites: Array<String>, changedFiles: Array<String>, nextActive: Array<{ file: String, source: String }>
	): Int {
		// `notedRewrites`, NOT `noted`: --fix runs several passes and a writer that needs two rewrites
		// on a file needs them on every pass that touches it, so the note needs a dedupe set — but
		// `noted` is the SKIPPED-file set the run summary counts, and a file that merely tripped this
		// note was fixed.
		if (FormatFixedPoint.rewritesNote(settled.rewrites) != null && !notedRewrites.contains(entry.file)) {
			CliEdit.warnRewrites('lint --fix', entry.file, settled.rewrites);
			notedRewrites.push(entry.file);
		}
		if (settled.text == entry.source) return 0;
		entry.source = settled.text;
		if (!changedFiles.contains(entry.file)) changedFiles.push(entry.file);
		nextActive.push(entry);
		return contributedEdits(groups).length;
	}

	/** Whether `group`'s edits reach the file's edit set: the check answered, no gate refused it, no earlier check overlapped it. */
	public static inline function contributes(group: RuleEdits): Bool {
		return group.edits.length > 0 && group.refusal == null && !group.overlapped;
	}

	/** The disjoint edit set `groups` currently contribute, in check order — recomputed, so a refusal recorded later shrinks it. */
	public static function contributedEdits(groups: Array<RuleEdits>): Array<FixEdit> {
		return CanonicalEdit.dropContainedEdits([ for (group in groups) if (contributes(group)) for (e in group.edits) e ]);
	}

	/**
	 * The VERBATIM CARRY declarations of the same groups `contributedEdits` returns edits for.
	 * Unfiltered by `dropContainedEdits` on purpose: the guard looks each declaration up by its
	 * edit's span and skips one whose edit is not in the set, so a contained edit's declaration
	 * costs a lookup rather than needing a second span filter to stay in step.
	 */
	public static function contributedCarried(groups: Array<RuleEdits>): Array<CarriedEdit> {
		return [ for (group in groups) if (contributes(group)) for (declared in group.carried) declared ];
	}

	/**
	 * Re-ask the writer-emit gate one CHECK at a time after it refused the file's whole edit set:
	 * returns the canonicalized text of the largest subset that survives (null when none does), and
	 * names each refused rule in `blamed`.
	 *
	 * `RefactorSupport.canonicalize` round-trips the whole spliced file, so its verdict is per FILE
	 * and one check's un-writable fix cost every other check's work on that file, every pass.
	 *
	 * A source the writer cannot round-trip AT ALL is told apart FIRST, by asking the gate with an
	 * EMPTY edit set: no subset of edits changes that answer, so there is nothing to bisect and every
	 * contributing group takes the file-level sentence. That case is the bulk of it — the same
	 * files `apq fmt --write` refuses — which is why "the rule proposed what the writer refuses"
	 * explains almost none of this defect.
	 *
	 * The granularity is the CHECK first, then the FINDING, never the bare edit: splitting one check's set by edit would apply a
	 * signature edit without its call-site edits, while one finding's edits are atomic by the `--range` contract (`findingSplitter`). A
	 * refused group of two or more findings is re-asked through `split` a finding at a time and each part judged on its own, so one
	 * refused finding costs only itself; without `split` (or for a single finding) the group is refused whole. Greedy in check order, so
	 * the surviving set is MAXIMAL rather than maximum (checks whose pairs A+B and A+C are refused
	 * while B+C is fine keep A and blame both others), and a refusal caused by the COMBINATION of two
	 * checks is charged to the later one — the same first-come rule the overlap test applies.
	 */
	public static function salvageFileLintEdits(
		source: String, groups: Array<RuleEdits>, message: String, cached: GrammarPlugin, optsJson: Null<String>, blamed: Array<String>,
		?split: (RuleEdits) -> Array<RuleEdits>
	): Null<{ text: String, rewrites: Null<Int> }> {
		switch CanonicalEdit.canonicalize(source, [], false, cached, optsJson) {
			case Ok(_, _):
			case Err(_):
				// The loop's OWN predicate, never `contributes` — that one excludes an OVERLAPPED
				// group, and on this arm nothing is ever written, so such a group's edits did not land
				// either. Read through `contributes` it got no refusal row and the ledger then credited
				// it with edits on a run that wrote nothing. This arm is the common path, not the
				// corner.
				for (group in groups) if (group.edits.length > 0 && group.refusal == null) group.refusal = message;
				return null;
		}
		// Overlap is RE-DERIVED on the bisect arm against the SURVIVING set, never read off the collection pass. A
		// group deferred because it overlapped one the gate then REFUSES would otherwise never be
		// offered at all — and every pass recomputes the same state, so its edits would be lost for
		// ever: the very defect this salvage exists to close, one level down. Without the
		// re-derivation a `redundant-parens` edit inside the region a refused
		// `prefer-if-expression-assignment` fix covered stayed unwritten across every pass, and the run
		// blamed only the rule that was actually refused.
		final kept: Array<RuleEdits> = [];
		final keptEdits: Array<{ span: Span, text: String }> = [];
		var settled: Null<{ text: String, rewrites: Null<Int> }> = null;
		// The parts a split put in, so their blame lines can name the SITE: a whole group's rule id is the
		// whole answer to "which", a part's is not, since its siblings may have landed.
		final parts: Array<RuleEdits> = [];
		// An index walk, not a `for`: a refused group is REPLACED in `groups` by its per-finding parts,
		// which the walk then offers next. In place, because `groups` is what the ledger reads after
		// this returns, and a part a finding was refused in is that finding's row.
		var i: Int = 0;
		while (i < groups.length) {
			final group: RuleEdits = groups[i++];
			if (group.edits.length == 0 || group.refusal != null) continue;
			if (CanonicalEdit.editsOverlapAny(group.edits, keptEdits)) {
				group.overlapped = true;
				continue;
			}
			group.overlapped = false;
			kept.push(group);
			switch CanonicalEdit.canonicalize(source, contributedEdits(kept), false, cached, optsJson, contributedCarried(kept)) {
				case Ok(text, rewrites):
					settled = { text: text, rewrites: rewrites };
					for (e in group.edits) keptEdits.push(e);
				case Err(why):
					kept.pop();
					// One refused FINDING no longer costs the rule's others in this file: the group is
					// re-asked a finding at a time and each part takes its own verdict. Only a group of
					// two or more findings splits, and every part holds ONE, so a part never splits again.
					final pieces: Array<RuleEdits> = split == null || group.findings.length < 2 ? [] : split(group);
					if (pieces.length > 1) {
						groups.splice(--i, 1);
						for (k in 0...pieces.length) groups.insert(i + k, pieces[k]);
						for (part in pieces) parts.push(part);
						continue;
					}
					group.refusal = why;
					blamed.push('${group.rule}${parts.contains(group) ? findingAt(source, group) : ''}: $why');
			}
		}
		return settled;
	}

	/**
	 * ` at <line>:<col>` naming a ONE-finding group's site in a blame line, or nothing for a whole
	 * group, whose rule id is the whole answer to "which".
	 */
	private static function findingAt(source: String, group: RuleEdits): String {
		if (group.findings.length != 1) return '';
		final at: Null<Span> = group.findings[0].span;
		if (at == null) return '';
		final pos: Position = at.lineCol(source);
		return ' at ${pos.line}:${pos.col}';
	}

	/**
	 * Fold one file's per-check outcomes into the run's fix ledger, AFTER the writer-emit gate has
	 * answered.
	 *
	 * The ONE place in the tool that knows what a check answered for a given set of its own findings,
	 * and now also whether the driver could write it: "no edit came back" and "the edits were refused"
	 * are both facts only this path holds, and every reading of them downstream was a guess. An
	 * OVERLAPPED group still counts its edits, deliberately: on the paths where the file IS written an
	 * overlap is temporary — the salvage re-derives it against the survivors, so a check deferred
	 * behind a refused one is offered in the same pass and one deferred behind a WRITTEN one fires on
	 * the next. Where nothing is written at all (a source the writer cannot round-trip) the salvage
	 * gives every group that produced edits the file-level refusal instead, so none of them reaches
	 * this row claiming an edit.
	 */
	public static function ledgerFileLintEdits(
		ledger: Map<String, RuleFixOutcome>, groups: Array<RuleEdits>, countDeclines: Bool, checks: Array<Check>
	): Void {
		for (group in groups) {
			final check: Null<Check> = checks.find(c -> c.id() == group.rule);
			final arm: Null<RiskyArm> = check is RiskyArm ? cast check : null;
			final handedOff: Array<Violation> = arm == null
				? [] : arm.riskyArmFindings(group.findings).concat(arm.riskyCrossFileFindings(group.findings));
			noteFixOutcome(
				ledger, group.rule, group.findings, group.refusal == null ? group.edits.length : 0, countDeclines, handedOff, group.refusal
			);
		}
	}

	/**
	 * `rule`'s ledger row, created empty on first sight. Every writer goes through here so a
	 * rule that reports before it is ever asked for a fix (and one asked before it reports,
	 * on a later pass) share one row instead of racing to create two.
	 */
	public static function ledgerFor(ledger: Map<String, RuleFixOutcome>, rule: String): RuleFixOutcome {
		final found: Null<RuleFixOutcome> = ledger[rule];
		if (found != null) return found;
		final created: RuleFixOutcome = {
			reported: 0,
			declined: 0,
			edits: 0,
			reasons: [],
			refusals: [],
			handedOff: 0,
			handedOffReasons: []
		};
		ledger[rule] = created;
		return created;
	}

	/**
	 * Record what `rule`'s `Check.fix` answered for `own` — `editCount` edits for those findings.
	 *
	 * `edits` accumulates on EVERY pass: one edit anywhere is proof the rule HAS an autofix, and
	 * that single bit is what two slices got wrong by reading `fixed 0 issue(s)`. `declined` is
	 * counted only when `countDeclines` (the first pass), so it stays comparable with `reported`
	 * — a later pass re-reports whatever an earlier edit exposed, and summing those would count
	 * one finding several times.
	 *
	 * The REASON is never invented here, but it has two sources. Normally it is whatever the check
	 * itself wrote on its own findings (`Violation.declineReason`); when the writer-emit gate REFUSED
	 * the check's edits, `refusal` carries the gate's own sentence and stands for all of them — the
	 * check answered, the driver threw the answer away, and the driver is the only one that can say
	 * so. A rule that says nothing either way leaves it null and the ledger reports only what it
	 * observed.
	 */
	private static function noteFixOutcome(
		ledger: Map<String, RuleFixOutcome>, rule: String, own: Array<Violation>, editCount: Int, countDeclines: Bool,
		handedOff: Array<Violation>, ?refusal: String
	): Void {
		final entry: RuleFixOutcome = ledgerFor(ledger, rule);
		entry.edits += editCount;
		if (editCount != 0) {
			notePartialDeclines(entry, own, countDeclines, handedOff);
			return;
		}
		// EVERY pass, and counted in EDIT SETS rather than findings — the whole point of it having a
		// list of its own. A gate refusal is not a re-report of what an earlier edit exposed, it is a
		// standing fact about these edits and the only sentence anyone gets about why the fix
		// vanished; `declined` cannot carry it, because `declined` has to stay a FIRST-pass count to
		// stay comparable with `reported`, and the same findings come back refused every later pass.
		// A refusal first landing on pass 2 used to reach no report at all.
		if (refusal != null) bumpReason(entry.refusals, refusal, 1);
		if (!countDeclines) return;
		entry.declined += own.length;
		// Counted over exactly the findings `declined` counts, so the two numbers are comparable:
		// a reason total BELOW `declined` says the check spoke for some of them and not the rest,
		// which is a fact about the check, not an artefact of where the counting happened.
		for (v in own) {
			final reason: Null<String> = refusal ?? v.declineReason;
			if (reason != null) bumpReason(entry.reasons, reason, 1);
			if (handedOff.contains(v)) noteHandOff(entry, reason);
		}
	}

	/**
	 * Record that one finding `declined` just counted was a hand-off — the safe arm of a `RiskyArm` rule leaving it to the
	 * risky arm, under `reason` (null when it said nothing) — so `LintFixVerify.ledgerRiskyTallies` can take exactly that
	 * share back out once the risky arm answers for the finding itself.
	 */
	private static function noteHandOff(entry: RuleFixOutcome, reason: Null<String>): Void {
		entry.handedOff++;
		if (reason != null) bumpReason(entry.handedOffReasons, reason, 1);
	}

	/**
	 * Count the findings a check declined in a call that DID return edits — the ones it fixed some
	 * of and refused the rest of.
	 *
	 * The ledger read a non-empty edit list as "this rule answered", and every finding in the same
	 * call that it had refused went unmentioned: no `declined` count, no reason, no row — a
	 * `member-order` container whose reorder was refused while its BLANK-LINE fix landed made the
	 * rule's edit count for that file non-zero, and the refusal disappeared.
	 *
	 * Only a finding the check itself SPOKE for is counted here. A silent one cannot be: the call
	 * returned edits, so "no edit for this finding" is not derivable from the edit list — a check is
	 * free to fix three findings with one span. `Violation.declineReason` is the only evidence that
	 * a specific finding was refused, which is exactly what makes writing it the check's job.
	 */
	private static function notePartialDeclines(
		entry: RuleFixOutcome, own: Array<Violation>, countDeclines: Bool, handedOff: Array<Violation>
	): Void {
		if (!countDeclines) return;
		for (v in own) {
			final reason: Null<String> = v.declineReason;
			if (reason == null) continue;
			entry.declined++;
			bumpReason(entry.reasons, reason, 1);
			if (handedOff.contains(v)) noteHandOff(entry, reason);
		}
	}

	/**
	 * Add `count` to `list`'s row for `text`, creating it on first sight.
	 *
	 * The shape BOTH sentence lists share (`reasons`, `refusals`): one row per distinct sentence with
	 * the number of things that carried it, never one sentence per rule. What that number counts is the
	 * caller's to say — findings for `reasons`, refused edit sets for `refusals`.
	 */
	public static function bumpReason(list: Array<{ text: String, count: Int }>, text: String, count: Int): Void {
		final seen: Null<{ text: String, count: Int }> = list.find(r -> r.text == text);
		if (seen == null)
			list.push({ text: text, count: count })
		else
			seen.count += count;
	}

	/**
	 * Print the sentence of each exclusion whose configuration and cause `named` does not already hold, and record that identity.
	 *
	 * Every phase that judges measures its own baseline, so one broken build is reported by each of
	 * them — and a phase that shrinks to the green subset in silence reads as covering every build,
	 * which is why none of them may stay quiet. Once per (configuration, cause), never per sentence: a red build's sentence
	 * quotes an error line whose number moves when a safe fix edits the lines above it, and the reader needs to learn that their
	 * android target was dropped, not to read it twice with two line numbers. The first sentence wins. Uncapped, because the
	 * list is one line per configured build rather than per file.
	 */
	private static function nameExclusions(named: Array<String>, exclusions: Array<OracleExclusion>, oracle: OracleProvider): Void {
		for (exclusion in exclusions) {
			final key: String = oracle.exclusionKey(exclusion);
			if (named.contains(key)) continue;
			named.push(key);
			CliIo.stderr('apq lint --fix: compiler oracle ${exclusion.sentence}\n');
		}
	}

	/**
	 * Reconcile the safe pass against the compiler, given the verdict taken BEFORE its
	 * writes landed. `LintFixSafePass` owns every judgement; this seat owns the IO — the
	 * file sink that restores a file from `originalOf` (on disk and in `files`) and the
	 * oracle spawns the narrowing drives.
	 *
	 * A failing pass no longer costs the whole wave: `LintFixSafePass.narrow` reverts the
	 * files the compiler blames and keeps the rest, and when it can implicate nothing the run
	 * wrote, `LintFixSafePass.isolate` bisects the wave down to the files and rules the compiler
	 * rejects; only a wave that cannot be isolated is rolled back whole. Either way the tree ends
	 * on a build the oracle confirmed green, and the notice NAMES what went back; the caller
	 * goes on to its later phases (`settleRevert`).
	 *
	 * Split out of `applyLintFixes` to keep that function under the complexity budget.
	 */
	private static function reconcileSafePass(
		files: Array<{ file: String, source: String }>, changedFiles: Array<String>, originalOf: Map<String, String>,
		coupled: Array<Array<String>>, pre: Null<OracleBaseline>, oracle: OracleProvider, oracles: Array<OracleConfig>,
		created: Array<String>, trail: LintFixSafeTrail, rounds: OracleRounds
	): SafePassOutcome {
		if (pre == null || oracles.length == 0) return {
			reverted: false,
			revertedFiles: [],
			tail: '',
			notice: '',
			excluded: []
		};
		final measured: OracleBaseline = pre;
		final excluded: Array<OracleExclusion> = measured.excluded;
		// The net runs over the JUDGING configurations alone: one that was red before this run
		// wrote anything can detect no green-then-red transition, so including it would read the
		// pre-existing failure as damage the safe pass did — the same exclusion rule the two
		// verified phases take their baselines by.
		final judging: Array<OracleConfig> = measured.judging;
		final resolved: OracleOutcome = measured.verdict;
		// with `-v`: the risky phase's coverage probe (`OracleCoverage.probedOnce`) asks about exactly this tree next, and a
		// green `-v` compile answers it from the run's memo instead of compiling every configuration again
		final decision: SafePassDecision = LintFixSafePass.classify(
			resolved,
			LintFixSafePass.isConfirmed(resolved)
				? rounds.judge(SafePass, changedFiles.length, oracle.typecheckAll.bind(judging, true)) : null
		);
		final errors: String = switch decision {
			case Proceed: return {
				reverted: false,
				revertedFiles: [],
				tail: '',
				notice: '',
				excluded: excluded
			};
			case NoNet(tail): return {
				reverted: false,
				revertedFiles: [],
				tail: tail,
				notice: '',
				excluded: excluded
			};
			case Revert(text): text;
		};
		// ONE `writeFiles`, not a write per file. This is the ROLLBACK path, reached because the
		// tree already fails to typecheck, and a rollback that stops half way leaves precisely the
		// mixed state `writeFiles` exists to prevent — with no second chance, since the wave it was
		// undoing is what made the tree red.
		function restore(list: Array<String>): Void {
			final undo: Array<{ path: String, content: String }> = [];
			// A file with no bytes in `originalOf` did not exist when they were taken: this round CREATED it, so its
			// revert is a DELETE — and it leaves `files`, since the phases after this one judge what is on disk. Asked of
			// the snapshot, not of `created`: a file an EARLIER round created is in the follow-up round's snapshot and is
			// restored to those bytes, where deleting it would break every file that imports it. Taken after the writes,
			// so a failed write set leaves the tree as it was rather than half restored and half removed.
			final remove: Array<String> = [];
			for (entry in files) if (list.contains(entry.file)) {
				if (!originalOf.exists(entry.file)) {
					remove.push(entry.file);
					continue;
				}
				final original: String = originalOf[entry.file] ?? entry.source;
				entry.source = original;
				undo.push({ path: entry.file, content: original });
			}
			// The other half of the same question: a path the snapshot holds and the run no longer does was DELETED by
			// this round, so its revert writes the snapshot's bytes back and the file rejoins `files`.
			for (path in list) {
				final original: Null<String> = originalOf[path];
				if (original == null || files.exists(entry -> entry.file == path)) continue;
				files.push({ file: path, source: original });
				undo.push({ path: path, content: original });
			}
			CliIo.writeFiles(undo);
			for (path in remove) {
				CliIo.deletePath(path);
				created.remove(path);
				final gone: Null<{ file: String, source: String }> = files.find(entry -> entry.file == path);
				if (gone != null) files.remove(gone);
			}
		}
		// The round's own bytes, taken before `narrow` rolls any of them back: a bisection probes subsets of THEM.
		final fixedOf: Map<String, String> = sourceSnapshot(files);
		// What narrowing has rolled back so far: each of its rounds judges only the files still at the round's bytes.
		final narrowedBack: Array<String> = [];
		final narrowing: SafePassNarrowing = LintFixSafePass.isolate(
			LintFixSafePass.narrow(errors, changedFiles, coupled, (list: Array<String>) -> {
				narrowedBack.pushAllUnique(list);
				restore(list);
			}, () -> {
				final candidates: Int = changedFiles.count(file -> !narrowedBack.contains(file));
				return rounds.judge(SafePass, candidates, oracle.typecheckAll.bind(judging, false));
			}, LintFixSafePass.NARROW_ROUNDS),
			changedFiles, coupled, trail.seat(changedFiles, coupled, originalOf, fixedOf, judging, oracle, rounds), trail.probesLeft()
		);
		// Every arm settles the same way, because an isolation probe may have left any written file at a candidate the
		// oracle rejected: the files it blamed back whole, a split file at the text it kept, every other one at the round's
		// bytes — on disk and in the run, checked against the disk. Whatever went back is banned for the rest of the run.
		final culprits: Array<SafeCulprit> = switch narrowing {
			case Narrowed(blamed, _): blamed.map(trail.whole);
			case Bisected(cut, _): cut;
			case WholeWave(_): changedFiles.map(trail.whole);
		};
		trail.ban(culprits);
		final partialKept: Map<String, Int> = [
			for (culprit in culprits) if (culprit.kept != null) culprit.file => trail.keptEdits(culprit)
		];
		final reverted: Array<String> = LintFixSafeTrail.settle(culprits, changedFiles, files, originalOf, fixedOf, created, restore);
		final split: Int = partialKept.count();
		// Every arm ends on a tree the oracle confirmed green: `Narrowed` on its
		// last probe, `Bisected` on its confirm, `WholeWave` on the bytes the
		// pre-write verdict judged (`classify` reverts only after a green one). So the caller goes on to its later phases.
		return {
			reverted: true,
			revertedFiles: reverted,
			partialKept: partialKept,
			tail: ', safe-pass REVERTED ${reverted.length - split} file(s)${split > 0 ? ' and part of $split more' : ''} the compiler'
				+ ' rejected (their edits are not counted)',
			notice: LintFixSafePass.revertNotice(narrowing, changedFiles.length, errors),
			excluded: excluded
		};
	}

	/** Every file's current bytes, keyed by path - the baseline a later round measures its own writes against. */
	private static function sourceSnapshot(files: Array<{ file: String, source: String }>): Map<String, String> {
		final snapshot: Map<String, String> = [];
		for (entry in files) snapshot[entry.file] = entry.source;
		return snapshot;
	}

	/** The entries whose in-memory source has moved since `snapshot` was taken. */
	private static function changedSince(
		files: Array<{ file: String, source: String }>, snapshot: Map<String, String>
	): Array<{ file: String, source: String }> {
		return [ for (entry in files) if (entry.source != snapshot[entry.file]) entry ];
	}

	/** Every path `snapshot` holds that `files` no longer does — a file the run DELETED since the snapshot was taken. */
	private static function goneSince(files: Array<{ file: String, source: String }>, snapshot: Map<String, String>): Array<String> {
		return [ for (file in snapshot.keys()) if (!files.exists(entry -> entry.file == file)) file ];
	}

	/**
	 * Write `changed` to disk under the green-then-red net: typecheck BEFORE writing, write, typecheck
	 * again, and roll the wave back when a tree that was green turned red. Shared by the first safe
	 * round and by the follow-up round after the verified phases - both commit UNVERIFIED fixes over a
	 * tree the previous phase left green, so both owe the same insurance, and a second hand-written
	 * copy of this dance is exactly how one of them would come to lack it.
	 */
	private static function commitSafeWrites(
		files: Array<{ file: String, source: String }>, changed: Array<String>, originalOf: Map<String, String>,
		coupled: Array<Array<String>>, oracle: OracleProvider, oracles: Array<OracleConfig>, created: Array<String>,
		trail: LintFixSafeTrail, rounds: OracleRounds, ?pre: OracleBaseline
	): SafePassOutcome {
		// `pre` is the verdict a CREATING fix already forced before it wrote — reused rather than
		// re-measured, because the tree it describes is the one before this run touched anything and
		// the tree here is not.
		final baseline: Null<OracleBaseline> = pre ?? (oracles.length > 0 && changed.length > 0 ? oracle.judging(oracles) : null);
		// A created file is written again rather than skipped: a later pass may have EXTENDED it in
		// memory only, and the write is idempotent where it did not.
		CliIo.writeFiles([ for (entry in files) if (changed.contains(entry.file)) { path: entry.file, content: entry.source } ]);
		return reconcileSafePass(files, changed, originalOf, coupled, baseline, oracle, oracles, created, trail, rounds);
	}

	/**
	 * Re-enter the safe fixed-point loop over the files the VERIFIED phases rewrote.
	 *
	 * `verifyRiskyFixes` and `applyOracleAssistedFixes` both write after the safe loop has converged,
	 * so until this round existed every finding their edits EXPOSED was left in the tree by the run
	 * that created it: `--fix` printed a success line, and a byte-identical second invocation of the
	 * same command fixed more. The motivating pair is `prefer-inline` and `member-order` - marking a
	 * method `inline` moves it under the within-rank sub-order, and the loop that would have re-sorted
	 * it had already finished.
	 *
	 * `converge` is the caller's own loop, passed as a closure because it owns the run-wide counters;
	 * it takes the active set and answers how many fixes the round made. The net restores the bytes
	 * the VERIFIED phases left, never the ones the safe loop settled on - rolling back to the latter
	 * would undo an oracle-CONFIRMED risky fix as collateral for a follow-up edit that broke the
	 * build. A run with no oracle reaches here with nothing changed and returns at the first line.
	 */
	private static function followUpRound(
		files: Array<{ file: String, source: String }>, settledOf: Map<String, String>,
		converge: (Array<{ file: String, source: String }>) -> Int, coupled: Array<Array<String>>, changedFiles: Array<String>,
		oracle: OracleProvider, oracles: Array<OracleConfig>, created: Array<String>, editsOf: Map<String, Int>, trail: LintFixSafeTrail,
		rounds: OracleRounds
	): SafePassOutcome {
		final quiet: SafePassOutcome = {
			reverted: false,
			revertedFiles: [],
			tail: '',
			notice: '',
			excluded: []
		};
		final verifiedChanged: Array<{ file: String, source: String }> = changedSince(files, settledOf);
		if (verifiedChanged.length == 0) return quiet;
		final verifiedOf: Map<String, String> = sourceSnapshot(files);
		final fixed: Int = converge(verifiedChanged);
		// Over ALL files, not just `verifiedChanged`: a cross-file rename in this round commits slices
		// into files the verified phases never touched.
		final rewritten: Array<String> = changedSince(files, verifiedOf).map(entry -> entry.file).concat(goneSince(files, verifiedOf));
		if (rewritten.length == 0) return quiet;
		changedFiles.pushAllUnique(rewritten);
		final pass: SafePassOutcome = commitSafeWrites(files, rewritten, verifiedOf, coupled, oracle, oracles, created, trail, rounds);
		// What the round KEPT: a file its net reverted is back at the verified bytes, so neither it nor its edits are counted —
		// bar the edits a file the net only split kept.
		var kept: Int = fixed + splitKept(pass);
		for (file in pass.revertedFiles) kept -= editsOf[file] ?? 0;
		final keptFiles: Int = changedSince(files, verifiedOf).length + goneSince(files, verifiedOf).length;
		return {
			reverted: pass.reverted,
			revertedFiles: pass.revertedFiles,
			tail: '${pass.tail}, follow-up: $kept edit(s) in $keptFiles file(s) exposed by the verified phases',
			notice: pass.notice,
			excluded: pass.excluded
		};
	}

	/**
	 * The `--fix` half of `runLint`, split out so the fix path's own `--no-oracle` branch does not
	 * cost `runLint` complexity budget it has none of.
	 *
	 * `--no-oracle` means the compiler is not asked ANYTHING this run, in fix mode as much as in
	 * report mode. The flag used to be read only by the report path, so `--fix --no-oracle` still
	 * spawned the project-wide typecheck AND still silently reverted whole waves — an iteration
	 * loop could not see its own fixer's raw output, and the flag's own stderr note (report mode
	 * only) never appeared to contradict it. Handing `applyLintFixes` a null hxml is exactly
	 * "behave as if the project configured no compilerOracle": no safe-pass revert net, risky
	 * fixes stay report-only, oracle-assisted checks stay inert. That makes the flag more dangerous in fix
	 * mode than in report mode, which is what the usage text now says.
	 *
	 * The same netless state is reached WITHOUT the flag, by a project that configured no
	 * `compilerOracle` at all — the state every foreign project starts in — and that arm used
	 * to print nothing. One compile survives the flag: the declared builds are probed, lazily and only when
	 * a fix adds an import, to answer whether the file's own builds can see that module (`ImportReach`).
	 *
	 * Both now go through `LintFixSafePass.netNotice`, which says the net is
	 * off and names the remedy for whichever arm it is.
	 */
	public static function runLintFix(
		files: Array<{ file: String, source: String }>, checks: Array<Check>, plugin: GrammarPlugin, resolveConfig: (String) -> LintConfig,
		applyEnablement: Bool, resolution: Null<ResolutionScope>, oracles: Array<OracleConfig>, noOracle: Bool,
		windowOf: Null<LintWindowOf>, verbose: Bool, runLedger: RunLedger, probeCap: Int = LintFixSafePass.PROBE_CAP, ?reviewBudget: Int
	): Int {
		FmtCommand.warnCommentGuardDeclined();
		// Said BEFORE the first write, and said in both netless arms — the flag the user passed
		// and the config key they never added. `LintFixSafePass.netNotice` owns which of them
		// speaks by default and which waits for `--verbose`.
		final notice: Null<String> = LintFixSafePass.netNotice(oracles, noOracle, verbose);
		if (notice != null) CliIo.stderr(notice);
		// `--no-oracle` hands the fixer an EMPTY configuration list, which is the one spelling of
		// "behave as if the project configured no compilerOracle" — the flag and the missing key
		// then cannot drift apart by construction.
		final before: Map<String, String> = sourceSnapshot(files);
		final exit: Int = applyLintFixes(
			files, checks, plugin, resolveConfig, applyEnablement, windowOf, verbose, noOracle ? [] : oracles, probeCap, reviewBudget,
			new ImportReach(OracleProviders.of(plugin), oracles), runLedger, resolution
		);
		// After every revert net has settled, so a fragment follows only the bytes the run kept. The opt-out of a write op's own
		// `--fix` reaches here through the shared run ledger.
		if (!RegistryFollowCommand.optedOut(runLedger))
			RegistryFollowCommand.followWrite(
				'lint',
				[ for (e in files) if (before.exists(e.file)) { path: e.file, before: before[e.file] ?? e.source, after: e.source } ],
				plugin
			);
		return exit;
	}

	/** Add `edits` to `file`'s tally in `editsOf` — the per-file count a reverted file's edits are taken back by. */
	private static inline function countEdits(editsOf: Null<Map<String, Int>>, file: String, edits: Int): Void {
		if (editsOf != null && edits > 0) editsOf[file] = (editsOf[file] ?? 0) + edits;
	}

	/**
	 * Settle the run's books after a safe round the net rolled back, and say the run goes on: the round's edits in each
	 * reverted file (`editsOf`, this round's own tally) come off the count, and `changedFiles` keeps only the files whose
	 * bytes still differ from the run's start (a file the revert deleted has left `files` and counts as unchanged). Answers
	 * the number of edits to take off; 0 when the round reverted nothing.
	 *
	 * The run does not stop here. It used to — and the tree it left was the one the net had just confirmed green, so a
	 * single bad safe edit silently cancelled every risky and oracle-assisted fix of the run.
	 */
	private static function settleRevert(
		outcome: SafePassOutcome, editsOf: Map<String, Int>, changedFiles: Array<String>, files: Array<{ file: String, source: String }>,
		originalOf: Map<String, String>, goesOn: Bool
	): Int {
		if (!outcome.reverted) return 0;
		CliIo.stderr(outcome.notice);
		if (goesOn)
			CliIo.stderr(
				'apq lint --fix: the tree is back to a build the oracle confirmed green — the risky and oracle-assisted phases go on\n'
			);
		var takenBack: Int = -splitKept(outcome);
		for (file in outcome.revertedFiles) takenBack += editsOf[file] ?? 0;
		// A file the run deleted is still a change: it is no longer held, and the snapshot still has its bytes.
		final stillChanged: Array<String> = [
			for (file in changedFiles)
				if (
					files.exists(entry -> entry.file == file && entry.source != originalOf[file])
					|| (originalOf.exists(file) && !files.exists(entry -> entry.file == file))
				)
					file
		];
		changedFiles.resize(0);
		for (file in stillChanged) changedFiles.push(file);
		return takenBack;
	}

	/** The texts a pass may still ask about: every file's current source, and the active subset's. */
	private static function passSources(
		files: Array<{ file: String, source: String }>, active: Array<{ file: String, source: String }>
	): Array<String> {
		return files.map(entry -> entry.source).concat(active.map(entry -> entry.source));
	}

	/** How many edits the files a safe round's net only SPLIT kept — owed back to a count that took their whole files off. */
	private static function splitKept(outcome: SafePassOutcome): Int {
		var kept: Int = 0;
		final split: Null<Map<String, Int>> = outcome.partialKept;
		if (split != null) for (edits in split) kept += edits;
		return kept;
	}

	/**
	 * The findings a fix run left on lines it changed, per file with that file's text. A safe fix can write the very
	 * shape another rule reports (a risky rule that stays report-only without an oracle), and a finding on a line the run
	 * wrote is the run's own residue; a finding on a line it left alone is pre-existing and stays in the report.
	 * A finding the original text already held (`LintBaseline.added`) is carried, not new, whatever line it moved to; the baseline is
	 * spent on the unchanged lines first, so a same-keyed finding the run wrote is the one left over, not the one it merely sat beside.
	 * Per-file rules (`narrow`) lint the changed files only; every other rule reads the whole set, as its verdict on a file
	 * depends on the rest.
	 */
	private static function residueOnChangedLines(
		files: Array<{ file: String, source: String }>, originalOf: Map<String, String>, checks: Array<Check>, narrow: Array<Check>,
		cached: CachingGrammarPlugin, resolveConfig: (String) -> LintConfig, applyEnablement: Bool, said: RunLedger
	): Array<{ file: String, source: String, found: Array<Violation> }> {
		final changed: Map<String, Map<Int, Bool>> = [];
		final originals: Array<{ file: String, source: String }> = [];
		final indexes: Map<String, LineIndex> = [];
		for (entry in files) {
			final before: Null<String> = originalOf[entry.file];
			if (before != null) originals.push({ file: entry.file, source: before });
			if (before == entry.source) continue;
			changed[entry.file] = changedLines(before, entry.source);
			indexes[entry.file] = new LineIndex(entry.source);
		}
		final residue: Array<{ file: String, source: String, found: Array<Violation> }> = [];
		if (!changed.keys().hasNext()) return residue;
		final onChangedLine: (Violation) -> Bool = v -> {
			final lines: Null<Map<Int, Bool>> = changed[v.file];
			final index: Null<LineIndex> = indexes[v.file];
			final span: Null<Span> = v.span;
			return lines != null && index != null && span != null && lines.exists(index.lineColAt(span.from).line);
		};
		final lint: (Array<{ file: String, source: String }>, Array<Check>) -> Array<Violation> = (set, rules) -> {
			// The residue lints say their config notes through the run's ledger, as a pass does: a key the run said stays quiet.
			final notes: Array<ConfigNote> = [];
			final found: Array<Violation> = Linter.run(set, cached, rules, resolveConfig, applyEnablement, null, notes, true);
			Linter.sayConfigNotes(rules, notes, said, CliIo.stderr);
			found;
		};
		final wide: Array<Check> = checks.filter(c -> !narrow.contains(c));
		final identities: LintMessageIdentities = Linter.messageIdentities();
		final then: Array<Violation> = lintChangedFiles(lint, originals, narrow, wide, checks, changed);
		final carried: LintDiffTally = LintDiff.tally(LintDiff.parseReport(LintFormat.json(then, originalOf)), '', identities);
		final live: Array<Violation> = lintChangedFiles(lint, files, narrow, wide, checks, changed);
		final ordered: Array<Violation> = live.filter(v -> !onChangedLine(v)).concat(live.filter(onChangedLine));
		final now: Array<Violation> = LintBaseline.added(ordered, carried, '', identities).filter(onChangedLine);
		for (entry in files) {
			final found: Array<Violation> = now.filter(v -> v.file == entry.file);
			if (found.length > 0) residue.push({ file: entry.file, source: entry.source, found: found });
		}
		return residue;
	}

	/** The 1-based lines of `now` that differ from `before`: every line when the file is new or past the diff's budget. */
	private static function changedLines(before: Null<String>, now: String): Map<Int, Bool> {
		final nowLines: Array<String> = now.split('\n');
		final edits: Null<LineEdits> = before == null ? null : LineDiff.edits(before.split('\n'), nowLines, RESIDUE_MAX_EDITS);
		final lines: Map<Int, Bool> = [];
		for (i in (edits == null ? [ for (n in 0...nowLines.length) n ] : edits.inserted)) lines[i + 1] = true;
		return lines;
	}

	/** The line-diff budget for finding what a run changed in a file; a file past it counts as wholly changed. */
	private static inline final RESIDUE_MAX_EDITS: Int = 2000;

	/**
	 * Names the findings a fix run wrote itself — on a line it changed — and answers `EXIT_RESIDUE` when there are any, else
	 * `EXIT_OK`: a finding the run produced is a defect of the fix, not of the tree, and the exit says so apart from a revert.
	 */
	private static function reportResidue(
		files: Array<{ file: String, source: String }>, originalOf: Map<String, String>, checks: Array<Check>, narrow: Array<Check>,
		cached: CachingGrammarPlugin, resolveConfig: (String) -> LintConfig, applyEnablement: Bool, said: RunLedger
	): Int {
		final residue: Array<{ file: String, source: String, found: Array<Violation> }> = residueOnChangedLines(
			files, originalOf, checks, narrow, cached, resolveConfig, applyEnablement, said
		);
		final count: Int = residue.fold((r, n) -> n + r.found.length, 0);
		if (count == 0) return EXIT_OK;
		CliIo.stderr('apq lint --fix: $count finding(s) on lines this run changed\n');
		for (r in residue) CliIo.stderr(Text.renderViolations(r.file, r.source, r.found, true));
		return EXIT_RESIDUE;
	}

	/** The findings `lint` reports in the changed files of `set`: per-file rules over those files alone, the rest over the whole set. */
	private static function lintChangedFiles(
		lint: (Array<{ file: String, source: String }>, Array<Check>) -> Array<Violation>, set: Array<{ file: String, source: String }>,
		narrow: Array<Check>, wide: Array<Check>, checks: Array<Check>, changed: Map<String, Map<Int, Bool>>
	): Array<Violation> {
		final found: Array<Violation> = lint(set.filter(entry -> changed.exists(entry.file)), narrow);
		for (v in lint(set, wide)) found.push(v);
		return Linter.withoutSuperseded(found, checks).filter(v -> changed.exists(v.file));
	}

	/** The text of each of `notes` that `said` has not yet heard for `rule`, marking them said. */
	public static function freshNoteLines(said: RunLedger, rule: String, notes: Array<FixNote>): Array<String> {
		return [ for (note in notes) if (said.first('fix-note:$rule', note.key)) note.text ];
	}

	/**
	 * The edits of a `NotedFix`, its notes said on the way: each note's `key` once per run and rule, however many passes, splits
	 * and retries re-ask the same finding. A note is a line for the person reading the run, so it goes to stderr.
	 */
	private static function askNoted(
		check: NotedFix, rule: String, source: String, own: Array<Violation>, plugin: GrammarPlugin, index: SymbolIndex, said: RunLedger
	): Array<FixEdit> {
		final answer: NotedEdits = check.fixNoted(source, own, plugin, index);

		for (line in freshNoteLines(said, rule, answer.notes)) CliIo.stderr('$line\n');
		return answer.edits;
	}

	/**
	 * `--dry-run` when `enabled`, else plain `fix()`: `fix` runs for real (the oracle and the revert nets judge bytes on disk)
	 * under its own `WriteJournal`; what the run kept is printed as a per-file diff and every path is put back before the journal closes.
	 * The put-back stays inside `during`, so an enclosing journal (the post-write typecheck) never sees a write.
	 */
	public static function dryRun(enabled: Bool, fix: () -> Int): Int {
		if (!enabled) return fix();
		final journal: WriteJournal = new WriteJournal();
		return WriteJournal.during(journal, () -> {
			final exit: Int = try {
				fix();
			} catch (exception: Exception) {
				journal.rollback();
				throw exception;
			}
			final before: Array<JournalState> = journal.originals();
			final after: Array<JournalState> = journal.current();
			journal.rollback();
			for (i => was in before) printFileDiff(was.path, was.content, after[i].content);
			return exit;
		});
	}

	/** One file's change as `---` / `+++` headers and `DeclarationDelta.hunk` rows; nothing for a file left as it was. */
	private static function printFileDiff(path: String, was: Null<String>, now: Null<String>): Void {
		if (was == now) return;
		CliIo.sysPrint('--- ${was == null ? '/dev/null' : path}\n+++ ${now == null ? '/dev/null' : path}\n');
		for (row in DeclarationDelta.hunk(was?.split('\n') ?? [], now?.split('\n') ?? [], DIFF_CONTEXT)) CliIo.sysPrint('$row\n');
	}

	/** The unchanged lines `--dry-run` keeps on each side of an edit. */
	private static inline final DIFF_CONTEXT: Int = 3;

	/**
	 * Record the findings `NarrowingGate` held back in a file a cross-file fix wrote: the per-file loop passes over that file, so
	 * nothing else would say why they got no edit.
	 */
	private static function ledgerWithheld(
		ledger: Map<String, RuleFixOutcome>, withheld: Array<Violation>, countDeclines: Bool, checks: Array<Check>
	): Void {
		final groups: Array<RuleEdits> = [ for (v in withheld) {
			rule: v.rule,
			findings: [v],
			edits: [],
			carried: [],
			overlapped: false,
			refusal: null
		} ];
		ledgerFileLintEdits(ledger, groups, countDeclines, checks);
	}

	/** Rebuild the run's resolution index over its sources as they are now; a run with no resolution scope has none. */
	private static function refreshResolutionIndex(cached: CachingGrammarPlugin): Void {
		final sources: Null<Array<{ file: String, source: String }>> = cached.resolutionFiles();
		if (sources != null) cached.rebuildResolutionIndex(sources);
	}

}
