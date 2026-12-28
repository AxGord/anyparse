package anyparse.check.common.members;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.FindingWindow;
import anyparse.check.Check.OptionKeyed;
import anyparse.check.Check.VolatileMessage;
import anyparse.check.Check.WindowAnchored;
import anyparse.check.common.members.MemberInitDeps.InitOrderConstraint;
import anyparse.check.common.members.MemberOrderReason.OrderKeys;
import anyparse.check.common.members.MemberSlots.MemberRank;
import anyparse.check.common.members.MemberSlots.OrderedMember;
import anyparse.check.common.members.MemberSpacing.LayoutIssue;
import anyparse.check.common.members.MemberSpacing.SpacingPolicy;
import anyparse.check.common.members.MisplacedMembers.MisplacedMember;
import anyparse.check.scan.EnumAbstractForms;
import anyparse.ds.InOrder;
import anyparse.query.CondDirectives;
import anyparse.query.LexicalRegions;
import anyparse.query.SourceComments;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoProvider;
import anyparse.util.Compare;
import haxe.Exception;

/**
 * One container's sort context, its maps keyed by `groupKey` (section, condition, branch
 * shape). `groupFirst` is the first-occurrence source index of every conditional block - it
 * orders the PINNED blocks at their section end (the pre-existing shape) and doubles as the
 * ordinal that keeps a content-ranked block contiguous.
 * `ranked` carries the same index for exactly those blocks that passed all
 * three content-ranking gates, and `rankedInline` names those of them that hold nothing but
 * `inline` fields - the blocks that LEAD the plain members of their rank instead of trailing
 * them. `documentedFirst` is the file's `separateDocumentedSubgroup` option: the documented fields of a rank (`MemberDocs`)
 * lead its plain members.
 */
typedef SortPlan = {
	final groupFirst: Map<String, Int>;
	final ranked: Map<String, Int>;
	final rankedInline: Array<String>;
	final documentedFirst: Bool;
}

/**
 * What one fix pass knows of its file beside the text: `movableArglessNew` relaxes the side-effecting init constraint for a
 * pure argless `new` (an ORDER option of `apq.json`, read by the fix path only), `budget` is the file's review budget, and
 * `index` with `file` answers the build-macro gate.
 */
private typedef FixOptions = {
	final movableArglessNew: Bool;
	final budget: Int;
	final index: Null<SymbolIndex>;
	final file: Null<String>;
}

/**
 * One file as a pass over its containers reads it, resolved the same way by the report and the fix. `spacing` is the file's
 * spacing context (`MemberSpacing.policyOf`: the subgroup options and the writer's member-gap policy).
 */
private typedef LayoutScan = {
	final source: String;
	final shape: RefShape;
	final metaKinds: Array<String>;
	final accessors: Map<Int, Bool>;
	final regions: Array<LexRegion>;
	final directives: Array<CondDirective>;
	final spacing: SpacingPolicy;
	final valueStarts: Array<Int>;
}

/**
 * The `member-order` check and its reordering autofix: verifies a types members follow the canonical rank order (constants, properties,
 * fields, constructor, accessors, instance methods, static methods; public before private) with rank groups blank-line separated, and
 * rewrites them into that order when fixing. Within one rank plain unconditional members carry a sub-order (`subRank`): `inline` members
 * lead, then initialized fields lead init-less ones; the Accessor rank is exempt so a get/set pair keeps its source adjacency.
 * The side-effecting constraint pairs the side-effecting initializer only with another INITIALIZED same-phase field - an
 * init-less field runs no code in the init phase, so crossing it is unobservable. The REPORT path skips ONE pair the language itself pins:
 * a member whose initializer READS the sibling immediately above it cannot legally precede that sibling, so `outOfOrder` passes over
 * that pair and keeps scanning. That is per PAIR, not per container - consulting the fix path whole-container `reorderRefusal` here would
 * take the other order findings in the same container with it - and it shares `initReadsSibling` with
 * the constraint set the fix path sorts under, so the two gates cannot disagree. A conditional block
 * still moves as ONE atomic unit, branches and all: `#if` / `#elseif` / `#else` / `#end` is a single
 * group whose members sort within their own branch, so the construct is regenerated rather than flattened. Such a block sorts by its
 * CONTENT: when every member of the block carries the same `MemberRank`, the block sorts at that rank among the plain members of its
 * section, trailing them WITHIN the rank - crossing a rank boundary is what content ranking is for, position inside one rank is not, save
 * for the inline-field block below - so a guarded `public var` no longer trails the private instance fields it outranks. A block that
 * holds nothing but `inline` FIELDS is the single exception to that trailing: it LEADS the plain members of its rank (`uniformInline` /
 * `leadsRank`), which extends the inline-leads sub-order across the conditional boundary - an `#if` of `static inline final` constants
 * belongs with the constants at the top of the type, not below the initialized `static final` fields it shares rank 0 with. Methods and
 * accessors are excluded there even when `inline`, so a guarded platform implementation still goes to its section end and a get/set pair
 * keeps its adjacency; a block mixing inline and non-inline members has no sub-order of its own and keeps trailing its rank. A block is
 * one `groupKey` bucket (section, condition, branch shape), the same granularity the pinned order already used: a construct declaring both
 * fields and methods under one condition splits into one block per section, and each is ranked on its own. Content ranking is gated three
 * ways, and any doubt pins the block back to its section end (`comparePinned`, the pre-existing shape): (1) all members of the block must
 * share ONE rank, since a mixed-rank block would have to be split and atomicity beats ordering; (2) every byte of the conditional
 * construct must be accounted for by a member slot, an absorbed lead doc, a REGENERABLE directive line, or whitespace, and the `#end` line
 * must end there - anything else (a stray `;`, which projects as `EmptySemiMember` and is no collected member; a note on a directive line,
 * which the regenerated directive has nowhere to put; a note after the `#end`, which the rebuild drops or re-attaches to the wrong member)
 * would be lost or misplaced; (3) no field initializer may tie the block to its position, in EITHER direction - a field in the block whose
 * initializer has a side effect or reads another same-phase field, or a field outside it whose initializer reads one inside. Those gates
 * are deliberately INDEPENDENT of the `movableArglessNew` option below: `compareOrder` is shared by the REPORT path (`layoutIssues` ->
 * `firstLayoutIssue`) and the FIX path, and the report path reads no
 * ORDER option the fix does not read from the same file (the spacing-only
 * `separateInlineSubgroup` decides no rank and no sort; `separateDocumentedSubgroup` sorts the documented fields of one rank
 * first, through `SortPlan.documentedFirst`, resolved identically by both paths), so a rank that depended on an option only
 * one path read would make the two disagree and the fix would never converge. A
 * gate on position-sensitive constructs in the CONDITION of the `#if` itself is a
 * documented NO-OP for this grammar: a Haxe conditional-compilation condition is a pure compile-time define expression evaluated before
 * parsing, with no ordered declaration and no `#define`, so nothing in it has a position that could matter - a grammar that grows one must
 * add that gate here. A container holding an `#else` shape the branch model refuses (nested, spanning two
 * sections, or with an empty first branch), a conditional region holding bytes no member slot covers, an
 * `@:meta` run written above a member-level `#if` (covered by no slot at all, so the rebuild would DROP it - `rebuiltSpanCovered`), or a
 * construct whose COEXISTING members span two sections (`splitsCoexistingRegion`: splitting it per section lifts a field out of the region
 * its author wrote, away from the method that uses it, and re-derives a nested condition as a conjunct at the new site) - keeps its
 * order (the finding stays report-only) but still gets its rank-group spacing normalised, including the blank lines that set each
 * member-level `#if`/`#end` block off from its neighbours. A FIELD initializer no longer refuses a whole container: the pairs whose
 * current relative order the init phase fixes come back from `MemberInitDeps.orderConstraints` and the sort is a linear extension
 * of them, so every member no constraint holds still reaches its canonical slot and only a container they leave nothing to move in
 * declines (`initPin`). So an emitted edit no longer implies a canonical container, and the finding that survives one carries its
 * pin as the `declineReason`. One residual report-only case is specific to content ranking: a moved block that flips with
 * a same-phase side-effecting UNCONDITIONAL initializer is flagged and then bails to spacing-only. Demoting the block and re-sorting would
 * close it, but the sole trigger is the side-effecting constraint - the one the `movableArglessNew` option relaxes - so a retry would
 * reintroduce exactly the report/fix option disagreement the config-independent gates exist to prevent. The finding is the same advisory
 * shape the rule already produces for a plain unsafe container, and neither client nor this repo holds an instance of it. A container in a
 * type that transitively carries a BUILD MACRO is gated separately, and only on the FIX path (`macroBuiltMetaOrderKept`, which needs the
 * run`\s `SymbolIndex`): the relative order of its ANNOTATED members is preserved, because a build macro reads the field list in
 * declaration order and dispatches on metadata - Pony`\s `DeclaratorBuilder` turns `@:arg` fields into constructor PARAMETERS that way.
 * The opt-in `movableArglessNew` option (apq.json rule options, default OFF) relaxes that unsafe bail for a pure argless-`new`
 * initializer (`x = new T()`), which the project accepts as order-movable - reordering two independent allocations only changes their
 * relative construction order, unobservable without cross-init data flow.
 */
@:nullSafety(Strict)
final class MemberOrder extends RuleBase implements ConfigAware implements VolatileMessage implements OptionKeyed implements WindowAnchored {

	/**
	 * The source lines a single reorder may MOVE before `fix` declines it and emits only the
	 * spacing part, leaving the finding reported and the order alone.
	 *
	 * The unit is the genuinely-moved SET (`relocatedLines`), never the container: a member that
	 * merely shifts because another one crossed it costs a reviewer nothing, so the budget asks how
	 * much of the type has to be re-read. What it still refuses is a canonical order that is a
	 * wholesale reshuffle of a large type - a diff a reviewer reverts rather than checks, which is
	 * what a whole-container permutation of such a type produced twice before the budget existed.
	 * Splitting the type is `apq move-member` territory anyway. A project or one run may raise it: the `maxRelocatedLines`
	 * option of `apq.json`, which `lint --fix --review-budget` overlays for its run (`withBudget`).
	 */
	private static inline final MAX_RELOCATED_LINES: Int = 200;

	/**
	 * The linter's memoised per-file config resolver; null when run outside it (falls
	 * back to `LintConfig.discover`) - read for the rule options (`optionOn`).
	 */
	private var _resolveConfig: Null<(String) -> LintConfig> = null;

	/** The window the next run's findings must start in (`setWindow`); null reports each type's first offender. */
	private var _window: Null<FindingWindow> = null;

	public function new() {
		super(
			MemberOrderOptions.RULE_ID,
			'type members not in canonical order (constants, properties, fields, constructor, accessors, instance methods, static '
			+ 'methods; public before private; within one rank inline members lead, then initialized declarations lead init-less ones; '
			+ 'conditional members grouped into one #if block per condition and branch shape, sorted at the rank their members share and '
			+ 'leading it when the block holds only inline fields - or pinned to the end of their section when they span several ranks) '
			+ 'or rank groups and conditional blocks not separated by blank lines',
			RuleCategory.Members
		);
	}

	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void {
		_resolveConfig = resolve;
	}

	public function setWindow(window: Null<FindingWindow>): Void {
		_window = window;
	}

	public function messageIdentity(message: String): String {
		return MessageMask.maskRestAfter(message, MemberOrderReason.REASON_LEAD);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final shape: RefShape = plugin.refShape();
		if (!applicable(shape)) return [];
		final provider: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
		final window: Null<FindingWindow> = _window;
		return RunScan.collect(files, plugin, (entry, tree, violations) -> {
			final regions: Array<LexRegion> = plugin.lexicalRegions(entry.source);
			final scan: LayoutScan = {
				source: entry.source,
				shape: shape,
				metaKinds: plugin.metaShape().metaKinds,
				accessors: provider != null ? provider.propertyAccessors(entry.source) : [],
				regions: regions,
				directives: CondDirectives.scan(entry.source, shape, () -> regions),
				spacing: MemberSpacing.policyOf(
					entry.file, plugin, optionOn(entry.file, MemberOrderOptions.SEPARATE_INLINE_SUBGROUP),
					optionOn(entry.file, MemberOrderOptions.SEPARATE_DOCUMENTED_SUBGROUP), _configNotes
				),
				valueStarts: EnumAbstractForms.valueStarts(plugin, tree)
			};
			final asked: Null<(Span) -> Bool> = window == null ? null : window(entry.file, entry.source);
			for (container in orderedContainers(tree, shape)) for (issue in layoutIssues(container, scan, asked)) violations.push({
				file: entry.file,
				span: issue.member.span,
				rule: id(),
				severity: Severity.Info,
				message: issue.message
			});
		});
	}

	/**
	 * Reorder each flagged container's members into canonical order and normalise the
	 * blank lines between rank groups. Re-parses `source`, emits edits only for a
	 * container one of whose members a passed violation names; a
	 * container whose field initializers make reordering unsafe degrades to
	 * spacing-only edits - the blank-line normalisation still lands, the order
	 * finding stays report-only (see the class doc).
	 */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		final shape: RefShape = plugin.refShape();
		return applicable(shape)
			? RunScan.edits(plugin, source, tree -> {
				final provider: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
				final movableArglessNew: Bool = violations.length > 0
					&& optionOn(violations[0].file, MemberOrderOptions.MOVABLE_ARGLESS_NEW);
				final spacing: SpacingPolicy = violations.length > 0
					? MemberSpacing.policyOf(
						violations[0].file, plugin, optionOn(violations[0].file, MemberOrderOptions.SEPARATE_INLINE_SUBGROUP),
						optionOn(violations[0].file, MemberOrderOptions.SEPARATE_DOCUMENTED_SUBGROUP), _configNotes
					)
					: { separateInline: false, separateDocumented: false, writer: null };
				// Keyed by the flagged member's slot start — so a container that declines can write its reason onto the
				// very findings that reported it, rather than the caller inferring one from an empty edit list.
				final flagged: Map<Int, Violation> = [];
				for (v in violations) {
					final span: Null<Span> = v.span;
					if (span != null) flagged[span.from] = v;
				}
				final edits: Array<{ span: Span, text: String }> = [];
				// The file this pass is rewriting, for the build-macro gate: every violation a fix pass is
				// handed belongs to ONE file, the same source the per-file config option above is read from.
				// Null when the pass carries no violation — nothing to reorder anyway — which the gate reads
				// as "no file named" and answers from the whole index, as it did before it could be told.
				final file: Null<String> = violations.length > 0 ? violations[0].file : null;
				final budget: Int = violations.length > 0
					? LintConfig.resolveWith(_resolveConfig, violations[0].file).intOption(id(), MemberOrderOptions.BUDGET)
						?? MAX_RELOCATED_LINES
					: MAX_RELOCATED_LINES;
				final regions: Array<LexRegion> = plugin.lexicalRegions(source);
				final scan: LayoutScan = {
					source: source,
					shape: shape,
					metaKinds: plugin.metaShape().metaKinds,
					accessors: provider != null ? provider.propertyAccessors(source) : [],
					regions: regions,
					directives: CondDirectives.scan(source, shape, () -> regions),
					spacing: spacing,
					valueStarts: EnumAbstractForms.valueStarts(plugin, tree)
				};
				final options: FixOptions = {
					movableArglessNew: movableArglessNew,
					budget: budget,
					index: index,
					file: file
				};
				for (container in orderedContainers(tree, shape)) emitReorder(edits, container, scan, flagged, options, plugin);
				return edits;
			})
			: [];
	}

	public function acceptedOptions(): Array<String> {
		return [
			MemberOrderOptions.BUDGET,
			MemberOrderOptions.MOVABLE_ARGLESS_NEW,
			MemberOrderOptions.SEPARATE_INLINE_SUBGROUP,
			MemberOrderOptions.SEPARATE_DOCUMENTED_SUBGROUP
		];
	}

	/**
	 * Whether `file`'s `apq.json` turns the boolean `member-order` option `key` on (every one
	 * defaults to OFF): `movableArglessNew`, read by the fix path, and the `separateInlineSubgroup` /
	 * `separateDocumentedSubgroup` pair (through `MemberSpacing.policyOf`), read by BOTH paths from the same file so the report and
	 * the fix cannot disagree about the gap or the order they govern.
	 */
	private function optionOn(file: String, key: String): Bool {
		return LintConfig.resolveWith(_resolveConfig, file).boolOption(id(), key) == true;
	}

	/**
	 * The section a rank belongs to: 0 = fields, 1 = constructor, 2 = methods. A
	 * conditional member sorts to the END of its own section, never across one.
	 */
	private static inline function sectionOf(rank: MemberRank): Int {
		return if (rank < Constructor) 0 else if (rank == Constructor) 1 else 2;
	}

	/**
	 * The within-rank sub-order of a plain unconditional member: `inline` members lead their
	 * rank; under `separateDocumentedSubgroup` a documented field leads within each inline part; and among fields an initialized
	 * declaration leads an init-less one. The keys weigh in that order, so they compose lexicographically. The caller
	 * exempts the Accessor rank: a get/set pair must keep its source adjacency even when
	 * only one half is inline.
	 */
	private static inline function subRank(m: OrderedMember, plan: SortPlan): Int {
		return (m.isInline ? 0 : 1) << 2 | (plan.documentedFirst && m.documented ? 0 : 1) << 1 | (m.initNode != null ? 0 : 1);
	}

	/**
	 * The block ordinal of a member whose conditional block earned a content rank - the source
	 * index of the block's first member, shared by every member of the block so the block sorts
	 * as one contiguous unit - or null when the member is unconditional or its block stayed
	 * pinned.
	 */
	private static inline function rankedOrdinalOf(m: OrderedMember, plan: SortPlan): Null<Int> {
		final cond: Null<String> = m.condition;
		return cond == null ? null : plan.ranked[groupKey(sectionOf(m.rank), cond, MemberSlots.branchSignatureOf(m))];
	}

	/**
	 * The `computeGroupFirst` / `compareOrder` map key for a member's conditional block: keyed by
	 * section so a condition shared across two sections keeps a distinct block per section, and by
	 * branch shape (`branchSignatureOf`) so only constructs with the SAME `#elseif` / `#else` chain
	 * merge - two `#if X` blocks still coalesce, an `#if X` and an `#if X ... #else` never do.
	 */
	private static inline function groupKey(section: Int, cond: String, signature: String): String {
		return '$section $cond $signature';
	}

	/**
	 * Order two members of ONE construct by the branch they were declared in, so its branches keep
	 * their source order and each sorts internally instead of interleaving.
	 */
	private static inline function compareBranch(a: OrderedMember, b: OrderedMember): Int {
		return MemberSlots.branchIndexOf(a) - MemberSlots.branchIndexOf(b);
	}

	/**
	 * `compareOrder`'s pinned key of `m`, whose ranked-block ordinal is `ordinal`: 1 for a conditional member of
	 * no ranked block, which sinks, else 0.
	 */
	private static inline function pinnedKey(m: OrderedMember, ordinal: Null<Int>): Int {
		return m.condition != null && ordinal == null ? 1 : 0;
	}

	/**
	 * `compareOrder`'s within-rank step of `m`, whose ranked-block ordinal is `ordinal`: 0 for a plain member, and for a
	 * member of a content-ranked block -1 when the block leads its rank, 1 when it trails the plain members.
	 */
	private static inline function blockStep(m: OrderedMember, ordinal: Null<Int>, plan: SortPlan): Int {
		return if (ordinal == null) 0 else if (leadsRank(m, plan)) -1 else 1;
	}

	/** The members of `container` as `scan` ranks them. */
	private static inline function membersOf(container: QueryNode, scan: LayoutScan): Array<OrderedMember> {
		return MemberSlots.collectMembers(
			container, scan.source, scan.shape, scan.metaKinds, scan.accessors, scan.regions, scan.valueStarts, scan.directives
		);
	}

	/**
	 * Total source lines the reorder genuinely MOVES: the extent of every member that falls
	 * outside a longest common subsequence of the current and the sorted list, compared by node
	 * identity. Members of that subsequence keep their relative order, so a line diff of the
	 * rebuilt region leaves them untouched and they cost nothing to review.
	 *
	 * Counting SLOTS whose occupant changed instead charges the whole container for one member
	 * crossing it - a constant lifted from the end of a type to the front puts every member
	 * between into a new slot, while a reader sees ONE line move. The subsequence is weighted by
	 * line extent rather than by member count because a line diff matches LINES: keeping the
	 * heaviest common run is what actually minimises the review.
	 */
	private static function relocatedLines(members: Array<OrderedMember>, sorted: Array<OrderedMember>, source: String): Int {
		inline function extentOf(span: Span): Int {
			var lines: Int = 1;
			for (at in span.from ... span.to) if (source.fastCodeAt(at) == '\n'.code) lines++;
			return lines;
		}
		final extent: Array<Int> = [ for (m in members) extentOf(m.span) ];
		var total: Int = 0;
		for (n in extent) total += n;
		// `sorted` is a permutation of `members`, so a common subsequence of the two is exactly an
		// increasing run of source indices within `sorted` - the heaviest one is a line-weighted
		// longest-increasing-subsequence over those indices.
		final index: Array<Int> = sorted.map(m -> m.index);
		var kept: Int = 0;
		for (i => inRun in InOrder.kept(index, i -> extent[index[i]])) if (inRun) kept += extent[index[i]];
		return total - kept;
	}

	/** Whether the grammar supplies the kind-sets the check needs. */
	private static function applicable(shape: RefShape): Bool {
		return (shape.visibilityContainerKinds ?? []).length > 0
			&& (shape.memberDeclKinds ?? []).length > 0
			&& (shape.visibilityModifierKinds ?? []).length > 0
			&& shape.defaultVisibilityModifierText != null;
	}

	/** Every container of `tree` whose members the rule orders, an outer one before those inside it. */
	private static function orderedContainers(tree: QueryNode, shape: RefShape): Array<QueryNode> {
		final ordered: Bool = (shape.visibilityContainerKinds ?? []).contains(tree.kind) || tree.kind == shape.enumAbstractDeclKind;
		final found: Array<QueryNode> = ordered ? [tree] : [];
		return found.concat(tree.children.flatMap(child -> orderedContainers(child, shape)));
	}

	/**
	 * Emit the reorder edits for `container` when a passed violation names one of its members (the first offender in a whole run,
	 * any in a narrowed one) and the rebuild can place its bytes: sort ALL the members by rank within the init phase's
	 * constraints, then rebuild the member region as a single edit - blank-line separating rank groups and comment-led slots - or, for
	 * `#if`-guarded members, a rebuilt region with regenerated `#if`/`#end`
	 * directives. Falls back to in-place slot swaps when an inter-member gap holds
	 * non-whitespace a rebuild would silently drop. A container whose bytes the rebuild cannot place names its gate through
	 * `reorderRefusal`, and one the init phase leaves nothing to move in names its constraint through `initPin`; both degrade
	 * to `emitSpacingOnly`, so the blank-line normalisation between rank groups still lands and the order stays untouched.
	 */
	private static function emitReorder(
		edits: Array<{ span: Span, text: String }>, container: QueryNode, scan: LayoutScan, flagged: Map<Int, Violation>,
		options: FixOptions, plugin: GrammarPlugin
	): Void {
		final source: String = scan.source;
		final shape: RefShape = scan.shape;
		final regions: Array<LexRegion> = scan.regions;
		final directives: Array<CondDirective> = scan.directives;
		final members: Array<OrderedMember> = membersOf(container, scan);
		if (members.length < 2) return;
		final plan: SortPlan = computePlan(members, scan);
		final spacing: SpacingPolicy = MemberSpacing.forContainer(scan.spacing, container.kind);
		final bad: Null<LayoutIssue> = firstLayoutIssue(members, source, plan, spacing);
		if (bad == null) return;
		final reported: Array<OrderedMember> = members.filter(m -> flagged.exists(m.span.from));
		if (reported.length == 0) return;
		final decline: ((OrderedMember) -> String) -> Void = reasonOf -> for (m in reported) {
			final finding: Null<Violation> = flagged[m.span.from];
			if (finding != null) finding.declineReason = reasonOf(m);
		};
		if (bad.reportOnly == true) {
			decline(_ -> 'the finding asks for a human edit, so the fix has no change to make');
			return;
		}
		final constraints: Array<InitOrderConstraint> = MemberInitDeps.orderConstraints(members, shape, source, options.movableArglessNew);
		final canonical: Array<OrderedMember> = canonicalSort(members, plan);
		// A conditional block moves as ONE unit, which no pairwise edge can express, so a linear
		// extension that interleaves a member into one is dropped for the canonical order - and the
		// init phase then refuses that order whole, exactly as it did before constraints existed.
		final constrained: Array<OrderedMember> = constraints.length == 0 ? canonical : constrainedSort(members, plan, constraints);
		final sorted: Array<OrderedMember> = blocksContiguous(constrained) ? constrained : canonical;
		final pinned: Null<String> = reorderRefusal(members, source, regions, directives);
		if (pinned != null) {
			final refusal: String = pinned;
			decline(_ -> refusal);
			MemberSpacing.emitSpacingOnly(edits, members, source, spacing);
			return;
		}
		final pin: Null<InitOrderConstraint> = initPin(canonical, sorted, reported[0], constraints);
		if (pin != null) {
			final held: InitOrderConstraint = pin;
			decline(m -> MemberInitDeps.initPinReason((initPin(canonical, sorted, m, constraints) ?? held).kind));
			MemberSpacing.emitSpacingOnly(edits, members, source, spacing);
			return;
		}
		if (!macroBuiltMetaOrderKept(members, sorted, container, options.index, options.file)) {
			decline(_ ->
				'the order is pinned: this type is built by a MACRO that reads its field list in declaration '
				+ 'order, so the relative order of its annotated members is what the macro dispatches on'
			);
			MemberSpacing.emitSpacingOnly(edits, members, source, spacing);
			return;
		}
		if (relocatedLines(members, sorted, source) > options.budget) {
			// The number is deliberately NOT in the sentence: the ledger buckets by exact text, so a
			// per-container measurement would make one row per file and bury the shared cause under
			// its own detail. The budget IS the cause; the measurement is one `--rule member-order`
			// run away.
			decline(_ ->
				'the reorder is a whole-container permutation and this one would move more than ${options.budget}'
				+ ' lines for a single reported member, over the review budget — split the type, move the member with `apq move-member`,'
				+ ' or lift the budget for the run with `lint --fix --review-budget <lines>`'
			);
			MemberSpacing.emitSpacingOnly(edits, members, source, spacing);
			return;
		}
		if (!MemberSpacing.hasConditionalMember(members)) {
			if (MemberSpacing.hasNonWhitespaceGap(members, source)) {
				for (i in 0...members.length) if (members[i].node != sorted[i].node)
					edits.push({ span: members[i].span, text: source.substring(sorted[i].span.from, sorted[i].span.to) });
				return;
			}
			final region: Span = new Span(members[0].span.from, members[members.length - 1].span.to);
			edits.push({ span: region, text: MemberSpacing.joinMembers(sorted, source, spacing) });
			return;
		}
		final rebuilt: Null<String> = buildConditionalRegion(sorted, source, shape, spacing, plugin);
		if (rebuilt == null) {
			// The only decline that emits NOTHING, spacing included: the rebuild owns the whole
			// conditional region, so there is no sub-edit of it that is still safe to make.
			decline(_ ->
				'the order is pinned: the `#if` region could not be regenerated from its member slots, so reordering it would lose bytes'
			);
			return;
		}
		edits.push({ span: new Span(members[0].regionFrom, members[members.length - 1].regionTo), text: rebuilt });
	}

	/**
	 * The first member that sorts before its predecessor under `compareOrder` (a lower
	 * section, an unconditional member after a PINNED conditional one, a lower sort rank), or
	 * null when the sequence is canonical. Crossing a `#else` / `#elseif` directive RESETS the
	 * comparison: an alternative conditional-compilation branch is a sibling sequence, not a
	 * successor of the branch before it - comparing across the boundary false-flags a
	 * container whose every branch is itself canonical. The directive is detected in the
	 * inter-member gap only (never inside a member's own source, so fixture strings
	 * mentioning `#else` cannot trip it).
	 */
	private static function outOfOrder(members: Array<OrderedMember>, source: String, plan: SortPlan): Array<OrderedMember> {
		final elseExempt: Bool = MemberSlots.hasUnmodelledElse(members);
		return members.filter(m -> {
			if (m.index == 0 || m.branchBefore) return false;
			final prev: OrderedMember = members[m.index - 1];
			// The one pair whose canonical order the LANGUAGE forbids: `m` is ranked above `prev` and
			// its initializer reads `prev`, so putting it first would read a field before it is
			// initialized. Skipping only THIS pair — rather than consulting the fix path's whole-type
			// `reorderRefusal` here — is what keeps the container's other order findings reported.
			return (elseExempt ? m.rank < prev.rank : compareOrder(m, prev, plan) < 0) && !MemberInitDeps.initReadsSibling(m, prev, source);
		});
	}

	/**
	 * Why reordering `members` could change behaviour STRUCTURALLY, in the words the finding gets
	 * told - or null when it cannot. Bails on stranded trivia (an `#else` the branch model could not
	 * absorb, an orphan comment), on a conditional region holding bytes no member slot covers, and on
	 * a construct whose coexisting members span two sections.
	 *
	 * The OTHER way a reorder changes behaviour - a FIELD initializer's position - is not a
	 * container-wide refusal: it comes back from `MemberInitDeps.orderConstraints` as pairs the sort
	 * satisfies by construction, and only a container those pairs leave nothing to move in declines
	 * (`initPin`). So a bail here is about bytes the rebuild cannot place, never about what the init
	 * phase would observe.
	 *
	 * It returns the SENTENCE rather than a bool because every one of these bails is permanent for
	 * the container it fires on: re-running the fixer produces the same refusal for ever, and a
	 * reader who is not told which gate closed has no way to tell that from a fixer that has not got
	 * round to the case yet. The caller writes it onto the finding as `Violation.declineReason`.
	 */
	private static function reorderRefusal(
		members: Array<OrderedMember>, source: String, regions: Array<LexRegion>, directives: Array<CondDirective>
	): Null<String> {
		return if (MemberSlots.hasUnmodelledElse(members))
			'the order is pinned: this type holds an `#else` shape the branch model does not represent'
		else if (hasOrphanComment(members, source, regions))
			'the order is pinned: a comment between two members belongs to no member slot, so a reorder would strand it'
		else if (!conditionalRegionsCovered(members, source, regions, directives))
			'the order is pinned: a conditional region holds bytes no member slot covers, so rebuilding it would drop them'
		else if (splitsCoexistingRegion(members))
			'the order is pinned: one conditional construct declares members of two sections, and reordering would split it'
		else
			null;
	}

	/** `members` in canonical order - the permutation the fixer emits when the init phase constrains nothing. */
	private static function canonicalSort(members: Array<OrderedMember>, plan: SortPlan): Array<OrderedMember> {
		final sorted: Array<OrderedMember> = members.copy();
		sorted.sort(compareOrder.bind(_, _, plan));
		return sorted;
	}

	/**
	 * The canonical order restricted to the permutations the init phase allows: a linear extension of
	 * the constraint edges that takes the canonically-smallest available member at each step, so a
	 * pinned pair costs only that pair and every member no edge holds still reaches its canonical slot.
	 *
	 * Acyclic BY CONSTRUCTION: every edge runs from a lower source position to a higher one, so the
	 * source order is itself a linear extension and no step can run out of candidates - a step that
	 * does is a broken invariant, not bad input. Idempotent for the reason the edges are
	 * permutation-independent: they are read off the pair's CURRENT relative order, which the result
	 * preserves, and `compareOrder` breaks its last tie on source position.
	 */
	private static function constrainedSort(
		members: Array<OrderedMember>, plan: SortPlan, constraints: Array<InitOrderConstraint>
	): Array<OrderedMember> {
		final indegree: Array<Int> = [ for (_ in members) 0 ];
		for (c in constraints) indegree[c.after.index]++;
		final taken: Array<Bool> = [ for (_ in members) false ];
		final out: Array<OrderedMember> = [];
		while (out.length < members.length) {
			var best: Int = -1;
			for (i in 0...members.length)
				if (!taken[i] && indegree[i] == 0 && (best < 0 || compareOrder(members[i], members[best], plan) < 0)) best = i;
			if (best < 0)
				throw new Exception(
					'member-order: the init-order constraints hold a cycle, which edges from a lower to a higher '
						+ 'source position cannot form'
				);
			taken[best] = true;
			out.push(members[best]);
			for (c in constraints) if (c.before.index == best) indegree[c.after.index]--;
		}
		return out;
	}

	/**
	 * Whether every conditional block occupies ONE contiguous run of `order`. A block moves as one
	 * atomic unit, which no pairwise edge can express, so an order that interleaves a member into one
	 * is dropped: the rebuild would split the construct into two `#if`s of the same condition.
	 */
	private static function blocksContiguous(order: Array<OrderedMember>): Bool {
		final seen: Array<String> = [];
		var prev: Null<String> = null;
		for (m in order) {
			final cond: Null<String> = m.condition;
			final key: Null<String> = cond == null ? null : groupKey(sectionOf(m.rank), cond, MemberSlots.branchSignatureOf(m));
			if (key != null && key != prev) {
				if (seen.contains(key)) return false;
				seen.push(key);
			}
			prev = key;
		}
		return true;
	}

	/** Whether `order` holds every member at its own source position - the sort moved nothing. */
	private static function orderUnchanged(order: Array<OrderedMember>): Bool {
		for (i in 0...order.length) if (order[i].index != i) return false;
		return true;
	}

	/**
	 * The init-phase constraint that leaves this reorder nothing to do, or null when it can still move
	 * something. Two shapes reach it and both are one fact to a reader: `sorted` VIOLATES a constraint
	 * - only a container whose conditional blocks must stay atomic produces one, since that falls back
	 * to the canonical order - or `sorted` IS the source order back again while the canonical order
	 * wanted something else, so every improvement it wanted was pinned.
	 *
	 * It names the first constraint holding the REPORTED member, so the finding is told about its own
	 * pin; with none holding it the container's first constraint still names the gate that closed,
	 * which beats a finding that says nothing.
	 */
	private static function initPin(
		canonical: Array<OrderedMember>, sorted: Array<OrderedMember>, reported: OrderedMember, constraints: Array<InitOrderConstraint>
	): Null<InitOrderConstraint> {
		final at: Array<Int> = [ for (_ in sorted) 0 ];
		for (i in 0...sorted.length) at[sorted[i].index] = i;
		final violated: Null<InitOrderConstraint> = constraints.find(c -> at[c.after.index] < at[c.before.index]);
		return if (violated != null)
			violated
		else if (!orderUnchanged(sorted) || orderUnchanged(canonical))
			null
		else
			constraints.find(c -> c.before.node == reported.node || c.after.node == reported.node) ?? constraints[0];
	}

	/**
	 * Whether every conditional region holds only member slots, absorbed lead docs, regenerable
	 * directive lines and whitespace - `regionContentCovered` over every conditional member, in the
	 * same conservative direction the block-ranking gate reads it - AND whether the same holds of the
	 * WHOLE span the rebuild replaces, `[members[0].regionFrom, last.regionTo)`. The first question
	 * refuses an uncovered byte INSIDE a region (a stray `;`, which projects as `EmptySemiMember` and
	 * is no collected member); the second refuses one in the wider span, where exactly one thing
	 * lives that nothing else covers: an `@:meta` run written on the line(s) BEFORE a member-level
	 * `#if`. `MemberSlots.collectInto` reads such a run into the modifier flags it then RESETS across
	 * the guard, and `absorbLeadDoc` absorbs comments only, so the annotation belongs to no slot and
	 * `buildConditionalRegion` drops it outright, silently - a deleted `@SuppressWarnings` line
	 * still parses and still builds green. Refusing degrades the container to the spacing-only
	 * fallback instead. Note the first gate is SHARED with `computePlan`, at a different granularity -
	 * tightening it for a block-local reason also widens this container-wide bail.
	 */
	private static function conditionalRegionsCovered(
		members: Array<OrderedMember>, source: String, regions: Array<LexRegion>, directives: Array<CondDirective>
	): Bool {
		final conditional: Array<OrderedMember> = [ for (m in members) if (m.condition != null) m ];
		return conditional.length == 0 || (
			regionContentCovered(conditional, members, source, regions, directives)
			&& uncoveredIsDirectiveOnly(
				source, regions, directives, members[0].regionFrom, members[members.length - 1].regionTo, coveredSlotSpans(members)
			)
		);
	}

	/**
	 * Rebuild a container's whole member region from `sorted` (canonical order): each maximal
	 * run of members sharing one `#if` condition AND branch shape is wrapped in a single
	 * `#if <cond> ... #end`, set off by a blank line before the `#if` and after the `#end`;
	 * unconditional runs stay bare. Inside a block, each rise in branch index re-emits the
	 * construct's own `#elseif` / `#else` directives (every skipped one too, so an empty middle
	 * branch survives). A member's absorbed lead-doc is emitted just before it, inside the
	 * regenerated `#if`. The writer round-trip re-indents the rough newline joins. Returns null
	 * if the self-check finds any member no longer under its recorded condition and branch.
	 */
	private static function buildConditionalRegion(
		sorted: Array<OrderedMember>, source: String, shape: RefShape, spacing: SpacingPolicy, plugin: GrammarPlugin
	): Null<String> {
		final ifKw: Null<String> = shape.conditionalIfKeyword;
		final endKw: Null<String> = shape.conditionalEndKeyword;
		if (ifKw == null || endKw == null) return null;
		final parts: Array<String> = [];
		var prevCond: Null<String> = null;
		var prevSignature: String = '';
		var prevBranch: Int = 0;
		var prevMember: Null<OrderedMember> = null;
		var blockJustClosed: Bool = false;
		var hoisted: Null<QueryNode> = null;
		inline function emit(text: String, blankBefore: Bool): Void parts.push(parts.length == 0 ? text : (blankBefore ? '\n' : '') + text);
		for (m in sorted) {
			final signature: String = MemberSlots.branchSignatureOf(m);
			if (m.condition != prevCond || signature != prevSignature) {
				hoisted = null;
				if (prevCond != null) {
					emit(endKw, false);
					blockJustClosed = true;
				}
				final cond: Null<String> = m.condition;
				if (cond != null) {
					if (signature != '' && m.leadTrivia.trim() != '') {
						emit(m.leadTrivia.rtrim(), true);
						hoisted = m.node;
					}
					emit('$ifKw $cond', hoisted == null);
					blockJustClosed = false;
				}
				prevCond = m.condition;
				prevSignature = signature;
				prevBranch = 0;
				prevMember = null;
			}
			final branch: Int = MemberSlots.branchIndexOf(m);
			if (branch > prevBranch) {
				final opens: Array<String> = MemberSlots.branchOpensOf(m);
				while (prevBranch < branch) {
					emit(opens[prevBranch], false);
					prevBranch++;
				}
				prevMember = null;
			}
			final blankBefore: Bool = if (prevMember != null)
				MemberSpacing.separatorBetween(prevMember, m, source, spacing) != '\n';
			else if (m.condition != null)
				false;
			else
				blockJustClosed;
			emit((m.node == hoisted ? '' : m.leadTrivia) + source.substring(m.span.from, m.span.to), blankBefore);
			blockJustClosed = false;
			prevMember = m;
		}
		if (prevCond != null) emit(endKw, false);
		return verifyRegion(parts, sorted, shape, plugin) ? parts.join('\n') : null;
	}

	/**
	 * Re-derive each emitted member's surrounding condition and branch index
	 * from the directive stream and confirm both equal the recorded ones.
	 */
	private static function verifyRegion(parts: Array<String>, sorted: Array<OrderedMember>, shape: RefShape, plugin: GrammarPlugin): Bool {
		final text: String = parts.join('\n');
		final directives: Array<CondDirective> = CondDirectives.scan(text, shape, plugin.lexicalRegions.bind(text));
		var current: Null<String> = null;
		var branch: Int = 0;
		var si: Int = 0;
		var offset: Int = 0;
		for (p in parts) {
			final t: String = p.trim();
			final directive: Null<CondDirective> = CondDirectives.startingAt(directives, offset + p.length - p.ltrim().length);
			offset += p.length + 1;
			if (directive != null && directive.keyword == shape.conditionalEndKeyword) {
				current = null;
				branch = 0;
			} else if (directive != null && directive.keyword == shape.conditionalIfKeyword) {
				final condition: Null<Span> = directive.condition;
				current = condition == null ? null : CondDirectives.normalizeCondition(text.substring(condition.from, condition.to));
				branch = 0;
			} else if (directive != null && (shape.conditionalElseKeywords ?? []).contains(directive.keyword)) {
				branch++;
			} else if (isTriviaOnly(t)) {
				continue;
			} else {
				if (si >= sorted.length || current != sorted[si].condition || branch != MemberSlots.branchIndexOf(sorted[si])) return false;
				si++;
			}
		}
		return si == sorted.length;
	}

	/**
	 * Whether a comment in the member region is covered by no member's slot or absorbed lead-doc
	 * — an orphan note the reorder would strand. Directives are regenerated, so need no coverage.
	 */
	private static function hasOrphanComment(members: Array<OrderedMember>, source: String, regions: Array<LexRegion>): Bool {
		final comments: Array<{ from: Int, to: Int, isLine: Bool }> = SourceComments.collectCommentTokens(regions);
		final regionFrom: Int = members[0].regionFrom;
		final regionTo: Int = members[members.length - 1].regionTo;
		for (c in comments) if (!(c.to <= regionFrom || c.from >= regionTo)) {
			var covered: Bool = false;
			for (m in members) {
				final leadEnd: Int = m.leadFrom + m.leadTrivia.length;
				if ((c.from >= m.leadFrom && c.to <= leadEnd) || (c.from >= m.span.from && c.to <= m.span.to)) {
					covered = true;
					break;
				}
			}
			if (!covered) return true;
		}
		return false;
	}

	/**
	 * The first layout issue of a type, the one a whole run reports: the first out-of-order member, or -
	 * when the order is canonical - the first spacing offender. Shared by the check
	 * and the fix so both agree on whether the type has one.
	 */
	private static function firstLayoutIssue(
		members: Array<OrderedMember>, source: String, plan: SortPlan, spacing: SpacingPolicy
	): Null<LayoutIssue> {
		return firstOrderIssue(members, source, plan)
			?? MemberSpacing.firstSpacingIssue(members, source, spacing)
			?? MemberSpacing.firstDirectiveSpacingIssue(members, source)
			?? (plan.documentedFirst ? MemberDocs.firstSharedIssue(members) : null);
	}

	/**
	 * The first out-of-order member wrapped as a `LayoutIssue`, or null when the sequence is canonical.
	 *
	 * `members[bad.index - 1]` IS the neighbour it lost to: `index` is the position `pushMember` assigned in this very
	 * array, and `outOfOrder` never answers the member at index 0.
	 */
	private static function firstOrderIssue(members: Array<OrderedMember>, source: String, plan: SortPlan): Null<LayoutIssue> {
		final bad: Array<OrderedMember> = outOfOrder(members, source, plan);
		return bad.length == 0 ? null : orderIssue(bad[0], members[bad[0].index - 1], plan, MemberSlots.hasUnmodelledElse(members));
	}

	/**
	 * One container's sort context: the block-order map plus every conditional block that
	 * earned a content rank.
	 *
	 * `groupFirst` keeps its historical meaning exactly - first-occurrence source index of each
	 * conditional `#if` block, keyed by `groupKey` (section, condition and branch shape) - so a
	 * PINNED block still keeps the position of its earliest member, and every branch of one
	 * construct shares the key that holds the branches together.
	 *
	 * `ranked` carries that same index for the buckets that passed all three gates - uniform
	 * rank, `regionContentCovered`, `blockInitInert`. Failing any of them simply leaves the
	 * bucket out, which is exactly the pre-existing pinned behaviour. Buckets are keyed by
	 * `groupKey` too, SECTION INCLUDED: a construct declaring both fields and methods under one
	 * condition already splits into one block per section, and keying without the section would
	 * merge those two blocks and pin both on the mixed rank.
	 */
	private static function computePlan(members: Array<OrderedMember>, scan: LayoutScan): SortPlan {
		final groupFirst: Map<String, Int> = [];
		final buckets: Map<String, Array<OrderedMember>> = [];
		final order: Array<String> = [];
		for (m in members) {
			final cond: Null<String> = m.condition;
			if (cond == null) continue;
			final key: String = groupKey(sectionOf(m.rank), cond, MemberSlots.branchSignatureOf(m));
			final bucket: Null<Array<OrderedMember>> = buckets[key];
			if (bucket == null) {
				groupFirst[key] = m.index;
				buckets[key] = [m];
				order.push(key);
			} else {
				bucket.push(m);
			}
		}
		final ranked: Map<String, Int> = [];
		final rankedInline: Array<String> = [];
		for (key in order) {
			final bucket: Null<Array<OrderedMember>> = buckets[key];
			final ordinal: Null<Int> = groupFirst[key];
			if (bucket == null || ordinal == null || !MemberSlots.uniformRank(bucket)) continue;
			if (!regionContentCovered(bucket, members, scan.source, scan.regions, scan.directives)) continue;
			if (!MemberInitDeps.blockInitInert(bucket, members, scan.shape, scan.source)) continue;
			ranked[key] = ordinal;
			if (MemberSlots.uniformInline(bucket)) rankedInline.push(key);
		}
		return {
			groupFirst: groupFirst,
			ranked: ranked,
			rankedInline: rankedInline,
			documentedFirst: scan.spacing.separateDocumented
		};
	}

	/**
	 * Whether the content-ranked conditional block holding `m` leads the plain members of its
	 * rank rather than trailing them - it does when the block holds only `inline` fields, which
	 * extends the inline-leads sub-order across the conditional boundary: a compile-time constant
	 * guarded by `#if` belongs with the constants at the top of the type, not below the
	 * initialized fields it shares a rank with. A PINNED block never reaches here (`compareOrder`
	 * returns on it first).
	 */
	private static function leadsRank(m: OrderedMember, plan: SortPlan): Bool {
		final cond: Null<String> = m.condition;
		return cond != null && plan.rankedInline.contains(groupKey(sectionOf(m.rank), cond, MemberSlots.branchSignatureOf(m)));
	}

	/**
	 * Whether every byte of the conditional construct(s) `block` occupies is accounted for by a
	 * member slot, a member's absorbed lead doc, a conditional-compilation directive line, or
	 * whitespace. Anything else - a member the projection does not model (a stray `;` projects as
	 * `EmptySemiMember`, which is no collected member) or opaque region text - would be dropped or
	 * duplicated when `buildConditionalRegion` regenerates the region from member slots and
	 * directives alone, so the block must not move.
	 *
	 * Coverage is collected from EVERY member in `all`, not just from `block`: a nested,
	 * differently-conditioned member shares the outer construct's region and covers its own bytes
	 * there.
	 */
	private static function regionContentCovered(
		block: Array<OrderedMember>, all: Array<OrderedMember>, source: String, regions: Array<LexRegion>, directives: Array<CondDirective>
	): Bool {
		final covered: Array<Span> = coveredSlotSpans(all);
		final seen: Array<String> = [];
		for (m in block) {
			final key: String = '${m.regionFrom} ${m.regionTo}';
			if (seen.contains(key)) continue;
			seen.push(key);
			if (!uncoveredIsDirectiveOnly(source, regions, directives, m.regionFrom, m.regionTo, covered)) return false;
			if (!tailOfLineBlank(source, m.regionTo)) return false;
		}
		return true;
	}

	/**
	 * Whether every maximal chunk of `[from, to)` left uncovered by the
	 * from-sorted `covered` spans holds only blank or directive lines.
	 */
	private static function uncoveredIsDirectiveOnly(
		source: String, regions: Array<LexRegion>, directives: Array<CondDirective>, from: Int, to: Int, covered: Array<Span>
	): Bool {
		var cursor: Int = from;
		for (c in covered) {
			if (c.from >= to) break;
			if (c.to <= cursor) continue;
			if (c.from > cursor && !isDirectiveOrBlank(source, regions, directives, cursor, c.from)) return false;
			cursor = c.to;
			if (cursor >= to) return true;
		}
		return isDirectiveOrBlank(source, regions, directives, cursor, to);
	}

	/**
	 * Whether `text` holds only blank lines and conditional-compilation directive lines the rebuild
	 * regenerates. A directive line carrying a COMMENT is refused: `buildConditionalRegion` re-emits
	 * the directive from the recorded condition and branch shape alone, so the note has nowhere to
	 * go. `hasOrphanComment` already refuses the REBUILD for that shape, so what this clause adds is
	 * keeping the block pinned - without it the container reads as out of order and reports a finding
	 * the fixer can never apply.
	 */
	private static function isDirectiveOrBlank(
		source: String, regions: Array<LexRegion>, directives: Array<CondDirective>, from: Int, to: Int
	): Bool {
		var lineFrom: Int = from;
		while (lineFrom < to) {
			final newline: Int = source.indexOf('\n', lineFrom);
			final lineTo: Int = newline < 0 || newline >= to ? to : newline;
			final line: String = source.substring(lineFrom, lineTo);
			final trimmed: String = line.ltrim();
			if (
				trimmed != '' && (
					CondDirectives.startingAt(directives, lineFrom + line.length - trimmed.length) == null
					|| LexicalRegions.commentIntersects(lineFrom, lineTo, regions)
				)
			)
				return false;
			lineFrom = lineTo + 1;
		}
		return true;
	}

	/**
	 * Compare two members by the canonical order: section (fields, constructor, methods) first;
	 * within a section every PINNED conditional member sinks behind the rest (`comparePinned`
	 * orders those among themselves); the remaining members sort by their SORT rank, which for a
	 * member of a content-ranked block is that block's rank; ties break on the within-rank
	 * sub-order (`subRank` — plain unconditional members only, Accessor rank exempt), then on
	 * source index.
	 *
	 * Within one rank a content-ranked block trails the plain members of that rank (the `ca` / `cb`
	 * step). That is the minimal-motion choice: crossing a rank boundary is what content ranking
	 * exists for, position inside one rank is not, so every pre-existing expectation about a
	 * conditional block trailing its same-rank peers survives untouched.
	 *
	 * Every member of one ranked block shares that block's ordinal, which is what keeps the block
	 * atomic and contiguous; branch index then keeps a construct's branches in source order, each
	 * sorting internally.
	 */
	private static function compareOrder(a: OrderedMember, b: OrderedMember, plan: SortPlan): Int {
		final sa: Int = sectionOf(a.rank);
		final sb: Int = sectionOf(b.rank);
		if (sa != sb) return sa - sb;
		if (a.rank == EnumValue || b.rank == EnumValue) return a.rank != b.rank ? a.rank - b.rank : a.index - b.index;
		final oa: Null<Int> = rankedOrdinalOf(a, plan);
		final ob: Null<Int> = rankedOrdinalOf(b, plan);
		final pa: Int = pinnedKey(a, oa);
		final pb: Int = pinnedKey(b, ob);
		if (pa != pb) return pa - pb;
		if (pa == 1) return comparePinned(a, b, plan.groupFirst, sa);
		if (a.rank != b.rank) return a.rank - b.rank;
		final ca: Int = blockStep(a, oa, plan);
		final cb: Int = blockStep(b, ob, plan);
		if (ca != cb) return ca - cb;
		if (oa != null && ob != null) {
			if (oa != ob) return oa - ob;
			final branch: Int = compareBranch(a, b);
			if (branch != 0) return branch;
		}
		if (oa == null && ob == null && a.rank != Accessor) {
			final sub: Int = subRank(a, plan) - subRank(b, plan);
			if (sub != 0) return sub;
		}
		return a.index - b.index;
	}

	/**
	 * The pre-content-ranking comparison, unchanged: two PINNED conditional members order by their
	 * `#if` block's first occurrence, then by branch within that block, then by rank, then by
	 * source index. `section` is the section both sort into - a pinned member's sort rank IS its
	 * own rank, so it equals `sectionOf(a.rank)`.
	 */
	private static function comparePinned(a: OrderedMember, b: OrderedMember, groupFirst: Map<String, Int>, section: Int): Int {
		final ga: Int = pinnedOrdinal(a, groupFirst, section);
		final gb: Int = pinnedOrdinal(b, groupFirst, section);
		if (ga != gb) return ga - gb;
		final branch: Int = compareBranch(a, b);
		return if (branch != 0)
			branch
		else if (a.rank != b.rank)
			a.rank - b.rank
		else
			a.index - b.index;
	}

	/**
	 * The block-order index of a PINNED conditional member. `computePlan` records one for every
	 * conditional member under this exact key, and `comparePinned` only ever sees conditional
	 * members, so both fallbacks to the member's own source index are null-safety floors that
	 * cannot fire.
	 */
	private static function pinnedOrdinal(m: OrderedMember, groupFirst: Map<String, Int>, section: Int): Int {
		final cond: Null<String> = m.condition;
		return cond == null ? m.index : groupFirst[groupKey(section, cond, MemberSlots.branchSignatureOf(m))] ?? m.index;
	}

	/**
	 * Whether an emitted part is comment text only - the lead doc hoisted
	 * above a branched block's `#if`, which occupies no member slot.
	 */
	private static function isTriviaOnly(text: String): Bool {
		return StringTools.trim((~/\/\*[\s\S]*?\*\/|\/\/[^\n]*/g).replace(text, '')) == '';
	}

	/**
	 * Whether the rest of the line after `at` is blank. The region a conditional member reports ends
	 * right after its `#end`, so a comment written on that line (`#end // note`) sits just OUTSIDE
	 * the region and `uncoveredIsDirectiveOnly` never scans it. The rebuild replaces
	 * `[first.regionFrom, last.regionTo)`: for the LAST construct the note falls after that span and
	 * is left behind for whichever member ends up last, for any earlier construct it falls inside and
	 * is dropped outright. Refusing here keeps the note attached to the construct it annotates.
	 */
	private static function tailOfLineBlank(source: String, at: Int): Bool {
		final nl: Int = source.indexOf('\n', at);
		return source.substring(at, nl < 0 ? source.length : nl).trim() == '';
	}

	/**
	 * Whether some `#if` construct would be SPLIT across sections with members that COEXIST.
	 * `groupKey` carries the section, so two members of ONE construct sharing a condition AND a
	 * branch but ranking into different sections become two blocks - the fields lift out of the
	 * region their author wrote, away from the method that uses them, and a nested condition is
	 * re-derived as a conjunct at the new site (`#if !openfl` inside `#if !macro` re-emitted as
	 * `#if ((!macro) && (!openfl))`). The BRANCH index is part of the key on purpose: members in
	 * different branches of one construct are mutually exclusive - at most one of them ever
	 * compiles - so a per-section split there can separate a field from no user, which is why the
	 * branched shape keeps splitting.
	 */
	private static function splitsCoexistingRegion(members: Array<OrderedMember>): Bool {
		final sections: Map<String, Int> = [];
		for (m in members) {
			final cond: Null<String> = m.condition;
			if (cond == null) continue;
			final key: String = '${m.regionTo} $cond ${MemberSlots.branchSignatureOf(m)} ${MemberSlots.branchIndexOf(m)}';
			final section: Int = sectionOf(m.rank);
			final seen: Null<Int> = sections[key];
			if (seen == null)
				sections[key] = section;
			else if (seen != section)
				return true;
		}
		return false;
	}

	/**
	 * Whether the sort keeps the relative order of every ANNOTATED member of a container whose type
	 * transitively carries a build macro. A build macro reads `getBuildFields()` in DECLARATION order
	 * and dispatches on metadata, so the annotated members are exactly the ones whose order it can turn
	 * into generated output - Pony's `DeclaratorBuilder` turns `@:arg` fields into constructor
	 * PARAMETERS in that order, so swapping two of them rewrites the signature for every caller with no
	 * local error (the callers fail, files away).
	 * Which tag matters is unknowable from here - and inventing a per-tag meaning in the core would
	 * violate the declarative-format invariant - so the relative order of ALL annotated members is
	 * preserved and only unannotated ones move.
	 *
	 * Without an `index` (a check invoked directly, no lint scope) there is nothing to ask, and without
	 * the type in scope the answer is no: same narrow-scope limitation the seven other consumers of
	 * `transitivelyCarriesBuildMacro` carry. `file` is the source this fix pass is rewriting, and it is
	 * what makes the gate answer about THIS container rather than about a same-named type in another
	 * package - see the predicate's own doc for the measured cost of not naming it.
	 */
	private static function macroBuiltMetaOrderKept(
		members: Array<OrderedMember>, sorted: Array<OrderedMember>, container: QueryNode, index: Null<SymbolIndex>, file: Null<String>
	): Bool {
		if (index == null) return true;
		final owner: Null<String> = container.name;
		if (owner == null || !index.traits.transitivelyCarriesBuildMacro(owner, file)) return true;
		final before: Array<Int> = [ for (m in members) if (m.hasMeta) m.index ];
		final after: Array<Int> = [ for (m in sorted) if (m.hasMeta) m.index ];
		return before.join(',') == after.join(',');
	}

	/**
	 * Every byte range a rebuild re-emits verbatim - each member's own slot plus its absorbed
	 * lead doc - from-sorted for the linear scan `uncoveredIsDirectiveOnly` does over it.
	 */
	private static function coveredSlotSpans(members: Array<OrderedMember>): Array<Span> {
		final covered: Array<Span> = [];
		for (m in members) {
			covered.push(m.span);
			if (m.leadTrivia.length > 0) covered.push(new Span(m.leadFrom, m.leadFrom + m.leadTrivia.length));
		}
		covered.sort(Span.byFrom);
		return covered;
	}

	/**
	 * The issues the check reports for `container`: the first one, or, when `asked` narrows the file and the ORDER is broken,
	 * every misplaced member it accepts. A type whose `#else` the branch model does not represent has no order to place a
	 * member in, so there an asked member answers for its predecessor alone.
	 */
	private static function layoutIssues(container: QueryNode, scan: LayoutScan, asked: Null<(Span) -> Bool>): Array<LayoutIssue> {
		final members: Array<OrderedMember> = membersOf(container, scan);
		final source: String = scan.source;
		final plan: SortPlan = computePlan(members, scan);
		final broken: Array<OrderedMember> = asked == null ? [] : outOfOrder(members, source, plan);
		if (asked == null || broken.length == 0) {
			final first: Null<LayoutIssue> = firstLayoutIssue(
				members, source, plan, MemberSpacing.forContainer(scan.spacing, container.kind)
			);
			return first == null ? [] : [first];
		}
		if (MemberSlots.hasUnmodelledElse(members))
			return [ for (m in broken) if (asked(m.span)) orderIssue(m, members[m.index - 1], plan, true) ];
		final misplaced: Array<MisplacedMember> = MisplacedMembers.among(
			members, canonicalSort(members, plan), asked,
			(lower, upper) ->
				compareOrder(lower, upper, plan) < 0
				&& !MemberSlots.areAlternatives(lower, upper)
				&& !MemberInitDeps.initReadsSibling(lower, upper, source),
			m -> sectionOf(m.rank)
		);
		// The member a whole-file run names is never lost when the window holds it, whichever members `among` trusts.
		final first: OrderedMember = broken[0];
		final named: Array<MisplacedMember> = !asked(first.span) || misplaced.exists(found -> found.member == first)
			? misplaced
			: misplaced.concat([{ member: first, rival: members[first.index - 1] }]);
		named.sort((a, b) -> Compare.compareInt(a.member.index, b.member.index));
		return named.map(found -> orderIssue(found.member, found.rival, plan, false));
	}

	/**
	 * The finding on `bad`, which stands on the wrong side of `rival`.
	 *
	 * The message names the member AND the neighbour whose comparison it lost, because a rank
	 * vocabulary alone cannot state the within-rank keys (`inline`, initializer) that decide most
	 * findings.
	 */
	private static function orderIssue(bad: OrderedMember, rival: OrderedMember, plan: SortPlan, elseExempt: Bool): LayoutIssue {
		final below: Bool = bad.index > rival.index;
		final ahead: OrderedMember = below ? bad : rival;
		final behind: OrderedMember = below ? rival : bad;
		final section: Int = sectionOf(ahead.rank);
		final keys: OrderKeys = {
			elseExempt: elseExempt,
			section: section,
			otherSection: sectionOf(behind.rank),
			ranked: rankedOrdinalOf(ahead, plan),
			otherRanked: rankedOrdinalOf(behind, plan),
			pinnedOrdinal: pinnedOrdinal(ahead, plan.groupFirst, section),
			otherPinnedOrdinal: pinnedOrdinal(behind, plan.groupFirst, section),
			branch: compareBranch(ahead, behind),
			documentedFirst: plan.documentedFirst
		};
		final reason: String = MemberOrderReason.of(ahead, behind, keys);
		return {
			member: bad,
			message: 'type member ${MemberOrderReason.nameOf(bad)}${MemberOrderReason.REASON_LEAD}'
				+ (below ? reason : MemberOrderReason.standingAbove(ahead, reason))
		};
	}

}
