package anyparse.check.common.members;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.FrameworkAware;
import anyparse.check.Check.OptionKeyed;
import anyparse.check.Check.OracleRelaxable;
import anyparse.check.Check.RiskyFix;
import anyparse.check.scan.CheckScan;
import anyparse.check.scan.OperandBinder;
import anyparse.check.scan.ReflectionScan;
import anyparse.query.ElementSpan;
import anyparse.query.Lit;
import anyparse.query.MemberBranchScan;
import anyparse.query.MemberKinds;
import anyparse.query.MemberWriteScan;
import anyparse.query.NamingPolicy.FrameworkContract;
import anyparse.query.NamingPolicy.NamingSupport;
import anyparse.query.ParseGate;
import anyparse.query.RawSourceScan;
import anyparse.query.RefactorSupport;
import anyparse.query.SourceText;
import anyparse.query.SymbolIndex;
import anyparse.query.UnseenCode;

/** A method of the class under judgement that passed every gate its own file answers. */
private typedef LocalMethod = {
	final name: String;
	final fn: QueryNode;
	final span: Span;
	final isStatic: Bool;
}

/** One parsed file of the report set. */
private typedef ParsedFile = {
	final file: String;
	final source: String;
	final tree: QueryNode;
	final branch: MemberBranchSeams;
}

/** The run-wide evidence a class is judged by. */
private typedef InlineEvidence = {

	/** The report index united with the declared resolution scope, built on first demand. */
	final widest: () -> SymbolIndex;

	/** The candidate names something in the report reads as a value. */
	final valueBlocked: Array<String>;

	/** The candidate names something in a project file outside the report reads as a value, scanned on first demand. */
	final valuesOutside: () -> Array<String>;

	/** The candidate names a reflective string in scope spells, scanned on first demand. */
	final reflectNames: () -> Array<String>;

	/** Whether a compiler oracle verifies the fix. */
	final relaxed: Bool;

	/** The annotation that keeps a declaration reachable by name, if the grammar has one. */
	final retained: Null<String>;

	final naming: Null<NamingSupport>;
	final contracts: Array<FrameworkContract>;
	final plugin: GrammarPlugin;

}

/**
 * Flags a method whose inlining BUYS something and that can therefore be marked `inline`, per the user's rule: use
 * `inline` on trivial getters / setters, thin delegation wrappers and no-op stubs. `Severity.Info`; `--fix` inserts
 * `inline ` before the `function` keyword.
 *
 * A method qualifies when its body is one of three BENEFIT classes: (A) an EMPTY block — the call compiles away, and
 * a FUTURE override of an inlined method fails loudly at the overriding site (the same subtype-gate evidence the other
 * classes rely on, asked of report UNION the declared resolution scope — a subtype in an unlinted file is what
 * the report index cannot see); (B) a single accessor / thin-forward / trivial-mutator expression — a bare field chain, a
 * call through a chain with only chain / literal arguments, an assignment or increment over a chain — which collapses
 * into a direct read / write / forwarded call; (C) a constant / small-arithmetic expression (literals, chains and
 * operators only) which can fold at the call site. B and C are bounded by `MAX_BODY_NODES` (~32 AST nodes).
 * Everything else fails the class test by construction — an allocation (`new`, an array / object /
 * interpolated-string literal, a `macro` reification), a lambda argument, a computed forward argument, a loop, a
 * switch, a multi-statement body: none of them gain anything from `inline`, inlining would only duplicate their
 * codegen at every call site.
 *
 * ## Must-skip set (soundness — a miss over a wrong flag)
 *
 * - A method referenced anywhere in scope as a VALUE (callback registration, `.bind`,
 *   passed as an argument, stored in a var). A method-value reference cannot be inlined,
 *   so any value-position occurrence of the method's name — resolvable or not — skips it.
 *   Detected by a conservative name scan over the project's files: a name in value position (not a
 *   call callee) via `IdentExpr` / `FieldAccess` / `SafeFieldAccess` / `ForceFieldAccess`.
 *   NOT a soundness gate: a value
 *   reference to an `inline` method compiles and returns its value under `--dce std` and
 *   `--dce full` alike, so this gate withholds findings rather than preventing breakage.
 * - An `override` method, and a method OVERRIDDEN by a subtype (`SubtypeGraph.hasSubtype`
 *   plus a member-name lookup across strict subtypes) — inlining would break the override; and a method FILLING an
 *   abstract-superclass slot (`MemberLookup.supertypeDeclaresMember` — Haxe requires no `override` on such an
 *   implementation).
 * - A method an implemented interface declares (`MemberLookup.typeProvablyLacksMember`, which
 *   also refuses when the interface is unresolvable) — the interface requires a real method.
 * - EVERY method of a class whose own TYPE-level metadata is not `inlineNeutralMeta`
 *   (`metaBlockedClasses`). The whitelist is the gate, so `@:hlNative` /
 *   `@:nativeGen` / `@:cppFileCode` / `@:build` are examples and not the set. Such an annotation
 *   sits on a module-level sibling BEFORE the declaration, so no member-level modifier run can
 *   carry it, and what it binds is the whole type: a placeholder body the backend discards, or a
 *   member the host runtime calls BY NAME.
 * - EVERY method of a class under a build macro — its own, or one granted through a supertype /
 *   interface (`TypeTraits.transitivelyCarriesBuildMacro`) — whose OWN half is read off the parsed
 *   report source, asked BEFORE any index is built (`MemberWriteScan.carriesBuildMacro`, hop zero of
 *   that closure), so only an INHERITED grant costs the index. The builder writes an `override` of the
 *   method into subclasses with no `override` keyword for the modifier gate to read and no declared
 *   member for the subtype lookup to find, and Haxe reports it at the GENERATED override site, in
 *   another file and possibly another project.
 * - A method a FRAMEWORK reaches by NAME rather than through a written call —
 *   `NamingSupport.frameworkReachable` through `CheckScan.frameworkReachableMethod`, the same
 *   predicate and the same `apq.json` `frameworks` roster the two unused-* rules read. NOT a
 *   soundness gate: marking a utest `test*` method `inline` is legal and changes nothing — utest
 *   discovers by NAME out of `Context.getBuildFields()` at compile time, and an A/B of a `setup` /
 *   sync test / async test / `spec` method is discovered and runs identically with and without
 *   `inline`. It is a BENEFIT gate: the framework does emit a real call
 *   (`execute: function() { this.$test(); }`), one the compiler would fold an inline body into —
 *   but it is ONE call site, run once, so the fold buys nothing the rule exists to buy. The shape
 *   is the rule's largest false-positive class on a test tree.
 *   What the shared predicate costs in the other direction: `transitivelyExtends` matches a
 *   contract root by SIMPLE NAME and a prefix contract by bare `startsWith`, so a domain class
 *   extending a project type of its own called `Test` exempts its `spec…` / `setup…` / `test…`
 *   members too. Pre-existing for the two unused-* rules, and safe in the same direction for all
 *   three (a spurious yes only ever withholds a report), but it is a lost opportunity, not nothing.
 * - A `dynamic` method (re-bindable at runtime), a constructor (`new`), a `macro` method, a
 *   `@:keep` method, and any method whose name is passed to `Reflect.*` as a
 *   string literal anywhere in the DECLARED scope, not merely in the report set
 *   (`ReflectionScan.scopeFiles`) — all skipped conservatively. That one IS soundness: under
 *   `--dce full` a method both statically called and read by `Reflect.field(o, 'm')` answers
 *   FOUND while plain and MISSING once marked `inline`, silently.
 * - A thin forward whose callee is declared `macro` (`forwardsToMacro`): the expansion is substituted at every call
 *   site, so inlining the forwarder duplicates it. A callee the index cannot resolve stays a candidate.
 * - A method whose single expression references itself (a bare `foo` / `this.foo`) — a
 *   potential recursive inline; a delegation to a same-named method on another receiver
 *   (`other.foo()`) is NOT a self-reference and stays a candidate.
 * - A method whose body carries a `null` literal in a VALUE slot (`bodyHasNullSafetyRisk`) — not a
 *   `==` / `!=` / `??` null-check operand. Haxe re-type-checks an inline body in the CALLER's
 *   null-safety mode, so a `null` argument / operand that compiles in its own (looser / off) context
 *   can fail Strict re-checking at a caller. Over-skips a safe null-value body (the sound direction;
 *   a precise split would need null-flow typing).
 *
 * Every class body — plain / `final` / `abstract class` (`CheckScan.isClassBodyKind`) — is inspected; already-`inline`
 * methods are skipped (nothing to do). The gates mirror `trivial-getter`'s soundness model.
 */
@:nullSafety(Strict)
final class PreferInline extends RuleBase implements RiskyFix implements OracleRelaxable implements ConfigAware implements FrameworkAware
		implements OptionKeyed {

	/**
	 * The inline-candidate body budget in AST nodes. Calibrated on a large real tree: trivial getters
	 * run 3-6 nodes, thin delegations 8-16, small factories 15-25; past ~32 the bodies are string /
	 * object BUILDERS, `if`-chains, or comparator closures — real work whose codegen inlining would
	 * duplicate at every call site for no gain.
	 */
	private static inline final MAX_BODY_NODES: Int = 32;

	/**
	 * Metadata that provably does not change what a method's BODY means, so `inline` stays
	 * behaviour-preserving under it. Any OTHER metadata refuses the candidate.
	 *
	 * Positive by construction, because the harmful side is open-ended and a negative list leaks by
	 * category: one naming only `@:native` / `@:functionCode` / `@:extern` still lets a real tree's
	 * `@:hlNative` stubs, whose body is `return 0;`, through by the hundred. The whole
	 * target-binding family (`@:hlNative`, `@:cs.native`, `@:java.native`,
	 * `@:python.native`, `@:jsRequire`, `@:selfCall`, ...) and the code-injection family
	 * (`@:functionTailCode`) redirect or replace the generated call, so the written body is a
	 * placeholder the backend discards - inlining substitutes the placeholder at the call site and the
	 * redirect never happens, turning `native(x) == 0` into `0 == 0`.
	 *
	 * Refusing on an unrecognised annotation is this rule's declared bias (a miss over a wrong flag),
	 * and the accepted list is exactly the annotations that describe VISIBILITY, DOCUMENTATION or
	 * TYPING rather than code generation. `@:keep` is checked separately: it is about reachability, not
	 * about what the body means.
	 */
	private static final INLINE_NEUTRAL_METAS: Array<String> = [
		'@:access',
		'@:allow',
		'@:beta',
		'@:deprecated',
		'@:dox',
		'@:final',
		'@:from',
		'@:isVar',
		'@:noCompletion',
		'@:noDoc',
		'@:noUsing',
		'@:nullSafety',
		'@:op',
		'@:pure',
		'@:to',
		'@:unreflective',
		'@:value'
	];

	private var _oracleRelaxed: Bool = false;

	/** The linter's memoised per-file config resolver; null when run outside it (falls back to `LintConfig.discover`). */
	private var _resolveConfig: Null<(String) -> LintConfig> = null;

	public function new() {
		super(
			'prefer-inline',
			'a method whose inlining buys something — empty body, accessor / thin forward / trivial mutator, or a foldable '
			+ 'constant/arithmetic expression (<=32 AST nodes); Info, --fix inserts inline. Allocations, builders, loops, switches, '
			+ 'lambda/computed args are never candidates. Skips methods referenced as a value, override / subtype-overridden, '
			+ 'interface-declared, dynamic / macro / constructor / @:keep / Reflect-accessed methods, and every method of a '
			+ 'class whose own type metadata is not provably inline-neutral (e.g. @:hlNative / @:nativeGen / @:cppFileCode) '
			+ 'or that is under a build macro, its own or inherited',
			RuleCategory.Members
		);
	}

	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void {
		_resolveConfig = resolve;
	}

	/**
	 * Enable RELAXED candidate selection: drop the null-safety gate (`bodyHasNullSafetyRisk`) so a
	 * benefit-class body carrying a `null` literal in a value slot (a null argument / operand) also
	 * becomes a candidate. The benefit classes themselves are unchanged — relaxed mode widens ONLY the
	 * null gate. Set by `Cli.applyLintFixes` ONLY when this check runs as a verified `RiskyFix` (a
	 * compiler oracle is configured), so the extra candidates are always applied through the
	 * typecheck-and-revert pipeline, never unverified.
	 */
	public function setOracleRelaxed(relaxed: Bool): Void {
		_oracleRelaxed = relaxed;
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		// The report index is the wrong one to ask any of the ABSENCE questions `considerClass` puts
		// to it — no subtype overrides this, no supertype grants a build macro, no interface requires
		// it — because a file outside the lint scope answers all three. So they are asked of report
		// UNION the declared resolution scope, the repair the unused-* family already carries
		// (`UnusedPrivate.run`); a plugin declaring no scope falls back to the report index, so a run
		// with no `resolutionRoots` behaves as before — including a project whose only resolvable
		// scope is the std library, since the gate is `hasDeclaredResolutionScope`.
		//
		// DEMANDED PER CANDIDATE, never on entry. That index reads and parses the whole declared
		// scope, orders of magnitude above the harness floor for a one-file run. The widest index only
		// ever REFUTES a flag, so nothing needs it until a method has survived every LOCAL gate —
		// `considerClass` returns before touching this thunk when the class offers no locally-eligible
		// method, and again when the owner's own file carries a build-macro tag, and then no index
		// is built at all, not even the report one. The file-scoped metadata read behind
		// `transitivelyCarriesBuildMacro` answers the own-file half from the source this run already
		// holds; only an INHERITED grant costs the index. The report index is likewise built inside
		// the thunk, so a full run over a declared scope never indexes the report set and then the
		// wider set that contains it.
		//
		// The price where roots ARE declared: the widest index keys types by SIMPLE name, so a class
		// named like one the library subclasses reads as having a subtype and goes unflagged
		// (`PreferInlineCheckTest.testSimpleNameCollisionCostsTheTwinNamedLikeALibraryType` pins the
		// twins). That is the same collision `supertypeDeclaresMember` in the unused-* family already
		// lives with, and it errs toward silence, which is the safe direction for a rule that WRITES.
		var wide: Null<SymbolIndex> = null;
		function widest(): SymbolIndex {
			final ready: Null<SymbolIndex> = wide;
			if (ready != null) return ready;
			final built: SymbolIndex = IndexScope.widest(files, plugin);
			wide = built;
			return built;
		}
		final shape: RefShape = plugin.refShape();
		// The framework carve-out's two halves: the grammar's own naming seam (which knows the
		// frameworks its language ships) and the project's declared roster. Resolved once per run
		// — `frameworksFor` reads a config per file, and the answer is the same for every method.
		final metaKinds: Array<String> = plugin.metaShape().metaKinds;
		final naming: Null<NamingSupport> = plugin.namingSupport();
		final contracts: Array<FrameworkContract> = LintConfig.frameworksFor(_resolveConfig, files);
		// The grammar's RETAINED tag (Haxe `@:keep`). Asked separately from the inline-neutral
		// whitelist below it: that set is about what a body MEANS, this is about reachability.
		final retained: Null<String> = shape.retainedDeclMetaName;
		final trees: Array<ParsedFile> = [ for (entry in files) {
			final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, entry.source);
			if (tree != null) {
				final root: QueryNode = tree;
				{
					file: entry.file,
					source: entry.source,
					tree: root,
					branch: MemberBranchScan.seamsOf(shape, entry.source, plugin.lexicalRegions.bind(entry.source))
				};
			}
		} ];
		// Pass A: the names of every LOCALLY-eligible method (single-expression / empty, and not
		// inline / dynamic / macro / override / @:keep / constructor / self-recursive) — the only
		// names the reference-kind scan below must resolve, keeping its blocked sets small.
		final candidateNames: Array<String> = [];
		for (t in trees)
			for (cls in CheckScan.classBodies(t.tree)) forEachMethod(cls, t.branch, shape, metaKinds, (name, fn, mods, metas) -> {
				if (isCandidateMethod(name, fn, mods, metas, _oracleRelaxed, retained, shape) && !candidateNames.contains(name))
					candidateNames.push(name);
			});
		// Pass B: the value-reference gate. It is NOT a soundness gate: `final f: Void -> Int = h.m;` over an `inline` method
		// compiles and returns the value under `--dce std` AND `--dce full` — the compiler keeps a physical copy for the
		// closure. The report trees are read first, as they refuse most candidates for free; the rest of the project is read
		// only for a candidate every other gate let through, so a lint of one file reports what the whole lint reports there.
		final valueBlocked: Array<String> = [];
		for (t in trees) collectValueRefs(t.tree, false, candidateNames, valueBlocked, shape);
		var outside: Null<Array<String>> = null;
		function valuesOutside(): Array<String> {
			final known: Array<String> = outside ?? valueNamesOutside(files, candidateNames, plugin);
			outside = known;
			return known;
		}
		// Pass B2: the REFLECTION gate, over the whole declared scope and demanded per candidate.
		// Unlike the value gate this one IS soundness: under `--dce full`, a method that is
		// statically called AND read by `Reflect.field(o, 'm')` answers FOUND while
		// plain and MISSING once marked `inline` — the fold removes the only reference DCE counted,
		// and nothing reports it, at compile time or at run time. (With no static call site `--dce
		// full` drops the member either way, MISSING both ways, so `inline` is not what breaks THAT
		// one.) The scope is `ReflectionScan.scopeFiles` — the one definition every name-keyed
		// reflection gate in the check layer shares — so a `Reflect.field` in a file this run was not
		// asked to lint still blocks. The narrow scanner is kept rather than
		// `ReflectionScan.reflectionSurface`: that surface is EVERY plain literal in scope, and a
		// method name is a common word, so reading it here would withhold findings by the hundred.
		// Where the scope is UNDECLARED, `scopeFiles` gates on `hasAnyResolutionScope`, so a std-only
		// scope makes this gate parse the std where `widest()` above never does. Extra refusals are the
		// safe direction; the std parse is the price and it is not zero.
		var reflectScanned: Bool = false;
		final reflectBlocked: Array<String> = [];
		function reflectNames(): Array<String> {
			if (reflectScanned) return reflectBlocked;
			reflectScanned = true;
			for (entry in ReflectionScan.scopeFiles(files, plugin)) {
				final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, entry.source);
				// A scope file the parser could not read still spells whatever `Reflect.field` call it
				// holds, and the narrow scanner above needs a tree. So it degrades to the same
				// word-boundary mention every skipped-file proof in the check layer reduces to
				// (`ReflectionScan.runtimeName` states the trade): an ordinary call spells the name too
				// and costs one refusal, where the missing answer costs a fold that compiles and then
				// answers MISSING at run time.
				if (tree != null)
					collectReflectNames(tree, candidateNames, reflectBlocked, shape);
				else
					for (candidate in candidateNames)
						if (!reflectBlocked.contains(candidate) && RawSourceScan.mentionsWord(entry.source, candidate))
							reflectBlocked.push(candidate);
			}
			return reflectBlocked;
		}
		// Pass C: emit a finding for each candidate the cross-file gates leave standing. A class whose
		// own TYPE-level annotation is not inline-neutral is skipped whole (see `metaBlockedClasses`).
		final evidence: InlineEvidence = {
			widest: widest,
			valueBlocked: valueBlocked,
			valuesOutside: valuesOutside,
			reflectNames: reflectNames,
			relaxed: _oracleRelaxed,
			retained: retained,
			naming: naming,
			contracts: contracts,
			plugin: plugin
		};
		final out: Array<Violation> = [];
		for (t in trees) {
			final metaBlocked: Array<QueryNode> = metaBlockedClasses(t.tree, t.branch, shape, metaKinds);
			for (cls in CheckScan.classBodies(t.tree)) if (!metaBlocked.contains(cls)) considerClass(out, cls, t, evidence);
		}
		return out;
	}

	/**
	 * Insert `inline ` before the `function` keyword of each wanted method (its FnMember span
	 * start). The report already applied every soundness gate — the fix only re-locates each
	 * violated method by span and emits the single insertion, skipping a method somehow already
	 * `inline`.
	 */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return RunScan.edits(plugin, source, tree -> {
			final wanted: Array<String> = RunScan.spanKeys(violations);
			final edits: Array<{ span: Span, text: String }> = [];
			final shape: RefShape = plugin.refShape();
			final branch: MemberBranchSeams = MemberBranchScan.seamsOf(shape, source, plugin.lexicalRegions.bind(source));
			for (cls in CheckScan.classBodies(tree)) forEachMethod(
				cls, branch, shape, plugin.metaShape().metaKinds, (name, fn, mods, metas) -> {
					final span: Null<Span> = fn.span;
					if (span == null || mods.exists(m -> m == shape.inlineModifierKind) || !wanted.contains('${span.from}:${span.to}'))
						return;
					final edit: Null<FixEdit> = plugin.constructs()?.withModifier(ElementSpan.declarationHeadAt(tree, span.from), Inline);
					if (edit != null) edits.push(edit);
				}
			);
			return edits;
		});
	}

	public function acceptedOptions(): Array<String> {
		return [LibrarySurface.CLOSED_WORLD_KEY];
	}

	/** `node` with a wrapping value-return peeled (an arrow `return EXPR` body projects the wrapper). */
	private static inline function unwrapReturn(node: QueryNode, shape: RefShape): QueryNode {
		return (shape.valueReturnKinds ?? []).contains(node.kind) && node.children.length == 1 ? node.children[0] : node;
	}

	/** Whether `node` qualifies as a thin-forward argument / mutator operand: a bare chain or a plain literal. */
	private static inline function isSimpleOperand(node: QueryNode, shape: RefShape): Bool {
		return isChain(node, shape) || MemberKinds.isPlainLiteral(node, shape);
	}

	/** Whether `fn`'s body is an empty statement block (the no-op arm's message discriminator). */
	private static inline function isEmptyBody(fn: QueryNode, shape: RefShape): Bool {
		final body: Null<QueryNode> = bodyOf(fn, shape);
		return body != null && body.kind == shape.blockBodyKind && body.children.length == 0;
	}

	/** Whether `fn`'s body exceeds the `MAX_BODY_NODES` inline budget (node count of the body subtree). */
	private static inline function bodyExceedsBudget(fn: QueryNode, shape: RefShape): Bool {
		final body: Null<QueryNode> = bodyOf(fn, shape);
		return body != null && nodeCount(body) > MAX_BODY_NODES;
	}

	/** Whether `kind` is an identifier / field-access value node whose name could be a method-value reference. */
	private static inline function isAccessKind(kind: String, shape: RefShape): Bool {
		return kind == shape.identKind || isChainLinkKind(kind, shape);
	}

	/**
	 * Whether `kind` is a member-access LINK — the grammar's plain, null-safe and force-unwrap field
	 * accesses, which are what a bare chain is built out of. Compared field by field rather than
	 * assembled into an array: `isChain` and `collectValueRefs` ask this once per node of a subtree
	 * walk, so an array would be rebuilt per node; a grammar leaving a spelling unset simply never
	 * matches it, which narrows the chain vocabulary and can only withhold candidates.
	 */
	private static inline function isChainLinkKind(kind: String, shape: RefShape): Bool {
		return kind == shape.fieldAccessKind || kind == shape.nullSafeAccessKind || kind == shape.forceFieldAccessKind;
	}

	/**
	 * Whether `kind` is a PLAIN method host — a member host that is neither a field host nor the
	 * `final function` one. `RefShape.memberDeclKinds`'s own doc states the split (`explicit-type`
	 * reads `fieldDeclKinds` and treats the rest as functions); the `final` flavour comes out through
	 * `finalModifierMemberKind`, which this rule refuses for the same reason it refuses `override`.
	 */
	private static inline function isPlainMethodKind(kind: String, shape: RefShape): Bool {
		return (shape.memberDeclKinds ?? []).contains(kind)
			&& !(shape.fieldDeclKinds ?? []).contains(kind)
			&& kind != shape.finalModifierMemberKind;
	}

	/**
	 * Whether `kind` is a modifier that makes `inline` impossible or pointless: already inline,
	 * re-bindable at runtime (`dynamic`), compile-time only (`macro`), an override, or a body-less
	 * extern declaration. A grammar leaving one of these spellings unset simply drops that gate —
	 * there is nothing in its modifier vocabulary for it to have matched.
	 */
	private static inline function isInlineBlockingModifier(kind: String, shape: RefShape): Bool {
		return kind == shape.inlineModifierKind || kind == shape.dynamicModifierKind || kind == shape.macroModifierKind
			|| kind == shape.overrideModifierKind || kind == shape.externModifierKind;
	}

	/**
	 * Whether `node` is a `null` literal in a VALUE slot (not a `==` / `!=` / `??` null-check operand) —
	 * the one context-sensitive construct a benefit-class body can still carry: a `null` argument /
	 * operand re-typechecks in the CALLER's null-safety mode once inlined.
	 */
	private static inline function isRiskyHere(node: QueryNode, parentKind: String, shape: RefShape): Bool {
		return node.kind == shape.nullLiteralKind && parentKind != shape.eqKind && parentKind != shape.notEqKind
			&& parentKind != shape.nullCoalesceKind;
	}

	/**
	 * Whether `meta` provably leaves the method's BODY meaning unchanged. True for every USER
	 * annotation (a name not in the compiler's `@:` namespace is not read by any backend) and for the
	 * listed compiler annotations; false for every other `@:` one.
	 *
	 * The `@:` side is a whitelist on purpose. Its complement — the target-binding family
	 * (`@:native`, `@:hlNative`, `@:cs.native`, `@:java.native`, `@:python.native`, `@:jsRequire`,
	 * `@:selfCall`) and the code-injection family (`@:functionCode`, `@:functionTailCode`) — is
	 * open-ended, and a negative list leaks by category: one naming only `@:native` /
	 * `@:functionCode` / `@:extern` still lets a real tree's `@:hlNative` stubs, whose body is
	 * `return 0;`, through by the hundred. Under those the written body is
	 * a placeholder the backend discards, so inlining substitutes the placeholder at the call site
	 * and the redirect never happens, turning `native(x) == 0` into `0 == 0`.
	 *
	 * Residual: a `@:build` macro reading a USER annotation could replace the body. That is the same
	 * optimism this rule already applies to an unresolvable supertype, and refusing all user metadata
	 * measurably costs real findings (`@:beta`, `@SuppressWarnings`, `@ignore` on openfl / lime).
	 */
	private static inline function inlineNeutralMeta(meta: String): Bool {
		return !meta.startsWith('@:') || INLINE_NEUTRAL_METAS.contains(meta);
	}

	/**
	 * Whether `name` is reserved rather than chosen — the constructor, or a member the COMPILER
	 * or the target runtime invokes by name. For the second kind there is no call site to
	 * compile away, so the rule's benefit model and its message both describe something that
	 * does not exist; the constructor is excluded for its own unrelated reasons, and was the
	 * whole of this test before.
	 *
	 * The reserved spelling is the dunder convention every such hook in the Haxe std is written
	 * in — `__init__` (58 declarations, e.g. `hl.UI`, whose body IS the class's static-init side
	 * effect), plus `__iter__`, `__add__`, `__call__`, `__str__`, `__next__`, `__setitem__`,
	 * `__import__`, `__unprotect__`, `__alloc__`. Gating on the CONVENTION rather than on a list
	 * keeps the next target's hook out by construction; the two-character over-reach costs one
	 * `Info` finding on a method somebody chose to name that way. `length > 4` is what stops the
	 * two affixes OVERLAPPING — without it `__`, `___` and `____` all read as hooks.
	 *
	 * `HaxeNamingSupport.isReservedName` asks the same question for the naming rules and reaches
	 * it the right way, through the grammar. It is not reused here: it surfaces only as
	 * `NamingPolicy.reservedName`, a field on a per-declaration record the naming PROJECTION
	 * produces, and `isBaseCandidateMethod` holds no plugin handle to run that projection with.
	 * Keep the two in step, or thread the projection in and delete this copy.
	 *
	 * `inline __init__` was probed on js, with and without `-dce full`: it is a silent no-op, not
	 * a miscompile. So this gate removes NOISE, unlike the `@:hlNative` / `@:nativeGen` type gate,
	 * which removes a real breakage.
	 */
	private static inline function isReservedMemberName(name: String): Bool {
		return name == 'new' || (name.length > 4 && name.startsWith('__') && name.endsWith('__'));
	}

	/**
	 * The class nodes of `tree` whose own TYPE-level annotation is not `inlineNeutralMeta` — every
	 * member of such a class is untouchable.
	 *
	 * A type annotation is a module-level sibling BEFORE the declaration, never a child of it, so the
	 * member modifier run `forEachMethod` reads can never carry one: a `@:hlNative` / `@:nativeGen` /
	 * `@:cppFileCode` class passed every metadata gate the rule had. What those bind is the whole
	 * type — under `@:hlNative` each member's body is a placeholder the backend discards, and under
	 * `@:nativeGen` the host runtime calls members BY NAME, which under `-dce full` is a name an
	 * inlined method no longer has. `@:build` / `@:autoBuild` land here too, the same verdict
	 * `transitivelyCarriesBuildMacro` reaches for a grant INHERITED from a supertype.
	 *
	 * The run is carried by the grammar's modifier kinds and its `metaKinds` — metadata AND the modifier
	 * keywords, because `private` / `extern` project as SIBLING nodes BETWEEN the annotation and the
	 * declaration, and ending the run on them attributed the annotation to the keyword (which owns no
	 * class body) and handed the class out bare. Every other child ends the run, so an annotation
	 * cannot leak past its own declaration to the next type — verified for a typedef / enum /
	 * interface in between. `MemberBranchScan` descends into a `#if` region and folds each branch
	 * separately, so `#if A class X #else @:nativeGen class Y #end` blocks only `Y`, and an annotation
	 * wrapped in a region projects as a name-less `Meta` whose child carries the real name.
	 */
	private static function metaBlockedClasses(
		tree: QueryNode, branch: MemberBranchSeams, shape: RefShape, metaKinds: Array<String>
	): Array<QueryNode> {
		final out: Array<QueryNode> = [];
		final runKinds: Array<String> = (shape.modifierKinds ?? []).concat(metaKinds);
		MemberBranchScan.eachMember(branch, tree, child -> !runKinds.contains(child.kind), (decl, run, _) -> {
			if (run.exists(n -> carriesNonNeutralMeta(n, metaKinds))) for (cls in CheckScan.classBodies(decl)) out.push(cls);
		});
		return out;
	}

	/** Whether `node` is — or holds anywhere below it — a metadata node whose name is not `inlineNeutralMeta`. */
	private static function carriesNonNeutralMeta(node: QueryNode, metaKinds: Array<String>): Bool {
		final metaName: Null<String> = metaKinds.contains(node.kind) ? node.name : null;
		// A NAMED annotation's own verdict is final — descending into its ARGUMENTS would let a
		// `@:privateAccess` inside a whitelisted `@:value(...)` refuse the class. Only the name-less
		// wrappers a `#if` region projects are worth recursing through.
		return metaName != null ? !inlineNeutralMeta(metaName) : node.children.exists(c -> carriesNonNeutralMeta(c, metaKinds));
	}

	/**
	 * Flag each candidate method of `cls` (a benefit-class body) that passes every soundness gate:
	 * not value-referenced in the REPORT (a method value over `inline` compiles), not reflection-named
	 * anywhere in the DECLARED scope (`Reflect.field` under `-dce full` silently loses an inlined
	 * method that a static call site keeps), not overridden by a subtype, not implementing
	 * an abstract-superclass slot, not required by an implemented interface, and — per
	 * `isCandidateMethod` — not a reserved name (a constructor or a compiler-invoked hook), an
	 * override, dynamic, macro, `@:keep`, already inline, or self-recursive, with its body in a
	 * benefit class.
	 *
	 * The gates are ORDERED by what they cost, not by what they mean: everything answerable from this
	 * class and this file runs first, and the widest index is demanded only by the survivors. Two
	 * refusals are free — no locally-eligible method at all, and a build-macro token in the owner's
	 * own source — and each of them is the whole index's price avoided (`run`'s thunk states the
	 * measurement). The reflection scan stays LAST for the same reason: it walks the scope a second
	 * time.
	 */
	private static function considerClass(out: Array<Violation>, cls: QueryNode, parsed: ParsedFile, evidence: InlineEvidence): Void {
		final file: String = parsed.file;
		final source: String = parsed.source;
		final tree: QueryNode = parsed.tree;
		final branch: MemberBranchSeams = parsed.branch;
		final plugin: GrammarPlugin = evidence.plugin;
		final className: Null<String> = cls.name;
		if (className == null) return;
		// Re-bound to a non-null local: the narrowing does not reach into the nested callback below.
		final owner: String = className;
		final shape: RefShape = plugin.refShape();
		// Defaulted to a kind no modifier run can hold: a grammar that names no static modifier then
		// answers `false` for every member, which is this rule's safe direction (the framework carve-out
		// stays as wide as it was).
		final staticKind: String = shape.staticModifierKind ?? '';
		// The LOCAL half of the gate runs FIRST and on its own, because everything below it demands the
		// widest index — the whole declared scope read and indexed. A class offering no locally-eligible
		// method must not pay for it, which is what makes a lint of a file with no candidate cost the
		// harness floor instead of the index build.
		final locals: Array<LocalMethod> = [];
		forEachMethod(cls, branch, shape, plugin.metaShape().metaKinds, (name, fn, mods, metas) -> {
			final span: Null<Span> = fn.span;
			if (
				span == null
				|| evidence.valueBlocked.contains(name)
				|| !isCandidateMethod(name, fn, mods, metas, evidence.relaxed, evidence.retained, shape)
			)
				return;
			// Re-bound: strict null-safety does not narrow inside a struct literal.
			final at: Span = span;
			locals.push({
				name: name,
				fn: fn,
				span: at,
				isStatic: mods.contains(staticKind)
			});
		});
		if (locals.length == 0) return;
		// Hop ZERO of the build-macro closure below reads the owner's OWN file: `SupertypeWalk.declarationsOf`
		// starts the walk at the declaration in `file`, and its first act reads that file's module-level
		// build-macro metadata — the same nodes this source, which the run already holds, parses to (a yes
		// here is a yes there). Asking it here answers the commonest refusal without building the widest
		// index at all. Only the INHERITED grant — a supertype or interface carrying `@:autoBuild` — needs
		// the index, and that is what the call below still asks.
		if (MemberWriteScan.sourceCarriesBuildMacro(source, plugin)) return;
		final index: SymbolIndex = evidence.widest();
		// A build macro on the owner — or granted by a supertype / interface through `@:autoBuild` —
		// writes members no scan of this source can see, an `override` of this very method in every
		// subclass included, with no `override` keyword anywhere for the modifier gate to read and no
		// declared member for `subtypeMemberNames` to find. Haxe accepts `inline` on the declaration
		// silently and rejects it at the GENERATED override site ("Field <m> is inlined and cannot be
		// overridden") — another file, possibly another project.
		if (index.traits.transitivelyCarriesBuildMacro(owner, file)) return;
		final open: Array<String> = openToSubtypes(
			emptyHooks(cls, branch, plugin.metaShape().metaKinds, staticKind, shape), owner, file, index
		);
		final ifaces: Array<String> = implementedInterfaces(cls, shape.implementsClauseKind);
		var binder: Null<OperandBinder> = null;
		var binderBuilt: Bool = false;
		function binderOfFile(): Null<OperandBinder> {
			if (!binderBuilt) {
				binderBuilt = true;
				binder = OperandBinder.forFile(plugin, file, source, tree, index);
			}
			return binder;
		}
		for (candidate in locals) {
			final name: String = candidate.name;
			if (open.contains(name)) continue;
			// An abstract-superclass implementation carries no `override` (Haxe does
			// not require it), so the modifier gate misses it — a resolvable
			// supertype declaring the member means this method fills a base slot and
			// must stay physical. An unresolvable supertype stays optimistic, like
			// the extends chain always was for this rule.
			if (index.typing.members.supertypeDeclaresMember(owner, name, file)) continue;
			if (interfaceRequires(index, ifaces, name, file)) continue;
			// A forward to a MACRO is not thin: the callee expands at the call site, so inlining the forwarder copies
			// the expansion to every caller. Only the callee's declaration can say, which is why it is asked here.
			if (forwardsToMacro(candidate.fn, binderOfFile, shape)) continue;
			// A method a FRAMEWORK reaches by name has ONE call site, the one that framework's own
			// macro writes or its runtime dispatches, and it runs once — so the fold buys nothing
			// and the rule's premise ("inlining BUYS something") is unmet. Asked through the shared
			// adapter over `NamingSupport.frameworkReachable`, so a project that declares a
			// framework in `apq.json` gets the carve-out here and from the two unused-* rules at
			// once, and no framework NAME appears in this file.
			//
			// The index is the report UNION RESOLUTION scope, like the sibling rule's: a contract's
			// root can sit behind a base declared in a configured library
			// (`class T extends TestBase extends Test`), and the report index alone stops at the
			// first supertype it cannot name — which answers "no framework" and flags the method.
			// `resolutionIndexOf` asks the WIDER gate (`hasAnyResolutionScope`, the std-only scope
			// included) than the fallback beside it does, which is why the two are not one call; the
			// memo behind both means this costs nothing once `widest()` above has forced it — under a
			// DECLARED scope; a std-only scope makes `widest()` build the report index instead, and the
			// first call here pays the resolution index build.
			// The modifier run decides `static`, and the contract cannot claim one: utest discovers with
			// `!isStatic && isTestName(...)`, so a `public static function testX()` in a `Test` subclass
			// is called by nobody and the carve-out would be a free pass. The adapter used to hand
			// `nominated` an EMPTY modifier list, so this rule and `unused-public-member` exempted every
			// such method while `unused-private` — which passes the projected declaration — did not.
			if (CheckScan.frameworkReachableMethod(
				evidence.naming, name, owner, candidate.span, () -> IndexScope.resolutionIndexOf(plugin) ?? index, evidence.contracts,
				candidate.isStatic
			))
				continue;
			// LAST, because these two walk the sources of the scope a second time (`run`'s Pass B and B2).
			if (blockedAcrossScope(name, evidence)) continue;
			out.push({
				file: file,
				span: candidate.span,
				rule: 'prefer-inline',
				severity: Severity.Info,
				message: isEmptyBody(candidate.fn, shape)
					? 'method \'$name\' has an empty body and no value references; mark it inline — the call compiles away'
					: 'method \'$name\' is a single-expression method with no value references; mark it inline',
				// a static method has no override for `inline` to refuse
				narrows: candidate.isStatic ? null : [name],
				exposed: overridableByUsers(candidate, cls, tree, file, index, plugin)
			});
		}
	}

	/**
	 * Invoke `cb(name, fnNode, mods, metas)` for every plain method of `cls`, where `mods` is the
	 * member's preceding modifier-kind run (the grammar's visibility / static / inline / … sibling
	 * kinds) and `metas` its preceding metadata names, both reset at each member boundary.
	 *
	 * The boundary is `RefShape.memberDeclKinds` — every member host a modifier run can attach to —
	 * and the METHOD half of it is that set minus the field hosts (`fieldDeclKinds`) minus the
	 * `final function` host (`finalModifierMemberKind`), which is what `isPlainMethodKind` computes.
	 * So a field and a `final function` still END a run without being offered as candidates, and no
	 * member kind is named here.
	 */
	private static function forEachMethod(
		cls: QueryNode, branch: MemberBranchSeams, shape: RefShape, metaKinds: Array<String>,
		cb: (String, QueryNode, Array<String>, Array<String>) -> Void
	): Void {
		final memberKinds: Array<String> = shape.memberDeclKinds ?? [];
		MemberBranchScan.eachMember(branch, cls, child -> memberKinds.contains(child.kind), (member, run, certain) -> {
			// A modifier run only SOME builds see cannot answer this rule's gates — see
			// `MemberBranchScan.joinRuns`. It also closes the real shape `#if X inline #end function f`,
			// where the flat reading missed the guarded `inline` and told you to inline it again.
			if (!certain || !isPlainMethodKind(member.kind, shape)) return;
			final name: Null<String> = member.name;
			if (name == null) return;
			final mods: Array<String> = [];
			final metas: Array<String> = [];
			for (mod in run)
				if (metaKinds.contains(mod.kind)) {
					final nm: Null<String> = mod.name;
					if (nm != null) metas.push(nm);
				} else {
					mods.push(mod.kind);
				}
			cb(name, member, mods, metas);
		});
	}

	/**
	 * Whether `name` / `fn` is an inline candidate: a non-constructor method with a benefit-class body,
	 * not already `inline` / `dynamic` / `macro` / `override`, not `@:keep`, not self-recursive (a bare
	 * `name` / `this.name` in its body), and whose body is a benefit class (see `isBaseCandidateMethod`).
	 */
	private static function isCandidateMethod(
		name: String, fn: QueryNode, mods: Array<String>, metas: Array<String>, relaxed: Bool, retained: Null<String>, shape: RefShape
	): Bool {
		return isBaseCandidateMethod(name, fn, mods, metas, retained, shape) && (relaxed || !bodyHasNullSafetyRisk(fn, shape));
	}

	/**
	 * The candidate gates EXCEPT the context-sensitive null-safety one: a non-constructor method, not
	 * already `inline` / `dynamic` / `macro` / `override`, not `@:keep`, not self-recursive, whose body
	 * is a BENEFIT class — EMPTY (the call compiles away), or a single accessor / thin-forward /
	 * trivial-mutator / constant expression within the `MAX_BODY_NODES` budget. A body outside these
	 * classes (an allocation — `new`, array / object / interpolated-string literal, a reification —
	 * a lambda argument, a loop, a switch, a computed forward argument) gains nothing from `inline`
	 * and is never a candidate. `isCandidateMethod` layers the null-safety gate on top, unless
	 * `relaxed` (the oracle path) drops it.
	 */
	private static function isBaseCandidateMethod(
		name: String, fn: QueryNode, mods: Array<String>, metas: Array<String>, retained: Null<String>, shape: RefShape
	): Bool {
		if (isReservedMemberName(name)) return false;
		if (mods.exists(m -> isInlineBlockingModifier(m, shape))) return false;
		if (retained != null && metas.contains(retained)) return false;
		if (metas.exists(m -> !inlineNeutralMeta(m))) return false;
		if (referencesSelf(fn, name, shape)) return false;
		if (handsParameterOver(fn, fn, shape)) return false;
		if (isEmptyBody(fn, shape)) return true;
		final root: Null<QueryNode> = bodyRootExpr(fn, shape);
		return root != null && (isAccessorOrForward(root, shape) || isConstExpr(root, shape)) && !bodyExceedsBudget(fn, shape);
	}

	/**
	 * The single root expression of a candidate body: an expression body's expression (a wrapping
	 * `ReturnExpr` peeled), or a one-statement block body's `ReturnStmt` / `ExprStmt` expression;
	 * null for every other shape (multi-statement, bodyless — the EMPTY body is class A, tested
	 * separately by `isEmptyBody`).
	 *
	 * WHICH kind is which is the grammar's answer: `RefShape.expressionBodyKinds` names the
	 * wrappers whose single child IS the value, `blockBodyKind` the statement list. A body kind
	 * that is neither — `untyped`, a conditional-compilation region — falls to the refusal it
	 * always did.
	 */
	private static function bodyRootExpr(fn: QueryNode, shape: RefShape): Null<QueryNode> {
		final body: Null<QueryNode> = bodyOf(fn, shape);
		if (body == null || body.children.length != 1) return null;
		if ((shape.expressionBodyKinds ?? []).contains(body.kind)) return unwrapReturn(body.children[0], shape);
		if (body.kind != shape.blockBodyKind) return null;
		final stmt: QueryNode = body.children[0];
		final isValueCarrier: Bool = (shape.valueReturnKinds ?? []).contains(stmt.kind) || stmt.kind == shape.exprStatementKind;
		return isValueCarrier && stmt.children.length == 1 ? stmt.children[0] : null;
	}

	/**
	 * Whether `node` is a bare field-access chain (`x`, `this.x`, `a.b.c`, `obj?.f`). A chain rooted at
	 * `super` is REJECTED — Haxe refuses `inline` on a body containing `super` ("Cannot inline function
	 * containing super"), and the no-oracle fix path would emit exactly that.
	 */
	private static function isChain(node: QueryNode, shape: RefShape): Bool {
		return node.kind == shape.identKind
			? node.name != shape.superReferenceText
			: isChainLinkKind(node.kind, shape) && node.children.length == 1 && isChain(node.children[0], shape);
	}

	/**
	 * Whether `root` is an accessor / thin-forward / trivial-mutator body: a bare chain read, a call
	 * whose callee is a chain and whose every argument is a simple operand, or an assignment-family
	 * node over a chain and a simple operand. Inlining any of these collapses the call into a direct
	 * read / write / forwarded call — the benefit class the rule exists for. A `.bind` callee is
	 * REJECTED: it allocates a closure, so the forward is not thin.
	 */
	private static function isAccessorOrForward(root: QueryNode, shape: RefShape): Bool {
		final kids: Array<QueryNode> = root.children;
		return isChain(root, shape) || (
			kids.length >= 1 && isChain(kids[0], shape) && kids[0].name != 'bind' && (
				root.kind == shape.callKind
					? allSimpleOperands(kids, 1, shape)
					: shape.writeParentKinds.contains(root.kind) && (kids.length == 1 || isSimpleOperand(kids[1], shape))
			)
		);
	}

	/** Whether every element of `nodes` from `start` on is a simple operand. */
	private static function allSimpleOperands(nodes: Array<QueryNode>, start: Int, shape: RefShape): Bool {
		for (i in start ... nodes.length) if (!isSimpleOperand(nodes[i], shape)) return false;
		return true;
	}

	/**
	 * Whether `node` is a constant / small-arithmetic expression: literals, chains, and the grammar's
	 * `pureOperandKinds` only — nothing that allocates or calls, so the call site can fold it. The one
	 * non-expression child shape, `Is`'s type name (`Named`), is skipped.
	 *
	 * The operator half was a hand-written table until the grammar declared one, and it disagreed with
	 * the two other tables of the same concept: it carried `Is` (which they lacked) and lacked `BitNot`
	 * (which they carried), so `return ~_mask;` was not an inline candidate while `return -_mask;` was.
	 */
	private static function isConstExpr(node: QueryNode, shape: RefShape): Bool {
		return constExprWalk(node, shape, MemberKinds.pureOperandKinds(shape), shape.typeAnnotationKinds ?? []);
	}

	/**
	 * `isConstExpr`'s recursion, with the two derived vocabularies passed down rather than re-derived.
	 * `pureOperandKinds` assembles a fresh array from the shape on every call, so asking it inside the
	 * walk rebuilt it once per NODE of the subtree; `typeAnnotationKinds` is the same shape read.
	 */
	private static function constExprWalk(node: QueryNode, shape: RefShape, pure: Array<String>, typeChildKinds: Array<String>): Bool {
		return isSimpleOperand(node, shape) || (
			pure.contains(node.kind)
			&& node.children.foreach(c -> typeChildKinds.contains(c.kind) || constExprWalk(c, shape, pure, typeChildKinds))
		);
	}

	/**
	 * `fn`'s body child — an expression body or a statement block, else null. Deliberately NOT
	 * `RefShape.functionBodyKinds`, which also names the bodyless marker and the shapes this
	 * rule cannot reason about; the two kinds below are the ones every caller here can read.
	 */
	private static function bodyOf(fn: QueryNode, shape: RefShape): Null<QueryNode> {
		final blockKind: Null<String> = shape.blockBodyKind;
		final exprKinds: Array<String> = shape.expressionBodyKinds ?? [];
		return fn.children.find(c -> exprKinds.contains(c.kind) || c.kind == blockKind);
	}

	/** The number of nodes in `node`'s subtree, itself included. */
	private static function nodeCount(node: QueryNode): Int {
		var total: Int = 1;
		for (c in node.children) total += nodeCount(c);
		return total;
	}

	/** Whether `node`'s subtree references `name` as a bare identifier or a self-receiver field access — a self / recursive reference. */
	private static function referencesSelf(node: QueryNode, name: String, shape: RefShape): Bool {
		return selfRefName(node, shape) == name || node.children.exists(c -> referencesSelf(c, name, shape));
	}

	/** The name a node references as a bare identifier or a `<self>.<name>` field access, else null. */
	private static function selfRefName(node: QueryNode, shape: RefShape): Null<String> {
		if (node.kind == shape.identKind) return node.name;
		final selfReceiver: Bool = node.kind == shape.fieldAccessKind && node.children.length == 1
			&& node.children[0].kind == shape.identKind
			&& node.children[0].name == shape.selfReferenceText;
		return selfReceiver ? node.name : null;
	}

	/**
	 * Record into `out` each name in `candidateNames` that appears in a VALUE position (not a call
	 * callee) via an `IdentExpr` / `FieldAccess` / `SafeFieldAccess` / `ForceFieldAccess` node — the
	 * method-value references that forbid inlining. `inCalleePos` marks `node` as the callee child
	 * (child 0) of a `Call`, where an occurrence is an invocation, not a value.
	 */
	private static function collectValueRefs(
		node: QueryNode, inCalleePos: Bool, candidateNames: Array<String>, out: Array<String>, shape: RefShape
	): Void {
		final name: Null<String> = node.name;
		if (name != null && !inCalleePos && isAccessKind(node.kind, shape) && candidateNames.contains(name) && !out.contains(name))
			out.push(name);
		final isCall: Bool = node.kind == shape.callKind;
		final children: Array<QueryNode> = node.children;
		for (i in 0...children.length) collectValueRefs(children[i], isCall && i == 0, candidateNames, out, shape);
	}

	/**
	 * Record into `out` each name in `candidateNames` passed to a `Reflect.<m>(...)` call as a string
	 * literal — a method reached by reflection is not safe to inline.
	 */
	private static function collectReflectNames(node: QueryNode, candidateNames: Array<String>, out: Array<String>, shape: RefShape): Void {
		if (node.kind == shape.callKind && node.children.length >= 1) {
			final callee: QueryNode = node.children[0];
			if (
				callee.kind == shape.fieldAccessKind && callee.children.length == 1
				&& callee.children[0].kind == shape.identKind
				&& callee.children[0].name == 'Reflect'
			) for (i in 1...node.children.length) {
				final lit: Null<String> = Lit.plainStringValue(node.children[i], shape);
				if (lit != null && candidateNames.contains(lit) && !out.contains(lit)) out.push(lit);
			}
		}
		for (c in node.children) collectReflectNames(c, candidateNames, out, shape);
	}

	/** The simple names of every interface in `cls`'s `implements` clauses. */
	private static function implementedInterfaces(cls: QueryNode, implementsKind: Null<String>): Array<String> {
		final out: Array<String> = [];
		for (child in cls.children) if (child.kind == implementsKind) for (named in child.children) {
			final nm: Null<String> = named.name;
			if (nm != null) out.push(SourceText.lastSegment(nm));
		}
		return out;
	}

	/**
	 * Whether an implemented interface declares `name` — so a physical (non-inline) method is
	 * required. `typeProvablyLacksMember` returns false for an unresolvable interface, so an
	 * unreachable interface conservatively blocks the candidate.
	 */
	private static function interfaceRequires(index: SymbolIndex, ifaces: Array<String>, name: String, file: String): Bool {
		return ifaces.exists(iface -> !index.typing.members.typeProvablyLacksMember(iface, name, file));
	}

	/**
	 * Whether `fn`'s body contains a construct whose null-safety validity is CONTEXT-SENSITIVE, so
	 * inlining could break a caller: a `null` literal in a VALUE slot — a call argument, assignment
	 * RHS, return or ternary branch — but NOT a `==` / `!=` / `??` null-check operand (context-neutral).
	 * Haxe re-type-checks an inline body at every call site in the CALLER's null-safety mode, so a
	 * `null` that compiles in this class's (looser / off) context can fail Strict re-checking
	 * elsewhere. A `== null` / `!= null` comparison that is NOT the whole body is a GUARD (see
	 * `isNullGuard`): the narrowing it gives the rest of the body does not survive the inline, because
	 * the caller's argument need not be a narrowable local. Over-skips a safe null-value body (the sound
	 * direction); a precise split would need null-flow typing.
	 */
	private static function bodyHasNullSafetyRisk(fn: QueryNode, shape: RefShape): Bool {
		final body: Null<QueryNode> = bodyOf(fn, shape);
		return body != null && subtreeHasNullSafetyRisk(body, body.kind, bodyRootExpr(fn, shape), shape);
	}

	/** Whether `node`'s subtree contains a null literal in a value slot. */
	private static function subtreeHasNullSafetyRisk(node: QueryNode, parentKind: String, root: Null<QueryNode>, shape: RefShape): Bool {
		return isRiskyHere(node, parentKind, shape)
			|| (node != root && isNullGuard(node, shape))
			|| node.children.exists(c -> subtreeHasNullSafetyRisk(c, node.kind, root, shape));
	}

	/** Whether `node` is a `== null` / `!= null` comparison — a guard whose narrowing an inlined body loses. */
	private static function isNullGuard(node: QueryNode, shape: RefShape): Bool {
		return (node.kind == shape.eqKind || node.kind == shape.notEqKind) && node.children.exists(c -> c.kind == shape.nullLiteralKind);
	}

	/**
	 * Whether `fn`'s body is a call whose callee is declared `macro`: the expansion is substituted at the call site, so
	 * inlining the forwarder duplicates it into every caller. An unresolved callee answers false (today's behaviour).
	 */
	private static function forwardsToMacro(fn: QueryNode, binder: () -> Null<OperandBinder>, shape: RefShape): Bool {
		final root: Null<QueryNode> = bodyRootExpr(fn, shape);
		if (root == null || root.kind != shape.callKind || root.children.length == 0) return false;
		final members: Null<Array<MemberInfo>> = binder()?.callees().calleeMembers(root.children[0]);
		return members != null && members.exists(m -> m.isMacro);
	}

	/**
	 * The methods a subtype of `owner` overrides or may be meant to: the members its subtypes declare, and all of `hooks`, the
	 * class's empty instance methods, when one of those is among them. A subtype overriding one empty method makes the class a
	 * template-method base, whose other empty methods are hooks as well, and `inline` on one refuses the next subclass its override.
	 */
	private static function openToSubtypes(hooks: Array<String>, owner: String, file: String, index: SymbolIndex): Array<String> {
		final overridden: Array<String> = index.subtypes.subtypeMemberNames(owner, file);
		return hooks.exists(name -> overridden.contains(name)) ? overridden.concat(hooks) : overridden;
	}

	/**
	 * The empty instance methods of `cls`, a constructor aside. Whether one could be inlined itself is not asked: an overridden
	 * empty method that is no candidate still makes the class a template-method base.
	 */
	private static function emptyHooks(
		cls: QueryNode, branch: MemberBranchSeams, metaKinds: Array<String>, staticKind: String, shape: RefShape
	): Array<String> {
		final hooks: Array<String> = [];
		forEachMethod(cls, branch, shape, metaKinds, (name, fn, mods, metas) -> {
			if (!mods.contains(staticKind) && !isReservedMemberName(name) && isEmptyBody(fn, shape)) hooks.push(name);
		});
		return hooks;
	}

	/**
	 * Whether code outside the project may override `method` of the class `cls` of `file`: a public instance method, of a class that
	 * is neither final nor private to its module.
	 */
	private static function overridableByUsers(
		method: LocalMethod, cls: QueryNode, tree: QueryNode, file: String, index: SymbolIndex, plugin: GrammarPlugin
	): Bool {
		final declared: Null<TypeDeclInfo> = index.fileInfo(file)?.types.find(t -> t.name == cls.name);
		return !method.isStatic && declared?.isFinal != true && declared?.isPrivate != true
			&& MemberKinds.fieldExposed(tree, method.fn, cls, plugin, plugin.refShape());
	}

	/** The names of `candidateNames` a project file outside `files` reads as a value. */
	private static function valueNamesOutside(
		files: Array<{ file: String, source: String }>, candidateNames: Array<String>, plugin: GrammarPlugin
	): Array<String> {
		final out: Array<String> = [];
		final project: Array<{ file: String, source: String }> = RefactorSupport.resolutionProjectSourcesOf(plugin) ?? [];
		final reported: Map<String, Bool> = [ for (entry in files) entry.file => true ];
		final shape: RefShape = plugin.refShape();
		for (entry in project) if (!reported.exists(entry.file)) {
			final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, entry.source);
			if (tree != null) collectValueRefs(tree, false, candidateNames, out, shape);
		}
		return out;
	}

	/** Whether a file of the project outside the report reads `name` as a value, or a reflective string anywhere in scope spells it. */
	private static function blockedAcrossScope(name: String, evidence: InlineEvidence): Bool {
		return evidence.valuesOutside().contains(name) || evidence.reflectNames().contains(name);
	}

	/**
	 * Whether code under `node` hands a parameter of `fn` to code the engine cannot read. The parameter is a copy only while
	 * the function stands: inlined, the caller's own variable stands in its place, and what the unseen code writes lands there.
	 */
	private static function handsParameterOver(node: QueryNode, fn: QueryNode, shape: RefShape): Bool {
		return UnseenCode.handed(node, shape).exists(storage ->
			storage.kind == shape.identKind && fn.children.exists(p -> (shape.paramKinds ?? []).contains(p.kind) && p.name == storage.name)
		)
			|| node.children.exists(child -> handsParameterOver(child, fn, shape));
	}

}
