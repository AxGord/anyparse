package anyparse.check.common.control;

import anyparse.check.scan.CasePatternScan;
import anyparse.check.scan.SwitchChain;
import anyparse.query.CanonicalEdit;
import anyparse.query.CaseSlotTypes;
import anyparse.query.Constructs;
import anyparse.query.ElementSpan;
import anyparse.query.IndexScope;
import anyparse.query.LexicalRegions;
import anyparse.query.PatternNameScope;
import anyparse.query.SymbolIndex;
import anyparse.query.TokenSpans.TokenSpan;
import anyparse.query.TypeInfoProvider;

/**
 * One guard a capture pattern can carry: the guard reported, the span deleted with it after the pattern run, the
 * binder the constant goes into, the constant, and whether the arm reads the binder anywhere else, so the capture stays.
 */
private typedef Site = {
	final guard: Span;
	final dropped: Span;
	final binder: Span;
	final name: String;
	final constant: Span;
	final kept: Bool;
};

/** An equality of a guard split into its constant and the operand it tests; `proven` when the switch rules' own proof holds. */
private typedef Equality = { final constant: QueryNode; final tested: QueryNode; final proven: Bool; };

/** What one parsed file is scanned with. */
private typedef Scan = {
	final plugin: GrammarPlugin;
	final source: String;
	final tree: QueryNode;
	final seams: CaseSeams;
	final chain: ChainSeams;
	final equality: ChainScope;
	final slots: CaseSlotTypes;
	final names: Null<PatternNameScope>;
	final regions: () -> Array<LexRegion>;
};

/**
 * Flags a case arm whose WHOLE guard compares a binder of the arm's own pattern with a constant, and moves the
 * constant into the pattern: `case V(t) if (t == Kind.A): use(t);` becomes `case V(t = Kind.A): use(t);`, and
 * `case V(Kind.A):` when nothing else in the arm reads the binder. `Info`: the arm already behaves this way.
 *
 * A pattern matches a constant by the language's own equality, so the rewrite holds only where the guard's `==` is that
 * equality on the binder's type. The constant must be one the switch rules prove a pattern (`SwitchChain.caseEquality`:
 * a literal, an enum-abstract value or a static inline field whose type overloads no `==`), or a constructor without
 * arguments of the enum the binder's slot holds (`CaseSlotTypes`). The slot's declared type must be the one the constant
 * names — the literal's type or the qualifier of `T.M` — so the binder's `==` is the constant's, and never the real type,
 * whose equality this rule leaves to the guard. A constructor needs a slot declared to admit null: in any other a null, which
 * the guard's `==` passes over, makes the pattern throw. An unresolved slot, a binder bound twice or not bound by this arm, a
 * second conjunct, a comment in the label: each refuses.
 *
 * It never meets `prefer-case-guard`: that rule takes only arms whose patterns bind nothing and refuses a guarded one,
 * and this one takes only a guarded arm binding the compared name; its output carries no guard to take back.
 */
@:nullSafety(Strict) final class PreferCaseCapturePattern extends RuleBase {

	private static final RULE_ID: String = 'prefer-case-capture-pattern';

	public function new() {
		super(RULE_ID, 'a case guard comparing a pattern binder with a constant, writable as a capture pattern', RuleCategory.Control);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		// The RESOLUTION index: the type a slot holds may be declared in a library or the std.
		final index: SymbolIndex = IndexScope.resolution(files, plugin);
		return RunScan.collect(files, plugin, (entry, tree, out) -> {
			final scan: Null<Scan> = scanOf(entry.file, entry.source, tree, plugin, index);
			if (scan != null) for (site in collect(scan)) out.push({
				file: entry.file,
				span: site.guard,
				rule: RULE_ID,
				severity: Severity.Info,
				message: 'this guard compares \'${site.name}\' with a constant; match the constant in the pattern'
			});
		});
	}

	/** Write each flagged guard's constant into its binder and delete the guard; the constant is copied, the capture built. */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		final build: Null<Constructs> = plugin.constructs();
		if (build == null || violations.length == 0) return [];
		final constructs: Constructs = build;
		final file: String = RunScan.oneFile(violations, RULE_ID);
		return RunScan.edits(plugin, source, tree -> {
			final files: Array<{ file: String, source: String }> = [{ file: file, source: source }];
			final resolved: SymbolIndex = IndexScope.resolutionIndexOf(plugin) ?? index ?? IndexScope.over(files, plugin);
			final scan: Null<Scan> = scanOf(file, source, tree, plugin, resolved);
			if (scan == null) return [];
			final byGuard: Map<String, Site> = [];
			for (site in collect(scan)) byGuard['${site.guard.from}:${site.guard.to}'] = site;
			final edits: Array<FixEdit> = [];
			RunScan.eachMatched(violations, byGuard, (site, _) -> for (edit in editsOf(source, site, constructs)) edits.push(edit));
			return CanonicalEdit.dropContainedEdits(edits);
		});
	}

	/** The scan of one file, or null when the grammar leaves a seam unset or offers no type info. */
	private static function scanOf(file: String, source: String, tree: QueryNode, plugin: GrammarPlugin, index: SymbolIndex): Null<Scan> {
		final seams: Null<CaseSeams> = CasePatternScan.seamsOf(plugin);
		final chain: Null<ChainSeams> = SwitchChain.seamsOf(plugin, [], false);
		final provider: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
		if (seams == null || chain == null || provider == null) return null;
		final caseSeams: CaseSeams = seams;
		final chainSeams: ChainSeams = chain;
		return {
			plugin: plugin,
			source: source,
			tree: tree,
			seams: caseSeams,
			chain: chainSeams,
			// the tested operand is a binder of the slot's own type, which `comparesAsPattern` proves
			equality: SwitchChain.scopeOf(plugin, file, source, tree, () -> index, null),
			slots: new CaseSlotTypes(file, source, tree, plugin, provider, index),
			names: PatternNameScope.of(file, tree, plugin, index),
			regions: ElementSpan.lazyRegions(source, plugin)
		};
	}

	private static function collect(scan: Scan): Array<Site> {
		final out: Array<Site> = [];
		CasePatternScan.eachCaseArm(scan.seams, scan.tree, (switchNode, at) -> {
			final site: Null<Site> = siteAt(scan, switchNode, at);
			if (site != null) out.push(site);
		});
		return out;
	}

	/** The site of the arm at `at` of `switchNode`, or null when its guard is not one comparison a pattern can make. */
	private static function siteAt(scan: Scan, switchNode: QueryNode, at: Int): Null<Site> {
		final seams: CaseSeams = scan.seams;
		final arm: QueryNode = switchNode.children[at];
		final run: Array<QueryNode> = CasePatternScan.patternRun(seams, arm);
		final guard: Null<QueryNode> = CasePatternScan.guardOf(seams, arm, run.length);
		if (guard == null || run.length != 1 || run[0].children.length != 1) return null;
		final equality: Null<Equality> = equalityOf(scan, peeled(seams, guard));
		final name: Null<String> = equality?.tested.name;
		if (equality == null || name == null || equality.tested.kind != seams.identKind || equality.tested.children.length != 0)
			return null;
		final group: Null<Array<PatternBinder>> = CasePatternScan.binderGroups(seams, arm)?.find(g -> g[0].name == name);
		if (group == null || group.length != 1 || !group[0].bare) return null;
		final binder: PatternBinder = group[0];
		if (!CasePatternScan.provesCapture(seams, scan.tree, switchNode, arm, binder, scan.names)) return null;
		final slot: Null<SlotType> = scan.slots.slotAt(switchNode, run[0].children[0], binder.node);
		if (slot == null || !comparesAsPattern(scan, slot, equality)) return null;
		final runSpan: Null<Span> = run[0].span;
		final guardSpan: Null<Span> = guard.span;
		final binderSpan: Null<Span> = binder.node.span;
		final constantSpan: Null<Span> = equality.constant.span;
		if (runSpan == null || guardSpan == null || binderSpan == null || constantSpan == null) return null;
		if (LexicalRegions.commentIntersects(runSpan.from, guardSpan.to, scan.regions())) return null;
		// a node's span runs on through its trailing trivia; the label keeps none of it ahead of its terminator
		final tokens: Array<TokenSpan> = scan.plugin.tokenSpans(scan.source, runSpan.from, runSpan.to);
		return tokens.length == 0 ? null : {
			guard: guardSpan,
			dropped: new Span(tokens[tokens.length - 1].to, guardSpan.to),
			binder: binderSpan,
			name: name,
			constant: constantSpan,
			// the binder's own occurrence and the guard's read; any other mention reads it
			kept: CasePatternScan.mentionCount(seams, arm, name) > 2
		};
	}

	/** `test` read as an equality with a constant: by the switch rules' proof, else as an `==` with a qualified name. */
	private static function equalityOf(scan: Scan, test: QueryNode): Null<Equality> {
		final proven: Null<{ constant: QueryNode, tested: QueryNode }> = SwitchChain.caseEquality(
			test, scan.chain, scan.equality, scan.source
		);
		if (proven != null) return { constant: proven.constant, tested: proven.tested, proven: true };
		if (test.kind != scan.chain.eqKind || test.children.length != 2) return null;
		final left: QueryNode = test.children[0];
		final right: QueryNode = test.children[1];
		return if (qualifierOf(scan, right) != null)
			{ constant: right, tested: left, proven: false }
		else if (qualifierOf(scan, left) != null)
			{ constant: left, tested: right, proven: false }
		else
			null;
	}

	/**
	 * Whether the pattern `equality.constant` matches exactly the values of `slot` the guard's `==` accepts: the constant
	 * names the slot's own type, which is not the real type, and is a proven pattern, or an argument-less constructor of it in
	 * a slot whose null the compiler tests for ahead of the constructor (`CaseSlotTypes.matchesPastNull`).
	 */
	private static function comparesAsPattern(scan: Scan, slot: SlotType, equality: Equality): Bool {
		final shape: RefShape = scan.seams.shape;
		final type: Null<String> = scan.slots.nominalOf(slot);
		final real: Null<String> = shape.coreValueTypes?.real;
		if (type == null || real == null || type == real) return false;
		final constant: QueryNode = equality.constant;
		final literal: Null<String> = (shape.literalTypeNames ?? [])[constant.kind];
		if (literal != null) return equality.proven && literal == type;
		final member: Null<String> = constant.name;
		return member != null
			&& qualifierOf(scan, constant) == type
			&& (scan.slots.arglessConstructor(slot, member) ? scan.slots.matchesPastNull(slot) : equality.proven);
	}

	/** The bare qualifier of `node` when it is a `T.M` reference, else null. */
	private static function qualifierOf(scan: Scan, node: QueryNode): Null<String> {
		final seams: CaseSeams = scan.seams;
		return node.kind == seams.fieldAccessKind && node.children.length == 1 && node.children[0].kind == seams.identKind
			? node.children[0].name : null;
	}

	private static function peeled(seams: CaseSeams, node: QueryNode): QueryNode {
		var inner: QueryNode = node;
		while (inner.kind == seams.parenKind && inner.children.length == 1) inner = inner.children[0];
		return inner;
	}

	/** The constant written into the binder's place, with the binder as its capture when the arm still reads it, and the guard deleted. */
	private static function editsOf(source: String, site: Site, build: Constructs): Array<FixEdit> {
		final constant: Null<Built> = build.copied(source, site.constant, Expression);
		final pattern: Null<Built> = constant == null || !site.kept ? constant : build.capture(site.name, constant);
		return pattern == null ? [] : [{ span: site.binder, text: pattern.text }, { span: site.dropped, text: '' }];
	}

}
