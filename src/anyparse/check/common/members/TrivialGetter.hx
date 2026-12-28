package anyparse.check.common.members;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.CrossFileEdits;
import anyparse.check.Check.CrossFileFix;
import anyparse.check.Check.OptionKeyed;
import anyparse.check.LintConfig;
import anyparse.check.scan.CheckScan;
import anyparse.query.AccessorClause;
import anyparse.query.CanonicalEdit;
import anyparse.query.Constructs;
import anyparse.query.ElementSpan;
import anyparse.query.FieldRefScan;
import anyparse.query.FieldRename;
import anyparse.query.MemberBranchScan;
import anyparse.query.MemberKinds;
import anyparse.query.MemberWriteScan;
import anyparse.query.NodeShape;
import anyparse.query.OccurrenceScan;
import anyparse.query.ParseGate;
import anyparse.query.RefactorSupport;
import anyparse.query.ShapeVocab;
import anyparse.query.SourceText;
import anyparse.query.SymbolIndex;

/** What `memberTables` reads off one class body: its private fields, its accessors by name, and its `get` properties. */
private typedef MemberTables = {
	privateFieldNodes: Map<String, QueryNode>,
	getters: Map<String, {
		node: QueryNode,
		dyn: Bool,
		isOverride: Bool,
		isInline: Bool
	}>,
	setters: Map<String, {
		node: QueryNode,
		dyn: Bool,
		isOverride: Bool,
		isInline: Bool
	}>,
	properties: Array<{
		name: String,
		node: QueryNode,
		span: Span,
		isPublic: Bool,
		isStatic: Bool,
		write: String,
		clause: AccessorClause,
		isVarMeta: Null<QueryNode>
	}>
};

/** The file whose classes are judged, and the run-wide evidence they are judged by. */
private typedef JudgedFile = {

	final file: String;
	final source: String;
	final tree: QueryNode;
	final branch: MemberBranchSeams;
	final plugin: GrammarPlugin;
	final shape: RefShape;

	/** The resolution scope's index, the report one when none is configured. */
	final index: SymbolIndex;

	/** The most writes past the setter a collapse may leave (the rule's `maxBypassWrites`). */
	final maxBypass: Int;

	final sourceByFile: Map<String, String>;

	/** The files of the run, the only ones the fix may write. */
	final inRun: Map<String, Bool>;

};

/**
 * Flags a property that only bridges a backing field through trivial accessors, and collapses it
 * to a plainer form. The user's rule: don't hand-write a trivial getter/setter over a backing
 * field, use property access instead.
 * `Severity.Info`, with an autofix that renames the backing field into the property within the
 * class and deletes the collapsed accessors — airtight only when every backing-field reference
 * is a bare or `this.` access (other shapes stay report-only).
 *
 * The backing field comes in two spellings, and the shapes below are stated for the BRIDGED one
 * (a private same-class field of a DIFFERENT name). The other is the SELF-BACKED spelling, which
 * has its own section at the end.
 *
 * ## Shapes
 *
 * - `public var x(get, never):T` / `(get, null):T` with `get_x` body exactly `return _x;` ->
 *   `(default, null)`, `get_x` deleted.
 * - `public var x(get, set):T` with a TRIVIAL getter (`return _x;`) and a NON-TRIVIAL setter ->
 *   `(default, set)`, `get_x` deleted, `set_x` kept. Decided three ways by the external writes
 *   (below).
 * - `public var x(get, set):T` with BOTH accessors trivial (getter `return _x;`, setter `return
 *   _x = value;`) -> a plain field `public var x:T`, both accessors deleted.
 * - `public var x(get, set):T` with a NON-TRIVIAL getter and a TRIVIAL setter -> `(get,
 *   default)`, `set_x` deleted, `get_x` kept. Read-gated (below).
 *
 * A trivial getter is exactly `return _x;` / `return this._x;`; a trivial setter is exactly
 * `return _x = value;` / `return this._x = value;` over the setter's single parameter. A `(get,
 * set)` with BOTH accessors non-trivial is left alone.
 *
 * ## Soundness gates (a miss over a wrong flag)
 *
 * 1. The read accessor is exactly `get`; the write is `never` / `null` / `set`. A custom-named
 *    accessor or a plain stored slot is skipped — only the standard `get_` / `set_` resolve.
 * 2. Neither accessor is `dynamic` (re-bindable at runtime — real behaviour).
 * 3. The backing field is private and declared in the SAME class, or is the property itself (the
 *    SELF-BACKED spelling below). Interfaces (no accessor bodies) are skipped wholesale: every
 *    class body — plain / `final` / `abstract class` (`CheckScan.isClassBodyKind`) — is inspected.
 * 4. No (transitive) subtype overrides the property accessor or redeclares it
 *    (`SubtypeGraph.subtypeOverridesProperty`) AND no subtype references the private backing field
 *    directly (`SubtypeGraph.subtypeReferencesField`) — the collapse deletes the field, and a
 *    subclass reading it (private members are subclass-visible) would break; both queries run over
 *    report + resolution scope. A subclass merely extending the class without touching the
 *    property does not block; an override is attributed to the type declaring the member it
 *    overrides, so only an unattributable one keeps an unresolvable subtype hierarchy blocked
 *    conservatively.
 * 5. When the class `implements` anything and the property is PUBLIC, an implemented interface
 *    may declare it and so require a physical accessor; a COLLAPSING shape is skipped unless every
 *    implemented interface is resolvable in the index and provably lacks it
 *    (`MemberLookup.typeProvablyLacksMember`). The inline arm (below) keeps `get_x`, so this gate
 *    never applies to it.
 * 6. The owner type is not MACRO-BUILT (`TypeTraits.transitivelyCarriesBuildMacro`). This rule
 *    DELETES the getter and the backing field, and a member a `@:build` / `@:autoBuild` /
 *    `@:genericBuild` builder generates around them is in no text this scan reads — a builder
 *    adding `function readBacking() return _active` compiles before the collapse and is
 *    `Unknown identifier : _active` after it. Asked per OWNER, not per file: the `@:autoBuild`
 *    grant arrives through `implements` and the class then carries no metadata of its own.
 *
 * ## The `(default, set)` shape-A write decision (three-way)
 *
 * After the `(get, set)` -> `(default, set)` collapse the property gains physical storage, so
 * inside `set_x` the renamed `x = value` is a DIRECT physical write (no recursion), and property
 * reads that previously went through the trivial (now-deleted) getter become identical direct
 * reads. Writes to a `(default, set)` property route through `set_x` EVERYWHERE except inside
 * `set_x` itself, so an external backing-field write, once renamed, would newly route through the
 * setter — a behavior change unless it is marked a direct write. Let `writes` be the external
 * statement-level writes to the backing field outside `set_x` (excluding the one movable
 * constructor-init below):
 *
 * - 0 writes -> collapse to `(default, set)` exactly as before.
 * - 1..`maxBypassWrites` writes, ALL statement-level -> collapse anyway and prefix each such write
 *   statement with `@:bypassAccessor ` (a bypass write on a `(default, set)` property is a direct
 *   field write — semantics preserved). Those writes still rename `_x` -> `x` (or `this.x` under
 *   shadowing). `maxBypassWrites` is the `trivial-getter` `maxBypassWrites` option (default 3).
 * - more than `maxBypassWrites`, or ANY write NOT at statement level (nested in a larger
 *   expression, e.g. `if ((_x = v)) ...`, which cannot be marked) -> do NOT collapse; instead
 *   mark `get_x` `inline` (property and backing field kept). Skipped when the getter is already
 *   `inline` or carries `override` (inline + override do not mix; an overriding accessor must stay
 *   overridable).
 *
 * ## The `(get, default)` read-gate
 *
 * After the `(get, set)` -> `(get, default)` collapse the property still has physical storage
 * (the `default` write forces it), so inside the kept `get_x` the renamed property read is a
 * DIRECT physical read (no recursion). The gate exists because READS of a `(get, default)`
 * property route through `get_x` EVERYWHERE except inside `get_x` itself: a backing-field read
 * outside the getter, once renamed, would start routing through the non-trivial getter — a
 * behavior change. So the property is skipped if there is ANY read of the backing field outside
 * `get_x`. A compound-assignment / incr / decr target reads the field (`x += 1` compiles to
 * `x = get_x() + 1`) and so also disqualifies. Writes are direct (`default` write) and never gate.
 *
 * ## Constructor-init exception (shape `(default, set)` only)
 *
 * A single top-level `_x = <literal>;` in the constructor (a compile-time literal, the FIRST
 * reference to `_x` in the constructor, and no field decl-initializer) is a deliberate
 * setter-bypass init. It is relocated onto the property declaration as `= <literal>` — a
 * physical `(default, set)` initializer, identical to the original direct write — and the
 * constructor statement is deleted. It is excluded from `writes`, so it never counts toward the
 * bypass cap.
 *
 * Internal writes to a `(get, never)` / `(get, null)` backing field from other methods are FINE
 * — that is what `(default, null)` preserves — so no write gate applies to those shapes.
 *
 * ## The SELF-BACKED spelling: the property IS its own backing field
 *
 * A trivial getter may return the PROPERTY's own name. Haxe permits that only where the property
 * has physical storage of its own: `@:isVar` grants it to `(get, set)` and `(get, never)`, and an
 * already-physical accessor side grants it to `(get, null)`. Every shape above applies unchanged
 * — the same accessor combinations collapse to the same clauses — but the fix is a strict SUBSET
 * of the bridged one, because there is no second member: no field deletion, no initializer
 * relocation, no reference rename, and no `@:bypassAccessor` marking. That last one is not an
 * omission: an external write already routes through `set_x` before the collapse and still does
 * after, which is exactly the property the bridged arm's three-way write decision exists to
 * restore. Only two things differ in the outcome:
 *
 * - `@:isVar` is dropped WITH the collapse. Every target clause here has a physical side, so the
 *   metadata is dead the moment the getter goes — and it cannot be dropped on its own, since Haxe
 *   rejects the pre-collapse shape without it ("Add @:isVar here to enable it"). One edit, not two.
 * - A self-backed `(get, never)` collapses to `(default, never)`, not the bridged `(default,
 *   null)`. `never` refuses a write from every position, the constructor included, so there is no
 *   in-class writer to keep legal and widening to `null` would buy nothing.
 *
 * Gates: the subtype side is the shared `subtypeOverridesProperty`; `subtypeReferencesField` is
 * exempt (nothing is deleted, so no subtype reference is stranded) and there is no cross-file
 * slice for the same reason. The supertype side is its own — an `override` accessor refuses,
 * because a self-backed property can legally sit over a supertype's plain `get_x` and deleting
 * the override would re-point every call on that implementation. One shared gate is over-strict
 * here rather than wrong: `collapseConfinedToBranch` refuses a GUARDED self-backed property whose
 * name appears outside its `#if` region, a rule that exists because the bridged collapse RENAMES
 * the field into the property's name. The self-backed collapse renames nothing, so the refusal
 * costs only a missed finding on a shape neither corpus contains.
 *
 * NOTE the interaction with `hxq encapsulate-field`, which emits exactly the self-backed
 * both-trivial shape (`@:isVar var x(get, set)` plus a forwarding pair) as a SEAM for logic the
 * user is about to add. Until that logic arrives the accessors do nothing, so this rule reports
 * it — the same way it reports a hand-written bridged pair used as a seam. The finding is `Info`.
 */
@:nullSafety(Strict) final class TrivialGetter extends RuleBase implements ConfigAware implements CrossFileFix implements OptionKeyed {

	/**
	 * Default cap on statement-level backing-field writes a shape-A collapse marks
	 * `@:bypassAccessor` before it instead falls back to inlining the getter.
	 */
	private static inline final DEFAULT_MAX_BYPASS_WRITES: Int = 3;

	/**
	 * The write accessor that refuses a write from EVERY position, the constructor included — the
	 * one whose SELF-BACKED collapse target is `(default, never)` rather than `(default, null)`.
	 */
	private static inline final WRITE_NEVER: String = 'never';

	/** The `messageFor` shape tag of the `(get, set)` -> `(default, set)` collapse: a trivial getter over a real setter. */
	private static inline final SHAPE_SET_A: String = 'setA';

	/**
	 * The metadata that gives a property physical storage of its OWN — what makes a self-backed
	 * trivial getter legal, and dead the moment the collapse gives the property a `default` side.
	 */
	private static inline final IS_VAR_META: String = '@:isVar';

	private static final MAX_BYPASS_WRITES_KEY: String = 'maxBypassWrites';

	/** The linter's memoised per-file config resolver; null when run outside it (falls back to `LintConfig.discover`). */
	private var _resolveConfig: Null<(String) -> LintConfig> = null;

	public function new() {
		super(
			'trivial-getter',
			'a property bridging a backing field through trivial accessors — (get, never)/(get, null) collapses to (default, '
			+ 'null); (get, set) collapses to (default, set) when only the getter is trivial, or to a plain field when both are. The '
			+ 'backing field is a private same-class field, or the property ITSELF under @:isVar, which the collapse drops with it',
			RuleCategory.Members
		);
	}

	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void {
		_resolveConfig = resolve;
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		// A subtype, an implemented interface or a build macro's grant may sit in a file the run does not cover, or in a library.
		final index: SymbolIndex = IndexScope.resolution(files, plugin);
		// a subtype reading the backing field may sit in a file the run does not cover, and its reads are judged all the same
		final sourceByFile: Map<String, String> = [
			for (f in RefactorSupport.resolutionProjectSourcesOf(plugin) ?? files) f.file => f.source
		];
		final inRun: Map<String, Bool> = [ for (f in files) f.file => true ];
		final out: Array<Violation> = [];
		for (entry in files) {
			final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, entry.source);
			// Core-API bail: every collapse this rule makes rewrites the property's accessor pair,
			// and a `@:coreApi` type's members are pinned to the access of a core type in the
			// compiler's std path: `(get, null)` -> `(default, null)` on `sys.ssl.Certificate.commonName`
			// is "Field commonName has different property access than core type".
			if (tree == null || MemberWriteScan.coreApiPinsMemberShape(tree, plugin)) continue;
			final maxBypass: Int = LintConfig.resolveWith(_resolveConfig, entry.file).intOption('trivial-getter', MAX_BYPASS_WRITES_KEY)
				?? DEFAULT_MAX_BYPASS_WRITES;
			// Resolved ONCE per file, not per class: `refShape()` builds its struct — several
			// `concat`ed arrays among them — on every call.
			final shape: RefShape = plugin.refShape();
			final root: QueryNode = tree;
			final judged: JudgedFile = {
				file: entry.file,
				source: entry.source,
				tree: root,
				branch: MemberBranchScan.seamsOf(shape, entry.source, plugin.lexicalRegions.bind(entry.source)),
				plugin: plugin,
				shape: shape,
				index: index,
				maxBypass: maxBypass,
				sourceByFile: sourceByFile,
				inRun: inRun
			};
			for (cls in CheckScan.classBodies(tree)) {
				// Build-macro bail. This rule DELETES the getter and the backing field, so a member a
				// builder generates around them loses its referent: a `@:build` macro adding
				// `function readBacking() return _active` compiles before the collapse and
				// is `Unknown identifier : _active` after it. The grant is inherited through
				// `implements` / `extends` (`@:autoBuild`), where the class carries no metadata of its
				// own, which is why the per-owner index question and not the file-scoped text scan
				// beside the `@:coreApi` bail above.
				final owner: Null<String> = cls.name;
				if (owner != null && index.traits.transitivelyCarriesBuildMacro(owner, entry.file)) continue;
				considerClass(out, cls, judged);
			}
		}
		return out;
	}

	/**
	 * Rewrite each flagged trivial-getter property into `(default, null)` — carrying the
	 * backing field's initializer onto the property, deleting the getter and the backing
	 * field, and renaming every in-class reference to the backing field into the property
	 * name. Airtight only for the safe sub-shape where every backing-field reference is a
	 * bare identifier or a `this.<field>` access: a `<other>.<field>` access (a different
	 * instance / class the rename could not prove), a local / parameter / capture that
	 * shadows the FIELD name (including the grammar-dropped multi-var and key-value-for
	 * binding slots), or a case-pattern mention of it, all leave the finding report-only.
	 * A bare backing-field reference inside a function that binds the PROPERTY name in ANY form
	 * — parameter, local (static local and multi-var continuation included), loop / comprehension
	 * variable, catch variable, pattern capture, local function, lambda parameter — is rewritten
	 * as `this.<prop>` (`<Class>.<prop>` for a static property or a
	 * static method), since a plain `<prop>` would resolve to that binding, not the field —
	 * silent data loss. NOTE: a null `index` skips the
	 * subclass-override, backing-field-reference and interface-conformance gates — the production `lint --fix` caller
	 * always passes one; a direct caller without an index must ensure no subtype overrides or reads
	 * the getter or its backing field and no implemented interface requires it.
	 *
	 */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		// No findings, nothing to fix — and every finding names the ONE file this call is about, so
		// the early return is what lets `violations[0].file` below be read unconditionally.
		return violations.length == 0 ? [] : RunScan.edits(plugin, source, tree -> {
			final file: String = violations[0].file;
			final maxBypass: Int = LintConfig.resolveWith(_resolveConfig, file).intOption('trivial-getter', MAX_BYPASS_WRITES_KEY)
				?? DEFAULT_MAX_BYPASS_WRITES;
			final wanted: Array<String> = RunScan.spanKeys(violations);
			final edits: Array<{ span: Span, text: String }> = [];
			// the scope the report judged by: a subtype or an interface may sit in a file the run does not cover
			final scope: Null<SymbolIndex> = IndexScope.resolutionIndexOf(plugin) ?? index;
			final shape: RefShape = plugin.refShape();
			final branch: MemberBranchSeams = MemberBranchScan.seamsOf(shape, source, plugin.lexicalRegions.bind(source));
			for (cls in CheckScan.classBodies(tree))
				collectClassFixEdits(cls, source, file, wanted, scope, edits, maxBypass, branch, shape, plugin);
			return CanonicalEdit.dropContainedEdits(edits);
		});
	}

	/**
	 * Cross-file autofix (the `CrossFileFix` seam): collapse a property whose backing field is READ
	 * by a subtype in another file. The single-file `fix` (via its `subtypeFieldBlocks` gate) skips
	 * such a property — deleting the field would strand the subtype read; here the read is rewritten
	 * to the property name in every affected file and the whole collapse committed atomically. Each
	 * rename is the owner's shape-A collapse (property -> (default, ...) / @:bypassAccessor writes,
	 * backing field renamed to the property) PLUS every strict-subtype READ of the backing field
	 * rewritten `_x` -> `x` (identical semantics: a direct read of the (default, ...) storage). ANY
	 * subtype WRITE, an unprovable occurrence, an `#if` / string / directive mention turns the whole
	 * collapse report-only (fail-closed). `apq lint --fix` commits every affected file or none.
	 */
	public function crossFileFix(
		files: Array<{ file: String, source: String }>, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<Array<CrossFileEdits>> {
		if (violations.length == 0 || index == null) return [];
		final scope: SymbolIndex = IndexScope.resolutionIndexOf(plugin) ?? index;
		final sourceByFile: Map<String, String> = [ for (f in files) f.file => f.source ];
		final out: Array<Array<CrossFileEdits>> = [];
		for (v in violations) {
			final rename: Null<Array<CrossFileEdits>> = crossFileCollapseFor(v, sourceByFile, scope, plugin);
			if (rename != null) out.push(rename);
		}
		return out;
	}

	public function acceptedOptions(): Array<String> {
		return [MAX_BYPASS_WRITES_KEY, LibrarySurface.CLOSED_WORLD_KEY];
	}

	/**
	 * The atomic cross-file collapse fixing one flagged property, or null when it must stay
	 * report-only. Re-derives the owner's shape-A collapse edits (`buildFix`) from the violation's
	 * span, then the strict-subtype read-rewrite slices (`crossFileReadRewrite`); a null from either,
	 * an inline-arm classification (the field is kept — no cross-file edit needed), or a property
	 * with no subtype backing-field reference (the single-file `fix` handles that) yields null. The
	 * owner slice and the subtype slices are returned as ONE rename the caller commits all-or-nothing.
	 */
	private function crossFileCollapseFor(
		v: Violation, sourceByFile: Map<String, String>, index: SymbolIndex, plugin: GrammarPlugin
	): Null<Array<CrossFileEdits>> {
		final span: Null<Span> = v.span;
		if (span == null) return null;
		final source: Null<String> = sourceByFile[v.file];
		if (source == null) return null;
		final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, source);
		if (tree == null) return null;
		final maxBypass: Int = LintConfig.resolveWith(_resolveConfig, v.file).intOption('trivial-getter', MAX_BYPASS_WRITES_KEY)
			?? DEFAULT_MAX_BYPASS_WRITES;
		final shape: RefShape = plugin.refShape();
		final branch: MemberBranchSeams = MemberBranchScan.seamsOf(shape, source, plugin.lexicalRegions.bind(source));
		for (cls in CheckScan.classBodies(tree)) {
			final className: Null<String> = cls.name;
			if (className == null) continue;
			final owner: String = className;
			final t: MemberTables = memberTables(cls, RunScan.accessorClausesOf(plugin, source), branch, shape);
			for (prop in t.properties) if (prop.span.from == span.from) {
				if (subtypeBlocks(index, className, prop.name)) return null;
				final c = classifyProperty(
					cls, source, v.file, index, prop, t.getters, t.setters, t.privateFieldNodes, maxBypass, shape, plugin
				);
				// The self-backed arm deletes nothing outside the owner, so no other file can need an edit.
				if (c == null || c.inlineGetter != null || c.selfBacked) return null;
				if (accessorReachedOutside(index, owner, c.deletedAccessors, plugin)) return null;
				if (!backingFieldReachedOutside(index, owner, c.field, false, null, plugin)) return null;
				final ownerEdits: Null<Array<{ span: Span, text: String }>> = buildFix(
					cls, source, prop.span, prop.name, prop.isStatic, c, shape, plugin
				);
				if (ownerEdits == null) return null;
				final oe: Array<{ span: Span, text: String }> = ownerEdits;
				final subtypeSlices: Null<Array<CrossFileEdits>> = BackingFieldRefs.crossFileReadRewrite(
					owner, c.field, prop.name, v.file, index, sourceByFile, plugin
				);
				if (subtypeSlices == null) return null;
				final rename: Array<CrossFileEdits> = [{ file: v.file, edits: oe }];
				for (slice in subtypeSlices) rename.push(slice);
				return rename;
			}
		}
		return null;
	}

	/**
	 * Whether a (transitive) subtype overrides property `propName`'s accessor or redeclares the
	 * property (`SubtypeGraph.subtypeOverridesProperty`) — the precise per-property subtype gate
	 * that replaces the blanket `hasSubtype` skip. A null index (a direct fix caller without one)
	 * cannot resolve the hierarchy and so never blocks: the report pass, which always carries an
	 * index, has already gated the finding.
	 */
	private static inline function subtypeBlocks(index: Null<SymbolIndex>, className: Null<String>, propName: String): Bool {
		return index != null && className != null && index.subtypes.subtypeOverridesProperty(className, propName);
	}

	/**
	 * Whether a file other than the owner's names the backing field the collapse deletes — a subtype, or a file a
	 * privilege opens it to (`MemberWriteScan.accessGrantMayReference`: an `@:access` grant naming the type, its package or
	 * the member, or a `@:privateAccess` waiver). Either one sends the collapse down the cross-file path, whose
	 * `BackingFieldRefs.crossFileReadRewrite` rewrites what it can attribute and refuses the rest.
	 */
	private static inline function backingFieldReachedOutside(
		index: Null<SymbolIndex>, className: Null<String>, field: String, selfBacked: Bool, inlineGetter: Null<QueryNode>,
		plugin: GrammarPlugin
	): Bool {
		return !selfBacked && inlineGetter == null && index != null && className != null && (
			index.subtypes.subtypeReferencesField(className, field)
			|| MemberWriteScan.accessGrantMayReference(className, field, index, plugin)
		);
	}

	/**
	 * The collapse target of a read-only property (`(get, never)` / `(get, null)`): `(default,
	 * null)`, except for a SELF-BACKED `(get, never)`, which becomes `(default, never)`. The
	 * difference is measured: `never` refuses a write from EVERY position, the constructor
	 * included, so a self-backed `(get, never)` property has no writer to keep legal and
	 * `(default, null)` would widen its access for nothing. The bridged arm has the opposite
	 * need — its private backing field IS written inside the class, and those writes become
	 * property writes, which only `null` permits.
	 */
	private static inline function readOnlyClauseText(propName: String, write: String, field: String): String {
		return write == WRITE_NEVER && field == propName ? '(default, never)' : '(default, null)';
	}

	/**
	 * Whether either accessor carries `override`, which refuses the self-backed collapse. A
	 * self-backed property can legally sit over an INHERITED accessor method (a supertype
	 * declaring a plain `get_x` the subclass's `@:isVar var x(get, ...)` then overrides, which
	 * compiles), and deleting the override would silently re-point every call on
	 * the supertype's own implementation. The bridged arm reaches the same shapes through
	 * `subtypeOverridesProperty` in the other direction; this is its supertype-side twin.
	 */
	private static inline function accessorOverrides(getter: { isOverride: Bool }, setter: Null<{ isOverride: Bool }>): Bool {
		return getter.isOverride || (setter != null && setter.isOverride);
	}

	/**
	 * Flag each collapsible property of `cls` (`classifyProperty` decides the shape and applies
	 * the soundness gates), using the shared `memberTables`. A class whose property a subtype overrides in the
	 * index is skipped — a subclass could override an accessor, so the suggested rewrite would
	 * break that override.
	 */
	private static function considerClass(out: Array<Violation>, cls: QueryNode, judged: JudgedFile): Void {
		final file: String = judged.file;
		final source: String = judged.source;
		final plugin: GrammarPlugin = judged.plugin;
		final shape: RefShape = judged.shape;
		final branch: MemberBranchSeams = judged.branch;
		final index: SymbolIndex = judged.index;
		final className: Null<String> = cls.name;
		if (className == null) return;
		final owner: String = className;
		final t: MemberTables = memberTables(cls, RunScan.accessorClausesOf(plugin, source), branch, shape);
		for (prop in t.properties) if (!subtypeBlocks(index, className, prop.name)) {
			final c = classifyProperty(
				cls, source, file, index, prop, t.getters, t.setters, t.privateFieldNodes, judged.maxBypass, shape, plugin
			);
			if (c == null) continue;
			// Every member the collapse DELETES: the accessors, plus the backing field on the bridged
			// arm. The self-backed arm deletes no field — the property IS the storage — so its
			// deletion set is the accessors alone.
			final deletions: Array<QueryNode> = c.selfBacked ? c.deletedAccessors : [c.fieldNode].concat(c.deletedAccessors);
			// Every node the collapse touches: the inline arm rewrites only the getter, the collapse
			// arm deletes the backing field and the accessors and rewrites the property head.
			final touched: Array<QueryNode> = c.inlineGetter != null ? [c.inlineGetter] : [prop.node].concat(deletions);
			if (!collapseConfinedToBranch(branch, cls, source, touched, c.field)) continue;
			if (c.inlineGetter == null && accessorReachedOutside(index, className, c.deletedAccessors, plugin)) continue;
			// Emptying a `#if` region of members leaves a shape the grammar does not model, and the
			// re-parse gate would then drop EVERY edit the pass had for this file. The collapse arm
			// removes the field and the accessors together, so it is judged as one set.
			if (
				c.inlineGetter == null
				&& MemberBranchScan.survivingDeletions(branch, cls, deletions, MemberKinds.isMemberDeclNode).length != deletions.length
			)
				continue;
			// A subtype references the backing field the collapse deletes; still emit when every such
			// occurrence is a provable READ (the cross-file collapse rewrites them), else stay blocked.
			final rewrites: Null<Array<CrossFileEdits>> = backingFieldReachedOutside(
				index, className, c.field, c.selfBacked, c.inlineGetter, plugin
			)
				? BackingFieldRefs.crossFileReadRewrite(owner, c.field, prop.name, file, index, judged.sourceByFile, plugin) : [];
			if (rewrites == null) continue;
			final beyond: Null<CrossFileEdits> = rewrites.find(slice -> !judged.inRun.exists(slice.file));
			final narrowed: Array<QueryNode> = c.inlineGetter != null ? touched : deletions;
			out.push({
				file: file,
				span: prop.span,
				rule: 'trivial-getter',
				severity: Severity.Info,
				message: c.message,
				declineReason: beyond == null ? null : 'the backing field is also read in ${beyond.file}, which this run does not cover',
				// an outside subclass overriding an accessor, or reading the backing field, names what the edit takes away
				narrows: [ for (node in narrowed) {
					final taken: Null<String> = node.name;
					if (taken != null) taken;
				} ],
				exposed: narrowed.exists(node -> MemberKinds.fieldExposed(judged.tree, node, cls, plugin, shape))
			});
		}
	}

	/**
	 * The backing-field name a getter trivially returns — `_x` for a body of
	 * exactly `return _x;` or `return this._x;` — else null (any other body
	 * carries real logic).
	 */
	private static function trivialReturnField(getter: QueryNode, shape: RefShape): Null<String> {
		final body: Null<QueryNode> = bodyOf(getter, shape);
		return if (body == null || body.children.length != 1)
			null
		else if (body.kind == shape.blockBodyKind)
			returnedField(body.children[0], shape.returnStatementKind, shape)
		else if ((shape.expressionBodyKinds ?? []).contains(body.kind))
			returnedField(body.children[0], shape.returnExpressionKind, shape)
		else
			null;
	}

	/**
	 * The getter's body node — a statement block (`RefShape.blockBodyKind`) or an expression
	 * body (`expressionBodyKinds`), else null. Deliberately not `functionBodyKinds`, which also
	 * names the bodyless marker and the body shapes this rule cannot read.
	 */
	private static function bodyOf(getter: QueryNode, shape: RefShape): Null<QueryNode> {
		final blockKind: Null<String> = shape.blockBodyKind;
		final exprKinds: Array<String> = shape.expressionBodyKinds ?? [];
		return getter.children.find(child -> child.kind == blockKind || exprKinds.contains(child.kind));
	}

	/**
	 * The field name returned by a single-value `return` node (`ReturnStmt` /
	 * `ReturnExpr`, kind given by `returnKind`) — the name of a bare `IdentExpr`
	 * or a `this.<name>` `FieldAccess` — else null.
	 */
	private static function returnedField(ret: QueryNode, returnKind: Null<String>, shape: RefShape): Null<String> {
		return ret.kind != returnKind || ret.children.length != 1 ? null : FieldRefScan.fieldRefName(ret.children[0], shape);
	}

	/**
	 * Collect the rewrite edits for every wanted collapsible property of `cls`, using the shared
	 * `memberTables` + `classifyProperty` for the shape / backing-field / accessor nodes and
	 * gates, and skipping a property a subtype overrides (a subclass override).
	 */
	private static function collectClassFixEdits(
		cls: QueryNode, source: String, file: String, wanted: Array<String>, index: Null<SymbolIndex>,
		out: Array<{ span: Span, text: String }>, maxBypass: Int, branch: MemberBranchSeams, shape: RefShape, plugin: GrammarPlugin
	): Void {
		final className: Null<String> = cls.name;
		if (className == null) return;
		final t: MemberTables = memberTables(cls, RunScan.accessorClausesOf(plugin, source), branch, shape);
		for (prop in t.properties) if (
			wanted.contains('${prop.span.from}:${prop.span.to}') && !subtypeBlocks(index, className, prop.name)
		) {
			final c = classifyProperty(cls, source, file, index, prop, t.getters, t.setters, t.privateFieldNodes, maxBypass, shape, plugin);
			if (c == null) continue;
			if (backingFieldReachedOutside(index, className, c.field, c.selfBacked, c.inlineGetter, plugin)) continue;
			if (c.inlineGetter == null && accessorReachedOutside(index, className, c.deletedAccessors, plugin)) continue;
			final e: Null<Array<{ span: Span, text: String }>> = buildFix(
				cls, source, prop.span, prop.name, prop.isStatic, c, shape, plugin
			);
			if (e != null) for (edit in e) out.push(edit);
		}
	}

	/**
	 * The edits realising a classified collapse: rewrite the accessor clause (to `(default,
	 * null)` / `(default, set)`, or remove it for a plain field), move the backing initializer
	 * onto the property (the field's decl-initializer, or the movable constructor-init literal
	 * for a `(default, set)` collapse), delete each collapsed accessor and the backing field (and
	 * the relocated ctor statement), and rename every in-class backing-field reference to the
	 * property name. The KEPT accessor (the setter of a `(default, set)` collapse) is walked and
	 * its references renamed; the deleted accessors and the relocated ctor statement are skipped.
	 * Null when a semicolon / span cannot be located or the reference rename is not provably safe.
	 */
	private static function buildFix(
		cls: QueryNode, source: String, propSpan: Span, propName: String, propStatic: Bool, c: {
			field: String,
			fieldNode: QueryNode,
			message: String,
			clauseSpan: Span,
			clauseText: String,
			deletedAccessors: Array<QueryNode>,
			ctorInit: Null<{ stmt: QueryNode, rhsSpan: Span }>,
			bypassStmts: Array<QueryNode>,
			inlineGetter: Null<QueryNode>,
			selfBacked: Bool,
			metaSpan: Null<Span>
		},
		shape: RefShape, plugin: GrammarPlugin
	): Null<Array<FixEdit>> {
		final inlineGetter: Null<QueryNode> = c.inlineGetter;
		if (inlineGetter != null) {
			// The inline arm keeps the property and backing field untouched — a single `inline `
			// insertion before the getter's `function` keyword (the FnMember span start).
			final gSpan: Null<Span> = inlineGetter.span;
			final edit: Null<FixEdit> = gSpan == null
				? null : plugin.constructs()?.withModifier(ElementSpan.declarationHeadAt(cls, gSpan.from), Inline);
			return edit == null ? null : [edit];
		}
		if (c.selfBacked) return buildSelfBackedFix(cls, source, c.clauseSpan, c.clauseText, c.deletedAccessors, c.metaSpan);
		final build: Null<Constructs> = plugin.constructs();
		final edits: Array<{ span: Span, text: String }> = [{ span: c.clauseSpan, text: c.clauseText }];
		final initSpan: Null<Span> = if (c.ctorInit != null)
			c.ctorInit.rhsSpan
		else if (c.fieldNode.children.length >= 1)
			c.fieldNode.children[0].span
		else
			null;
		if (initSpan != null) {
			final initial: Null<FixEdit> = initialValueEdit(build, source, propSpan, initSpan);
			if (initial == null) return null;
			edits.push(initial);
		}
		final deleted: Array<{ node: QueryNode, span: Span }> = [];
		for (acc in c.deletedAccessors) {
			final s: Null<Span> = acc.span;
			if (s == null) return null;
			deleted.push({ node: acc, span: s });
		}
		final skipSpans: Array<Span> = deleted.map(d -> d.span);
		if (c.ctorInit != null) {
			final cs: Null<Span> = c.ctorInit.stmt.span;
			if (cs == null) return null;
			skipSpans.push(cs);
		}
		final renames: Null<Array<{ span: Span, text: String }>> = FieldRename.collectRenameEdits(
			cls, source, c.field, skipSpans, c.fieldNode, propName, propStatic, shape
		);
		if (renames == null) return null;
		for (e in renames) edits.push(e);
		return if (!appendRemovalEdits(edits, source, cls, deleted, c.fieldNode, c.ctorInit))
			null
		else if (BackingFieldRefs.applyBypassMarks(c.bypassStmts, edits, build))
			edits
		else
			null;
	}

	/**
	 * The edits realising a SELF-BACKED collapse: the accessor-clause rewrite, the `@:isVar` removal
	 * when the property carries it, and one whole-declaration deletion per collapsed accessor. This
	 * is the bridged collapse minus everything that existed only because the storage was a SECOND
	 * member — no field deletion, no initializer relocation, no reference rename and no
	 * `@:bypassAccessor` marking. Dropping the metadata is not a separate tidy-up: Haxe rejects the
	 * pre-collapse `(get, set)` / `(get, never)` shape without it and the post-collapse shape does
	 * not need it, so the two edits are one change and are emitted together or not at all.
	 */
	private static function buildSelfBackedFix(
		cls: QueryNode, source: String, clauseSpan: Span, clauseText: String, deletedAccessors: Array<QueryNode>, metaSpan: Null<Span>
	): Null<Array<FixEdit>> {
		final edits: Array<{ span: Span, text: String }> = [{ span: clauseSpan, text: clauseText }];
		if (metaSpan != null) edits.push({ span: ElementSpan.metaRemovalSpan(source, metaSpan), text: '' });
		for (acc in deletedAccessors) {
			final span: Null<Span> = acc.span;
			if (span == null) return null;
			edits.push({
				span: ElementSpan.lineExtendedSpan(source, ElementSpan.declGroupSpan(acc, MemberKinds.memberHostOf(cls, acc), span)),
				text: ''
			});
		}
		return edits;
	}

	/**
	 * Whether collapsing the property `propName` of `cls` to `(default, null)` could drop a
	 * `get_propName` that an implemented interface requires (Haxe: "Field get_propName needed
	 * by I is missing"). True when `cls` implements anything and the property is public, UNLESS
	 * every implemented interface is resolvable in `index` and provably lacks the property
	 * (`typeProvablyLacksMember`). A null `index` cannot prove absence, so any implemented
	 * interface blocks. A private property is never exposed through an interface, so never blocks.
	 */
	private static function interfaceRequiresGetter(
		cls: QueryNode, propName: String, isPublic: Bool, index: Null<SymbolIndex>, file: String, shape: RefShape
	): Bool {
		if (!isPublic) return false;
		final ifaces: Array<String> = implementedInterfaces(cls, shape);
		// The clause's SIMPLE names resolve against this file's own imports / package.
		return ifaces.length != 0
			&& (index == null || ifaces.exists(iface -> !index.typing.members.typeProvablyLacksMember(iface, propName, file)));
	}

	/** The simple names of every interface in `cls`'s `implements` clauses. */
	private static function implementedInterfaces(cls: QueryNode, shape: RefShape): Array<String> {
		final out: Array<String> = [];
		for (child in cls.children) if (child.kind == shape.implementsClauseKind) for (named in child.children) {
			final nm: Null<String> = named.name;
			if (nm != null) out.push(SourceText.lastSegment(nm));
		}
		return out;
	}

	/**
	 * Build the member tables of `cls` shared by `considerClass` (report) and
	 * `collectClassFixEdits` (fix): private field nodes by name, `get_` getters and `set_`
	 * setters by name (each with its `dynamic` flag), and the collapsible read-only / paired
	 * properties — `(get, never)`, `(get, null)` and `(get, set)`. The shape decision and
	 * soundness gates for each live in `classifyProperty`.
	 */
	private static function memberTables(
		cls: QueryNode, clauses: Map<Int, AccessorClause>, branch: MemberBranchSeams, shape: RefShape
	): MemberTables {
		final privateFieldNodes: Map<String, QueryNode> = [];

		final getters: Map<String, {
			node: QueryNode,
			dyn: Bool,
			isOverride: Bool,
			isInline: Bool
		}> = [];
		final setters: Map<String, {
			node: QueryNode,
			dyn: Bool,
			isOverride: Bool,
			isInline: Bool
		}> = [];
		final properties: Array<{
			name: String,
			node: QueryNode,
			span: Span,
			isPublic: Bool,
			isStatic: Bool,
			write: String,
			clause: AccessorClause,
			isVarMeta: Null<QueryNode>
		}> = [];
		final memberKinds: Array<String> = shape.memberDeclKinds ?? [];
		final fieldKinds: Array<String> = shape.fieldDeclKinds ?? [];
		// An unset modifier seam reads as a kind no node carries: the member is then never public / static / ….
		final has: (Array<String>, Null<String>) -> Bool = (mods, kind) -> kind != null && mods.contains(kind);
		MemberBranchScan.eachMember(branch, cls, child -> memberKinds.contains(child.kind), (child, run, certain) -> {
			// A modifier run only SOME builds see cannot answer `public` / `static`, both of which this
			// rule reads as enabling — see `MemberBranchScan.joinRuns`. The member is left out of the
			// tables entirely, so neither a property nor an accessor built on it can be collapsed.
			if (!certain) return;
			final mods: Array<String> = run.map(mod -> mod.kind);
			if (fieldKinds.contains(child.kind)) {
				final name: Null<String> = child.name;
				final span: Null<Span> = child.span;
				if (name != null && span != null) {
					final isPublic: Bool = has(mods, shape.publicModifierKind);
					if (!isPublic) privateFieldNodes[name] = child;
					if ((shape.mutableFieldDeclKinds ?? []).contains(child.kind)) {
						final access: Null<AccessorClause> = clauses[span.from];
						if (
							access != null && access.read == 'get'
							&& (access.write == WRITE_NEVER || access.write == 'null' || access.write == 'set')
						) properties.push({
							name: name,
							node: child,
							span: span,
							isPublic: isPublic,
							isStatic: has(mods, shape.staticModifierKind),
							write: access.write,
							clause: access,
							isVarMeta: run.find(node -> node.kind == shape.bareMetaKind && node.name == IS_VAR_META)
						});
					}
				}
			} else {
				final name: Null<String> = child.name;
				if (name != null) {
					final entry: {
						node: QueryNode,
						dyn: Bool,
						isOverride: Bool,
						isInline: Bool
					} = {
						node: child,
						dyn: has(mods, shape.dynamicModifierKind),
						isOverride: has(mods, shape.overrideModifierKind),
						isInline: has(mods, shape.inlineModifierKind)
					};
					if (name.startsWith('get_'))
						getters[name] = entry;
					else if (name.startsWith('set_'))
						setters[name] = entry;
				}
			}
		});
		return {
			privateFieldNodes: privateFieldNodes,

			getters: getters,
			setters: setters,
			properties: properties
		};
	}

	/**
	 * Classify one `(get, …)` property into a finding, or null to skip. Shared by
	 * `considerClass` (report) and `collectClassFixEdits` (fix) so the shape decision and the
	 * soundness gates live in ONE place. Shapes:
	 *
	 * - `(get, never)` / `(get, null)` with a trivial getter -> `(default, null)`.
	 * - `(get, set)`, trivial getter + NON-trivial setter -> shape A, decided three ways by the
	 *   external statement-level writes (see `classifySetProperty` / `collectExternalWrites`):
	 *   collapse to `(default, set)` (delete get, keep set) with 0 writes, collapse plus
	 *   `@:bypassAccessor` marks on 1..`maxBypass` writes (`bypassStmts`), or keep the property and
	 *   mark the getter `inline` (`inlineGetter`) beyond the cap / on a non-statement-level write.
	 *   Plus the constructor-init exception.
	 * - `(get, set)`, both trivial -> a plain field (delete both). No gate.
	 * - `(get, set)`, NON-trivial getter + trivial setter -> `(get, default)` (delete set, keep
	 *   get). Read-gated (see `hasExternalRead`): `(get, default)` has physical storage because the
	 *   `default` write forces it, so inside the kept getter the renamed property read is a DIRECT
	 *   physical read, but a backing-field read OUTSIDE the getter, once renamed, would newly route
	 *   through the non-trivial getter -- so the property is skipped if any read of the backing
	 *   field occurs outside `get_x`. Writes are direct (`default` write) and never gate.
	 *
	 * A `(get, set)` with both accessors non-trivial is skipped. The subclass gate is applied at the
	 * call site; the interface gate applies here to every COLLAPSING shape — the inline arm keeps
	 * `get_x`, so an interface-required accessor is never dropped and that gate does not block it.
	 */
	private static function classifyProperty(
		cls: QueryNode, source: String, file: String, index: Null<SymbolIndex>, prop: {
			name: String,
			node: QueryNode,
			span: Span,
			isPublic: Bool,
			write: String,
			clause: AccessorClause,
			isVarMeta: Null<QueryNode>
		},
		getters: Map<String, {
			node: QueryNode,
			dyn: Bool,
			isOverride: Bool,
			isInline: Bool
		}>,
		setters: Map<String, {
			node: QueryNode,
			dyn: Bool,
			isOverride: Bool,
			isInline: Bool
		}>,
		privateFieldNodes: Map<String, QueryNode>, maxBypass: Int, shape: RefShape, plugin: GrammarPlugin
	): Null<{
		field: String,
		fieldNode: QueryNode,
		message: String,
		clauseSpan: Span,
		clauseText: String,
		deletedAccessors: Array<QueryNode>,
		ctorInit: Null<{ stmt: QueryNode, rhsSpan: Span }>,
		bypassStmts: Array<QueryNode>,
		inlineGetter: Null<QueryNode>,
		selfBacked: Bool,
		metaSpan: Null<Span>
	}> {
		final getter: Null<{
			node: QueryNode,
			dyn: Bool,
			isOverride: Bool,
			isInline: Bool
		}> = getters['get_${prop.name}'];
		if (getter == null || getter.dyn) return null;
		final trivGet: Null<String> = trivialReturnField(getter.node, shape);
		final raw: Null<{
			field: String,
			clauseText: String,
			deleted: Array<QueryNode>,
			ctorInit: Null<{ stmt: QueryNode, rhsSpan: Span }>,
			message: String,
			bypassStmts: Array<QueryNode>,
			inlineGetter: Null<QueryNode>
		}> = prop.write == 'set'
			? classifySetProperty(
				cls, prop, getter.node, getter.isInline, getter.isOverride, trivGet, setters, privateFieldNodes, maxBypass, shape
			)
			: classifyReadOnlyProperty(prop.name, prop.write, getter.node, trivGet);
		if (raw == null) return null;
		// SELF-BACKED: the trivially returned name is the property's OWN, which Haxe permits only
		// when the property has physical storage of its own (`@:isVar`, or an already-physical
		// accessor side). There is no second slot, so the property node stands in for the backing
		// field and every rename / write / deletion the bridged arm performs on that slot is moot.
		final selfBacked: Bool = raw.field == prop.name;
		if (selfBacked && accessorOverrides(getter, setters['set_${prop.name}'])) return null;
		final fieldNode: Null<QueryNode> = selfBacked ? prop.node : privateFieldNodes[raw.field];
		if (fieldNode == null) return null;
		// A collapsing arm merges the property and its backing field into ONE slot, so
		// their declared types must match — a getter performing an implicit conversion
		// (e.g. Array -> ReadOnlyArray) would otherwise retype the storage and break
		// every mutating use of the old field. The inline arm keeps both slots. A self-backed
		// property is compared against itself, so the check reduces to "carries an annotation".
		if (raw.inlineGetter == null && !declaredTypesMatch(source, prop.node, fieldNode)) return null;
		// The interface-conformance gate applies only to a COLLAPSING shape (the getter is dropped);
		// the inline arm keeps the getter, so a required interface accessor is never removed.
		if (raw.inlineGetter == null && interfaceRequiresGetter(cls, prop.name, prop.isPublic, index, file, shape)) return null;
		// A comment between the declaration's start and the clause leaves the head unproven, so no span is offered for either arm.
		final removal: Null<Span> = prop.clause.removalSpan(plugin.lexicalRegions(source), prop.span.from);
		final removesClause: Bool = raw.clauseText == '' && raw.inlineGetter == null;
		final clauseSpan: Null<Span> = removal == null || removesClause ? removal : prop.clause.parenSpan();
		final metaSpan: Null<Span> = selfBacked ? prop.isVarMeta?.span : null;
		return clauseSpan == null ? null : {
			field: raw.field,
			fieldNode: fieldNode,
			message: selfBacked ? selfBackedMessage(prop.name, raw.clauseText, raw.deleted, metaSpan != null) : raw.message,
			clauseSpan: clauseSpan,
			clauseText: raw.clauseText,
			deletedAccessors: raw.deleted,
			ctorInit: raw.ctorInit,
			bypassStmts: raw.bypassStmts,
			inlineGetter: raw.inlineGetter,
			selfBacked: selfBacked,
			metaSpan: metaSpan
		};
	}

	/**
	 * The `(get, never)` / `(get, null)` classification: a trivial getter collapses the property
	 * onto its own storage (`readOnlyClauseText` picks the clause) and the getter is deleted.
	 * Internal writes never gate here — that is exactly what the surviving write side preserves.
	 * Null for any other write accessor, and for a getter carrying real logic.
	 */
	private static function classifyReadOnlyProperty(propName: String, write: String, getterNode: QueryNode, trivGet: Null<String>): Null<{
		field: String,
		clauseText: String,
		deleted: Array<QueryNode>,
		ctorInit: Null<{ stmt: QueryNode, rhsSpan: Span }>,
		message: String,
		bypassStmts: Array<QueryNode>,
		inlineGetter: Null<QueryNode>
	}> {
		return trivGet == null || (write != WRITE_NEVER && write != 'null') ? null : {
			field: trivGet,
			clauseText: readOnlyClauseText(propName, write, trivGet),
			deleted: [getterNode],
			ctorInit: null,
			message: messageFor('nullcase', propName, trivGet),
			bypassStmts: [],
			inlineGetter: null
		};
	}

	/**
	 * The report message for a SELF-BACKED collapse, built from the target clause and the accessors
	 * it deletes: `clauseText` is the accessor clause the property ends up with (empty for a plain
	 * field), `deleted` the accessor members that go. The `@:isVar` clause is appended only when the
	 * property actually carries the metadata — a `(get, null)` property is self-backed without it.
	 */
	private static function selfBackedMessage(propName: String, clauseText: String, deleted: Array<QueryNode>, hasMeta: Bool): String {
		final decl: String = clauseText == '' ? 'a plain field \'var $propName\'' : '\'var $propName$clauseText\'';
		final names: Array<String> = deleted.map(acc -> acc.name ?? '?');
		return 'property \'$propName\' is its own backing field; use $decl, remove ${names.join('/')}'
			+ (hasMeta ? ' and drop $IS_VAR_META' : '');
	}

	/**
	 * The report message for a finding `shape` (`nullcase` / `setA` / `setABypass` / `setAInline` /
	 * `setB` / `setC`). `count` is the external-write count the two write-aware shape-A arms report
	 * (`setABypass`: writes to mark `@:bypassAccessor`; `setAInline`: writes blocking the collapse);
	 * the other shapes ignore it.
	 */
	private static function messageFor(shape: String, propName: String, field: String, count: Int = 0): String {
		return switch shape {
			case SHAPE_SET_A:
				'property \'$propName\' has a trivial getter over backing field \'$field\'; use \'var $propName'
					+ '(default, set)\' and remove get_$propName';
			case 'setABypass':
				'property \'$propName\' has a trivial getter over backing field \'$field\'; use \'var $propName'
					+ '(default, set)\', remove get_$propName and mark $count external write(s) with @:bypassAccessor';
			case 'setAInline':
				'property \'$propName\' has a trivial getter over backing field \'$field\', but $count'
					+ ' external write(s) block a (default, set) collapse; mark get_$propName inline';
			case 'setB':
				'property \'$propName\' has a trivial getter and setter over backing field \'$field\'; use a plain field \'var '
					+ '$propName\' and remove get_$propName/set_$propName';
			case 'setC':
				'property \'$propName\' has a trivial setter over backing field \'$field\'; use \'var $propName'
					+ '(get, default)\' and remove set_$propName';
			case _:
				'property \'$propName\' has a trivial getter returning backing field \'$field\'; use \'var $propName'
					+ '(default, null)\' and remove get_$propName';
		}
	}

	/**
	 * The backing-field name a setter trivially assigns — `_x` for a body of exactly `return _x =
	 * value;` / `return this._x = value;` (`value` = the setter's single parameter) — else null
	 * (any other body carries real logic).
	 */
	private static function trivialSetterField(setter: QueryNode, shape: RefShape): Null<String> {
		final paramName: Null<String> = setterParamName(setter, shape);
		if (paramName == null) return null;
		final body: Null<QueryNode> = bodyOf(setter, shape);
		if (body == null || body.children.length != 1) return null;
		final ret: QueryNode = body.children[0];
		final retKind: Null<String> = if (body.kind == shape.blockBodyKind)
			shape.returnStatementKind;
		else if ((shape.expressionBodyKinds ?? []).contains(body.kind))
			shape.returnExpressionKind;
		else
			null;
		if (retKind == null || ret.kind != retKind || ret.children.length != 1) return null;
		final assign: QueryNode = ret.children[0];
		if (assign.kind != shape.assignKind || !NodeShape.hasAssignShape(assign)) return null;
		final value: QueryNode = assign.children[1];
		return value.kind != shape.identKind || value.name != paramName ? null : FieldRefScan.fieldRefName(assign.children[0], shape);
	}

	/** The name of a setter's single value parameter (its first `Required` / `Optional` child), or null. */
	private static function setterParamName(setter: QueryNode, shape: RefShape): Null<String> {
		final single: Array<String> = ShapeVocab.singleParamKinds(shape);
		final param: Null<QueryNode> = setter.children.find(c -> single.contains(c.kind));
		return param?.name;
	}

	/**
	 * The one relocatable constructor-init write of `field` — a top-level `field = <literal>;` in
	 * the constructor's block body, where the literal is a compile-time constant, the write is
	 * the FIRST reference to `field` in the constructor (no earlier read to reorder past), and the
	 * backing field has no decl-initializer (checked by the caller). Its RHS is moved onto the
	 * `(default, set)` property (a physical init, sound) and the statement is deleted. Null when
	 * the first constructor reference to `field` is anything else.
	 */
	private static function findMovableCtorInit(
		cls: QueryNode, field: String, shape: RefShape
	): Null<{ stmt: QueryNode, assign: QueryNode, rhsSpan: Span }> {
		final methods: Array<String> = ShapeVocab.methodDeclKinds(shape);
		final ctor: Null<QueryNode> = cls.children.find(c -> methods.contains(c.kind) && c.name == 'new');
		if (ctor == null) return null;
		final body: Null<QueryNode> = bodyOf(ctor, shape);
		if (body == null || body.kind != shape.blockBodyKind) return null;
		final firstMention: Null<QueryNode> = body.children.find(stmt -> FieldRefScan.mentionsField(stmt, field, shape));
		return firstMention == null ? null : movableInitOf(firstMention, field, shape);
	}

	/** `stmt` as a movable ctor-init of `field` (`ExprStmt` of `field = <literal>`), else null. */
	private static function movableInitOf(
		stmt: QueryNode, field: String, shape: RefShape
	): Null<{ stmt: QueryNode, assign: QueryNode, rhsSpan: Span }> {
		if (stmt.kind != shape.exprStatementKind || stmt.children.length != 1) return null;
		final assign: QueryNode = stmt.children[0];
		if (
			assign.kind != shape.assignKind
			|| !NodeShape.hasAssignShape(assign)
			|| FieldRefScan.fieldRefName(assign.children[0], shape) != field
		)
			return null;
		final rhs: QueryNode = assign.children[1];
		if (!MemberKinds.isMovableLiteral(rhs, shape)) return null;
		final rhsSpan: Null<Span> = rhs.span;
		return rhsSpan == null ? null : { stmt: stmt, assign: assign, rhsSpan: rhsSpan };
	}

	/**
	 * The `(get, set)` shape decision for `classifyProperty`, given the already-resolved getter
	 * node, its `inline` / `override` flags, and its trivial-field name (`trivGet`, null when the
	 * getter is non-trivial):
	 *
	 * - only the getter trivial -> shape A, three-way on the external statement-level writes
	 *   (`collectExternalWrites`, the movable constructor-init excluded): 0 writes -> `(default,
	 *   set)` collapse; 1..`maxBypass` writes -> the collapse plus `bypassStmts` (each marked
	 *   `@:bypassAccessor` by the fix); more than `maxBypass`, or any write NOT at statement level
	 *   -> `inlineGetter` (keep the property, mark `get_x` `inline`), skipped entirely when the
	 *   getter is already `inline` or carries `override`,
	 * - both accessors trivial over the same backing field -> shape B (plain field),
	 * - only the setter trivial -> shape C `(get, default)` (read-gated),
	 * - else null (both non-trivial).
	 */
	private static function classifySetProperty(
		cls: QueryNode, prop: {
			name: String,
			node: QueryNode,
			span: Span,
			isPublic: Bool,
			write: String
		},
		getterNode: QueryNode, getterInline: Bool, getterOverride: Bool, trivGet: Null<String>, setters: Map<String, {
			node: QueryNode,
			dyn: Bool,
			isOverride: Bool,
			isInline: Bool
		}>,
		privateFieldNodes: Map<String, QueryNode>, maxBypass: Int, shape: RefShape
	): Null<{
		field: String,
		clauseText: String,
		deleted: Array<QueryNode>,
		ctorInit: Null<{ stmt: QueryNode, rhsSpan: Span }>,
		message: String,
		bypassStmts: Array<QueryNode>,
		inlineGetter: Null<QueryNode>
	}> {
		final setter: Null<{
			node: QueryNode,
			dyn: Bool,
			isOverride: Bool,
			isInline: Bool
		}> = setters['set_${prop.name}'];
		if (setter == null || setter.dyn) return null;
		final trivSet: Null<String> = trivialSetterField(setter.node, shape);
		if (trivGet != null && trivSet == null)
			return classifyTrivGetOpaqueSetter(
				cls, prop, getterNode, getterInline, getterOverride, trivGet, setter, privateFieldNodes, maxBypass, shape
			);
		if (trivGet != null && trivSet != null) return trivGet != trivSet ? null : {
			field: trivGet,
			clauseText: '',
			deleted: [getterNode, setter.node],
			ctorInit: null,
			message: messageFor('setB', prop.name, trivGet),
			bypassStmts: [],
			inlineGetter: null
		};
		if (trivGet != null || trivSet == null) return null;
		// A self-backed setter assigns the property's OWN name; there is no private slot to find.
		if (trivSet != prop.name && !privateFieldNodes.exists(trivSet)) return null;
		final getterSpan: Null<Span> = getterNode.span;
		return if (getterSpan == null)
			null
		else if (BackingFieldRefs.hasExternalRead(cls, trivSet, getterSpan, shape))
			null
		else
			{
				field: trivSet,
				clauseText: '(get, default)',
				deleted: [setter.node],
				ctorInit: null,
				message: messageFor('setC', prop.name, trivSet),
				bypassStmts: [],
				inlineGetter: null
			};
	}

	/**
	 * The `classifySetProperty` arm for a TRIVIAL getter paired with an OPAQUE
	 * (non-trivial or absent-bodied) setter: mark the property's few external
	 * writes as bypasses and drop to `(default, set)`, or — when there are too many
	 * writes, or an unmarkable nested write — keep the property and just inline the
	 * getter. Extracted from `classifySetProperty` (its sole caller) to keep that
	 * dispatcher under the cyclomatic-complexity ceiling. `setter` is the resolved
	 * `set_<prop>` accessor; returns null when the rewrite is unsafe.
	 */
	private static function classifyTrivGetOpaqueSetter(
		cls: QueryNode, prop: {
			name: String,
			node: QueryNode,
			span: Span,
			isPublic: Bool,
			write: String
		},
		getterNode: QueryNode, getterInline: Bool, getterOverride: Bool, trivGet: String, setter: {
			node: QueryNode,
			dyn: Bool,
			isOverride: Bool,
			isInline: Bool
		},
		privateFieldNodes: Map<String, QueryNode>, maxBypass: Int, shape: RefShape
	): Null<{
		field: String,
		clauseText: String,
		deleted: Array<QueryNode>,
		ctorInit: Null<{ stmt: QueryNode, rhsSpan: Span }>,
		message: String,
		bypassStmts: Array<QueryNode>,
		inlineGetter: Null<QueryNode>
	}> {
		// SELF-BACKED: the property is its own storage, so an external write already routes through
		// `set_x` and keeps routing through it after the collapse — there is no bypass to mark, no
		// constructor-init to relocate, and so no write count that could push this to the inline arm.
		if (trivGet == prop.name) return {
			field: trivGet,
			clauseText: '(default, set)',
			deleted: [getterNode],
			ctorInit: null,
			message: messageFor(SHAPE_SET_A, prop.name, trivGet),
			bypassStmts: [],
			inlineGetter: null
		};
		if (!privateFieldNodes.exists(trivGet)) return null;
		final fieldNode: Null<QueryNode> = privateFieldNodes[trivGet];
		final setterSpan: Null<Span> = setter.node.span;
		if (fieldNode == null || setterSpan == null) return null;
		final ci: Null<{ stmt: QueryNode, assign: QueryNode, rhsSpan: Span }> = fieldNode.children.length == 0
			? findMovableCtorInit(cls, trivGet, shape) : null;
		final allowStmt: Null<QueryNode> = ci?.stmt;
		final writes: Null<Array<QueryNode>> = BackingFieldRefs.collectExternalWrites(cls, trivGet, setterSpan, allowStmt, shape);
		// Too many writes, or a write nested inside a larger expression (unmarkable): keep the
		// property and just inline the getter. Skip when the getter is already inline or overrides
		// — inline + override do not mix, and an overriding accessor must stay overridable.
		return if (writes != null && writes.length <= maxBypass)
			{
				field: trivGet,
				clauseText: '(default, set)',
				deleted: [getterNode],
				ctorInit: ci == null ? null : { stmt: ci.stmt, rhsSpan: ci.rhsSpan },
				message: writes.length == 0
					? messageFor(SHAPE_SET_A, prop.name, trivGet)
					: messageFor('setABypass', prop.name, trivGet, writes.length),
				bypassStmts: writes,
				inlineGetter: null
			}
		else if (getterInline || getterOverride)
			null
		else
			{
				field: trivGet,
				clauseText: '',
				deleted: [],
				ctorInit: null,
				message: messageFor(
					'setAInline', prop.name, trivGet, BackingFieldRefs.countExternalWrites(cls, trivGet, setterSpan, allowStmt, shape)
				),
				bypassStmts: [],
				inlineGetter: getterNode
			};
	}

	/**
	 * Append the source-removal edits that a property→field rewrite needs: one per
	 * deleted accessor, one for the backing field itself, and one for a moved ctor
	 * initialiser statement when present. Each span is line-extended so the whole
	 * declaration line goes. Extracted from `buildFix` (its sole caller) to keep it
	 * under the cyclomatic-complexity ceiling; returns false (rewrite unsafe) if any
	 * required span is null.
	 */
	private static function appendRemovalEdits(
		edits: Array<{ span: Span, text: String }>, source: String, cls: QueryNode, deleted: Array<{ node: QueryNode, span: Span }>,
		fieldNode: QueryNode, ctorInit: Null<{ stmt: QueryNode, rhsSpan: Span }>
	): Bool {
		// The member's own host, not the container: a guarded member's modifier run lives inside the
		// `#if` region, and a group span computed against the container would leave it behind.
		for (d in deleted)
			edits.push({
				span: ElementSpan.lineExtendedSpan(
					source, ElementSpan.declGroupSpan(d.node, MemberKinds.memberHostOf(cls, d.node), d.span)
				),
				text: ''
			});
		final fieldSpan: Null<Span> = fieldNode.span;
		if (fieldSpan == null) return false;
		edits.push({
			span: ElementSpan.lineExtendedSpan(
				source, ElementSpan.declGroupSpan(fieldNode, MemberKinds.memberHostOf(cls, fieldNode), fieldSpan)
			),
			text: ''
		});
		if (ctorInit != null) {
			final cs: Null<Span> = ctorInit.stmt.span;
			if (cs == null) return false;
			edits.push({ span: ElementSpan.lineExtendedSpan(source, cs), text: '' });
		}
		return true;
	}

	/**
	 * Whether the property's declared type byte-equals (whitespace-insensitive) the
	 * backing field's declared type. A missing annotation on either side refuses
	 * conservatively — the collapse may not silently retype the merged slot.
	 */
	private static function declaredTypesMatch(source: String, propNode: QueryNode, fieldNode: QueryNode): Bool {
		final propType: Null<String> = declaredTypeText(source, propNode);
		final fieldType: Null<String> = declaredTypeText(source, fieldNode);
		return propType != null && propType == fieldType;
	}

	/**
	 * The declared type annotation of a `var` / `final` member — the node's `type` slot —
	 * whitespace-stripped. Null when the member carries no annotation.
	 */
	private static function declaredTypeText(source: String, node: QueryNode): Null<String> {
		final type: Null<Span> = node.type?.span;
		return type == null ? null : normalizedSlice(source, type.from, type.to);
	}

	/** The `[from, to)` slice of `source` with every whitespace char and `;` removed. */
	private static function normalizedSlice(source: String, from: Int, to: Int): String {
		final out: StringBuf = new StringBuf();
		for (i in from ... to) {
			final c: Int = source.fastCodeAt(i);
			if (c == ' '.code || c == '\t'.code || c == '\n'.code || c == '\r'.code || c == ';'.code) continue;
			out.addChar(c);
		}
		return out.toString();
	}

	/**
	 * Whether the collapse of one property is safe to emit given how its members are spread across
	 * conditional branches. `touched` is every node the collapse deletes or rewrites — the property, its
	 * backing field and its accessors.
	 *
	 * Two conditions, both necessary:
	 *
	 *   - Every touched node must be declared in the SAME branch (or all of them unguarded). Two
	 *     mutually exclusive branches never compile together, so a collapse reaching from one into
	 *     another edits members no single build has: a getter duplicated per branch is the live case,
	 *     where the map keyed by name keeps only the last branch's and the collapse silently deletes
	 *     the `#if` branch's side effects.
	 *   - When that branch is a guarded one, the backing field's name must not occur outside it. The
	 *     collapse renames the field into the PROPERTY's name, which only exists where that branch
	 *     compiles, so a reader elsewhere would be rewritten to a member its own build lacks. The test
	 *     is a plain occurrence scan: cheap, and it errs only toward refusing (a mention in a comment
	 *     or an unrelated local costs the finding, never correctness).
	 */
	private static function collapseConfinedToBranch(
		branch: MemberBranchSeams, cls: QueryNode, source: String, touched: Array<QueryNode>, field: String
	): Bool {
		final first: Null<Span> = MemberBranchScan.branchSpanOf(branch, cls, touched[0]);
		for (node in touched) {
			final span: Null<Span> = MemberBranchScan.branchSpanOf(branch, cls, node);
			if (first == null != (span == null) || (first != null && span != null && (first.from != span.from || first.to != span.to)))
				return false;
		}
		if (first == null) return true;
		final region: Span = first;
		// Every member the collapse deletes or rewrites lives in ONE branch. What remains to prove is
		// that nothing OUTSIDE that branch names the backing field, since the rename gives it the
		// property's name — a member only that branch's build declares.
		return !OccurrenceScan.referencedInRange(source, field, 0, region.from, [])
			&& !OccurrenceScan.referencedInRange(source, field, region.to, source.length, []);
	}

	/**
	 * Whether a file other than the owner's names one of the accessors the collapse deletes — a subtype calling it by its own
	 * name, or a file a privilege opens it to (`MemberWriteScan.accessGrantMayReference`). The collapse rewrites no such call,
	 * so it is refused outright; a null index (a direct fix caller) never blocks, the report pass having gated.
	 */
	private static function accessorReachedOutside(
		index: Null<SymbolIndex>, className: Null<String>, accessors: Array<QueryNode>, plugin: GrammarPlugin
	): Bool {
		if (index == null || className == null) return false;
		final idx: SymbolIndex = index;
		final owner: String = className;
		return accessors.exists(accessor -> {
			final name: Null<String> = accessor.name;
			name != null
				&& (idx.subtypes.subtypeReferencesField(owner, name) || MemberWriteScan.accessGrantMayReference(owner, name, idx, plugin));
		});
	}

	/**
	 * The edit giving the property declared at `propSpan` the value written at `initSpan`, copied as it stands; null when the
	 * declaration does not close with `;` or `build` gives no initial value.
	 */
	private static function initialValueEdit(build: Null<Constructs>, source: String, propSpan: Span, initSpan: Span): Null<FixEdit> {
		final semi: Int = propSpan.to - 1;
		if (semi < 0 || semi >= source.length || source.fastCodeAt(semi) != ';'.code) return null;
		final value: Null<Built> = build?.copied(source, initSpan, Expression);
		return value == null ? null : build?.withInitialValue(semi, value);
	}

}
