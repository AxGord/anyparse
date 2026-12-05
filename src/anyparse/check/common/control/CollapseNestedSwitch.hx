package anyparse.check.common.control;

import anyparse.check.Check.DefaultOff;
import anyparse.check.FactsOracle;
import anyparse.check.scan.CasePatternScan;
import anyparse.query.CanonicalEdit;
import anyparse.query.CasePatterns;
import anyparse.query.CaseSlotTypes;
import anyparse.query.Constructs;
import anyparse.query.ElementSpan;
import anyparse.query.IndexScope;
import anyparse.query.LexicalRegions;
import anyparse.query.MemberKinds;
import anyparse.query.OracleProviders;
import anyparse.query.PatternNameScope;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoProvider;

using StringTools;

/** One collapsible arm: the span replaced, and the spliced arm run that replaces it. */
private typedef Candidate = { final span: Span; final text: String; };

/** The nodes one collapse is built from, resolved once by `candidateFor` for `emit` to read. */
private typedef Frame = {

	final switchNode: QueryNode;
	final at: Int;
	final arm: QueryNode;
	final plain: QueryNode;
	final pat: QueryNode;

	/** The binder's occurrence INSIDE the outer pattern — the slot each inner pattern is spliced into. */
	final binderNode: QueryNode;

	final inner: QueryNode;
	final innerArms: Array<QueryNode>;

	/** The call subject moved into the slot as an extractor; null when the subject is the bare binder. */
	final call: Null<QueryNode>;

	/** The call's argument that is the outer binder; null with `call`. */
	final use: Null<QueryNode>;

	/** The subject's field access when the nested switch reads a field of the binder; the slot then holds a structure pattern. */
	final field: Null<QueryNode>;

};

/** An outer arm that passed the shape gates, before the binder the nested switch reads is chosen. */
private typedef Site = {
	final switchNode: QueryNode;
	final at: Int;
	final arm: QueryNode;
	final plain: QueryNode;
	final pat: QueryNode;
	final inner: QueryNode;
	final subject: QueryNode;
};

/** The outer label text every spliced arm reproduces: the `case` lead, the slot around the binder, the terminator. */
private typedef Label = {

	final lead: String;

	/** The call moved into the binder's slot (placeholder where the binder stood, then the arrow); empty for a bare-binder collapse. */
	final extractor: String;

	final prefix: String;
	final suffix: String;
	final terminator: String;

};

/** One inner arm cut into the fragments the splice reproduces. */
private typedef InnerArm = {

	final patterns: Array<String>;

	/** The text between consecutive patterns, one per pattern after the first. */
	final separators: Array<String>;

	/** The guard verbatim, its ` if ` spelling included; empty when the arm has none. */
	final guard: String;

	final body: String;

	/** Whether the arm matches every subject: one wildcard pattern, no guard. */
	final catchAll: Bool;

};

/** The per-file scan context: the parsed tree, its source, and the resolved seams. */
private typedef Scan = {

	final tree: QueryNode;
	final source: String;
	final seams: Seams;

	/** What the file's lookup order may bind a bare pattern name to; null when the index does not hold the file. */
	final scope: Null<PatternNameScope>;

	/** The typed proofs of a capture and of inner coverage; null without type info. */
	final slots: Null<CaseSlotTypes>;

	/** The grammar's construct builder; null when it offers none, which closes the structure-slot collapse. */
	final constructs: Null<Constructs>;

	/** The file's lexical regions, scanned once on the first comment gate a candidate reaches. */
	final regions: () -> Array<LexRegion>;

};

/** The seam kinds `CollapseNestedSwitch` resolves once per run. */
private typedef Seams = {

	/** The shape the seams were read from — what `CasePatterns` takes. */
	final shape: RefShape;

	final switchKinds: Array<String>;

	/** The statement-position subset — empty leaves the outer fall-through path permanently closed. */
	final switchStatementKinds: Array<String>;

	final caseBranchKind: String;
	final defaultBranchKind: Null<String>;
	final wildcardPatternName: String;
	final identKind: String;
	final parenKind: String;

	/** The assignment kind — inside a pattern it is the `=`-CAPTURE form, whose left slot holds a NAME, not a pattern. */
	final assignKind: String;

	/** A `'$b'` read projects as this, never as `identKind` — the binder-isolation gate counts both. */
	final stringInterpIdentKind: Null<String>;

	final binderKinds: Array<String>;

	/** Pattern kinds that RUN code while matching — empty models a family whose patterns evaluate nothing. */
	final extractorKinds: Array<String>;

	/** The call kind and the extractor operator — both set opens the call-subject collapse. */
	final callKind: Null<String>;

	/** The field-access kind — set opens the collapse of a switch on a field of the binder. */
	final fieldAccessKind: Null<String>;

	final extractorArrow: Null<String>;
	final conditionalKind: Null<String>;
	final opaqueKinds: Array<String>;

};

/**
 * Flags an outer `case P(b):` whose body is EXACTLY one `switch b { … }` on that
 * binder, and rewrites it as DEEP PATTERN MATCHING: each inner `case Q_i: body_i`
 * is spliced back as an outer `case P(Q_i): body_i`, replacing the whole outer arm.
 * Only the switched binder's slot substitutes — every other slot of a multi-binder
 * pattern keeps its text verbatim. `Info` — the code is correct, this is a
 * readability simplification that flattens two match levels into one. DEFAULT OFF:
 * how deep a pattern should read is a project style call, so opt in with
 * `"collapse-nested-switch": { "enabled": true }`.
 *
 * ## Why the gates are correctness, not taste
 *
 * The ONE way this rewrite can change behaviour is a value that matched `P(...)`
 * but matched no inner arm. Before, it fell out of the nested switch and the outer
 * arm was CONSUMED; after, it resumes matching at the outer switch's LATER arms.
 * The coverage gate below closes that; the shape gates above it rule out the ways
 * the splice would not even be well-formed:
 *
 * 1. The arm is a `caseBranchKind` — a `defaultBranchKind` binds nothing.
 * 2. Its leading pattern run is EXACTLY ONE pattern, holding exactly one node.
 *    `case A(c), B(c):` offers two slots for one substitution.
 * 3. No guard. A guard sits between the pattern run and the body, in the very span
 *    the spliced label has to reuse. Stated as its own requirement, though the
 *    exactly-two-children shape of gates 4-5 refuses a guarded arm too — no fixture
 *    can separate the two.
 * 4. Exactly ONE body statement, and (5) that statement IS a switch. A block-wrapped
 *    `{ switch b { … } }` is REFUSED rather than unwrapped here: `unnecessary-block`
 *    owns that unwrap and the two compose across `--fix` passes.
 * 6. The nested switch has a subject and at least one arm.
 * 7. The subject is a bare identifier whose first character is NOT an uppercase
 *    ASCII letter. In Haxe — and in every ML-family pattern syntax — a capitalised
 *    bare identifier in a pattern position is a CONSTRUCTOR or constant reference,
 *    not a capture binder, and substituting a sub-pattern into a constant's slot
 *    would change what the arm matches. This is a family SPELLING assumption of
 *    exactly the kind `prefer-case-guard` already makes (it hardcodes the ` if (…):`
 *    guard spelling), and it is licensed by the same opt-in: a grammar that spells
 *    patterns differently leaves `plainCasePatternKind` / `wildcardPatternName`
 *    unset and the check stays inert.
 * 8. BINDER ISOLATION. The name is mentioned exactly TWICE in the whole arm: once
 *    inside the outer pattern, once as the nested switch's subject. A third mention
 *    is either a read the splice would STRAND (the deep pattern rebinds that slot
 *    per arm, so a body read of `b` no longer resolves) or a re-binding that changes
 *    what the name means. All three mention shapes count — an ordinary identifier, a
 *    string-interpolation identifier (a `'$b'` read is not an `identKind`), and a
 *    case-pattern binder (`case var b:`). A body use of the binder is deliberate future
 *    work; the `=`-capture form (`case P(b = …)`) is refused outright by gate 9.
 * 9. NO `=`-CAPTURE anywhere in the outer pattern. `case b = P(x):` and `case P(b = Q):`
 *    both put the binder's name where only a NAME may stand, so splicing a pattern into
 *    that slot would emit `case Q = P(x)` / `case P(R = Q)` — text the compiler rejects.
 *    Gate 8 cannot see this on its own: a capture's left side IS an ordinary identifier,
 *    so it counts as exactly the one in-pattern mention that gate demands.
 * 10. No conditional-compilation region anywhere in the arm — an `#if` wrapping
 *     arms holds a run this scan cannot enumerate.
 * 11. No opaque (reification) node anywhere in the arm, AND the arm is not itself
 *     inside one (`walk` never descends into an opaque subtree). A splice in either
 *     position may reference bindings this scan cannot see — gate 8 counts the
 *     mentions it can read, and a `$expr` built at macro time is not one of them.
 *     The enclosing direction is not decoration: both of anyparse's OWN matches for
 *     this rule were arms written inside a `macro { … }`.
 * 12. EVERY child of the nested switch after its subject is a case branch. That one
 *     test refuses an inner `default:` (which carries no pattern to splice) and an
 *     inner `#if`-wrapped arm run alike.
 * 13. BINDER FRESHNESS. No inner pattern binds a name the outer pattern already binds in
 *     ANOTHER slot. Nested, the inner binding merely SHADOWED the outer one; spliced, the
 *     two land in a SINGLE pattern, and Haxe rejects `case P(a, Q(a))` with `Variable a is
 *     bound multiple times`. Runs last: it reads the inner arm list gate 12 just validated.
 *
 * ## What the emission reproduces, and the comment gates that follow from it
 *
 * An emitted arm is `lead + prefix + pattern + suffix` per inner pattern (joined by
 * the inner separators), then the inner guard, the label terminator, and the inner
 * body. Every one of those fragments is READ OUT OF THE SOURCE — the `case` lead,
 * the terminator, the guard's ` if ` spelling — so no keyword is hardcoded and the
 * outer label's own text survives. Everything ELSE in the region is DISCARDED: the
 * `switch b {` header, the closing brace, the gaps between arms, and whatever
 * trails the nested switch inside the arm. A comment in any of those regions
 * refuses the collapse rather than being silently dropped, and a comment in the
 * outer pattern's prefix / suffix refuses because those are reproduced ONCE PER
 * SPLICED ARM — it would be DUPLICATED, not merely moved. (That also refuses the
 * rare pattern carrying a `//` inside a string literal: a documented conservative
 * miss.) A comment INSIDE an inner body is kept, the body being taken verbatim.
 *
 * ## The coverage gate
 *
 * Three shapes produce a value that falls out of the collapsed run: a nested switch
 * with no catch-all, a catch-all that is merged away, and a run of guarded arms that
 * all reject. One property closes all three.
 *
 * `fallThroughHarmless` holds when the OUTER switch is in statement position (an
 * expression switch's arms must each yield a value, so it has no empty arm to fall
 * into and this path is never sound for one), there is at least one later outer arm,
 * EVERY later arm is unguarded, EXTRACTOR-FREE, and EMPTY-bodied (so falling
 * into any of them does nothing — exactly what falling out of the nested switch did
 * — and neither a guard nor an extractor is newly evaluated: an extractor RUNS code
 * while MATCHING, so reaching one of those arms for the first time would run it),
 * and at least one of them is a catch-all (which is what keeps the arm list
 * exhaustive once coverage shrinks). Then:
 *
 * - MERGE — a trailing catch-all with an EMPTY body, under a harmless fall-through,
 *   is DROPPED from the emitted run: both wildcards do nothing, so one is redundant.
 *   A catch-all in a NON-final position is never eligible: merging it away would
 *   revive the arms it currently makes unreachable.
 * - COVERS — any other trailing catch-all is EMITTED, as `case P(_): <its body>`.
 *   The spliced run then matches everything the outer arm did, nothing falls
 *   through, and no outer gate is needed. This is also what makes inner GUARDS safe
 *   to carry over verbatim: a failing guard falls to the next spliced arm in the
 *   same order, and the emitted `case P(_)` backstops the whole run exactly as the
 *   inner catch-all did.
 * - TYPED — no trailing catch-all, but the inner subject is declared an enum and every constructor of it has an
 *   unguarded arm matching it whole (`CaseSlotTypes.covers`): nothing falls out, whichever position the outer switch stands in.
 * - Otherwise `fallThroughHarmless` is REQUIRED.
 *
 * An emitted run that would be EMPTY (a nested switch whose only arm is the merged
 * catch-all) is refused: that is dead-arm removal, not pattern deepening.
 *
 * ## The extractor form
 *
 * A nested switch on a CALL taking the binder as exactly one bare-identifier argument collapses into
 * `P(f(…, _, …) => Q_i)`, the call spelled identically in every arm so the matcher evaluates it once.
 * It runs while matching, so `extractorSound` requires no extractor in any outer pattern, no wildcard
 * inner arm but the unguarded trailing one (the matcher drops a wildcard extractor), no name the call
 * reads bound by either pattern, and no inner extractor; the run may not open on a catch-all. Coverage is
 * the ordinary rule: the outer switch must stay exhaustive, so a hole in the inner arms needs the trailing
 * catch-all, the typed proof or a harmless fall-through. An or-pattern of wildcards is a wildcard too.
 *
 * A nested switch on a FIELD of the binder (`switch b.f`, the binder read nowhere else) collapses into
 * `P({f: Q_i})`, each slot built by the grammar's `Constructs.structureLiteral`; the binder's slot type must
 * prove `f` plain storage (`CaseSlotTypes.readsFieldDirectly`), so an unresolved type closes it.
 *
 * ## Seams, autofix, idempotence
 *
 * Detection is seam-driven: `switchKinds`, `switchStatementKinds`, `caseBranchKind`,
 * `defaultBranchKind`, `plainCasePatternKind`, `wildcardPatternName`, `identKind`,
 * `parenKind`, `assignKind`, `stringInterpIdentKind`, `casePatternBinderKinds`,
 * `casePatternExtractorKinds`, `conditionalMemberKind` and `opaqueKinds`, plus `callKind` and
 * `casePatternExtractorArrow` for the extractor form. A required
 * one unset makes the check a no-op, report and fix alike; an optional one unset only
 * closes the path that reads it (with `switchStatementKinds` unset the outer
 * fall-through path never opens, so only the COVERS shape collapses; with
 * `casePatternExtractorKinds` unset that path models a family whose patterns evaluate
 * nothing). No line budget is consulted; the typed proofs of a capture and of coverage read the resolution index through `CaseSlotTypes`
 * and decline on an unknown. Every gate is a proof, of a shape or of a declaration, which is why this is NOT a `RiskyFix`: the edit is
 * applied unverified like every other builtin.
 *
 * ONE edit per finding replaces the whole outer arm with the joined run. Layout is
 * not this edit's business: the caller re-emits through
 * `RefactorSupport.canonicalize`, which owns indentation and arm wrapping. After the
 * fix each arm's body is the former inner body, so a second pass finds nothing —
 * unless that body is ITSELF a nested switch on its own binder, in which case the
 * next pass collapses one more level, converging.
 */
@:nullSafety(Strict)
final class CollapseNestedSwitch extends RuleBase implements DefaultOff {

	/** A collapsible nested switch has a subject and at least one arm. */
	private static inline final MIN_INNER_CHILDREN: Int = 2;

	/** The binder is mentioned exactly twice: once inside the outer pattern, once as the nested switch's subject. */
	private static inline final BINDER_MENTION_COUNT: Int = 2;

	/** A collapsible outer arm has exactly [pattern, nested switch]. */
	private static inline final COLLAPSIBLE_ARM_CHILD_COUNT: Int = 2;

	/** All that may separate the outer pattern from the nested switch: the label's own terminator. */
	private static final LABEL_TERMINATOR: String = ':';

	private static final RULE_ID: String = 'collapse-nested-switch';
	private static final MESSAGE: String = 'this case body is a switch on its own binder; collapse it into a deep pattern';

	public function new() {
		super(RULE_ID, 'a case whose only statement is a switch on its own binder, collapsible into a deep pattern', RuleCategory.Control);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		// The RESOLUTION index: a subject's enum and the type its slot holds may be declared in a library or the std.
		final index: SymbolIndex = IndexScope.resolution(files, plugin);
		// a type a macro defines has no declaration in the index: what the run's compiler declared it to be stands in
		final facts: Null<FactsOracle> = OracleProviders.of(plugin).factsForFiles(plugin, files, () -> null);
		return RunScan.collectWith(files, plugin, resolveSeams(plugin), (entry, tree, resolved, violations) -> {
			for (candidate in collect(scanOf(entry.file, entry.source, tree, plugin, resolved, index, facts))) violations.push({
				file: entry.file,
				span: candidate.span,
				rule: RULE_ID,
				severity: Severity.Info,
				message: MESSAGE
			});
		});
	}

	/**
	 * Collapse each flagged arm. The candidate set is re-derived from the tree, so a
	 * reported span that no longer names a collapsible arm (a stale or foreign violation)
	 * produces no edit. Nested findings — a three-level nest reports the outer arm AND the
	 * middle one — are de-overlapped by `dropContainedEdits`, so one pass deepens one
	 * level and the next pass deepens the one below it.
	 */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		final seams: Null<Seams> = resolveSeams(plugin);
		if (seams == null || violations.length == 0) return [];
		final resolved: Seams = seams;
		final file: String = RunScan.oneFile(violations, RULE_ID);
		final facts: Null<FactsOracle> = OracleProviders.of(plugin).factsForFix(plugin, file, source);
		return RunScan.edits(plugin, source, tree -> {
			final resolvedIndex: SymbolIndex = IndexScope.resolutionIndexOf(plugin)
				?? index
				?? IndexScope.over([{ file: file, source: source }], plugin);
			final byKey: Map<String, Candidate> = [];
			for (candidate in collect(scanOf(file, source, tree, plugin, resolved, resolvedIndex, facts)))
				byKey['${candidate.span.from}:${candidate.span.to}'] = candidate;

			return CanonicalEdit.dropContainedEdits(
				CheckScan.collectSpanEdits(violations, byKey, (candidate, _) -> ({ span: candidate.span, text: candidate.text }))
			);
		});
	}

	/** What a scan of one parsed file reads; a plugin without type info closes the typed proofs alone. */
	private static function scanOf(
		file: String, source: String, tree: QueryNode, plugin: GrammarPlugin, seams: Seams, index: SymbolIndex, facts: Null<FactsOracle>
	): Scan {
		final provider: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
		return {
			tree: tree,
			source: source,
			seams: seams,
			scope: PatternNameScope.of(file, tree, plugin, index),
			slots: provider == null ? null : new CaseSlotTypes(file, source, tree, plugin, provider, index, facts),
			constructs: plugin.constructs(),
			regions: ElementSpan.lazyRegions(source, plugin)
		};
	}

	/** Every collapsible arm in `scan`'s source, in document order. */
	private static function collect(scan: Scan): Array<Candidate> {
		final out: Array<Candidate> = [];
		walk(scan, scan.tree, out);
		return out;
	}

	/**
	 * Walk the whole tree so a switch nested in another switch's arm is reached too, but never
	 * DESCEND into an opaque (reification) subtree: a splice inside one may carry a read of the
	 * binder that no source scan can see, so an arm written inside `macro { … }` is out of reach
	 * by construction. The mirror direction — a reification nested INSIDE an otherwise ordinary
	 * arm — is the gate `candidateFor` applies.
	 */
	private static function walk(scan: Scan, node: QueryNode, out: Array<Candidate>): Void {
		if (scan.seams.opaqueKinds.contains(node.kind)) return;
		if (scan.seams.switchKinds.contains(node.kind)) for (at in 1...node.children.length) {
			final candidate: Null<Candidate> = candidateFor(scan, node, at);
			if (candidate != null) out.push(candidate);
		}
		for (child in node.children) walk(scan, child, out);
	}

	/**
	 * The collapse for `switchNode`'s arm at `at`, or null when any structural gate refuses
	 * it. The gates run in the order they are documented on the type, and that order is what
	 * each refusal test discriminates: a fixture aimed at the binder-isolation gate must pass
	 * every shape gate above it.
	 */
	private static function candidateFor(scan: Scan, switchNode: QueryNode, at: Int): Null<Candidate> {
		final seams: Seams = scan.seams;
		final arm: QueryNode = switchNode.children[at];
		if (arm.kind != seams.caseBranchKind) return null;
		final kids: Array<QueryNode> = arm.children;
		if (patternRunLength(seams, kids) != 1) return null;
		final plain: QueryNode = kids[0];
		if (plain.children.length != 1) return null;
		final pat: QueryNode = plain.children[0];
		if (kids.length > 1 && kids[1].kind == seams.parenKind) return null;
		if (kids.length != COLLAPSIBLE_ARM_CHILD_COUNT) return null;
		final inner: QueryNode = kids[1];
		if (!seams.switchKinds.contains(inner.kind) || inner.children.length < MIN_INNER_CHILDREN) return null;
		final site: Site = {
			switchNode: switchNode,
			at: at,
			arm: arm,
			plain: plain,
			pat: pat,
			inner: inner,
			subject: inner.children[0]
		};
		for (use in binderUses(seams, site.subject)) {
			final candidate: Null<Candidate> = collapseAt(scan, site, use);
			if (candidate != null) return candidate;
		}
		return null;
	}

	/**
	 * The nodes the nested switch's subject could read the outer binder through: the subject itself
	 * when it is a bare identifier, the receiver of a field access when it is a bare identifier, or each
	 * bare-identifier ARGUMENT of a call subject when the grammar can spell an extractor. A callee is never
	 * a use — the call's own head is not a slot.
	 */
	private static function binderUses(seams: Seams, subject: QueryNode): Array<QueryNode> {
		return if (subject.kind == seams.identKind)
			[subject]
		else if (subject.kind == seams.fieldAccessKind)
			subject.children.length == 1 && subject.children[0].kind == seams.identKind ? [subject.children[0]] : []
		else if (seams.callKind == null || seams.extractorArrow == null || subject.kind != seams.callKind)
			[]
		else
			[ for (i in 1...subject.children.length) if (subject.children[i].kind == seams.identKind) subject.children[i] ];
	}

	/**
	 * The collapse of `site` when the nested switch reads the outer binder through `use`, or null
	 * when a gate refuses. A `use` that is not the subject itself is an extractor collapse.
	 */
	private static function collapseAt(scan: Scan, site: Site, use: QueryNode): Null<Candidate> {
		final seams: Seams = scan.seams;
		final binder: Null<String> = use.name;
		if (binder == null || CasePatternScan.startsUpper(binder)) return null;
		final resolvedBinder: Null<QueryNode> = isolatedBinder(scan, site.switchNode, site.arm, site.pat, use, binder);
		if (resolvedBinder == null) return null;
		final binderNode: QueryNode = resolvedBinder;
		if (MemberKinds.subtreeContainsAnyKind(site.pat, [seams.assignKind])) return null;
		final conditional: Null<String> = seams.conditionalKind;
		if (conditional != null && MemberKinds.subtreeContainsAnyKind(site.arm, [conditional])) return null;
		if (MemberKinds.subtreeContainsAnyKind(site.arm, seams.opaqueKinds)) return null;
		final innerArms: Array<QueryNode> = site.inner.children.slice(1);
		for (innerArm in innerArms) if (innerArm.kind != seams.caseBranchKind) return null;
		if (bindersCollide(seams, site.pat, binderNode, innerArms)) return null;
		final field: Null<QueryNode> = site.subject.kind == seams.fieldAccessKind ? site.subject : null;
		if (field != null && !fieldReadDirectly(scan, site, binderNode, field)) return null;
		final call: Null<QueryNode> = use == site.subject || field != null ? null : site.subject;
		return call != null && !extractorSound(seams, site.switchNode, site.pat, binderNode, call, use, innerArms)
			? null
			: emit(scan, {
				switchNode: site.switchNode,
				at: site.at,
				arm: site.arm,
				plain: site.plain,
				pat: site.pat,
				binderNode: binderNode,
				inner: site.inner,
				innerArms: innerArms,
				call: call,
				use: use,
				field: field
			});
	}

	/**
	 * Whether `call` may move into the binder's pattern slot as an extractor. It then runs while MATCHING, so:
	 * no pattern of the outer switch may hold an extractor and no inner wildcard arm may be anything but the
	 * unguarded trailing one (both change how often or in what order calls run); no name the call reads
	 * (an interpolated one included) may be bound by the outer or an inner pattern, since the extractor is
	 * evaluated outside those bindings; the call may not already spell the placeholder; and an inner
	 * pattern may not be an extractor itself.
	 */
	private static function extractorSound(
		seams: Seams, switchNode: QueryNode, pat: QueryNode, binderNode: QueryNode, call: QueryNode, use: QueryNode,
		innerArms: Array<QueryNode>
	): Bool {
		if (!outerPatternsExtractorFree(seams, switchNode) || !wildcardArmsSound(seams, innerArms)) return false;
		final read: Array<String> = [];
		readNames(seams, call, use, read);
		if (read.contains(seams.wildcardPatternName)) return false;
		final bound: Array<String> = [];
		boundNames(seams, pat, binderNode, bound);
		for (innerArm in innerArms) for (kid in innerArm.children) if (CasePatterns.isElement(kid, seams.shape)) {
			if (MemberKinds.subtreeContainsAnyKind(kid, seams.extractorKinds)) return false;
			boundNames(seams, kid, binderNode, bound);
		}
		return read.foreach(name -> !(bound.contains(name)));
	}

	/** Every identifier name `node` reads, `skip`'s own node aside. */
	private static function readNames(seams: Seams, node: QueryNode, skip: QueryNode, out: Array<String>): Void {
		final name: Null<String> = node.name;
		if (node != skip && name != null && (node.kind == seams.identKind || node.kind == seams.stringInterpIdentKind)) out.push(name);
		for (child in node.children) readNames(seams, child, skip, out);
	}

	/**
	 * The spliced arm run for `frame`, or null when a comment sits in a region the emission
	 * DISCARDS, when an inner arm cannot be decomposed, or when the coverage gate refuses.
	 * Every reproduced fragment is read out of the source here — the `case` lead, the slot
	 * around the binder, the label terminator — so no keyword spelling is hardcoded.
	 */
	private static function emit(scan: Scan, frame: Frame): Null<Candidate> {
		final source: String = scan.source;
		final armSpan: Null<Span> = frame.arm.span;
		final plainSpan: Null<Span> = frame.plain.span;
		final patSpan: Null<Span> = frame.pat.span;
		final binderSpan: Null<Span> = frame.binderNode.span;
		final innerSpan: Null<Span> = frame.inner.span;
		if (armSpan == null || plainSpan == null || patSpan == null || binderSpan == null || innerSpan == null) return null;
		if (LexicalRegions.commentIntersects(armSpan.from, plainSpan.from, scan.regions())) return null;
		if (LexicalRegions.commentIntersects(patSpan.from, binderSpan.from, scan.regions())) return null;
		if (LexicalRegions.commentIntersects(binderSpan.to, patSpan.to, scan.regions())) return null;
		final terminator: String = source.substring(patSpan.to, innerSpan.from).trim();
		if (terminator != LABEL_TERMINATOR || !innerGapsClean(scan, frame, innerSpan, armSpan)) return null;
		final spelled: Null<String> = extractorText(scan, frame);
		if (spelled == null) return null;
		final extractor: String = spelled;
		final label: Label = {
			extractor: extractor,
			lead: source.substring(armSpan.from, plainSpan.from),
			prefix: source.substring(patSpan.from, binderSpan.from),
			suffix: source.substring(binderSpan.to, patSpan.to),
			terminator: terminator
		};
		final parts: Array<InnerArm> = [];
		for (innerArm in frame.innerArms) {
			final part: Null<InnerArm> = splitInnerArm(scan, innerArm, terminator);
			if (part == null) return null;
			parts.push(part);
		}
		final kept: Null<Array<InnerArm>> = keptArms(scan, frame, parts);
		final field: Null<String> = frame.field?.name;
		final slotted: Null<Array<InnerArm>> = kept == null || field == null ? kept : structureSlots(scan.constructs, field, kept);
		return slotted == null ? null : { span: armSpan, text: slotted.map(render.bind(label)).join('\n') };
	}

	/**
	 * The inner arms the emitted run keeps, or null when the coverage gate refuses. An extractor collapse
	 * must open on a real pattern, since a leading catch-all would leave the call unevaluated.
	 */
	private static function keptArms(scan: Scan, frame: Frame, parts: Array<InnerArm>): Null<Array<InnerArm>> {
		final trailing: InnerArm = parts[parts.length - 1];
		final harmless: Bool = fallThroughHarmless(scan, frame.switchNode, frame.at);
		if (!trailing.catchAll && !harmless && !innerCovered(scan, frame)) return null;
		final kept: Array<InnerArm> = trailing.catchAll && trailing.body == '' && harmless ? parts.slice(0, parts.length - 1) : parts;
		return kept.length == 0 || (frame.call != null && kept[0].catchAll) ? null : kept;
	}

	/** Whether the inner arms match every value the inner subject can hold, by its declared type. */
	private static function innerCovered(scan: Scan, frame: Frame): Bool {
		final slots: Null<CaseSlotTypes> = scan.slots;
		final scope: Null<PatternNameScope> = scan.scope;
		if (slots == null || scope == null) return false;
		final type: Null<SlotType> = frame.call == null && frame.field == null
			? slots.slotAt(frame.switchNode, frame.pat, frame.binderNode)
			: slots.subjectType(frame.inner.children[0]);
		return type != null && slots.covers(type, frame.innerArms, scope);
	}

	/**
	 * Whether every region of the nested switch the emission DROPS — the `switch b {` header,
	 * the closing brace, the gaps between arms, and whatever trails the switch inside the arm
	 * — is free of a comment. Each is text that has nowhere to go once the switch is gone.
	 */
	private static function innerGapsClean(scan: Scan, frame: Frame, innerSpan: Span, armSpan: Span): Bool {
		final source: String = scan.source;
		final arms: Array<QueryNode> = frame.innerArms;
		final first: Null<Span> = arms[0].span;
		final last: Null<Span> = arms[arms.length - 1].span;
		if (first == null || last == null) return false;
		if (LexicalRegions.commentIntersects(innerSpan.from, first.from, scan.regions())) return false;
		if (LexicalRegions.commentIntersects(last.to, innerSpan.to, scan.regions())) return false;
		if (source.substring(innerSpan.to, armSpan.to).trim() != '') return false;
		for (i in 1...arms.length) {
			final prev: Null<Span> = arms[i - 1].span;
			final next: Null<Span> = arms[i].span;
			if (prev == null || next == null) return false;
			if (source.substring(prev.to, next.from).trim() != '') return false;
		}
		return true;
	}

	/**
	 * One inner arm cut into the fragments the splice reproduces: each pattern's text, the
	 * separators between them, the guard verbatim (the ` if (...)` spelling included), and the
	 * body after the label terminator. Null when the arm opens with something other than a
	 * spanned pattern (a `case var x:` capture projects as its own kind), when a pattern
	 * wrapper holds more than one child, or when a comment sits in a separator / before the
	 * guard — a region reproduced once per spliced arm, so a comment there would be DUPLICATED.
	 */
	private static function splitInnerArm(scan: Scan, arm: QueryNode, terminator: String): Null<InnerArm> {
		final seams: Seams = scan.seams;
		final source: String = scan.source;
		final kids: Array<QueryNode> = arm.children;
		final run: Int = patternRunLength(seams, kids);
		final armSpan: Null<Span> = arm.span;
		if (run == 0 || armSpan == null) return null;
		final nodes: Array<QueryNode> = [];
		final spans: Array<Span> = [];
		for (i in 0...run) {
			final plain: QueryNode = kids[i];
			// The whole-pattern wildcard node is its own pattern text; a plain wrapper holds it as its one child.
			final node: Null<QueryNode> = if (CasePatterns.isWildcard(plain, seams.shape))
				plain
			else if (plain.children.length == 1)
				plain.children[0]
			else
				null;
			if (node == null) return null;
			final span: Null<Span> = node.span;
			if (span == null) return null;
			nodes.push(node);
			spans.push(span);
		}
		final separators: Array<String> = [];
		for (i in 1...spans.length) {
			if (LexicalRegions.commentIntersects(spans[i - 1].to, spans[i].from, scan.regions())) return null;
			separators.push(source.substring(spans[i - 1].to, spans[i].from));
		}
		final headStart: Int = spans[spans.length - 1].to;
		final guardNode: Null<QueryNode> = run < kids.length && kids[run].kind == seams.parenKind ? kids[run] : null;
		var guard: String = '';
		var headEnd: Int = headStart;
		if (guardNode != null) {
			final guardSpan: Null<Span> = guardNode.span;
			if (guardSpan == null || LexicalRegions.commentIntersects(headStart, guardSpan.from, scan.regions())) return null;
			guard = source.substring(headStart, guardSpan.to);
			headEnd = guardSpan.to;
		}
		final rest: String = source.substring(headEnd, armSpan.to);
		final at: Int = firstNonSpace(rest);
		if (at == -1 || rest.substr(at, terminator.length) != terminator) return null;
		final wildcard: Bool = spans.length == 1 && guardNode == null && CasePatterns.isWildcard(kids[0], seams.shape);
		return {
			patterns: spans.map(span -> source.substring(span.from, span.to)),
			separators: separators,
			guard: guard,
			body: rest.substring(at + terminator.length).trim(),
			catchAll: wildcard
		};
	}

	/**
	 * Whether falling OUT of the collapsed run is indistinguishable from falling out of the
	 * nested switch — the property that lets an arm collapse with no inner catch-all, and lets
	 * an EMPTY inner catch-all merge into the outer one. All five clauses are load-bearing: an
	 * expression switch's arms must each yield a value (so it has no empty arm to fall into and
	 * this path is never sound for one); there must be a later arm at all; every later arm must
	 * be unguarded and EXTRACTOR-FREE (nothing new is EVALUATED — an extractor runs code
	 * while matching) and EMPTY (nothing new RUNS); and one of them must
	 * be a catch-all, which is what keeps the arm list exhaustive once coverage shrinks.
	 */
	private static function fallThroughHarmless(scan: Scan, switchNode: QueryNode, at: Int): Bool {
		final seams: Seams = scan.seams;
		if (!seams.switchStatementKinds.contains(switchNode.kind)) return false;
		final arms: Array<QueryNode> = switchNode.children;
		if (at + 1 >= arms.length) return false;
		final defaultKind: Null<String> = seams.defaultBranchKind;
		var catchAll: Bool = false;
		for (i in at + 1...arms.length) {
			final later: QueryNode = arms[i];
			if (MemberKinds.subtreeContainsAnyKind(later, seams.extractorKinds)) return false;
			if (defaultKind != null && later.kind == defaultKind) {
				if (later.children.length != 0) return false;
				catchAll = true;
			} else {
				if (later.kind != seams.caseBranchKind) return false;
				final kids: Array<QueryNode> = later.children;
				final run: Int = patternRunLength(seams, kids);
				if (run == 0 || kids.length != run) return false;
				if (run == 1 && CasePatterns.isWildcard(kids[0], seams.shape)) catchAll = true;
			}
		}
		return catchAll;
	}

	/**
	 * One spliced arm: the outer label with each inner pattern dropped into the binder's slot,
	 * the inner guard and label terminator verbatim, and the inner body. An empty body emits
	 * nothing after the terminator, so an empty arm stays empty.
	 */
	private static function render(label: Label, part: InnerArm): String {
		final buf: StringBuf = new StringBuf();
		buf.add(label.lead);
		for (i in 0...part.patterns.length) {
			if (i > 0) buf.add(part.separators[i - 1]);
			buf.add(label.prefix);
			// a catch-all matches whatever the extractor already evaluated in the arms before it
			if (!part.catchAll) buf.add(label.extractor);
			buf.add(part.patterns[i]);
			buf.add(label.suffix);
		}
		buf.add(part.guard);
		buf.add(label.terminator);
		if (part.body != '') buf.add(' ${part.body}');
		return buf.toString();
	}

	/**
	 * The binder's occurrence inside the outer pattern, or null when the name is NOT isolated to
	 * exactly two mentions: that one and the nested switch's subject. A third mention is a read
	 * the splice would strand (the deep pattern rebinds the slot per arm) or a re-binding that
	 * changes what the name means. Three node shapes count as a mention: an ordinary identifier,
	 * a string-interpolation identifier (a `'$b'` read is NOT an `identKind`, and missing it
	 * would leave a dangling read behind the fix), and a case-pattern binder (`case var b:`).
	 * A body use of the binder is deliberate future work; the `=`-capture
	 * form (`case P(b = ...)`) is refused by its OWN gate: a capture spells its bound name with
	 * an ordinary identifier, so it satisfies this one.
	 */
	private static function isolatedBinder(
		scan: Scan, switchNode: QueryNode, arm: QueryNode, pat: QueryNode, use: QueryNode, binder: String
	): Null<QueryNode> {
		final seams: Seams = scan.seams;
		final all: Array<QueryNode> = [];
		mentions(seams, arm, binder, all);
		if (all.length != BINDER_MENTION_COUNT || !all.contains(use)) return null;
		final inPattern: Array<QueryNode> = [];
		mentions(seams, pat, binder, inPattern);
		if (inPattern.length != 1) return null;
		final node: QueryNode = inPattern[0];
		if (node == use) return null;
		// The splice turns `switch binder` into a sub-pattern, which is only the same program when the
		// binder CAPTURES; a bare name a constant may claim compares, and `switch binder` reads another binding.
		final resolve: QueryNode -> Null<QueryNode> = CasePatternScan.subjectResolver(scan.tree, seams.shape);
		final slots: Null<CaseSlotTypes> = scan.slots;
		final typedSlot: Null<PatternIdent -> Bool> = slots?.slotProof(switchNode, pat);
		return CasePatterns.provesCaptureAt(arm, switchNode, node, resolve, scan.scope, scan.tree, seams.shape, typedSlot)
			|| (slots != null && slots.compiledCapture(switchNode, pat, node))
			? node : null;
	}

	/** Every node in `node`'s subtree that MENTIONS `binder` — see `isolatedBinder` for the three shapes. */
	private static function mentions(seams: Seams, node: QueryNode, binder: String, out: Array<QueryNode>): Void {
		if (
			node.name == binder
			&& (node.kind == seams.identKind || node.kind == seams.stringInterpIdentKind || seams.binderKinds.contains(node.kind))
		)
			out.push(node);
		for (child in node.children) mentions(seams, child, binder, out);
	}

	/**
	 * Whether an inner pattern binds a name the OUTER pattern already binds in ANOTHER slot. The
	 * splice lands both in one pattern — `case P(a, b):` over an inner `case Q(a):` emits
	 * `case P(a, Q(a))`, which Haxe rejects with `Variable a is bound multiple times`, while the
	 * nested form merely shadowed. Only the binder's OWN slot is exempt: that is the slot being
	 * replaced, and the isolation gate already proved its name occurs nowhere else in the arm.
	 */
	private static function bindersCollide(seams: Seams, pat: QueryNode, binderNode: QueryNode, innerArms: Array<QueryNode>): Bool {
		final outer: Array<String> = [];
		boundNames(seams, pat, binderNode, outer);
		if (outer.length == 0) return false;
		for (innerArm in innerArms) for (kid in innerArm.children) if (CasePatterns.isElement(kid, seams.shape)) {
			final inner: Array<String> = [];
			boundNames(seams, kid, binderNode, inner);
			for (name in inner) if (outer.contains(name)) return true;
		}
		return false;
	}

	/**
	 * Every name a pattern subtree BINDS: an identifier or a case-pattern binder whose name is
	 * neither the wildcard nor a capitalised constructor reference, `skip`'s own node aside.
	 * A conservative over-read (a structure pattern's field label reads as a name) can only
	 * REFUSE a collapse, never admit one.
	 */
	private static function boundNames(seams: Seams, node: QueryNode, skip: QueryNode, out: Array<String>): Void {
		final name: Null<String> = node.name;
		if (
			node != skip && name != null && name != seams.wildcardPatternName
			&& !CasePatternScan.startsUpper(name)
			&& (node.kind == seams.identKind || seams.binderKinds.contains(node.kind))
		)
			out.push(name);
		for (child in node.children) boundNames(seams, child, skip, out);
	}

	/** The length of `kids`' LEADING run of case-pattern wrappers. */
	private static function patternRunLength(seams: Seams, kids: Array<QueryNode>): Int {
		var run: Int = 0;
		while (run < kids.length && CasePatterns.isElement(kids[run], seams.shape)) run++;
		return run;
	}

	/** The index of `text`'s first non-whitespace character, or -1 when it has none. */
	private static function firstNonSpace(text: String): Int {
		for (i in 0...text.length) {
			final code: Int = text.fastCodeAt(i);
			if (code != ' '.code && code != '\t'.code && code != '\n'.code && code != '\r'.code) return i;
		}
		return -1;
	}

	/** The seam kinds both passes read, or null when the grammar leaves a required one unset. */
	private static function resolveSeams(plugin: GrammarPlugin): Null<Seams> {
		final shape: RefShape = plugin.refShape();
		final switchKinds: Array<String> = shape.switchKinds ?? [];
		final caseBranchKind: Null<String> = shape.caseBranchKind;
		final plainKind: Null<String> = shape.plainCasePatternKind;
		final wildcard: Null<String> = shape.wildcardPatternName;
		final parenKind: Null<String> = shape.parenKind;
		final assignKind: Null<String> = shape.assignKind;
		return switchKinds.length == 0 || caseBranchKind == null || plainKind == null || wildcard == null || parenKind == null
			|| assignKind == null
			? null
			: {
				shape: shape,
				switchKinds: switchKinds,
				switchStatementKinds: shape.switchStatementKinds ?? [],
				caseBranchKind: caseBranchKind,
				defaultBranchKind: shape.defaultBranchKind,
				wildcardPatternName: wildcard,
				identKind: shape.identKind,
				parenKind: parenKind,
				assignKind: assignKind,
				stringInterpIdentKind: shape.stringInterpIdentKind,
				binderKinds: shape.casePatternBinderKinds ?? [],
				extractorKinds: shape.casePatternExtractorKinds ?? [],
				callKind: shape.callKind,
				fieldAccessKind: shape.fieldAccessKind,
				extractorArrow: (shape.casePatternExtractorKinds ?? []).length == 0 ? null : shape.casePatternExtractorArrow,
				conditionalKind: shape.conditionalMemberKind,
				opaqueKinds: shape.opaqueKinds ?? []
			};
	}

	/**
	 * The extractor text every spliced arm puts before its inner pattern: the nested switch's call
	 * with the binder argument replaced by the placeholder, then the arrow. Empty for a bare-binder
	 * collapse; null when the grammar or the spans cannot spell one.
	 */
	private static function extractorText(scan: Scan, frame: Frame): Null<String> {
		final call: Null<QueryNode> = frame.call;
		if (call == null) return '';
		final callSpan: Null<Span> = call.span;
		final useSpan: Null<Span> = frame.use?.span;
		final arrow: Null<String> = scan.seams.extractorArrow;
		if (callSpan == null || useSpan == null || arrow == null) return null;
		final source: String = scan.source;
		return source.substring(callSpan.from, useSpan.from)
			+ scan.seams.wildcardPatternName
			+ source.substring(useSpan.to, callSpan.to)
			+ ' $arrow ';
	}

	/**
	 * Whether no PATTERN of any arm of the outer switch, the collapsing arm's own included, holds an
	 * extractor. An extractor that shares a column with the moved call changes how many times the call
	 * runs, and one right of the binder's slot changes the order of the calls; bodies and guards are
	 * not read.
	 */
	private static function outerPatternsExtractorFree(seams: Seams, switchNode: QueryNode): Bool {
		for (arm in switchNode.children) if (arm.kind == seams.caseBranchKind) {
			final kids: Array<QueryNode> = arm.children;
			for (i in 0...patternRunLength(seams, kids)) if (MemberKinds.subtreeContainsAnyKind(kids[i], seams.extractorKinds))
				return false;
		}
		return true;
	}

	/**
	 * Whether the only inner arm that spells the wildcard as a pattern, parenthesised or not, is an unguarded,
	 * single-pattern TRAILING one written bare. The matcher drops an extractor whose pattern is the wildcard,
	 * so any other wildcard arm would leave the call unevaluated or evaluated in another order than the
	 * nested form.
	 */
	private static function wildcardArmsSound(seams: Seams, innerArms: Array<QueryNode>): Bool {
		for (at => innerArm in innerArms) {
			final kids: Array<QueryNode> = innerArm.children;
			final run: Int = patternRunLength(seams, kids);
			final trailing: Bool = at == innerArms.length - 1 && run == 1 && (run >= kids.length || kids[run].kind != seams.parenKind);
			for (i in 0...run) {
				final head: QueryNode = kids[i].children.length == 1 ? kids[i].children[0] : kids[i];
				final bare: Bool = CasePatterns.isWildcard(kids[i], seams.shape);
				if (spelledWildcard(seams, head) && !(trailing && bare)) return false;
			}
		}
		return true;
	}

	/** Whether `node`, parentheses peeled at any depth, is the wildcard pattern: the whole-pattern node or a nested `_`. */
	private static function spelledWildcard(seams: Seams, node: QueryNode): Bool {
		var inner: QueryNode = node;
		while (inner.kind == seams.parenKind && inner.children.length == 1) inner = inner.children[0];
		// `_ | _` is a wildcard to the matcher too; one wildcard side leaves the other side to run the call.
		return inner.kind == seams.shape.orPatternKind
			? inner.children.foreach(side -> spelledWildcard(seams, side))
			: CasePatterns.isWildcard(inner, seams.shape) || (inner.kind == seams.identKind && inner.name == seams.wildcardPatternName);
	}

	/**
	 * Whether `field`, the field the nested switch reads off the binder `binderNode` of the outer pattern, is plain storage
	 * of the binder's slot type, so the structure pattern that replaces the read sees what the read saw.
	 */
	private static function fieldReadDirectly(scan: Scan, site: Site, binderNode: QueryNode, field: QueryNode): Bool {
		final slots: Null<CaseSlotTypes> = scan.slots;
		final name: Null<String> = field.name;
		if (slots == null || name == null) return false;
		final type: Null<SlotType> = slots.slotAt(site.switchNode, site.pat, binderNode);
		return type != null && slots.readsFieldDirectly(type, name);
	}

	/**
	 * `parts` with each pattern held in the structure pattern `{field: pattern}` the grammar's constructs build. A catch-all
	 * stays bare: it matches the slot whatever its fields hold. Null when the grammar builds no such pattern.
	 */
	private static function structureSlots(build: Null<Constructs>, field: String, parts: Array<InnerArm>): Null<Array<InnerArm>> {
		if (build == null) return null;
		final out: Array<InnerArm> = [];
		for (part in parts) {
			if (part.catchAll) {
				out.push(part);
				continue;
			}
			final wrapped: Array<String> = [];
			for (text in part.patterns) {
				final inner: Null<Built> = build.copied(text, new Span(0, text.length), ConstructKind.Expression);
				if (inner == null) return null;
				final present: Built = inner;
				final slot: Null<Built> = build.structureLiteral([{ name: field, value: present }]);
				if (slot == null) return null;
				wrapped.push(slot.text);
			}
			out.push({
				patterns: wrapped,
				separators: part.separators,
				guard: part.guard,
				body: part.body,
				catchAll: false
			});
		}
		return out;
	}

}
