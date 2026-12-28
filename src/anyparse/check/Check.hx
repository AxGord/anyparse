package anyparse.check;

import anyparse.query.RunMemo;
import anyparse.query.SymbolIndex;
import anyparse.runtime.Span;

/**
 * One finding produced by a `Check`. `file` is the path the finding
 * belongs to (so a flat `Array<Violation>` from several checks can be
 * grouped back per file); `span` is the source range to report (null
 * when the check cannot resolve one — rendered without a coordinate);
 * `rule` is the producing check's `id()`; `severity` ranks it; `message`
 * is the human-facing description; the optional `declineReason` is
 * why no autofix edit was produced for it.
 */
typedef Violation = {

	var file: String;
	var span: Null<Span>;
	var rule: String;
	var severity: Severity;
	var message: String;

	/**
	 * Why THIS finding got no autofix edit, in the producing check's OWN words, or null —
	 * the default, and the state of every finding nothing declined.
	 *
	 * Written AT the site that declines, by the code that decides to decline: in `run` when a
	 * whole-scope gate closes before any edit is computed (`prefer-typed-throw`'s catch-clause
	 * scan), inside `fix` when the gate is per-site (`import-order`'s same-simple-name guard —
	 * `fix` is handed the caller's OWN violation objects, so a note set there reaches the
	 * reporter). Writing it anywhere else means inventing a reason, which is the defect the
	 * field exists to end.
	 *
	 * Only `apq lint --fix`'s per-rule unfixed ledger reads it. The text report and the json /
	 * checkstyle records are built field by field from the other fields, so a rule that adopts
	 * this one changes no reported byte.
	 */
	@:optional
	var declineReason: Null<String>;

	/**
	 * The finding's identity as structured data, or null: what a message spells in prose, in fields a tool can key on
	 * without parsing it. Only the json record carries it (as `data`); the text report and checkstyle are unchanged.
	 */
	@:optional
	var data: Null<FindingData>;

	/**
	 * The module a finding's remedy names that the file must resolve, or null when the remedy names none the file's builds could
	 * lack — set by a rule whose advice is a project-configured helper. `ImportReach.reportable` withholds the finding in a file
	 * whose build cannot see the module; no reported byte changes, as for `declineReason`.
	 */
	@:optional
	var remedy: Null<String>;

	/**
	 * The names other code spells to override, write, extend or read what this finding's edit takes from it (`inline`, `final`,
	 * a narrower access, a read-only type), or null when the edit narrows nothing. `NarrowingGate.fixable` withholds the edit
	 * while a project source the run did not read spells one.
	 */
	@:optional
	var narrows: Null<Array<String>>;

	/**
	 * Whether what `narrows` lists is PUBLIC, so code outside the project may spell it too; null or false for a private
	 * declaration and for one the language gives outside code no way to override. Only the rule knows; `LibrarySurface` reads it.
	 */
	@:optional
	var exposed: Null<Bool>;

	/**
	 * Why no fix may act on this finding whatever the rule would answer, or null. `LibrarySurface` sets it on the run's findings,
	 * `NarrowingGate` obeys it, and unlike `declineReason` the text and json reports say it.
	 */
	@:optional
	var withheld: Null<String>;

}

/**
 * A finding's identity as data — the key a scorer or a snapshot diff matches findings by, which a re-rendered message
 * (a chain found by another path, a capped list) must not move. `family` is the rule's own kind of finding, `member`
 * the declaration the finding sits in (`Type.member`, the json key `function`), `subject` what it is about (a sink, a
 * lock, a pair of locks), and `chain` the evidence behind it, untruncated, in the rule's own ids.
 */
typedef FindingData = {

	var family: String;
	var member: String;
	var subject: String;
	var chain: Array<String>;

	/**
	 * The repeating calls that run the finding's call more than once, when the rule says so (`thread-safety`: a long
	 * sink a loop up the main thread's way repeats) — what ranks a per-item stall above a one-off one; not identity.
	 */
	@:optional
	var repeatedBy: Null<Array<RepeatSite>>;

}

/**
 * A repeating call (`FindingData.repeatedBy`): the member it sits in and what repeats there, by name — a loop's header,
 * the call a value is handed to, or the call itself.
 */
typedef RepeatSite = { var member: String; var at: String; }

/**
 * A `Check` that reads per-file `apq.json` OPTIONS (e.g. complexity `max`,
 * magic-number `ignore`, thread-safety `sinks`) while it runs — as opposed to
 * enablement / severity, which the framework applies after the fact. `Linter.run`
 * injects the caller's memoised per-file resolver so a large run does not re-walk
 * the ancestor directories and re-parse the JSON once per file per check. A check
 * invoked directly (a unit `check.run`) is never injected and falls back to its own
 * `LintConfig.discover`, so it still resolves config correctly — just unmemoised.
 */
@:nullSafety(Strict) interface ConfigAware {

	/** Inject the linter's per-file config resolver, or null to fall back to `discover`. */
	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void;

}

/**
 * A check whose config diagnostics — a declaration naming nothing, an `hxformat.json` setting hxq ignores — go to the
 * run's notes: the linter hands it the array the command later says through its `RunLedger`, or null for a caller with
 * no ledger, whose reads fall back to `ConfigNotes.warn`'s stderr line.
 */
@:nullSafety(Strict) interface ConfigNoting {

	public function setConfigNotes(notes: Null<Array<anyparse.check.LintConfig.ConfigNote>>): Void;

}

/**
 * Opt-OUT marker for a `Check` that legitimately needs to see INSIDE a `macro …` quotation.
 *
 * By default every finding whose span sits inside a reification subtree is dropped before it is
 * ever reported or fixed — source written there is the AST the surrounding program BUILDS, so a
 * rewrite that is equivalent anywhere else hands the macro different data instead, and a
 * report-only finding there is un-actionable besides (see `ReificationScan`). The drop is applied
 * once, in `Linter.collect`, through which every consumer of a check's findings reads them.
 *
 * A builtin implements it only with its reason written down beside it: `redundant-parens` (a pair dropped in a delimited slot
 * types the same inside a quotation, the splice-arity and operand gates covering what does not), `empty-statement` (a stray
 * `;` is not in the reified AST at all), and the brace and if-shape rules `asymmetric-branch-braces`, `redundant-braces`,
 * `collapsible-if` and `collapsible-else-if` (the typer scopes a branch body as a block either way; a spliced statement is
 * left alone, `BranchChain.isSplice`), the ternary and if-expression rules (the same value builds either way), and
 * `redundant-else-after-return`, whose scope gate reads a frame that a spliced statement hides and so refuses it
 * (`ScopeFrames.UNKNOWN_BINDINGS`). A rule that reads types or bindings it cannot refuse around stays out: a splice hides what
 * it reads; `unnecessary-block` stays out because a block in a quotation is the scope structure the macro emits.
 * The slot exists so the central drop is a policy a future check can DECLINE rather than a trap
 * it cannot see: a check that analyses quotations AS DATA — a macro-hygiene rule, a reification
 * linter — would otherwise silently report nothing at all and give no hint why.
 */
@:nullSafety(Strict) interface QuotationAware {}

/**
 * Opt-in marker for a `Check` whose `fix()` edits are STRUCTURALLY RISKY — a
 * rewrite or deletion NOT gated by a structurally-provable shape invariant, so
 * it can emit parseable-but-miscompiling output (the class of bug the 2026-07
 * autofix campaign found report-canaries missed and only a real `--fix` +
 * typecheck caught). A check that does NOT implement this marker is trusted and
 * applied unverified — the default, and the state of EVERY builtin today.
 *
 * When the project configures a compiler oracle (`apq.json` `compilerOracle`),
 * `apq lint --fix` applies a `RiskyFix` check's edits speculatively, typechecks
 * the project, and REVERTS any file whose risky edit breaks the build — that
 * file's finding degrades to report-only. Without an oracle configured, a risky
 * check is left report-only wholesale (its `fix()` never runs), so the no-oracle
 * path is byte-identical to a run with no risky checks at all. The intended
 * first consumers are a future avoid-dynamic fix and any rewrite lacking a
 * provable shape gate; the machinery lives in `FixVerifier` / `CompilerOracle`.
 */
interface RiskyFix {}

/**
 * Opt-in capability of a TRUSTED check one of whose fix ARMS is risky - the per-arm counterpart of
 * the whole-check `RiskyFix` marker. The check's ordinary `fix` / `crossFileFix` stays in the
 * unverified safe loop and must DECLINE every finding the risky arm owns; the arm's own edits come
 * from `riskyFix` and reach the tree only through `FixVerifier`'s typecheck-and-revert pipeline, so
 * without a `compilerOracle` such a finding is report-only (the check is offered to the verifier
 * only when one is configured, so a run with none is byte-identical to one without the arm).
 *
 * The first consumer is `naming`'s privatize arm: a public `_x` nothing outside its type reads is
 * made private rather than renamed, and that verdict rests on a NEGATIVE whole-project gate list,
 * exactly the reason `unused-public-member`'s deletions are `RiskyFix`.
 *
 * An arm can also be CROSS-FILE (`riskyCrossFileFix`): each answer is one atomic multi-file edit set,
 * which the verifier writes, typechecks and reverts as a whole. `naming`'s type / enum-value rename is
 * the consumer: its occurrence set comes from `rename --scope`, whose misses are compile errors.
 */
interface RiskyArm {

	/**
	 * The subset of `violations` (this check's own, from its latest `run`) whose fix is the risky
	 * arm. The verifier asks only these of `riskyFix` and tallies only these, so a finding the safe
	 * arm already handles never reads as a risky decline.
	 */
	public function riskyArmFindings(violations: Array<Violation>): Array<Violation>;

	/** The risky arm's edits for `violations` (its own findings, all in `source`). */
	public function riskyFix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit>;

	/**
	 * The subset of `violations` whose fix is the risky CROSS-FILE arm — disjoint from
	 * `riskyArmFindings`, so the verifier tallies each finding under exactly one arm.
	 */
	public function riskyCrossFileFindings(violations: Array<Violation>): Array<Violation>;

	/**
	 * The cross-file arm's edit sets for `violations` (its own findings, over every file of `files`), one per finding it
	 * can fix; a finding it refuses carries the reason in `Violation.declineReason`. Every set is relative to `files`' current
	 * sources and touches only files among them.
	 */
	public function riskyCrossFileFix(
		files: Array<{ file: String, source: String }>, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<RiskyCrossFileEdit>;

}

/**
 * Opt-in MARKER of a `Check` that reads the project's framework roster
 * (`LintConfig.frameworksFor`) — the `apq.json` `frameworks` contracts naming which member
 * names a framework reaches by name, on which root types.
 *
 * Its one consumer is `Cli.runLint`, which warns when a lint scope spans `apq.json` roots
 * that disagree about that roster. The warning says the first root's roster "applies to all N
 * file(s)", and that sentence is only true when some rule in the run actually reads one: a
 * `--rule prefer-single-quotes` run over two such roots applies no roster at all and gets no
 * line. Gating on this marker is what keeps the diagnostic from being a claim about work the
 * run did not do — the same defect, in the opposite direction, as the silence it replaced.
 *
 * DECLARED rather than inferred from "who calls `frameworksFor`": that caller list is invisible
 * from the CLI, and a fifth consumer added without the marker would silently re-open the gap.
 */

interface FrameworkAware {}

/**
 * Opt-in capability of a `RiskyFix` `Check` whose autofix has a RELAXED candidate set the
 * compiler oracle unlocks. `Cli.applyLintFixes` calls `setOracleRelaxed(true)` exactly when it
 * moves the check into the verified `RiskyFix` path (an oracle is configured), so the check may
 * drop a structural gate it keeps for the no-oracle safe path and emit the extra candidates —
 * always applied through the typecheck-and-revert pipeline, never unverified. Without the call
 * (no oracle, or a non-relaxable risky check) the gate stays on. The first consumer is
 * `prefer-inline`, which drops its null-safety gate to reach object-literal / block-lambda bodies.
 */
@:nullSafety(Strict) interface OracleRelaxable {

	/** Toggle the oracle-relaxed candidate set (see the type doc). */
	public function setOracleRelaxed(relaxed: Bool): Void;

}

/**
 * Opt-in marker for a `Check` that is OFF by default — dropped from the default
 * check set and from a bare `lint … --all` report unless a project explicitly
 * opts in via `apq.json` (`"rules": { "<id>": { "enabled": true } }`), or an
 * explicit `--rule <id>` selects it (which bypasses enablement, as for every rule).
 * The framework reads the marker where it applies enablement (`Cli.runLint` builds
 * the active set; `Linter.run` drops a disabled finding), inverting the
 * default-enabled assumption for these rules only. A check that does NOT implement
 * this marker is ON by default — the state of every other builtin. The first
 * consumer is `explicit-local-type`, a per-project style preference.
 */
@:nullSafety(Strict) interface DefaultOff {}

/**
 * Opt-in MARKER of a `Check` whose fix deletes or narrows a declaration because nothing in the scope references it.
 *
 * The verdict is a claim about the whole program, and a write op's `--fix` asks it while the program is half
 * written: the new member's first caller is the op's NEXT edit, so the fix would delete what the op just wrote.
 * `lint --keep-unreferenced` drops these checks from the run, and a write op's own `--fix` passes it.
 */
@:nullSafety(Strict) interface ReferenceVerdict {}

/**
 * A check whose FIX emits syntax the language only gained at a given version.
 *
 * `??` and `?.` are Haxe 4.3; `haxe.Exception` is 4.1. A rule that rewrites into one of
 * them is correct on a project targeting that version and a silent portability break on a
 * project that does not — and nothing in the tree says which. On one library the rules in this family
 * spread `??` from a single module into dozens, core types among them, and raised the floor of many
 * more, all of which had to be undone by hand beside the library's own `#if (haxe_ver >= 4.2)` guards.
 *
 * A project states its floor once (`apq.json` `languageVersion`), and a rule declaring
 * a higher minimum is dropped for that file. No declared version means no constraint —
 * the behaviour every existing config already has.
 *
 * `--rule <id>` does NOT lift it, though it force-enables a config-disabled rule: enablement is
 * the project's preference, which an explicit selection may overrule, while the version is a
 * correctness limit — a fix past it writes syntax the project's compiler rejects.
 */
interface VersionGated {

	/** The lowest language version whose syntax this rule's fix may emit, as a dotted string (`'4.3'`). */
	function minLanguageVersion(): String;

}

/**
 * A check written for named grammars only: its findings and fixes rest on one language's own syntax or standard
 * library, so a run over any other grammar does not run it. A check without this marker answers through its
 * `GrammarPlugin` and runs on every grammar.
 *
 * `Linter.collect` skips the check when the run's `GrammarPlugin.langName()` is not among `languages()`, and an
 * explicit `--rule <id>` naming it on such a run is refused rather than answered with an empty report. A builtin
 * bound to one language lives in that language's package, `anyparse.check.<lang>.<category>`.
 */
interface LanguageBound {

	/** The `GrammarPlugin.langName()` values this check runs on. */
	function languages(): Array<String>;

}

/**
 * A check whose OWN options decide, per file, whether it scans that file at all: a rule with
 * nothing to look for until the project configures it, a rule that carves paths out of its
 * scope, or a rule whose options switch every one of its findings off.
 *
 * `skipReason` is the one answer to "does this rule run for this file under this config".
 * `Linter.collect` hands the rule only the files it answers null for (a `GraphScoped` rule reads
 * more and reports only there), and `EffectiveRules` reports the same answer, so a rule listing
 * and a lint run cannot disagree about what was verified. The rule's `run` does not re-filter.
 */
interface FileGated {

	/** Null when the rule scans `file` under `config`; otherwise why not — `needs-config`, `config-excluded` or `config-noop`. */
	function skipReason(file: String, config: LintConfig): Null<String>;

}

/**
 * A `FileGated` rule whose analysis is a graph over the whole run: it SCANS for the graph and REPORTS per gate.
 *
 * `skipReason` keeps its meaning for the report — `EffectiveRules` lists the rule off in a file it refuses, and
 * `Linter.collect` drops every finding sitting in one. What the rule READS is `scanSkipReason`'s narrower answer: a
 * file the report gate refuses still carries edges and registrations other files' findings depend on, and cutting
 * it out of the graph changes what the rest of the run reports. A run whose files the report gate refuses in full
 * reads nothing.
 */
interface GraphScoped extends FileGated {

	/** Null when `file` belongs in the graph under `config`; otherwise why not. */
	function scanSkipReason(file: String, config: LintConfig): Null<String>;

}

/**
 * A check that DECLARES the option keys it reads from its `rules` entry — the one answer to "which keys of this rule's
 * config object does it accept". A key in `apq.json` outside that list (and outside `enabled` / `severity`, which every
 * rule takes) is said as a config note naming the rule, the key and the accepted keys, nearest first; an empty list says
 * the rule takes no options. A check that does not implement it is not checked: its keys are silently ignored.
 */
@:nullSafety(Strict) interface OptionKeyed {

	/** Every option key the rule reads, besides `enabled` and `severity`. */
	function acceptedOptions(): Array<String>;

}

/**
 * One bound of an `OptionConstraint`: the key the constrained option must stay below, and the value that bound takes
 * when the config does not write it (null: an unwritten bound constrains nothing).
 */
typedef OptionBound = { final key: String; final fallback: Null<Int>; }

/**
 * An integer option that must stay STRICTLY BELOW each of its bounds: `key` against every bound whose value is known,
 * `effect` the consequence a violation is said with.
 */
typedef OptionConstraint = { final key: String; final below: Array<OptionBound>; final effect: String; }

/**
 * A check that DECLARES the order its integer options must keep — the one answer to "which option keys must stay
 * strictly below another". The config loader judges each constraint on the MERGED config of a chain, the keys the
 * documents wrote together, never one document alone, and says a violated one through the option-key note channel. A
 * key's derived default (and the tier a statement reads it at) stays the check's own reading; only an explicit key is
 * judged. A check that does not implement it declares no constraint.
 */
@:nullSafety(Strict) interface OptionConstrained {

	/** The constraints over the rule's option keys; each constrained key is also an `OptionKeyed` one. */
	function optionConstraints(): Array<OptionConstraint>;

}

/**
 * The type-query seam an `OracleAssisted` check asks for a type it cannot pin structurally. It is
 * STRUCTURAL: each question names the declaration it is about — a local, a function's return or
 * parameter, a field, an expression — by its span and name, so an oracle reading the compiler's
 * typed tree (`FactsTypeOracle`) and one reading a display server at a byte position
 * (`PositionTypeOracle`) answer the same question. A `Typed` answer is the compiler's type spelled
 * as Haxe source, still fully qualified, with a type parameter printed `<owner>.<name>` — the check
 * normalises it (`LiteralInfer.normalizeWith`). A `Declined` answer says why no sound type exists,
 * and the check records it as the finding's decline reason.
 *
 * `nameEnd` is the offset right after the declaration's name token, which is where a
 * position-based oracle asks.
 */
@:nullSafety(Strict) interface TypeOracle {

	/** The type of the local named `name` declared at `decl`. */
	public function localType(file: String, decl: Span, name: String, nameEnd: Int): OracleType;

	/** The return type of the function named `name` declared at `fn`. */
	public function returnType(file: String, fn: Span, name: String, nameEnd: Int): OracleType;

	/** The type of the `index`-th parameter, named `param`, of the function named `name` declared at `fn`. */
	public function paramType(file: String, fn: Span, name: String, index: Int, param: String, nameEnd: Int): OracleType;

	/** The type of the field named `name` declared at `field`. */
	public function fieldType(file: String, field: Span, name: String, nameEnd: Int): OracleType;

	/** The type of the expression at `expr`. */
	public function expressionType(file: String, expr: Span): OracleType;

}

/** A `TypeOracle` answer: the type spelled as Haxe source, or why the oracle names none. */
enum OracleType {
	Typed(type: String);
	Declined(reason: String);
}

/**
 * Opt-in marker for a `Check` whose autofix needs the compiler ORACLE while it
 * COMPUTES its edits (not merely to verify them afterwards, as `RiskyFix` does) —
 * a type the check cannot resolve structurally is asked of the `TypeOracle`. Active
 * ONLY when the project configures a `compilerOracle`; `Cli.applyLintFixes` then runs
 * `fixWithOracle` for each unfixed finding, applies the edits per file, and verifies
 * the file still typechecks (reverting it otherwise — the report-only fallback). With
 * no oracle configured the seam is never entered, so behaviour is byte-identical to a
 * run without the key. The consumers are `explicit-local-type`, whose resolver-unreachable
 * tail (generics / inference) only the compiler can name, `avoid-dynamic`, and
 * `explicit-type`, whose non-Void return types have no structural evidence at all.
 */
@:nullSafety(Strict) interface OracleAssisted {

	/**
	 * The oracle-assisted source edits for `violations` (this check's OWN, for ONE
	 * `source` / file), each a raw `{span, text}` the caller batches into a single
	 * `RefactorSupport.canonicalize` — the same contract as `Check.fix`, but free to
	 * consult `oracle` for a type it cannot pin structurally. A finding the oracle
	 * cannot soundly type yields no edit.
	 */
	public function fixWithOracle(source: String, violations: Array<Violation>, plugin: GrammarPlugin, oracle: TypeOracle): Array<FixEdit>;

}

/** One written name a rewrite moves: its offset in the text before the rewrite and in the text after it. */
typedef NameSite = { before: Int, after: Int };

/**
 * The compiler's answer to whether a rewrite keeps what a written name means: for each of `sites`, the name at its
 * `before` offset of `before` and the one at its `after` offset of `after`, both read as the text of `file`, name the same
 * declaration under every configuration that compiles the site. `edits` is the rewrite itself, `after` being `before` with
 * them applied, so a declaration in `file` that the rewrite pushed down is still the same one. False on any
 * disagreement and wherever no configuration answers — never a guess. Every site of one rewrite of a file is asked at once,
 * so the compiler is asked in one round.
 */
@:nullSafety(Strict) interface NameOracle {

	public function sameDeclarations(
		file: String, before: String, after: String, sites: Array<NameSite>, edits: Array<{ span: Span, text: String }>
	): Array<Bool>;

}

/**
 * A check whose fix asks a `NameOracle` while it computes its edits. `FixVerifier` installs one for the verified pass and
 * removes it afterwards; a check left with none treats every such question as unanswered.
 */
@:nullSafety(Strict) interface NameOracleAware {

	public function setNameOracle(oracle: Null<NameOracle>): Void;

}

/**
 * One file's slice of a cross-file rename: the file path plus the raw
 * `{span, text}` edits that fall within THAT file's source. A `CrossFileFix`
 * groups its edits this way so `apq lint --fix` can canonicalize each affected
 * file independently while committing the whole rename atomically.
 */
typedef CrossFileEdits = {

	final file: String;
	final edits: Array<{ span: Span, text: String }>;

	/**
	 * The WHOLE text of a file this slice CREATES, or null — the default, and the state of every
	 * slice that edits a file the run already holds.
	 *
	 * A create is its own member rather than an edit over an empty span because the two answers a
	 * caller needs from a slice are different: an edit is refused when the file is missing, a
	 * create is refused when it is present, and the commit owes a created file a DELETE on revert
	 * that no edit list can express. `edits` must be empty beside it.
	 */
	@:optional
	final create: Null<String>;

	/**
	 * True when this slice DELETES the file — one the run already holds. `edits` must be empty beside it,
	 * and no other slice of the component may edit or create the same path.
	 *
	 * Its own member for the reason `create` is one: a delete is refused where the file is not held, and
	 * its revert RESTORES the bytes the run started from, which no edit list can express.
	 */
	@:optional
	final remove: Null<Bool>;

};

/** One edit set of a cross-file `RiskyArm`: the finding it fixes and its per-file slices, verified and reverted as one. */
typedef RiskyCrossFileEdit = { final violation: Violation; final slices: Array<CrossFileEdits>; };

/**
 * Opt-in capability of a `Check` whose autofix spans MULTIPLE files atomically —
 * a rename whose references live in files OTHER than the one carrying the
 * violation (a private field read by a subtype, an `@:access` grantee). The
 * per-file `fix` seam cannot express this: its edits all land in one `source`.
 *
 * `crossFileFix` returns a list of INDEPENDENT renames; each rename is the set
 * of per-file edit slices (`CrossFileEdits`) that must all apply or none. `apq
 * lint --fix` canonicalizes every affected file and commits a rename only when
 * EVERY file's canonicalization succeeds — any failure reverts the whole rename
 * (the `CrossRename` / `CrossRenameMember` all-or-nothing contract, routed
 * through the lint pipeline). A check with no cross-file fix returns an empty
 * array. The first (and only) consumer is `naming`, for a non-confined private
 * field whose references cross into its subtypes / `@:access`-grant files.
 */
@:nullSafety(Strict) interface CrossFileFix {

	/**
	 * The cross-file renames fixing `violations` (this check's OWN, across ALL
	 * `files`). `plugin` carries the resolution scope (report UNION libraries) for
	 * the checks that consult it; `index` is the report-scoped `SymbolIndex`. Each
	 * returned rename is a set of per-file `CrossFileEdits` the caller applies
	 * atomically. An empty array = nothing to fix.
	 */
	public function crossFileFix(
		files: Array<{ file: String, source: String }>, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<Array<CrossFileEdits>>;

}

/**
 * One fix edit: `text` replaces `[span.from, span.to)`, an empty `text` being a deletion — the
 * raw shape `Check.fix` returns, named so a producer that threads it through several signatures
 * does not restate it at each one. Structurally identical to that inline declaration, so the two
 * spellings unify wherever they meet.
 */
typedef FixEdit = { span: Span, text: String };

/**
 * One fix edit plus the ATOMIC GROUP it belongs to. `span` / `text` are the raw edit
 * `Check.fix` returns (`text` replaces `[span.from, span.to)`, empty = a deletion);
 * `group` names the unit the edit may only be kept or dropped WITH. A null `group` is
 * the default and means independently revertible — exactly what every edit is today.
 * Ids are opaque and scoped to ONE `fixGrouped` call: equal non-null ids mean one
 * indivisible unit, and nothing more.
 */
typedef GroupedEdit = { final span: Span; final text: String; final group: Null<Int>; }

/**
 * Opt-in capability of a `Check` whose autofix edits are NOT all independently
 * revertible — some of them only make sense together. The motivating class is the
 * ORPHAN IMPORT: a rewrite that shortens a qualified type reference also inserts the
 * `import` the short name needs, and dropping the rewrites while KEEPING the import
 * leaves a file that still compiles, so a verifier probing subsets has no way to tell
 * that subset is wrong. The flat `Array<{span, text}>` of `Check.fix` carries no slot
 * to say so; this seam adds one.
 *
 * The ONLY consumer is `FixVerifier`'s bisect, so grouping is honoured ONLY on the
 * `RiskyFix` path that verifier serves — and both implementors today are `RiskyFix`.
 * It is not honoured in the safe fix loop, which is also capable of splitting an edit
 * set: `Cli.computeFileLintEdits` gates per CHECK (`editsOverlapAny`) but then filters
 * per EDIT through `RefactorSupport.dropContainedEdits`. A `RiskyFix` check never
 * enters that loop (`Cli.applyLintFixes` routes it to the verifier instead), which is
 * why the gap is theoretical today — a future `GroupedFix` check that is NOT also
 * `RiskyFix` would have no grouping guarantee. `Cli`'s oracle-assisted batch is the
 * one path that genuinely cannot break a group: `verifyOracleBatch` restores a whole
 * file's `before`. A check that does not implement this interface is bisected per edit
 * exactly as before, byte for byte.
 *
 * CONTRACT: the justification rule on `Check.fix` binds here too, and grouping is where it is
 * easiest to lose. `shorten-type-ref` shipped the worked example: its `import` insert was
 * planned per source path and pushed whenever ANY rewrite survived, so a path whose every
 * occurrence carried a `noqa` left an orphan import behind — an edit no surviving violation
 * asked for, riding in a group with rewrites it had nothing to do with. Deriving an edit from
 * the SOURCE is what invites it; a group id does not make an edit deserved.
 *
 * CONTRACT: a `GroupedFix`'s `Check.fix` MUST be the pure projection of `fixGrouped`
 * (`[for (e in fixGrouped(...)) { span: e.span, text: e.text }]`), so the flat and the
 * grouped view can never disagree about WHICH edits a fix produces — only about how
 * they may be split. Nothing detects a divergence, so the obligation is on the
 * implementor.
 */
@:nullSafety(Strict) interface GroupedFix {

	/**
	 * The same edits `Check.fix` returns for `violations` (this check's OWN, for ONE
	 * `source`), each carrying the atomic group it belongs to. A null `group` is an
	 * independently revertible edit; edits sharing a non-null id are kept or dropped
	 * together by the verifier's bisect. An empty array = nothing to fix.
	 */
	public function fixGrouped(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<GroupedEdit>;

}

/**
 * One fix edit plus the source ranges its replacement quotes VERBATIM. `span` / `text` are the
 * raw edit `Check.fix` returns; `carried` names the ranges of the SAME source whose text appears
 * byte for byte inside `text`, in the order they appear THERE.
 *
 * A rewriting fix assembles its replacement out of the code it keeps — a condition, a returned
 * value, a branch body — and interleaves whatever else stood in the region. That interleaving is
 * where a comment stops leading the statement it explains, and no gate can see it from the two
 * texts alone, because an ordinary in-place rewrite changes the same bytes. Naming the quoted
 * ranges is what makes it decidable; see `anyparse.query.CanonicalEdit.CarriedEdit`, the seam-side
 * form this projects into, and `CommentOwnerGuard.hoistedComment`, the question it answers.
 *
 * An empty `carried` is a legal declaration and means what it says: this edit quotes nothing, so
 * nothing can have been moved across it. A fix that emits fresh syntax is in that state by nature.
 */
typedef CarryingEdit = { final span: Span; final text: String; final carried: Array<Span>; }

/**
 * Opt-in capability of a `Check` whose autofix builds its replacement out of SOURCE FRAGMENTS,
 * declaring which ones so `lint --fix` can refuse an edit that carries a comment past the code it
 * documents.
 *
 * The flat `Array<{span, text}>` of `Check.fix` has no slot to say it, and the seam it feeds is
 * where the question has to be asked: `CanonicalEdit.canonicalize` is the one function every
 * writer-emit op and both `--fix` paths pass through, and the three structural refusals it
 * already makes (`BodySlotGuard.emptiedSlot`, `docSplittingEdit`,
 * `CommentOwnerGuard.detachedComment`) are all decidable from the texts. This fourth one is not,
 * which is why it is the only one that needs the producer to speak.
 *
 * The cost is deliberately paid by the producer that BENEFITS. A check that declares nothing is
 * judged exactly as before, byte for byte; a check that declares gets its comment-hoisting edits
 * refused by the framework instead of having to model the hazard itself. `prefer-ternary-return`
 * is the worked example, and it is worth reading for the price: its `buildEdit` already held the
 * three spans it quotes (it passes them to `preservedComments` to decide which comments to
 * hoist), so the declaration is the array it had already built.
 *
 * LIMIT, the mirror of the one `GroupedFix` records: the declaration is read in
 * `LintFixDriver.collectFileLintEdits`, which is the SAFE fix loop. `FixVerifier` calls
 * `Check.fix` directly for a `RiskyFix` check and passes no carry, so a check that is both would
 * get no carry guard on the verified path. Theoretical today — the one implementor is not
 * `RiskyFix` — and it is the same shape of gap, one seam over.
 *
 * CONTRACT, the same one `GroupedFix` carries: a `CarryingFix`'s `Check.fix` MUST be the pure
 * projection of `fixCarrying` (`[for (e in fixCarrying(...)) { span: e.span, text: e.text }]`), so
 * the two views can never disagree about WHICH edits the fix produces — only about what is known
 * about them. Nothing detects a divergence; the obligation is on the implementor.
 */
@:nullSafety(Strict) interface CarryingFix {

	/**
	 * The same edits `Check.fix` returns for `violations` (this check's OWN, for ONE `source`),
	 * each carrying the source ranges its replacement quotes verbatim. An empty array = nothing
	 * to fix.
	 */
	public function fixCarrying(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<CarryingEdit>;

}

/**
 * One line a fixer wants said about a finding it left alone: `key` identifies the finding within its rule (the run says each
 * `key` once, however many fixpoint passes re-ask), `text` is the whole line without a trailing newline.
 */
typedef FixNote = { var key: String; var text: String; }

/** What `NotedFix.fixNoted` answers: the edits `Check.fix` returns, and the notes that go with them. */
typedef NotedEdits = { var edits: Array<FixEdit>; var notes: Array<FixNote>; }

/**
 * Opt-in declaration that a `Check`'s fix has something to SAY besides its edits — a finding it withheld, and why, in a line
 * the run prints.
 *
 * `fix` is re-asked on every fixpoint pass, and from several paths, so a fixer that printed from inside it said the same line
 * again each time. The producer returns the lines instead and the driver (`LintFixDriver.ruleEditsFor`) says each `key` once per
 * run. The edit-list return of `Check.fix` is untouched, so no other fixer pays for this.
 *
 * CONTRACT, the one `CarryingFix` carries: `Check.fix` MUST be the pure projection of `fixNoted` (`fixNoted(...).edits`) so the
 * two views never disagree about WHICH edits the fix produces. LIMIT: a caller that asks `fix` directly (a unit `check.fix`,
 * `FixVerifier` for a risky check) never sees a note, and a check that is both `CarryingFix` and `NotedFix` is asked through
 * `fixCarrying` only.
 */
@:nullSafety(Strict) interface NotedFix {

	/** The same edits `Check.fix` returns for `violations` (this check's OWN, for ONE `source`), with the notes to say. */
	public function fixNoted(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): NotedEdits;

}

/**
 * Opt-in declaration that a `Check` has NO autofix AT ALL — report-only BY DESIGN, rather
 * than because a gate closed on this run.
 *
 * The two readings of an unfixed finding — the rule CANNOT fix, or its fix DECLINED here —
 * were indistinguishable from outside, and `Check` had no slot that told them apart:
 * `fix` answers an empty array for both. `apq lint --fix`'s own tail spelled the ambiguity
 * out ("the check has no autofix, or when its fix declined here") and three readers took
 * the first branch; two of them filed work on it, and both rules HAD a fix —
 * `import-order`'s already carried the guard the work was to invent, `prefer-typed-throw`'s
 * is closed wholesale by a project-wide catch-clause gate.
 *
 * A check implementing this says the first reading is the true one, and `noAutofixReason`
 * says why a machine must not do the rewrite. A check that does NOT implement it is NOT
 * thereby claiming an autofix: the `--fix` ledger reports what it OBSERVED (the fix was
 * called for these findings and returned no edit) instead of guessing, which is where every
 * builtin starts. The declaration only upgrades that observation into a verdict.
 *
 * The other half of the same question — a check that HAS a fix and withheld it at one site —
 * is `Violation.declineReason`, written where the decline happens.
 */
@:nullSafety(Strict) interface NoAutofix {

	/**
	 * Why the finding cannot be mechanised: a lower-case fragment the run prints after
	 * `no autofix by design — `, in terms a reader can act on ("which decomposition is right is
	 * a human call"), never a restatement of the rule name.
	 */
	public function noAutofixReason(): String;

}

/**
 * Opt-in declaration that part of this check's MESSAGE is a source MEASUREMENT — a
 * position or an extent that moves under an edit which is not a finding — and how to
 * blank it out for the purpose of IDENTITY.
 *
 * `apq lint-diff` keys a finding on `(file, rule, severity, message)`: line and column
 * are already excluded because they re-key every finding below an insertion. The message
 * carries the same hazard one field over, for the rules that quote a coordinate INSIDE it.
 * `duplicate-code` names its partner block `<path>:<line>`; `unused-local` names the
 * re-declaration that took a binding over; `oversized-type` quotes the type's line extent.
 * All three re-key on an edit that changed no finding, and the blast-radius gate then
 * reports movement where nothing moved. A gate waived by reflex has stopped being a
 * gate, so the identity must not carry the drifting quantity.
 *
 * The MESSAGE keeps it. "This type is too big" without a size is useless, and the reader who
 * wants the extent finds it in the two REPORTS — so identity and message come apart here
 * rather than the numbers coming out of the prose. `lint-diff` itself prints the KEY as its
 * example line, masked digits and all, because that is what it compared; a raw number there
 * would contradict the verdict beside it.
 *
 * The check declares this about ITSELF, and `lint-diff` holds no list of rules: the
 * registry is asked which of its checks implement this interface (`Linter.messageIdentities`),
 * so a new rule that quotes a coordinate is covered by writing this one method — never by
 * editing the consumer. That inversion is the point; a hard-coded pair of rule ids could only
 * ever be right for the rules someone had already tripped over.
 *
 * What must NOT be masked — and the criterion here is NOT "does this number change only
 * when the code changes". That rule is wrong: it keeps `oversized-type`'s member count,
 * `string-literal-dup`'s repetition count and `complexity`'s score, and a blast-radius
 * verdict then reports bumps of exactly those numbers with the finding standing unchanged
 * on both sides. A quantity that moves with the code is not thereby a finding; the finding
 * APPEARED when the threshold was crossed, which the key already shows on its own.
 *
 * Two things must survive the mask instead:
 *
 *  • a CONFIGURED threshold (`(max 50)`, `(max 20)`) — changing it IS a change.
 *  • a number that is the last DISCRIMINATOR between two neighbouring findings. `lint-diff`
 *    keys on `(file, rule, severity, message)` with no span, so if masking a number lets two
 *    findings in one file collide, a substitution between them goes invisible.
 *    Two rules are kept out of the map for this reason. `duplicate-code`: whichever wording a
 *    finding uses, its ONE coordinate is already masked and its partner path is shared by
 *    every clone against the same file, so the statement COUNT is all that is left, and
 *    blanking it merges most of that rule's findings into shared keys.
 *    `fragmented-doc-comment`: its message carries no name and no position at all, so the
 *    block tally is not merely the last discriminator, it is the only one. For the rules
 *    that ARE masked the same collapse costs a handful of keys, all
 *    `extract-repeated-expression` (one expression, two bodies of one file) — see
 *    `LintDiff` for why that count is scope-dependent.
 *
 * The price paid knowingly: the mask has no MAGNITUDE bound, so a type growing by hundreds
 * of members reports no movement, exactly as one growing by one does. The gate answers "did
 * a finding appear or disappear", not "by how much"; the two REPORTS still carry every
 * number. `MessageMask`'s anchored primitives stay narrow so that only the intended quantity
 * leaves.
 */
@:nullSafety(Strict) interface VolatileMessage {

	/**
	 * `message` — one this check's own `run` produced — with every source MEASUREMENT in it
	 * masked, and everything else left byte-identical. Must be idempotent, must be derived
	 * from `message` alone — not from instance state, which is why the registry may bind this
	 * method on a check it never configured — and must keep the two quantities named above: a configured
	 * threshold, and any number that is the last discriminator between two neighbouring
	 * findings.
	 *
	 * A volatile part need not be a number: the reason `member-order` gives (it names the NEIGHBOUR the member lost to,
	 * and that neighbour's rank) and the REWRITE `prefer-map` quotes move with unrelated edits just as a line does, and
	 * mask through `maskRestAfter`. The price is the same collapse as above: findings of one rule in one file that
	 * differ only in that part share a key, while the subject (`member-order`'s flagged member) stays.
	 *
	 * Build it with `MessageMask.maskAfter` / `maskBefore`, anchored on the SAME constant the
	 * message was built from, so the two cannot drift apart; and pin it in the check's own
	 * test against a message `run` produced, never against a hand-written one — a missing
	 * anchor is a silent no-op that restores the false movement.
	 */
	public function messageIdentity(message: String): String;

}

/**
 * A check that reports ONE finding for occurrences spread over several files, anchored at one of them.
 *
 * `Linter.collect` drops a finding whose own file's config gates its rule off, so an anchor picked without
 * looking at those gates loses the finding for every other file too — and which file comes first decided whether a
 * clone was reported at all. `setReportable` hands the check the linter's per-file answer before each run (null:
 * every file reports), and the check anchors at an occurrence it holds true for.
 */
interface CrossFileAnchored extends ScopeDependent {

	/** Whether a finding in a file survives the run's per-file gates, or null when every file's does. */
	function setReportable(reportable: Null<(String) -> Bool>): Void;

}

/**
 * A check that reports ONE finding for a whole type or file, on its first offender.
 *
 * A run narrowed to lines (`--range`, `--changed-since`, a write op's `--fix`) keeps the findings that start on them, so an
 * offender on the asked lines is lost behind an earlier one elsewhere. `Linter.collect` hands the check the run's window
 * before each run (null: nothing is narrowed), and in a narrowed file the check reports the offenders inside it instead.
 */
interface WindowAnchored {

	/** The window the next run's findings must start in, or null when the run is not narrowed. */
	function setWindow(window: Null<FindingWindow>): Void;

}

/** What a narrowed run asks of one file, given its text: whether a finding on a span is wanted, or null for the whole file. */
typedef FindingWindow = (file: String, source: String) -> Null<(Span) -> Bool>;

/**
 * A check whose findings in one file depend on which OTHER files the run reports over, for no reason a wider index can undo: it
 * counts the modules an ambient import governs, anchors one finding for a clone spread over several files, or states its roots
 * and its closed world over the run. A check that only needs EVIDENCE from other files is not one: it reads them from the
 * project (`RefactorSupport.resolutionProjectSourcesOf`) and reports on the run's own.
 *
 * `dev.LintScope` keeps the base's findings of such a rule for a re-linted file rather than replacing them with the narrower
 * answer of a scoped lint, unless it is `AmbientGoverned`; a tool learns these rules from the `scopeDependent` field of
 * `apq lint --list-rules --format json`.
 */
interface ScopeDependent {}

/**
 * A `ScopeDependent` check whose finding in one file depends only on the modules an ambient source at or above the file's
 * folder governs or would govern, and that weighs such a site only when the run holds every module the site governs: a run
 * holding every module below a file's folder answers for that folder's site as the whole tree does, and is silent on a wider
 * site it does not hold whole.
 *
 * `dev.LintScope` judges such a rule fresh on a re-linted file; a tool learns these rules from the `ambientGoverned` field of
 * `apq lint --list-rules --format json`.
 */
interface AmbientGoverned extends ScopeDependent {}

/**
 * A check whose finding on a declaration REPLACES another rule's finding on that same declaration: the two rules
 * judge one identifier, and a reader told about it twice gets one fact in two sentences. `Linter.collect` drops a
 * finding of a rule `supersedes` names when this check reported, in the same run and after every per-file gate,
 * a finding starting where it starts. Asked of the run's surviving findings, so a rule disabled, gated off or
 * suppressed for the file leaves the other rule's finding standing - one finding per identifier, never zero.
 */
interface Supersedes {

	/** The rule ids whose same-span findings this check's findings replace. */
	function supersedes(): Array<String>;

}

/**
 * A check that reads run memos of the plugin's `RefsCache`. `Linter.collect` releases such a memo once the last of its checks
 * that names it here has run, so the memo is not held through the rest of a whole-tree run. A check that reads a memo and does not
 * name it still gets its answer, but fills the memo again after the release and keeps it to the end of the run.
 */
interface RunMemoReader {

	/** The memos this check's `run` reads. */
	function readsRunMemos(): Array<RunMemo>;

}

/**
 * A single analysis check. The framework is grammar-agnostic: a check
 * receives the same in-memory `(file, source)` set the query layer uses
 * plus the `GrammarPlugin` for the language, and returns the violations
 * it found across all of them. A check that parses a file itself is
 * responsible for skipping (not throwing on) unparseable input — the
 * `Linter` does not catch per-check exceptions, so a check must be as
 * tolerant as `SymbolIndex.build`.
 *
 * This is the documented extension seam of the analysis layer, mirroring
 * the `Strategy` / `Format` / `GrammarPlugin` plugin contracts: a new
 * check is a new class, never a core change. `run` is the only behaviour;
 * `id` / `description` are metadata for the `lint` CLI's selection and
 * usage output.
 */
@:nullSafety(Strict) interface Check {

	/** Stable kebab-case identifier, e.g. `unused-import`. */
	public function id(): String;

	/** One-line description for `lint --help` / the rule listing. */
	public function description(): String;

	/** The subject the rule is about — what an `apq.json` `categories` entry and `apq lint --category` select it by. */
	public function category(): RuleCategory;

	/**
	 * Run the check across `files` and return every violation found, in
	 * the check's natural order. Must not throw on unparseable input.
	 *
	 * CONSUMERS: call `Linter.collect` (or `Linter.run`) rather than this directly — that is where the
	 * central reification gate drops a finding written inside a `macro …` quotation, and a consumer
	 * that reaches past it silently re-opens the class of bug the gate exists for.
	 */
	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation>;

	/**
	 * The source edits that fix the auto-fixable subset of `violations` —
	 * the caller passes this check's OWN violations for ONE file (same
	 * `source`). Each edit is a raw `{span, text}` the caller batches into a
	 * single `RefactorSupport.canonicalize` per file, so several fixes apply
	 * without the span-shift a re-emit-per-fix would cause (`text` replaces
	 * `[span.from, span.to)`; empty = a deletion). A check with no autofix,
	 * or none applicable to these violations, returns an empty array — that
	 * is the default for any non-fixable check.
	 *
	 * JUSTIFICATION CONTRACT: every emitted edit must be justified by a
	 * violation in THIS call. `violations` is always a SUBSET of what `run`
	 * reported — `Linter.collect` drops the quoted and the suppressed before
	 * any fix path sees a finding — so an edit derived from the SOURCE rather
	 * than from `violations` can outlive the finding that motivated it. The
	 * worked example is on `GroupedFix`, whose grouping seam says which edits
	 * are inseparable, never that one is deserved.
	 *
	 * SAYING WHY NOTHING CAME BACK: an empty array is the same answer for a
	 * check that has NO autofix and for one whose gate declined HERE, and
	 * `apq lint --fix` reported the two identically until a reader filed work
	 * on a guard the rule already had. A check with no autofix at all declares
	 * `NoAutofix` and gives the reason once, on the class; a check that HAS a
	 * fix and withholds it at a site writes `Violation.declineReason` on that
	 * finding, naming the gate — here, or in `run` when the gate is
	 * whole-scope. Declaring neither is allowed and is not a defect: the run
	 * then reports only what it observed, that the fix was called for these
	 * findings and answered nothing.
	 */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit>;

}
