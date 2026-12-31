package anyparse.check.common.types;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.OptionKeyed;
import anyparse.check.Check.OracleAssisted;
import anyparse.check.Check.OracleType;
import anyparse.check.Check.TypeOracle;
import anyparse.check.LintConfig;
import anyparse.query.BoolExprShape;
import anyparse.query.Constructs;
import anyparse.query.IndexScope;
import anyparse.query.MemberKinds;
import anyparse.query.NodeShape;
import anyparse.query.NominalTypes;
import anyparse.query.ParseGate;
import anyparse.query.SourceText;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoMemo;
import anyparse.query.TypeRefPrinter;
import anyparse.query.TypeSyntax;

using anyparse.util.Strings;

/** What the structural arms of `ExplicitLocalType.inferLocalType` read of the file whose locals it types. */
private typedef LocalInference = {

	final file: String;
	final source: String;
	final shape: RefShape;
	final tree: QueryNode;
	final castTargets: () -> Map<Int, String>;
	final declaredTypeSources: () -> Map<Int, String>;

	/** The report scope: what declares a name here is what the file resolves. */
	final index: Null<SymbolIndex>;

	/** Report joined with the configured libraries and the std. */
	final resolution: Null<SymbolIndex>;

	/** The longest anonymous structure an annotation may spell. */
	final maxAnonLen: Int;

	final typeSyntax: TypeSyntaxReader;

	/** The grammar's construct builder, null for a grammar that writes none. */
	final build: Null<Constructs>;

};

/**
 * Flags a local `var` / `final` declared WITHOUT an explicit `:Type` annotation —
 * statement-position locals only (`RefShape.localDeclKinds`, Haxe `VarStmt` /
 * `FinalStmt`). Fields, parameters and return types are covered by the sibling
 * `explicit-type` check; this one closes the last omission, so every binding states
 * its type. The rule is ALL-mode: no trivial / non-trivial heuristic — in Haxe a
 * bare literal is not self-evident (`5` may be `Int` / `UInt` / `Float` / a domain
 * abstract via `@:from Int`), so uniformity and an explicit written type win over
 * apparent obviousness.
 *
 * ## Default OFF — opt-in
 *
 * The check is a `DefaultOff` marker: it is dropped from the default set and from a
 * bare `lint … --all` report unless a project opts in via `apq.json`
 * (`"rules": { "explicit-local-type": { "enabled": true } }`), or an explicit
 * `--rule explicit-local-type` selects it (which bypasses enablement). This keeps it
 * a per-project style preference, not a codebase-wide default.
 *
 * ## Autofix — the compiler's OWN inferred type, structurally certain
 *
 * `fix` annotates a flagged local ONLY when the initializer STRUCTURALLY pins the
 * type, so writing it re-states what the compiler already infers — a sound rewrite
 * by construction (the value's static type is UNCHANGED, unlike a `Dynamic`
 * narrowing whose implicit-conversion dispatch would shift). Handled shapes, via the
 * shared `LiteralInfer` (identical to `explicit-type`) plus four local extensions:
 *
 *  - a literal — `String` / `Int` / `Float` / `Bool` (negatives included);
 *  - `new T<...>()` with WRITTEN type parameters → `T<...>` verbatim;
 *  - a bare `new T(...)` whose `T` is PROVABLY non-generic → the written `T`
 *    verbatim: every declaration of the simple name in the narrowest index that
 *    knows it — the REPORT scope first, then report UNION the configured
 *    resolution libraries and the std — agrees on zero type parameters
 *    (`SymbolIndex.typeParamArityOf`); or, when NEITHER declares the name, `T` is
 *    a whitelisted always-in-scope non-generic constructor type (`StringBuf`,
 *    `EReg`, ...). A generic, ambiguous-arity or unknown `T`
 *    stays report-only (a bare `:T` would be a compile error or an inference
 *    change);
 *  - a typed cast / check-type `(x : T)` → `T`;
 *  - a NON-EMPTY, HOMOGENEOUS array literal of one KNOWN literal element type →
 *    `Array<T>` (a non-empty literal pins the element type — `[1, 2, 3]` is
 *    `Array<Int>`, a later `push(1.5)` already errors — so the annotation never
 *    introduces a fresh error); an empty `[]`, a heterogeneous or non-literal-
 *    element array yields nothing (the element type is inference-resolved);
 *  - a method call `recv.method(args)` whose return type is fixed for a String
 *    receiver (`split` → `Array<String>`, `substr` → `String`, `indexOf` → `Int`,
 *    via `RefShape.stringLiteralMethodReturns`) AND whose receiver is provably a
 *    `String` — either a string LITERAL (`'a,b'.split(',')`) or a VARIABLE whose
 *    declared type resolves to `String`. The variable's type is recovered with no
 *    compiler: the scope resolver (`TypeResolver.resolveBindingFrom`) plus the
 *    `TypeInfoProvider.declaredTypeSources` map, unwrapping one `Null<…>` layer (a
 *    `Null<String>` narrowed in a guard is a `String` at the call — calling a String
 *    method on it proves so). A receiver whose type does not resolve, resolves to a
 *    non-`String` type, or a method absent from the table (a generic `.map()` /
 *    `.filter()`, or nullable-return `charCodeAt`) stays report-only.
 *  - a static call `Type.method(...)` whose `Type.method` has a fixed, non-generic return
 *    in `RefShape.staticMethodReturns` (`Context.resolvePath` → `String`, `Context.currentPos`
 *    → `haxe.macro.Expr.Position`, `Date.now` → `Date`) — the receiver a genuine TYPE
 *    reference (its root ident binds to no local / parameter / field), unshadowed by a
 *    same-named indexed project type. Mirrors `StdlibPurity.calleePurity`'s receiver
 *    resolution; the arguments are irrelevant, the return being fixed. This is the ONLY
 *    structural route inside a macro function, where the display oracle is blind. A method
 *    absent from the table (a generic / inference-dependent return) stays report-only.
 *  - an INDEX ACCESS `= container[key]` whose container is a bare identifier with a written
 *    container type → the type ARGUMENT the grammar's `indexedElementTypeParams` names
 *    (`Map<K, V>` → `V`, `Array<T>` → `T`), wrapped `Null<…>` for a `nullableIndexTypeNames`
 *    container as Haxe types a map read. Pure generic substitution on the written source, so it
 *    works inside a macro function where the display oracle is blind; the container is resolved
 *    only to a local / parameter / own-file field, which is what makes copying its argument text
 *    import-safe. An unresolved container, one with no written arguments, a nominal outside the
 *    table or SHADOWED by a non-std indexed type, a `Dynamic` element (which the compiler leaves
 *    an unbound monomorph, not a `Dynamic`), and an anonymous-structure element over the
 *    `maxInferredTypeLength` cap all stay report-only.
 *  - a plain identifier read `= ident` whose binding (a local, a parameter or an
 *    own-class field) carries a WRITTEN type → that type VERBATIM, copied unchanged
 *    (a `Null<…>` field read stays `Null<…>` — a transcription of an existing
 *    annotation, not an inference). An identifier whose binding does not resolve (an
 *    inference-typed source, a cross-file inherited field), is re-shadowed in a visible
 *    scope, or is an OPTIONAL parameter with no default (whose body type `Null<T>`
 *    differs from its written source `T`, so a verbatim copy would drop the
 *    nullability) stays report-only.
 *  - a cross-class STATIC field read `= Type.field` whose type is another class in the
 *    lint scope: the field's WRITTEN type SOURCE, copied VERBATIM (`Null<…>` preserved)
 *    from the cross-file `SymbolIndex` (`memberTypeSourceOf`) threaded into `fix`, but ONLY
 *    when every component of that source is an always-in-scope builtin (String / Int /
 *    Array / Null / …) — the source is spelled in the field's DECLARING file, so a
 *    non-builtin name (a user type) might not resolve in the consumer's import scope and
 *    stays report-only. The receiver must be an upper-initial TYPE reference (a value-bound
 *    / lower-initial receiver is an INSTANCE access, left report-only) named unambiguously
 *    in the index, with a member of a single written type (a `#if`/`#else` pair of
 *    differing types, an inference-typed member, or a simple-name type collision →
 *    report-only). Without a threaded index — the receiver is cross-file — this shape stays
 *    report-only.
 *
 * A `new T<...>()` whose type name is a user nominal resolves through the written
 * generics, so no symbol lookup is needed; the built-in `String` / `Int` / `Float` /
 * `Bool` / `Array` always resolve. Everything the initializer does NOT structurally
 * pin — a bare `new T()` (possibly generic), a bare `new Map()`, `= null`, a
 * `.map()` / `.filter()` or any other call whose return depends on generics /
 * inference, a ternary, an identifier whose binding carries no written type — is left
 * report-only. The conservative skip is deliberate: coverage never trumps soundness,
 * so an uninferable local keeps its finding and no edit.
 *
 * ## Spelling the type — the shared `TypeRefPrinter`
 *
 * The compiler-oracle tail names a type in the compiler's own FULLY-QUALIFIED vocabulary,
 * which is not what belongs in the file. `TypeRefPrinter` owns that translation: the short
 * name when the type is already visible (import — including the `import pack.Module.SubType`
 * secondary form and aliases — same module, the MAIN type of a same-package module, or an
 * always-in-scope builtin), else the short name PLUS an inserted `import` when that name is
 * provably free in the file, else the correct fully-qualified form. For a secondary type that
 * last form is the module-qualified `pack.Module.SubType`, never the `pack.SubType` hybrid the
 * compiler prints — which resolves only while a matching import happens to exist — EXCEPT when
 * neither the file's imports nor the resolution index know the simple name, the limit documented
 * on `TypeRefPrinter`; the oracle pipeline's typecheck-and-revert pass is what covers that case.
 * The import edits the printer accumulates are appended to the annotation edits, so the batched
 * `canonicalize` applies them together — sound because every `normalizeWith` rejection precedes
 * the print, so a consulted printer always yields an edit.
 *
 * ## Grammar-agnostic
 *
 * `RefShape.localDeclKinds` are the hosts, `opaqueKinds` the reification subtrees to
 * skip (a spliced local's form is not literal source). The autofix reads
 * `literalTypeNames`, `numericLiteralKinds`, `negationKind`, `newExprKind`,
 * `typedCastKinds` (shared with `explicit-type`) plus `arrayLiteralKind` for the
 * array shape, and `stringLiteralMethodReturns` / `callKind` / `fieldAccessKind` /
 * `identKind` / `stringLiteralKinds` / `nullableWrapperTypeNames` (+ the optional
 * `TypeInfoProvider`) for the method-call shape; `identKind` + `optionalParamKind` +
 * the `TypeInfoProvider` also drive the identifier-read shape; `fieldAccessKind` +
 * `identKind` + the cross-file `SymbolIndex` drive the static-field-read shape. `staticMethodReturns` + `callKind`
 * + `fieldAccessKind` + `identKind` (+ the cross-file `SymbolIndex`) drive the static-method-call shape.
 * `indexAccessKind` + `indexedElementTypeParams` + `nullableIndexTypeNames` (+ the
 * `TypeInfoProvider`) drive the index-access shape.
 * `parenKind` peels the initializer's parentheses BEFORE any of them runs, so a
 * wrapped `(-1)` infers exactly as a bare `-1` does — `LiteralInfer` peels for its own
 * shared arms too, which is what keeps a field, a parameter and a local in agreement.
 * Any unset seam (or absent index) degrades that shape to report-only; an unset
 * `parenKind` simply means no unwrapping.
 */
@:nullSafety(Strict)
final class ExplicitLocalType extends RuleBase implements DefaultOff implements OracleAssisted implements ConfigAware implements OptionKeyed {

	private static inline final RULE_ID: String = 'explicit-local-type';

	/** Default `maxInferredTypeLength`: an anonymous-structure annotation longer than this stays report-only. */
	private static inline final DEFAULT_MAX_ANON_LEN: Int = 80;

	private static final MAX_INFERRED_TYPE_LENGTH_KEY: String = 'maxInferredTypeLength';

	/**
	 * Why `fix` produced no annotation for a finding — one sentence per gate, written on the
	 * `Violation` AT the gate that closed (`Violation.declineReason`).
	 *
	 * Every one of these is a per-SITE refusal of a rule that fixes plenty elsewhere; without them
	 * the ledger reports every unfixed finding as "the check declares neither NoAutofix nor a
	 * decline reason", which reads as a rule with no autofix — where the survivors are the hard
	 * shapes, which is the sentence the reader is owed.
	 */
	private static final DECLINE_NO_TREE: String = 'the file did not re-parse in the fix pass ('
		+ 'or the grammar names no local-declaration kind), so no flagged declaration could be located';

	/** The violation's span matched no local-declaration node in the tree `fix` re-parsed. */
	private static final DECLINE_NO_NODE: String = 'the flagged span matched no local declaration in the tree this pass re-parsed';

	/** A declaration with no initializer: the ladder infers FROM the initializer, and there is none. */
	private static final DECLINE_NO_INIT: String =
		'the declaration carries no initializer, and every rule this check has infers the type FROM one';

	/** The ladder DID name a type, and the name is one an annotation must not spell. */
	private static final DECLINE_INADMISSIBLE: String = 'the only type on offer is `Dynamic` / `Any` / `Void`, which an annotation must '
		+ 'not spell — it would pin down a value whose implicit-conversion dispatch the '
		+ 'compiler still resolves';

	/** No insertion point between the binder and the initializer (an unusual declaration shape). */
	private static final DECLINE_NO_INSERT_POINT: String =
		'the declaration offers no position between its binder and its initializer to write the annotation into';

	/**
	 * The inference ladder ran and no arm named a type. The commonest decline by far — and the one
	 * constant here that concatenates, so it sits LAST of the group: a non-`inline` `static final`
	 * reads as a FIELD, and a field between two constants is what `member-order` reports.
	 */
	private static final DECLINE_NO_STRUCTURAL_TYPE: String = 'no structural rule names the initializer type — the ladder spells a '
		+ 'literal, a bare `new` of a PROVABLY non-generic type, a homogeneous array literal, and a call / index / identifier whose '
		+ 'declared type this run can read; a generic constructor, one no index in the run declares, an empty array literal, and a '
		+ 'call into a module the run never indexed fall through all of them, and inferring one anyway would change the type rather '
		+ 'than restate it';

	/**
	 * Builtin type names a cross-file type SOURCE may be copied verbatim as: the source is
	 * spelled in the DECLARING file, so every component must resolve identically in ANY
	 * consumer with no import. Deliberately NARROWER than `StdTypes.toplevelPath` —
	 * that list answers "may the printer shorten TO this name here", a question it re-checks
	 * against the resolution index, while this one is an unindexed verbatim copy and can only
	 * trust names no project realistically redeclares.
	 */
	private static final COPYABLE_BUILTINS: Array<String> = [
		'Int',
		'UInt',
		'Float',
		'Bool',
		'String',
		'Void',
		'Dynamic',
		'Any',
		'Null',
		'Array',
		'Map'
	];

	/**
	 * Always-in-scope constructor types with NO type parameters — a bare `new T()`'s
	 * written name is provably its complete type. Consulted only when NEITHER index
	 * declares the name, and since the resolution scope now carries the std that means
	 * a run holding no resolution scope at all: a direct `check.fix` with a bare
	 * plugin, `APQ_NO_STD`, a machine without Haxe.
	 *
	 * The ALWAYS-IN-SCOPE property (that these builtins need no import to name) is NOT
	 * derivable from a declaration, so the list stays as intrinsic in-scope-ness
	 * knowledge and as that unindexed-run fallback, unlike the extension-method and
	 * static-return tables now derived from std.
	 */
	private static final NON_GENERIC_NEW_TYPES: Array<String> = [
		'StringBuf',
		'EReg',
		'Date',
		'StringInput',
		'BytesBuffer',
		'BytesInput',
		'BytesOutput',
		'Http',
		'Path'
	];

	/** Why a local whose type is known gets no annotation: the grammar writes none of that type into the declaration. */
	private static final DECLINE_UNWRITTEN: String = 'the grammar writes no annotation of the inferred type into the declaration';

	/** The per-file config resolver injected by the linter (`ConfigAware`), or null to fall back to `LintConfig.discover`. */
	private var _configResolver: Null<(String) -> LintConfig> = null;

	public function new() {
		super(RULE_ID, 'a local var/final declared without an explicit type annotation', RuleCategory.Types);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final shape: RefShape = plugin.refShape();
		final locals: Array<String> = shape.localDeclKinds ?? [];
		if (locals.length == 0) return [];
		final opaque: Array<String> = shape.opaqueKinds ?? [];
		return RunScan.collect(
			files, plugin, (entry, tree, violations) -> walk(violations, entry.file, entry.source, tree, locals, opaque)
		);
	}

	/**
	 * Annotate each flagged local whose initializer structurally pins its type,
	 * re-stating the compiler's own inference (a sound, dispatch-neutral rewrite).
	 * A local whose type the initializer does not pin yields no edit.
	 */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		final shape: RefShape = plugin.refShape();
		final locals: Array<String> = shape.localDeclKinds ?? [];
		final tree: Null<QueryNode> = locals.length == 0 ? null : ParseGate.parseOrNull(plugin, source);
		if (tree == null) return decline(violations, DECLINE_NO_TREE);
		final byKey: Map<String, QueryNode> = [];
		MemberKinds.indexNodesByKind(tree, locals, byKey);
		// A cast target lookup costs a second full parse (`castTargetSources`), so compute
		// it lazily and cache it — a run whose locals are never casts never pays for it.
		final castTargets: () -> Map<Int, String> = TypeInfoMemo.castTargetSources(RunScan.typeInfoOf(plugin), source);
		// A variable-receiver method call needs the receiver's declared type SOURCE (verbatim,
		// so `Null<String>` survives — `declaredTypes` would collapse it to the outer `Null`),
		// resolved lazily and cached like the cast targets above.
		final declaredTypeSources: () -> Map<Int, String> = TypeResolver.memoizedDeclaredTypeSources(plugin, source);
		// The anonymous-structure length cap is the SAME knob the oracle tail applies, so a shape
		// this rule refuses to spell when a compiler names it is not spelled when the index-access
		// arm names it either. It is read here rather than per-arm because `fix` is the one place
		// holding the violations the config resolver keys off.
		final anonCap: Int = maxAnonLen(violations);
		// The one question the REPORT index cannot answer: a constructor a configured library or the
		// std declares is undeclared here, and "undeclared" is not "non-generic" — see `bareNewType`.
		final resolution: Null<SymbolIndex> = IndexScope.resolutionIndexOf(plugin);
		final build: Null<Constructs> = plugin.constructs();
		final root: QueryNode = tree;
		final inference: LocalInference = {
			file: violations[0]?.file ?? '',
			source: source,
			shape: shape,
			tree: root,
			castTargets: castTargets,
			declaredTypeSources: declaredTypeSources,
			index: index,
			resolution: resolution,
			maxAnonLen: anonCap,
			typeSyntax: plugin.typeSyntax,
			build: build
		};
		final edits: Array<{ span: Span, text: String }> = [];
		for (v in violations) {
			final span: Null<Span> = v.span;
			if (span == null) continue;
			final node: Null<QueryNode> = byKey['${span.from}:${span.to}'];
			if (node == null) {
				v.declineReason = DECLINE_NO_NODE;
				continue;
			}
			if (node.children.length == 0) {
				v.declineReason = DECLINE_NO_INIT;
				continue;
			}
			final init: QueryNode = node.children[0];
			final typeSource: Null<String> = inferLocalType(init, inference);
			// The admissibility gate covers BOTH arms, not just the oracle's: a structural arm can
			// copy `Dynamic` or a `Void` return out of a declared type just as the compiler can
			// answer them, and the annotation is as bad either way (see `inadmissibleType`).
			// The two are ONE gate for the edit and TWO different answers for the reader, which is
			// why the reason is written per branch rather than once on the pair.
			if (typeSource == null) {
				v.declineReason = DECLINE_NO_STRUCTURAL_TYPE;
				continue;
			}
			if (LiteralInfer.inadmissibleType(typeSource)) {
				v.declineReason = DECLINE_INADMISSIBLE;
				continue;
			}
			final at: Int = LiteralInfer.insertPoint(node, init, source);
			if (at < 0) {
				v.declineReason = DECLINE_NO_INSERT_POINT;
				continue;
			}
			final declared: Null<FixEdit> = annotationOf(build, at, typeSource);
			if (declared == null) {
				v.declineReason = DECLINE_UNWRITTEN;
				continue;
			}
			edits.push(declared);
		}
		return edits;
	}

	/**
	 * The compiler-oracle TAIL of the autofix: for each finding the structural arm left
	 * report-only, ask the `TypeOracle` for the compiler's OWN inferred type at the
	 * local's name token, reject the ones no sound annotation can restate
	 * (`normalizeInferredType`), and emit `:Type` for the rest. Entered only when the
	 * project configures a `compilerOracle` — `Cli.applyLintFixes` verifies each edited
	 * file still typechecks and reverts it otherwise, so an over-eager annotation is
	 * caught rather than shipped. The query byte position is `insertPoint - 1` (the name
	 * token's last char, a position the display protocol resolves; the char AFTER the
	 * name is not a completion point); the SAME `insertPoint` is the edit anchor.
	 */
	public function fixWithOracle(source: String, violations: Array<Violation>, plugin: GrammarPlugin, oracle: TypeOracle): Array<FixEdit> {
		final shape: RefShape = plugin.refShape();
		final locals: Array<String> = shape.localDeclKinds ?? [];
		final tree: Null<QueryNode> = locals.length == 0 ? null : ParseGate.parseOrNull(plugin, source);
		final first: Null<Violation> = violations[0];
		if (tree == null || first == null) return [];
		final byKey: Map<String, QueryNode> = [];
		MemberKinds.indexNodesByKind(tree, locals, byKey);
		final printer: TypeRefPrinter = LiteralInfer.printerFor(source, tree, plugin, first.file);
		final maxAnon: Int = maxAnonLen(violations);
		final functions: Array<String> = functionKindsOf(shape);
		final edits: Array<{ span: Span, text: String }> = [];
		final typeParams: Map<Int, Array<String>> = RunScan.typeParamNamesOf(plugin, source);
		final build: Null<Constructs> = plugin.constructs();
		for (v in violations) {
			final span: Null<Span> = v.span;
			if (span == null) continue;
			final node: Null<QueryNode> = byKey['${span.from}:${span.to}'];
			if (node == null || node.children.length == 0) continue;
			final at: Int = LiteralInfer.insertPoint(node, node.children[0], source);
			if (at <= 0) continue;
			final name: Null<String> = node.name;
			if (name == null) continue;
			final raw: String = switch oracle.localType(v.file, span, name, at) {
				case Typed(type): type;
				case Declined(reason):
					v.declineReason = reason;
					continue;
			};
			final owner: Null<String> = enclosingGenericFunction(tree, span.from, functions, typeParams);
			// `normalizeWith` ENDS in a print, and printing is what promises the printer an import —
			// `admissibleLocal` only gets to reject the candidate afterwards. Abstaining has to take
			// the promise back, or it rides into the file on the next admissible candidate's edit
			// (the import block is materialised on `edits.length > 0`, not per candidate).
			final mark: Int = printer.pendingImportMark();
			final norm: Null<String> = LiteralInfer.admissibleLocal(
				LiteralInfer.normalizeWith(raw, printer, maxAnon, { file: v.file, methodName: owner }, at), printer
			);
			final declared: Null<FixEdit> = annotationOf(build, at, norm);
			if (declared == null) {
				printer.rollbackPendingImports(mark);
				v.declineReason = norm == null
					? LiteralInfer.unwritableReason(raw, maxAnon, { file: v.file, methodName: owner }, true) : DECLINE_UNWRITTEN;
			} else {
				edits.push(declared);
			}
		}
		if (edits.length > 0) for (importEdit in printer.pendingImportEdits()) edits.push(importEdit);
		return edits;
	}

	/** Inject the linter's per-file config resolver (for `maxInferredTypeLength`), or null to fall back to `discover`. */
	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void {
		_configResolver = resolve;
	}

	public function acceptedOptions(): Array<String> {
		return [MAX_INFERRED_TYPE_LENGTH_KEY];
	}

	/**
	 * The `maxInferredTypeLength` cap (chars) for an anonymous-structure annotation,
	 * read from the file's `apq.json` via the injected resolver (or discovered), or
	 * `DEFAULT_MAX_ANON_LEN` when unset. Resolved off the first violation's file — the
	 * oracle pass groups a `fixWithOracle` call per file.
	 */
	private function maxAnonLen(violations: Array<Violation>): Int {
		if (violations.length == 0) return DEFAULT_MAX_ANON_LEN;
		final cfg: LintConfig = LintConfig.resolveWith(_configResolver, violations[0].file);
		return cfg.intOption(RULE_ID, MAX_INFERRED_TYPE_LENGTH_KEY) ?? DEFAULT_MAX_ANON_LEN;
	}

	/**
	 * Record `reason` on every violation of a WHOLE-scope refusal and answer the empty edit list.
	 *
	 * `Check.fix` has one spelling for "nothing here", and it is the same one a check with NO autofix
	 * at all uses — so a refusal that returns it silently is indistinguishable from a rule that cannot
	 * fix. Two lines, at the site that refuses, is the entire difference.
	 */
	private static function decline(violations: Array<Violation>, reason: String): Array<FixEdit> {
		for (v in violations) v.declineReason = reason;
		return [];
	}

	/**
	 * The name of the innermost GENERIC function enclosing `offset`, or null when none does —
	 * the `methodName` proof `stripTypeParamQualifiers` needs. Genericity is the grammar's own
	 * reading (`TypeInfoProvider.typeParamNames`). Descending order makes the last match the
	 * innermost, and a subtree whose span excludes `offset` is pruned.
	 */
	private static function enclosingGenericFunction(
		tree: QueryNode, offset: Int, functions: Array<String>, typeParams: Map<Int, Array<String>>
	): Null<String> {
		var best: Null<String> = null;

		function walk(node: QueryNode): Void {
			final span: Null<Span> = node.span;
			// A spanless node (the module root) is NOT a miss — it is pruneless, so descend.
			if (span != null && (offset < span.from || offset > span.to)) return;
			final name: Null<String> = node.name;
			if (span != null && functions.contains(node.kind) && name != null && typeParams.exists(span.from)) best = name;
			for (c in node.children) walk(c);
		}
		walk(tree);
		return best;
	}

	/**
	 * Walk `node`, appending a finding for every local declaration with no `:Type`
	 * annotation. A reification (`opaqueKinds`) subtree is skipped wholesale — a
	 * splice-injected local is not a real source declaration.
	 */
	private static function walk(
		out: Array<Violation>, file: String, source: String, node: QueryNode, locals: Array<String>, opaque: Array<String>
	): Void {
		if (opaque.contains(node.kind)) return;
		if (locals.contains(node.kind) && !LiteralInfer.hasTypeBeforeInit(node, source)) push(out, file, node.span);
		for (c in node.children) walk(out, file, source, c, locals, opaque);
	}

	private static function push(out: Array<Violation>, file: String, span: Null<Span>): Void {
		if (span != null) out.push({
			file: file,
			span: span,
			rule: RULE_ID,
			severity: Severity.Warning,
			message: 'local var/final declared without an explicit type'
		});
	}

	/**
	 * The structurally-certain type of a local's `init`, with every enclosing parenthesis
	 * layer peeled off FIRST (`RefactorSupport.unwrapParens` via the grammar's `parenKind`
	 * seam) — `(-1)` is the same `Int` as `-1`, and every arm dispatches on the node KIND,
	 * so a wrapped initializer would otherwise miss all of them. The arms: the shared
	 * `LiteralInfer` shapes (literal / neg-numeric / written-generic `new` / cast), then a
	 * bare non-generic `new T()`, a homogeneous array literal, a fixed-return method call on
	 * a provable-String receiver, a tabled `Type.staticMethod()` return, a cross-class
	 * `Type.staticField` read (via `index`), an index access over a written container type,
	 * and finally a plain identifier read whose binding carries a written type. Null when
	 * none pins the type.
	 *
	 * `maxAnonLen` is the `maxInferredTypeLength` cap; only the index-access arm consults it
	 * today, because it is the only arm that lifts a SUBSTRING out of a larger annotation
	 * rather than transcribing one the reader has already seen.
	 *
	 * There are TWO peels and they overlap. `LiteralInfer.inferType` peels for itself, so a
	 * field and a parameter agree with a local on the shared shapes; on those shapes either
	 * peel alone would do, the second landing on an already-peeled node as a no-op. Each is
	 * still load-bearing for what only it reaches — this one for the local-only arms listed
	 * above, `LiteralInfer`'s for `explicit-type`'s fields and parameters, which never pass
	 * through here.
	 *
	 * Unwrapping NARROWS the node, so every span-reading arm (the cast lookup, the `new`
	 * type scan, the resolver's scope + shadow guards) sees the real expression's own
	 * position rather than the wrapper's — the same view it would have without the parens;
	 * `insertPoint` still takes the ORIGINAL initializer.
	 */
	private static function inferLocalType(rawInit: QueryNode, c: LocalInference): Null<String> {
		final init: QueryNode = BoolExprShape.unwrapParens(rawInit, c.shape.parenKind);
		return LiteralInfer.inferType(init, c.source, c.shape, c.castTargets)
			?? bareNewType(init, c.source, c.shape, c.index, c.resolution)
			?? arrayType(init, c.shape)
			?? methodReturnType(init, c.shape, c.tree, c.declaredTypeSources, c.typeSyntax)
			?? staticMethodReturnType(init, c.shape, c.tree, c.index)
			?? staticFieldType(init, c.shape, c.tree, c.index)
			?? indexAccessType(init, c)
			?? TypeResolver.identDeclaredTypeSource(init, c.shape, c.tree, c.declaredTypeSources, true);
	}

	/**
	 * The ELEMENT type an index access `container[key]` yields, when `container` is a bare
	 * identifier whose WRITTEN type names a `RefShape.indexedElementTypeParams` container: the type
	 * ARGUMENT at the listed position (`Map<K, V>` → `V`, `Array<T>` → `T`), wrapped `Null<…>` for a
	 * `RefShape.nullableIndexTypeNames` container, which is exactly how Haxe types a map read. Pure
	 * generic substitution over the written source — no oracle, so it is one of the few arms that
	 * answers inside a macro function.
	 *
	 * The container is resolved with `TypeResolver.identDeclaredTypeSource`, which reaches only a
	 * LOCAL, a PARAMETER or an OWN-FILE field. That restriction is what makes the argument text
	 * IMPORT-safe with no import analysis: it is spelled in THIS file, so whatever names it uses
	 * already resolve here. A cross-file member would have to clear the same import test
	 * `staticFieldType` runs, and is left report-only instead. What the restriction does NOT buy is
	 * resolution-safety against a type PARAMETER re-bound between the container's declaration and
	 * the annotation site (`class C<T> { var xs:Array<T>; function g<T>() { … } }`) — a shape the
	 * pre-existing identifier-read arm copies wrongly too, so it is a known module-wide limitation
	 * rather than one this arm introduces.
	 *
	 * `skipNullableOptionalParam` is TRUE: a rest parameter's body type is `haxe.Rest<T>` while its
	 * written source is the bare `T`, so `xs[0]` on a `...xs:Array<Int>` is an `Array<Int>` and the
	 * verbatim source would wrongly yield `Int`. One `Null<…>` layer is peeled off the container
	 * first (`Null<Map<K, V>>` indexes exactly as `Map<K, V>` does).
	 *
	 * Four refusals, each yielding null:
	 *
	 *  - a container with no written arguments, or a nominal absent from the table (a user abstract
	 *    with its own `@:arrayAccess`, whose return this cannot know);
	 *  - a nominal that may mean a NON-std file's type here (`NominalTypes.shadowedByNonStdType`). The
	 *    table is keyed on the SIMPLE name, so a project `Vector<T>` with its own `@:arrayAccess`
	 *    would otherwise be read as the stdlib one; every sibling arm carries the same shadow gate;
	 *  - a `Dynamic` element. `Array<Dynamic>[0]` does NOT infer `Dynamic` — the compiler leaves the
	 *    local an unbound monomorph that unifies with its first real use, so writing `:Dynamic`
	 *    SILENCES errors that would otherwise be raised. That is the dispatch-shifting narrowing
	 *    this rule's own soundness argument forbids;
	 *  - an ANONYMOUS-STRUCTURE element longer than `maxAnonLen`, the same `maxInferredTypeLength`
	 *    cap `normalizeWith` applies to the oracle's answer. The cap sits on THIS arm rather than on
	 *    the whole chain because the transcription argument that exempts the others fails here: they
	 *    copy an annotation the reader has seen written out, while this one lifts a SUBSTRING out of
	 *    a larger one, so the element never appeared standalone in the source.
	 */
	private static function indexAccessType(init: QueryNode, c: LocalInference): Null<String> {
		final shape: RefShape = c.shape;
		final indexKind: Null<String> = shape.indexAccessKind;
		final elementParams: Null<Map<String, Int>> = shape.indexedElementTypeParams;
		if (indexKind == null || elementParams == null || init.kind != indexKind || init.children.length == 0) return null;
		final containerSource: Null<String> = TypeResolver.identDeclaredTypeSource(
			init.children[0], shape, c.tree, c.declaredTypeSources, true
		);
		if (containerSource == null) return null;
		final container: String = NominalTypes.unwrapNullable(containerSource, shape.nullableWrapperTypeNames ?? [], c.typeSyntax);
		final path: Null<String> = NominalTypes.outerPathOf(container, [], c.typeSyntax);
		final args: Null<Array<String>> = NominalTypes.typeArgumentSourcesOf(container, c.typeSyntax);
		if (path == null || args == null) return null;
		final nominal: String = SourceText.lastSegment(path);
		final at: Null<Int> = elementParams[nominal];
		if (at == null || at >= args.length || NominalTypes.shadowedByNonStdType(c.index, path, c.file)) return null;
		final element: String = args[at];
		if (element == shape.rawDynamicTypeName) return null;
		final annotation: Null<String> = (shape.nullableIndexTypeNames ?? []).contains(nominal) ? nullableOf(element, c.build) : element;
		if (annotation == null) return null;
		final structured: Bool = c.typeSyntax(annotation)?.descendants().exists(t -> t.shape.match(Structure(_))) == true;
		// the cap counts no blanks: where the grammar's writer places them moves no type across it
		return structured && TypeResolver.stripWs(annotation).length > c.maxAnonLen ? null : annotation;
	}

	/**
	 * The written type of a bare (parameterless) `new T(...)` initializer, when `T`
	 * is provably non-generic: a name every declaration in the narrowest index that
	 * knows it agrees has zero type parameters, or — when NEITHER index declares the
	 * name — a whitelisted always-in-scope constructor type. A generic,
	 * ambiguous-arity or unknown `T` stays report-only (a bare `:T` annotation would
	 * be a compile error or an inference change), as does a written-generic `new`
	 * (`newTypeSource`'s arm).
	 *
	 * TWO indexes, asked in that order, because they answer for different SCOPES. `index` is the
	 * REPORT scope: when it declares the name, that declaration is what the file resolves — a
	 * project type shadows a library's same-named one — and its arity is the answer. `resolution`
	 * is report UNION the configured libraries and the std, consulted only when the project
	 * declares no such name at all. That case is exactly what the whitelist used to have to guess
	 * at: `new Stream()` in a project whose `resolutionLibs` name `hxnodejs` was unnameable not
	 * because its arity is unknown but because the only index holding it was never asked.
	 *
	 * Widening the LOOKUP is sound because the annotation copies the WRITTEN name verbatim into the
	 * same file, a token away from the `new` that already spells it: a type path resolves
	 * identically in `new T()` and in `:T`, so this edit needs no import (none of the structural
	 * arms emit one) and cannot rebind the name. All the wider index changes is where the ARITY
	 * proof comes from, and unanimity is still required — two declarations disagreeing about `T`
	 * leave `typeParamArityOf` null and the site report-only.
	 */
	private static function bareNewType(
		init: QueryNode, source: String, shape: RefShape, index: Null<SymbolIndex>, resolution: Null<SymbolIndex>
	): Null<String> {
		final newKind: Null<String> = shape.newExprKind;
		if (newKind == null || init.kind != newKind) return null;
		final made: Null<WrittenConstruction> = NominalTypes.writtenConstruction(init, shape, source);
		final written: Null<String> = made == null || made.args.length > 0 ? null : made.path;
		if (written == null) return null;
		final simple: String = SourceText.lastSegment(written);
		// Declared in an index: provably non-generic ONLY when every declaration THERE agrees on zero
		// type parameters. A unanimous non-zero arity, or an ambiguous one (declarations disagree, so
		// typeParamArityOf returns null), both fail `== 0` and stay report-only — ambiguity must never
		// prove non-genericity.
		// Undeclared in BOTH: the whitelist of always-in-scope non-generic stdlib constructors is the
		// only remaining signal, and it carries knowledge no declaration does.
		final declaring: Null<SymbolIndex> = declaringIndex(index, resolution, simple);
		return if (declaring != null)
			declaring.typeParamArityOf(simple) == 0 ? written : null
		else if (NON_GENERIC_NEW_TYPES.contains(simple))
			written
		else
			null;
	}

	/**
	 * The narrowest of `index` / `resolution` that declares `simple` at all, or null when neither
	 * does. The report scope goes first: a project type shadows a library's same-named one, so
	 * asking the union would let a library declaration disagree its arity proof away.
	 */
	private static function declaringIndex(index: Null<SymbolIndex>, resolution: Null<SymbolIndex>, simple: String): Null<SymbolIndex> {
		final report: Null<SymbolIndex> = index;
		if (report != null && report.refs.declaresName(simple)) return report;
		final wide: Null<SymbolIndex> = resolution;
		return wide != null && wide.refs.declaresName(simple) ? wide : null;
	}

	/**
	 * The verbatim declared type SOURCE of a cross-class static field read `Type.field` —
	 * a `fieldAccessKind` init whose single receiver child is an upper-initial `identKind`
	 * TYPE reference (not a value binding) — looked up in the cross-file `index`
	 * (`memberTypeSourceOf`, `Null<…>` preserved). Returned ONLY when EVERY nominal
	 * component of that source is an ALWAYS-IN-SCOPE builtin (`StdTypes.toplevelPath`): the
	 * source is spelled in the field's DECLARING file, so a non-builtin name may not
	 * resolve in the consumer's import scope (a copied `Foo` needs an `import` the consumer
	 * may lack, or could bind to a different `Foo`) — a builtin is unambiguously in scope
	 * everywhere. A qualified receiver (`pkg.Type.field`, whose receiver is itself a field
	 * access), a lower-initial or value-bound receiver (an INSTANCE access, left
	 * report-only), an absent / ambiguous type or member, a member with no written type, or
	 * a non-builtin-typed member all yield null. Null too when no `index` is threaded (the
	 * receiver is cross-file, so the single-source resolver cannot reach it).
	 */
	private static function staticFieldType(init: QueryNode, shape: RefShape, tree: QueryNode, index: Null<SymbolIndex>): Null<String> {
		if (index == null) return null;
		final faKind: Null<String> = shape.fieldAccessKind;
		final identKind: Null<String> = shape.identKind;
		if (faKind == null || identKind == null) return null;
		if (init.kind != faKind || init.children.length != 1) return null;
		final member: Null<String> = init.name;
		if (member == null) return null;
		final recv: QueryNode = init.children[0];
		final typeName: Null<String> = recv.name;
		final span: Null<Span> = recv.span;
		// The null checks stay in their own guard: strict null-safety carries a narrowing
		// fact into a later `||` operand only from the chain's FIRST operand, so a
		// `typeName`-consuming call in the tail would see it nullable again.
		if (recv.kind != identKind || typeName == null || span == null) return null;
		if (!SourceText.isUpperInitial(typeName)) return null;
		// A receiver that resolves to a local / parameter / field binding is a value — an
		// INSTANCE field access, a distinct (cross-type instance) case not handled here.
		// A genuine type reference resolves to no value binding.
		if (TypeResolver.resolveBindingFrom(typeName, span, tree, shape) != null) return null;
		final typeSrc: Null<String> = index.typing.members.memberTypeSourceOf(typeName, member);
		// The source is spelled in the DECLARING file; copy it into the consumer only when
		// every component is a builtin guaranteed in scope there (see the doc).
		return typeSrc != null && allComponentsAlwaysInScope(typeSrc) ? typeSrc : null;
	}

	/**
	 * Whether every nominal (identifier) component of the type source `typeSrc` is a
	 * `COPYABLE_BUILTINS` name — so the source resolves in ANY file without an
	 * import. Scans maximal identifier runs (splitting on `<`, `>`, `,`, `.`, whitespace); a
	 * dotted / generic component whose every segment is builtin still passes, while any
	 * user-type segment (an unqualified `Foo`, a package segment) fails.
	 */
	private static function allComponentsAlwaysInScope(typeSrc: String): Bool {
		final n: Int = typeSrc.length;
		var i: Int = 0;
		while (i < n) {
			if (!typeSrc.fastCodeAt(i).isIdentStart()) {
				i++;
				continue;
			}
			final start: Int = i;
			while (i < n && typeSrc.fastCodeAt(i).isIdentChar()) i++;
			if (!COPYABLE_BUILTINS.contains(typeSrc.substring(start, i))) return false;
		}
		return true;
	}

	/**
	 * The fixed return type of a method call `recv.method(...)` whose receiver is
	 * PROVABLY a `String`, when `method` is in `shape.stringLiteralMethodReturns`
	 * (`split` → `Array<String>`, `indexOf` → `Int`, …). A method absent from the
	 * table — a generic / inference-dependent return (`map` / `filter`) or a nullable
	 * one (`charCodeAt`) — yields null and stays report-only. Null too when the
	 * receiver is not a provable `String`, the shape lacks the call / field-access /
	 * table seams, or the call is not the `recv.method(...)` shape.
	 */
	private static function methodReturnType(
		init: QueryNode, shape: RefShape, tree: QueryNode, declaredTypeSources: () -> Map<Int, String>, typeSyntax: TypeSyntaxReader
	): Null<String> {
		final table: Null<Map<String, String>> = shape.stringLiteralMethodReturns;
		final callKind: Null<String> = shape.callKind;
		final faKind: Null<String> = shape.fieldAccessKind;
		if (table == null || callKind == null || init.kind != callKind) return null;
		final call: Null<MethodCall> = NodeShape.methodCall(init, faKind);
		if (call == null) return null;
		final ret: Null<String> = table[call.method];
		return if (ret == null) null else if (receiverIsString(call.receiver, shape, tree, declaredTypeSources, typeSyntax)) ret else null;
	}

	/**
	 * Whether `recv` is provably a `String`: a string-literal node, or an identifier
	 * whose declared-type source resolves (scope resolver + `TypeInfoProvider`) to the
	 * grammar's string type — a single `Null<…>` wrapper unwrapped, since a
	 * `Null<String>` receiver on which a String method is called IS a String at that
	 * point. An unresolved receiver, one of any other type, or a name RE-SHADOWED in a
	 * visible scope (where the first-wins resolver diverges from Haxe's binding) yields
	 * false.
	 */
	private static function receiverIsString(
		recv: QueryNode, shape: RefShape, tree: QueryNode, declaredTypeSources: () -> Map<Int, String>, typeSyntax: TypeSyntaxReader
	): Bool {
		final stringKinds: Array<String> = shape.stringLiteralKinds ?? [];
		if (stringKinds.contains(recv.kind)) return true;
		final stringType: Null<String> = stringTypeName(shape);
		if (stringType == null) return false;
		// A String method on a `Null<String>` / optional-param receiver still returns the tabled
		// type (`split` -> `Array<String>` regardless), so this path wants the DECLARED type and
		// must NOT drop optional params (`skipNullableOptionalParam = false`).
		final typeSrc: Null<String> = TypeResolver.identDeclaredTypeSource(recv, shape, tree, declaredTypeSources, false);
		return typeSrc != null && NominalTypes.unwrapNullable(typeSrc, shape.nullableWrapperTypeNames ?? [], typeSyntax) == stringType;
	}

	/**
	 * The grammar's string type name (`String`) — the type a string literal denotes,
	 * read off `literalTypeNames` via a `stringLiteralKinds` kind rather than hardcoded.
	 * Null when either seam is unset.
	 */
	private static function stringTypeName(shape: RefShape): Null<String> {
		final literalTypes: Map<String, String> = shape.literalTypeNames ?? [];
		if (shape.stringLiteralKinds != null) for (k in shape.stringLiteralKinds) {
			final t: Null<String> = literalTypes[k];
			if (t != null) return t;
		}
		return null;
	}

	/**
	 * `Array<T>` when `init` is a non-empty array literal whose every element is a
	 * literal of the SAME known type `T` (a non-empty literal pins the element type,
	 * so the annotation re-states it). An empty `[]`, a heterogeneous array, or any
	 * non-literal element (whose type needs inference) yields null.
	 */
	private static function arrayType(init: QueryNode, shape: RefShape): Null<String> {
		final arrKind: Null<String> = shape.arrayLiteralKind;
		if (arrKind == null || init.kind != arrKind) return null;
		final literalTypes: Map<String, String> = shape.literalTypeNames ?? [];
		final kids: Array<QueryNode> = init.children;
		if (kids.length == 0) return null;
		var elem: Null<String> = null;
		for (k in kids) {
			final t: Null<String> = literalTypes[k.kind];
			if (t == null) return null;
			if (elem == null)
				elem = t;
			else if (elem != t)
				return null;
		}
		return elem == null ? null : 'Array<$elem>';
	}

	/**
	 * The fixed return type of a static call `Type.method(...)` whose `Type.method` names a
	 * `shape.staticMethodReturns` entry (`Context.resolvePath` → `String`, `Context.currentPos`
	 * → `haxe.macro.Expr.Position`, `Date.now` → `Date`, …). The shape match and the genuine-TYPE
	 * receiver gate live in the shared `NominalTypes.tabledStaticCall`; what stays here is the
	 * SHADOW POLICY, which differs from the deep resolver's and is the only reason the two are not
	 * one function — see the comment in the body. Null when the shape does not match, the method is
	 * untabled, the receiver is not a provable type reference, or an indexed type carries the name.
	 * This is the ONLY structural route to a sound annotation inside a macro function, where the
	 * display oracle is blind.
	 */
	private static function staticMethodReturnType(
		init: QueryNode, shape: RefShape, tree: QueryNode, index: Null<SymbolIndex>
	): Null<String> {
		final hit: Null<TabledStatic> = NominalTypes.tabledStaticCall(init, tree, shape);
		// The table is the FALLBACK for a type absent from the resolution index (a config-less
		// run): its values are deliberately import-safe (`sys.io.FileOutput` fully qualified).
		// When the type IS indexed (std joined via `StdResolver`, or a same-named project type),
		// defer (null): `MemberLookup.returnNominalOf` verifies these same return types (see
		// `StdResolverReturnTypeTest`) but yields a SIMPLE nominal that may be out of the consumer's
		// import scope, so the oracle — or report-only — resolves it rather than risk a wrong
		// structural annotation. That is a STRICTER policy than the deep resolver's
		// `shadowedByNonStdType`, and deliberately so: this arm copies the source into the user's
		// file, where an oracle-named type is always the better answer.
		return if (hit == null)
			null
		else if (index != null && index.refs.declaresName(hit.typeName))
			null
		else
			hit.returnSource;
	}

	/** The annotation of the type `spelled` for the local whose name ends at `at`, as the grammar writes it; null when it writes none. */
	private static function annotationOf(build: Null<Constructs>, at: Int, spelled: Null<String>): Null<FixEdit> {
		final type: Null<Built> = spelled == null ? null : build?.typeRef(spelled);
		return type == null ? null : build?.withVariableType(at, type);
	}

	/** The kinds of a declaration that is a function, member or local, a field being none. */
	private static function functionKindsOf(shape: RefShape): Array<String> {
		final fields: Array<String> = shape.fieldDeclKinds ?? [];
		return [ for (k in (shape.memberDeclKinds ?? []).concat(shape.localFunctionKinds ?? [])) if (!fields.contains(k)) k ];
	}

	/** The nullable form of the type source `type`, as the grammar writes it; null when it writes none. */
	private static function nullableOf(type: String, build: Null<Constructs>): Null<String> {
		final ref: Null<Built> = build?.typeRef(type);
		return ref == null ? null : build?.nullable(ref)?.text;
	}

}
