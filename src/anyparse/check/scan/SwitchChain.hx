package anyparse.check.scan;

import anyparse.check.common.control.BranchChain;
import anyparse.check.scan.CaseValueKey.CaseValueSeams;
import anyparse.check.scan.IfExpressionChain.ShieldSeams;
import anyparse.check.scan.LeaveScan.LeaveSeams;
import anyparse.query.BinderScan;
import anyparse.query.BoolExprShape;
import anyparse.query.CaseSlotTypes;
import anyparse.query.CondRegionScan;
import anyparse.query.Constructs;
import anyparse.query.IndexScope;
import anyparse.query.MemberKinds;
import anyparse.query.MemberLookup.MemberDeclaration;
import anyparse.query.NodeShape;
import anyparse.query.ParseGate;
import anyparse.query.SourceComments;
import anyparse.query.StringFold.StringFoldSupport;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoProvider;
import anyparse.query.TypeResolver;
import anyparse.query.UnchangedLocal;

/** One rung of a scanned chain: the `case`-pattern's source range per discriminant position, and the branch body's. */
private typedef ChainRung = {

	final patterns: Array<Span>;

	/** The value key of each pattern, parallel to `patterns` (null = unknown). */
	final values: Array<Null<String>>;

	/** Whether a null subject throws at each pattern, parallel to `patterns` (`CasePattern.nullThrows`). */
	final nullThrows: Array<Bool>;

	final body: Span;

	/** The branch `body` is the range of. */
	final branch: QueryNode;

	/** The operand each pattern is tested against, parallel to `patterns`. */
	final discs: Array<QueryNode>;

};

/**
 * A scanned chain ready to render: the discriminant source ranges (one entry = a plain
 * subject, several = a tuple), the rungs in source order, and the trailing else-slot's body
 * range, which is rendered as `case _` — null for an else-less chain, which closes with
 * an EMPTY `case _:` (gate 7) — and the positions of `discs` whose null that closing arm names.
 */
private typedef ChainScan = {

	/** What the switch replaces: the chain's head, or a guard run from its first guard through its last. */
	final span: Span;

	/** Whether the rungs are a run of guards (`GuardRunSeams`) rather than one if / else-if chain. */
	final guardRun: Bool;

	final discs: Array<Span>;
	final rungs: Array<ChainRung>;

	/** The trailing else-slot, which has a coordinate. */
	final elseBranch: Null<QueryNode>;

	final nullSlots: Array<Int>;

};

/**
 * The statement lists an else-less chain may stand in and still close with an empty `case _:`:
 * `anywhere` holds a list whose last statement is never a value (a function's block body),
 * `beforeAnother` one whose last statement may be (a nested block, a block expression), where the
 * chain must have a statement after it.
 */
private typedef ElselessHosts = { final anywhere: Array<String>; final beforeAnother: Array<String>; };

/** What one walk over a file's chains carries: the file, the rule's configuration and what is done with each scanned chain. */
private typedef ChainWalk = {
	final source: String;
	final seams: ChainSeams;
	final scope: ChainScope;
	final hostAccepts: Null<String> -> Bool;
	final visit: ChainScan -> Void;
};

/** How a rule reads a run of early-exit guards as a chain. */
typedef GuardRunSeams = {

	/** What proves that a guard's body never falls through to the next guard. */
	final leaves: LeaveSeams;

	/** Whether another rule decides the run `list[first]` through `list[last]`: the switch rule then leaves it alone. */
	final claimed: (list: Array<QueryNode>, first: Int, last: Int, source: String) -> Bool;

	/** The finding text for a run over `subject`. */
	final message: (subject: String) -> String;

};

/**
 * The per-FILE services a constant proof asks for: the file's own parsed `root`, against
 * which a BARE identifier's binding is resolved, the lazy cross-file `SymbolIndex` a named
 * constant's modifiers are read from, and the types the file's operands hold.
 *
 * One value rather than several parameters because they must describe the SAME file — a root from one
 * file with an index over another silently answers "unprovable" for every bare constant, and a
 * check that under-reports its claim is the direction that lets a sibling rewrite double-claim
 * the site. They are values the caller owns for the length of one run; nothing here is cached
 * across a `run` / `fix` pair, `SwitchChain` holding no state of its own.
 */
typedef ChainScope = {

	final root: QueryNode;
	final resolveIndex: () -> Null<SymbolIndex>;

	/**
	 * The types the file's operands hold, which prove an enum constructor a pattern (gate 6d), built on first need; null where
	 * the grammar offers no type info or there is no index.
	 */
	final slots: () -> Null<CaseSlotTypes>;

	/**
	 * Whether an equality with this DISCRIMINANT operand selects the LANGUAGE's `==` as far as the
	 * discriminant's type decides it — gate 10's discriminant half (the pattern half is proved from the
	 * constant's own declaration). Built by `SwitchChain.scopeOf` from the run's `OperatorSelection`,
	 * so it is free in a scope where no type overloads `==` and binds the operand's declared type only
	 * where one does.
	 */
	final operandBuiltin: (QueryNode) -> Bool;

};

/**
 * The per-rule configuration a switch chain is scanned and rendered against, resolved once
 * per run by `SwitchChain.seamsOf`. Two fields are the CALLER's policy:
 * `chainKinds` (the statement rule passes `ifStatementKinds`, the expression rule `ternaryKind`
 * plus `ifExpressionKinds`) and `valued`. The
 * rest are `RefShape` seams, each degrading on its own when the grammar leaves it unset.
 */
typedef ChainSeams = {

	/**
	 * The whole `RefShape`, carried because the bare-identifier constant proof asks the
	 * RESOLVER (`TypeResolver.bareFieldOwner`) rather than a kind list, and the resolver takes
	 * a shape. The individual kind fields below stay because the scanner reads them per node.
	 */
	final shape: RefShape;

	final chainKinds: Array<String>;

	/** Whether the branch bodies are values, so the chain becomes a switch EXPRESSION, or statements, so it becomes a switch STATEMENT. */
	final valued: Bool;

	final eqKind: String;
	final litKinds: Array<String>;
	final fieldKinds: Array<String>;
	final andKind: Null<String>;
	final parenKind: Null<String>;
	final callKind: Null<String>;

	/**
	 * `CheckScan.mutationKinds(shape)` — every kind whose presence in a discriminant makes
	 * the per-rung-to-once collapse observable. Derived once by `seamsOf`; gate 5's set.
	 */
	final mutationKinds: Array<String>;

	final fieldAccessKind: Null<String>;
	final identKind: String;
	final enumAbstractDeclKind: Null<String>;
	final tuple: Null<{ open: String, close: String }>;
	final stringFold: Null<StringFoldSupport>;

	/** What a `case` pattern's VALUE is read through — gate 9's distinctness proof. */
	final values: CaseValueSeams;

	/** The built-in type names (`OperandBinder.builtinNamesOf`), none of which can overload `==` — gate 10. */
	final builtinTypeNames: Array<String>;

	/**
	 * Where an else-less chain may close with an empty `case _:` (gate 7), or null when the rule never
	 * closes one — the expression rule, whose chains are values.
	 */
	final elselessHosts: Null<ElselessHosts>;

	/** How a run of guards is read as a chain, or null when the rule reads none. */
	final guardRuns: Null<GuardRunSeams>;

	/** What `IfExpressionChain.elseRebinds` reads - gate 12. */
	final dangling: ShieldSeams;

};

/**
 * One equality of a rung condition, split into the source range of the constant a `case` pattern is
 * written from and the discriminant it tests.
 */
private typedef EqPair = {

	final pattern: Span;
	final disc: QueryNode;

	/** The pattern's `CaseValueKey`, or null when its value is not provably known — gate 9 then refuses the chain. */
	final value: Null<String>;

	/** Whether the PATTERN leaves the language's `==` selected — gate 10's pattern half (`CasePattern.builtinEq`). */
	final patternBuiltin: Bool;

	/** `CasePattern.nullThrows` of the pattern. */
	final nullThrows: Bool;

};

/** A pattern-valid operand: the source range of its `case` pattern and its `CaseValueKey` (null = unknown). */
private typedef CasePattern = {

	final span: Span;
	final value: Null<String>;

	/** Whether the pattern's own type leaves the language's `==` selected (`selectsBuiltinEq`). */
	final builtinEq: Bool;

	/**
	 * Whether matching a null subject against the pattern throws, where `==` answers false: an enum constructor is read
	 * off the subject, which only one declared nullable is first tested for null.
	 */
	final nullThrows: Bool;

};

/**
 * The shared scanner / renderer behind BOTH switch checks: `prefer-switch` (an `if` /
 * `else if` chain in STATEMENT position) and `prefer-switch-expression` (a ternary /
 * if-expression chain in VALUE position). The two rules differ only in which node kinds
 * head a chain, which parents may host the result, and whether the result is a statement or an
 * expression — the first and third are `ChainSeams` fields the rule supplies, the host
 * gate a predicate it passes in. Everything else (what a rung's condition may look like,
 * which constants are valid `case` patterns, how the discriminants must line up, how the
 * switch is spelled, and the whole of each rule's `run` / `fix` body) is one body of rules
 * and lives here. Pure statics, no state: a check parses independently in `run` and in
 * `fix`, so nothing may be cached across the two.
 *
 * ## What a chain is
 *
 * A right-nested run of `chainKinds` nodes, each `[cond, then, else]`, reached from a
 * HEAD (a chain node that is not itself another chain node's else-slot). The run ends at
 * an else-slot that is not a chain node — that slot's value becomes `case _`. Every rung
 * must satisfy every gate below or the WHOLE chain is skipped: a partial conversion is
 * never emitted.
 *
 * The statement rule reads a second spelling of one (`GuardRunSeams`): a run of consecutive else-less
 * `if (D == C)` statements of one statement list over one discriminant, each body leaving the function on
 * every path (`LeaveScan`), so no later guard is tested once one matched. It takes the same gates as an
 * else-less chain, gate 7 read at its last guard; a run another rule decides (`GuardRunSeams.claimed`) is skipped.
 *
 * ## Gates, and why each exists
 *
 * 1. **At least two rungs.** A lone `if` / a single ternary is not a chain, and a
 *    one-arm switch reads worse than the conditional it replaced.
 * 2. **Condition shape.** After stripping `parenKind` wrappers, the condition must be a
 *    flat left-associative `andKind` conjunction of `eqKind` nodes (a single `Eq` being
 *    the one-discriminant case). ANY other node in the conjunction — a `!=`, an ordering
 *    comparison, a call, a bare identifier — skips the chain: only `==` maps to a `case`
 *    pattern, and a `||` is not `andKind` so a mixed `&&` / `||` condition is rejected by
 *    the same test.
 * 3. **One constant per equality.** Each `Eq` must have EXACTLY one pattern-valid
 *    constant operand (gate 6); the other operand is that position's discriminant. Both
 *    constant or neither means there is no discriminant to switch on.
 * 4. **Uniform discriminant tuple.** Every rung must yield the SAME discriminants,
 *    positionally, compared with `RefactorSupport.sameSource`. A rung testing a SUBSET of
 *    the tuple is NOT wildcard-padded in this version (`a == C` -> `case [C, _]` is
 *    sound, first-match order being preserved, but it needs a per-position padding pass
 *    this scanner does not do) and a rung whose conjuncts are written in a different ORDER
 *    is likewise skipped — both are follow-ups.
 * 5. **Mutation-free discriminants.** Every discriminant must be free of every
 *    `CheckScan.mutationKinds` node — a call (`callKind`), a construction (`newExprKind`)
 *    and an assignment / increment (`writeParentKinds`): a switch evaluates its subject
 *    ONCE where the chain evaluates it per rung, so anything observable there is a
 *    behaviour change. The write half is not theoretical —
 *    `if (arr[i++] == 1) 'one' else if (arr[i++] == 2) 'two' else 'other'` over
 *    `arr = [9, 2]` answers `'two'`, and `switch (arr[i++])` answers `'other'`. Branch
 *    BODIES are deliberately unconstrained — a body is one value evaluated once either
 *    way, so a call in it is safe. A grammar that declares no `callKind` cannot prove
 *    call-freedom at all, so this gate then rejects EVERY chain rather than waving one
 *    through unchecked. The same gate and the same `CheckScan.mutationKinds` seam set
 *    that `prefer-null-coalescing` and `prefer-safe-nav-comparison` use for their own
 *    two-evaluations-to-one collapse.
 * 6. **Pattern-valid constants.** An operand qualifies as a `case` pattern when it is
 *    one of
 *    (a) a non-string literal kind (`litKinds`) or an interpolation-free string (via
 *        `stringFold.literalOf`, which yields null for an interpolated `'$x'`, whose
 *        value is not a compile-time constant);
 *    (c) a BARE identifier (`identKind` leaf) whose OCCURRENCE the resolver binds to a
 *        `fieldKinds` declaration — `TypeResolver.bareFieldOwner` — whose owning type then
 *        satisfies the same index proof as (b). The binding, not the name, is what decides:
 *        written bare, a `case` pattern naming a static inline field COMPARES, while one
 *        naming a LOCAL is a CAPTURE that matches everything and silently kills every later
 *        arm (`case target:` over a local leaves `pick('a','a')` and
 *        `pick('zzz','a')` both returning the first arm, with only a `WUnusedPattern` on the
 *        dead `case _`). A local SHADOWING a same-named constant reads identically to the
 *        constant, so a name-keyed lookup cannot separate them and a positive binding proof
 *        can. `Refs` is per-FILE, so an import-static, an inherited or a cross-file constant
 *        resolves to nothing and is refused — a miss, which costs a finding, where a wrong
 *        yes costs a behaviour; or
 *    (b) a QUALIFIED STATIC reference `T.M` — a `fieldAccessKind` node over a bare
 *        `identKind` receiver — that the `SymbolIndex` resolves to at least one member
 *        declaration, EVERY one of which is an unguarded field that is either an
 *        enum-abstract VALUE (a member of an `enumAbstractDeclKind` with no `static`
 *        modifier — always a compile-time constant) or a `static inline` field. The
 *        `inline` requirement is the LANGUAGE's own constness proof: Haxe refuses
 *        `inline` on a non-constant initializer (`Inline variable initialization must be
 *        a constant value`), so a `static inline` field is constant by construction. A
 *        plain `static final` is NOT accepted — it may hold anything, and
 *        `public static final A:Array<Int> = [1];` written as `case T.A` is
 *        `Incompatible pattern` (verified on 4.3.7). A member declared inside `#if` is
 *        branch-dependent while the index is branch-blind. Anything unresolvable,
 *        guarded or non-inline skips the whole chain — the index has documented blind
 *        spots (anonymous fields, `> Base` extension scope, conditional types), so the
 *        answer to any uncertainty is SKIP, never guess. A DOTTED receiver
 *        (`pkg.Mod.CONST`) is a follow-up: it is a legal PATTERN in
 *        Haxe; what is missing is not the language's permission but the index's key —
 *        `memberDeclarationsOf` is keyed by a type NAME, and matching a whole module PATH
 *        is its own piece of work; or
 *    (d) an ARGUMENT-LESS CONSTRUCTOR of a plain enum, bare or `E.X`, when the OTHER operand's
 *        type is proved to be that enum (`CaseSlotTypes.namesConstructor`). Its value key is its
 *        name, and an enum's `==` is the language's own. Written bare it must read as the
 *        constructor on both sides of the rewrite: `== X` compares whatever local or field
 *        outranks the constructor, `case X:` never does. An imported static outranks it only as
 *        the LEFT operand, typed before the enum is expected, in a file not importing the enum;
 *        refusing it elsewhere is caution.
 *
 *    (b) and (c) share ONE proof (`provesConstantMember`), so the qualified and the bare
 *    spelling of a constant can never disagree about whether it is a legal pattern. Both
 *    refuse a non-inline `static final`, which the compiler DOES accept when it holds a
 *    scalar: the index cannot see the initializer, and a non-scalar one
 *    (`static final A:Array<Int> = [1]`) is `Incompatible pattern` at the case site.
 * 7. **A wildcard, always, naming the nulls it would miss.** A chain ending in an else-slot renders it as `case _`; an
 *    else-less chain closes with an EMPTY `case _:` — it does nothing when no rung matches, and
 *    neither does that arm. Every converted switch therefore carries a wildcard, and so never
 *    depends on what the compiler enumerates. That is the lesson of a waiver that OMITTED the
 *    wildcard for an else-less chain whose subject type looked open, and kept leaking output
 *    that did not compile: a `Bool` subject (`Unmatched patterns: false`), an enum-abstract
 *    subject tested with plain literals (`Unmatched patterns: C`), constants declared on an
 *    unrelated class, a tuple subject (an array pattern is always exhaustiveness-checked), and a
 *    project type SHADOWING a built-in's name (`@:enum abstract Int32(Int)`, an aliasing
 *    `import pkg.Kind as Int32;`, a shadow invisible to a narrow lint scope) — exhaustiveness is a
 *    property of the SUBJECT's type, which no resolver can be trusted to name. The empty wildcard
 *    asks none of those questions. Matching an enum constructor (6d) reads it off the subject, so a
 *    null held by a discriminant not declared `Null<E>` throws ahead of the wildcard, where the
 *    chain's `==` was false: the closing arm then names null, `case null, _` (unless a rung tests
 *    it) or, in a tuple, `case [null, _], _` with one such pattern per position (a rung's null there
 *    constrains the other positions too). Two structural conditions remain, both statement-rule only
 *    (`ChainSeams.elselessHosts`; the expression rule's chains are values and keep requiring an
 *    else-slot):
 *    - the head stands in a statement LIST — a function's block body anywhere, any other block
 *      only before another statement (a block's last statement may be its value, and an
 *      else-less `if` and a switch with an empty arm do not type alike) — never as a brace-less
 *      body, where the switch would stop holding the `else` a dangling one binds to;
 *    - the next sibling is not a conditional-compilation region. `if (n == 1) a(); else if
 *      (n == 2) b(); #if js else c(); #end` projects as
 *      `(IfStmt cond then (IfStmt …)) (Conditional (OrphanElseStmt …))` — the guarded `else` is
 *      a SIBLING, never the inner `if`'s else-slot — and converting it strands an `#if` block
 *      that no longer parses (`Expected }`).
 * 8. **Comments.** A chain whose span carries a comment token is report-only: comments
 *    between rungs live in trivia the verbatim-body rebuild would drop, and losing one is
 *    worse than leaving the chain alone. Enforced in `editsOf`, so the finding still
 *    reports.
 * 9. **Distinct, KNOWN values.** Every pattern's value must be proved (`CaseValueKey`) and no
 *    two rungs may test the same value tuple. A repeated value is already dead in the chain
 *    and stays dead in the switch — first match wins in both — so the behaviour is kept, but
 *    the switch carries a `case` the compiler reports unused (`WUnusedPattern`), and the duplicate is invisible in the text: under
 *    `enum abstract M(Int) { var DEFAULT = 0; var AUTO = 0; var LINES = 1; }`, `M.DEFAULT`
 *    and `M.AUTO` are one value, and so are `M.LINES` and `1`, or `16` and `0x10`. A member's
 *    value is read off its initializer (`MemberInfo.initializerKind` / `initializerSource`)
 *    or, for an enum-abstract value written without one, off the value the language fills in
 *    (`RefShape.enumAbstractImplicitValues`). Unknown means refused: a reference initializer
 *    (`var B = A;`), an escape in a string, a literal suffix, a build-macro declaration.
 * 10. **The language's own `==`.** A switch matches a pattern by the BUILT-IN comparison, so
 *    an abstract overloading `==` (`@:op(A == B)`) is bypassed: over
 *    `enum abstract Op(Int) { var A = 1; var B = 2; }` declaring an `@:op(A == B)` that
 *    answers `true`, `m = Op.B` takes the `A` rung as a chain and the `B` case as a switch,
 *    on `--interp` and `-js` alike. Two halves. The DISCRIMINANT is asked of
 *    `OperatorSelection` through `ChainScope` — free where no type overloads `==`, bound by
 *    the operand's declared type where one does. The PATTERN is proved from its own
 *    declaration (`selectsBuiltinEq`): a literal, an enum-abstract value of a type
 *    overloading no `==` and carrying no build macro, or a `static inline` field of a
 *    built-in type. It cannot go through `OperatorSelection`, which binds no type to a
 *    qualified `T.M` and so answers `Unproven` for every one of them in any scope whose std
 *    declares an `==` overload.
 *
 * 11. **A narrowing the switch would drop.** Null safety narrows a FIELD past `if (f == null) return …;` and inside
 *    `if (f == 'x') …`, but neither after nor inside a `switch (f)`, so code reading the field there stops compiling. A
 *    chain or a guard run is report-only when a discriminant is not proved a local or a parameter no nested function writes
 *    (`UnchangedLocal`), which a switch narrows as the chain does, and code names it where the chain narrowed it: in the
 *    branch of a rung testing it against a constant, in the else-slot behind a lone null test, or later in the function when
 *    every branch a null takes may leave (`LeaveScan.mayLeave`) or names it, as one filling it does. Whether null safety is on
 *    there, or the discriminant can hold a null at all, is not asked. Applied in `editsOf`, so the finding still reports.
 * 12. **The `else` belongs to the rung in every configuration.** Where a rung's body ends in a conditional-compilation region
 *    with a branch that ends in a conditional without `else`, that configuration gives the rung's `else` to the inner
 *    conditional, so the source is no chain there and the switch would run other branches (`IfExpressionChain.elseRebinds`).
 *
 * ## Rendering
 *
 * With one discriminant: `switch (D) { case P: BODY … case _: ELSE }`. With several:
 * `switch [D1, D2] { case [P1, P2]: … }`, with NO
 * outer parentheses (a parenthesised tuple subject would draw a `redundant-parens` finding
 * on the result). The `case _` line is unconditional — the else-slot's body, or nothing for an else-less
 * chain, with the null patterns of gate 7 ahead of the wildcard. Either rule's switch is the grammar's own
 * (`Constructs.matching`), its subject, patterns and bodies copied from the source as statements or, where
 * `seams.valued`, as values; a grammar that builds none leaves the chain report-only. The canonical
 * pipeline reformats it.
 *
 * ## Two documented behaviour deltas, both deliberate
 *
 * - A TUPLE switch evaluates every discriminant eagerly where the `&&` chain
 *   short-circuits. Gate 5 keeps calls out, so the only way to observe the difference is
 *   a member access that THROWS (a null receiver) in a position the chain would have
 *   skipped. Both checks are `Info` — a suggestion an author reviews — and narrowing
 *   further would cost the axis its realistic inputs.
 * - A single-discriminant switch over a NULLABLE subject inherits the exposure
 *   `nullable-switch-missing-null` already documents for hand-written switches: `case _`
 *   does not run the null check on every target. That is unchanged from what
 *   `prefer-switch` has always emitted, and that rule is the designed net. A TUPLE
 *   subject is a fresh array literal and is never null itself; an element of it that is
 *   null is gate 7's.
 *
 * ## Grammar-agnostic
 *
 * Every kind is a `RefShape` seam resolved once per run by `seamsOf`; no language name is
 * written here. A grammar that leaves `tuplePatternDelimiters` unset simply never gets
 * past a multi-discriminant rung, and one that leaves `fieldAccessKind` or
 * `enumAbstractDeclKind` unset stays on literal patterns — each of those degrades toward
 * reporting LESS. `callKind` is the one seam whose absence would degrade the other way, a
 * call-bearing discriminant sailing through, so gate 5 inverts it: no call kind means
 * call-freedom is unprovable, and the chain is skipped. `writeParentKinds` is always
 * present, and `newExprKind` degrades toward reporting MORE only for a grammar that has
 * constructions and does not declare them — the exposure every `mutationKinds` consumer
 * carries.
 */
@:nullSafety(Strict) final class SwitchChain {

	/**
	 * Resolve the configuration both switch checks scan and render against: the caller's `chainKinds`
	 * and `valued`, and the `RefShape` seams. Null when a REQUIRED seam
	 * is unset — no `eqKind` (without `==` nothing maps to a `case` pattern) or no
	 * `caseLiteralKinds`. An empty `chainKinds` heads no chain, so such seams serve
	 * `caseEquality` alone. The optional seams degrade individually: no
	 * `andKind` leaves only single-discriminant conditions, no `tuplePatternDelimiters`
	 * rejects a multi-discriminant chain at scan time, no `fieldAccessKind` /
	 * `enumAbstractDeclKind` keeps patterns literal, and no `callKind` rejects every chain
	 * (gate 5 cannot prove call-freedom without it). `mutationKinds` is derived once here
	 * rather than per rung — gate 5 tests it on every discriminant of every rung.
	 */
	public static function seamsOf(
		plugin: GrammarPlugin, chainKinds: Array<String>, valued: Bool, closesElseless: Bool = false, ?guardRuns: GuardRunSeams
	): Null<ChainSeams> {
		final shape: RefShape = plugin.refShape();
		final eqKind: Null<String> = shape.eqKind;
		final litKinds: Array<String> = shape.caseLiteralKinds ?? [];
		return eqKind == null || litKinds.length == 0 ? null : {
			shape: shape,
			chainKinds: chainKinds,
			valued: valued,
			eqKind: eqKind,
			litKinds: litKinds,
			fieldKinds: shape.fieldDeclKinds ?? [],
			andKind: shape.logicalAndKind,
			parenKind: shape.parenKind,
			callKind: shape.callKind,
			mutationKinds: CheckScan.mutationKinds(shape),
			fieldAccessKind: shape.fieldAccessKind,
			identKind: shape.identKind,
			enumAbstractDeclKind: shape.enumAbstractDeclKind,
			tuple: shape.tuplePatternDelimiters,
			stringFold: plugin.stringFoldSupport(),
			values: CaseValueKey.seamsOf(shape),
			builtinTypeNames: OperandBinder.builtinNamesOf(shape),
			elselessHosts: closesElseless ? elselessHostsOf(plugin) : null,
			guardRuns: guardRuns,
			dangling: IfExpressionChain.shieldSeamsOf(plugin)
		};
	}

	/**
	 * The whole `Check.run` body of a switch rule: one `Info` per accepted chain head
	 * across `files`, tagged `rule` and described by `message(subject)`. `hostAccepts`
	 * gates a head by its PARENT kind — the statement rule accepts any host, the
	 * expression rule a whitelist.
	 */
	public static function violationsOf(
		files: Array<{ file: String, source: String }>, plugin: GrammarPlugin, seams: ChainSeams, hostAccepts: Null<String> -> Bool,
		rule: String, message: (String) -> String
	): Array<Violation> {
		final resolveIndex: () -> Null<SymbolIndex> = lazyIndexOf(files, plugin);
		final selection: Null<OperatorSelection> = OperatorSelection.of(plugin, files);
		return RunScan.collect(files, plugin, (entry, tree, out) -> {
			final file: String = entry.file;
			final source: String = entry.source;
			final scope: ChainScope = scopeOf(plugin, file, source, tree, resolveIndex, selection);
			eachChain(tree, {
				source: source,
				seams: seams,
				scope: scope,
				hostAccepts: hostAccepts,
				visit: scanned -> {
					final subject: Null<String> = subjectText(scanned, source, seams);
					if (subject == null) return;
					final guardRuns: Null<GuardRunSeams> = scanned.guardRun ? seams.guardRuns : null;
					out.push({
						file: file,
						span: scanned.span,
						rule: rule,
						severity: Severity.Info,
						message: guardRuns == null ? message(subject) : guardRuns.message(subject)
					});
				}
			});
		});
	}

	/**
	 * The whole `Check.fix` body of a switch rule: re-parse `source`, re-find the chain
	 * heads, and emit one replace edit per head whose span matches a passed violation. A
	 * head carrying a comment is skipped (report-only) — comments between rungs live in
	 * trivia the verbatim-body rebuild would drop — as is one that no longer scans or
	 * renders. `index` is the lint run's cross-file index when the caller has one; without
	 * it a constant declared in another file is unresolvable and its chain stays
	 * report-only, the conservative direction. An empty flagged set returns at once, before
	 * the source is parsed or re-tokenised for comments.
	 */
	public static function editsOf(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, seams: ChainSeams, hostAccepts: Null<String> -> Bool,
		?index: SymbolIndex
	): Array<{ span: Span, text: String }> {
		final flagged: Array<Int> = RunScan.spanStarts(violations);
		if (flagged.length == 0) return [];
		final build: Constructs = plugin.constructs() ?? return [];
		final parsed: Null<QueryNode> = ParseGate.parseOrNull(plugin, source);
		if (parsed == null) return [];
		final tree: QueryNode = parsed;
		// Every flagged violation names the file `source` came from; gate 10 binds operand types in it.
		final file: String = violations[0].file;
		final files: Array<{ file: String, source: String }> = [{ file: file, source: source }];
		final scope: ChainScope = scopeOf(
			plugin, file, source, tree, lazyIndexOf(files, plugin, index), OperatorSelection.of(plugin, files)
		);
		final comments: Array<{ from: Int, to: Int, isLine: Bool }> = SourceComments.collectCommentTokens(plugin.lexicalRegions(source));
		final leaves: Null<LeaveSeams> = LeaveScan.seamsOf(plugin);
		final edits: Array<{ span: Span, text: String }> = [];
		eachChain(tree, {
			source: source,
			seams: seams,
			scope: scope,
			hostAccepts: hostAccepts,
			visit: scanned -> {
				final span: Span = scanned.span;
				if (!flagged.contains(span.from) || carriesComment(comments, span.from, span.to)) return;
				if (dropsNarrowing(scanned, tree, leaves, seams)) return;
				final made: Null<Built> = built(scanned, source, build, seams);
				if (made != null) edits.push({ span: span, text: made.text });
			}
		});
		return edits;
	}

	/**
	 * Whether the chain at `head` is one a switch rule would REPORT — every SCAN gate of the
	 * type doc passes and a subject can be spelled. Gate 8 (comments) is deliberately not
	 * applied: it lives in `editsOf`, so a comment-carrying equality chain still REPORTS as a
	 * switch finding and must still be deferred to, even though no edit is emitted for it.
	 *
	 * The deferral seam a sibling rewrite asks before taking a chain of its own
	 * (`prefer-if-expression-chain`), so the two never double-report one site. It asks THIS
	 * scanner rather than mirroring its gates structurally: a mirror is a second implementation
	 * of one question and drifts the moment a gate here moves.
	 *
	 * `scope` must be the SAME pair the switch rule would use — the file's own parsed ROOT and
	 * a resolver built with `lazyIndexOf` over the same file set. A caller handing in a thunk
	 * that yields null makes every qualified-static constant unprovable, and a caller handing
	 * in another file's root makes every BARE constant unprovable; both under-report the claim,
	 * which is the direction that DOUBLE-claims a site.
	 */
	public static function claims(source: String, head: QueryNode, seams: ChainSeams, scope: ChainScope): Bool {
		// No caller hands the head's siblings in, so an else-less chain or a guard run is never claimed: the narrower answer.
		final scanned: Null<ChainScan> = scan(source, head, false, seams, scope);
		return scanned != null && subjectText(scanned, source, seams) != null;
	}

	/**
	 * The equality `node` read as a `case` match — the one answer to "may this `==` be written as a
	 * case pattern": its pattern-valid constant operand and the operand it tests, when exactly one
	 * side is such a constant or a constructor of the enum the other is proved to hold (gates 3 and 6), whose declaration leaves the `==`
	 * selected (gate 10's pattern half); else null. The tested operand's half is the caller's: the
	 * switch rules ask `ChainScope.operandBuiltin`, a case binder's type is the slot it is bound in.
	 */
	public static function caseEquality(
		node: QueryNode, seams: ChainSeams, scope: ChainScope, source: String
	): Null<{ constant: QueryNode, tested: QueryNode }> {
		final pair: Null<EqPair> = eqPair(node, seams, scope, source);
		return pair == null || !pair.patternBuiltin
			? null : { constant: node.children[0] == pair.disc ? node.children[1] : node.children[0], tested: pair.disc };
	}

	/**
	 * A memoised resolver for the cross-file `SymbolIndex` a qualified-static pattern is
	 * proved against: the plugin's resolution-scope index (report UNION library) when it has
	 * one, else the caller's `given` index, else one built from `files`. Resolution FIRST, because
	 * the `index` a lint `--fix` hands a check is REPORT-scoped (`LintFixDriver`): a constant
	 * declared outside the report scope — the enum abstract in a sibling module of a one-file
	 * `--fix` — resolved in `run` and not in `fix`, so the chain was reported and never fixed.
	 * Returned as a THUNK so a run whose chains are all literal never builds anything — `scan`
	 * calls it only after a structural qualified-reference pre-check has already matched.
	 *
	 * Public because a rule that DEFERS to the switch claim (`claims`) has to ask with the
	 * same resolver the switch rule itself would use; a weaker one under-reports the claim,
	 * which is the direction that double-claims a site.
	 */
	public static function lazyIndexOf(
		files: Array<{ file: String, source: String }>, plugin: GrammarPlugin, ?given: SymbolIndex
	): () -> Null<SymbolIndex> {
		var cached: Null<SymbolIndex> = null;
		return () -> {
			final have: Null<SymbolIndex> = cached;
			if (have != null) return have;
			final built: SymbolIndex = IndexScope.resolutionIndexOf(plugin) ?? given ?? IndexScope.report(files, plugin);
			cached = built;
			return built;
		};
	}

	/**
	 * The `ChainScope` of ONE file: its parsed `root`, the run's `resolveIndex`, and gate 10 asked of
	 * `selection` — the run's `OperatorSelection` (`OperatorSelection.of`), null when the grammar
	 * declares no operator-overload annotation and every `==` is therefore the language's own.
	 *
	 * Public for the same reason `lazyIndexOf` is: a rule deferring to `claims` must ask with the scope
	 * the switch rule itself would build, or a chain the switch refuses for an overloaded `==` reads
	 * as claimed and neither rule reports it.
	 */
	public static function scopeOf(
		plugin: GrammarPlugin, file: String, source: String, root: QueryNode, resolveIndex: () -> Null<SymbolIndex>,
		selection: Null<OperatorSelection>
	): ChainScope {
		final eqKind: Null<String> = plugin.refShape().eqKind;
		final eqKinds: Array<String> = eqKind == null ? [] : [eqKind];
		var typed: Null<CaseSlotTypes> = null;
		function slots(): Null<CaseSlotTypes> {
			final have: Null<CaseSlotTypes> = typed;
			if (have != null) return have;
			final provider: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
			final index: Null<SymbolIndex> = provider == null ? null : resolveIndex();
			if (provider == null || index == null) return null;
			final made: CaseSlotTypes = new CaseSlotTypes(file, source, root, plugin, provider, index);
			typed = made;
			return made;
		}
		if (selection == null) return {
			root: root,
			resolveIndex: resolveIndex,
			slots: slots,
			operandBuiltin: _ -> true
		};
		final operators: OperatorSelection = selection;
		// `declared` first: a scope where nothing overloads `==` never binds an operand's type at all.
		function builtin(operand: QueryNode): Bool {
			return !operators.declared(eqKinds)
				|| operators.verdictOfOperands([operand], eqKinds, operators.typingFor(file, source, root)).match(Builtin);
		}
		return {
			root: root,
			resolveIndex: resolveIndex,
			slots: slots,
			operandBuiltin: builtin
		};
	}

	/** Scan every chain and guard run under `node`, the root of a file, and hand each one accepted to `walk.visit`. */
	private static inline function eachChain(node: QueryNode, walk: ChainWalk): Void {
		walkChains(node, null, 0, false, walk);
	}

	/**
	 * The switch SUBJECT source for `scan` — the lone discriminant verbatim, or the
	 * delimited tuple `[d1, d2]` — or null when a tuple is needed and the grammar spells
	 * none. Both checks build their violation message from it, so the message names the
	 * same subject the fix would emit.
	 */
	private static inline function subjectText(scan: ChainScan, source: String, seams: ChainSeams): Null<String> {
		return groupText(scan.discs, source, seams);
	}

	/** The trimmed source text of `span`. */
	private static inline function spanText(source: String, span: Span): String {
		return source.substring(span.from, span.to).trim();
	}

	/** Whether some path through `branch` may leave the statements around it; a grammar naming no exit cannot tell. */
	private static inline function mayLeave(branch: QueryNode, leaves: Null<LeaveSeams>): Bool {
		return leaves == null || LeaveScan.mayLeave(branch, leaves);
	}

	/**
	 * Scan the chain at `head` into the pieces a switch is rendered from, or null when any
	 * gate rejects it (see the type doc). `scope.resolveIndex` is consulted ONLY for a
	 * NAMED-constant candidate — a structurally cheap pre-check runs first — so a file whose
	 * chains are all literal never pays for building an index; it may return null, which makes
	 * every named candidate unprovable and skips those chains.
	 */
	private static function scan(source: String, head: QueryNode, elseless: Bool, seams: ChainSeams, scope: ChainScope): Null<ChainScan> {
		final rungs: Array<ChainRung> = [];
		var elseBranch: Null<QueryNode> = null;
		var cur: QueryNode = head;
		// `head` is a chain node by construction and `cur` is only ever re-bound to one, so
		// the loop condition can never turn false on re-entry: every exit is a `break` or a
		// `return null`.
		// A fall-out would in any case leave `elseBranch` null, which `completeScan` rejects unless gate 7 lets the chain close else-less.
		while (seams.chainKinds.contains(cur.kind)) {
			final rung: Null<ChainRung> = rungOf(cur, rungs, source, seams, scope);
			if (rung == null) return null;
			rungs.push(rung);
			final elseChild: Null<QueryNode> = BranchChain.hasElse(cur) ? BranchChain.elseBranch(cur) : null;
			if (elseChild == null) break;
			if (seams.chainKinds.contains(elseChild.kind)) {
				cur = elseChild;
				continue;
			}
			if (elseChild.span == null) return null;
			elseBranch = elseChild;
			break;
		}
		return elseBranch == null && !elseless ? null : completeScan(head, head, rungs, elseBranch, false);
	}

	/**
	 * The conditional `node` as the rung after `earlier`, or null when a gate on one rung rejects it: the shape of its
	 * condition, a discriminant tuple the earlier rungs do not share or the grammar spells no delimiters for, or an equality
	 * that is not the language's own.
	 */
	private static function rungOf(
		node: QueryNode, earlier: Array<ChainRung>, source: String, seams: ChainSeams, scope: ChainScope
	): Null<ChainRung> {
		if (!BranchChain.hasThen(node)) return null;
		if (IfExpressionChain.elseRebinds(node, source, seams.dangling)) return null;
		final pairs: Array<EqPair> = conditionPairs(BranchChain.condOf(node), seams, scope, source) ?? return null;
		if ((pairs.length > 1 && seams.tuple == null) || cannotProveEvaluationSafe(pairs, seams)) return null;
		// Gate 10: a `switch` matches by the language's own equality, so an overloaded `==` is bypassed.
		if (!pairs.foreach(p -> p.patternBuiltin && scope.operandBuiltin(p.disc))) return null;
		final branch: QueryNode = BranchChain.thenOf(node);
		final body: Span = branch.span ?? return null;
		return earlier.length != 0 && !sameDiscriminants(earlier[0].discs, pairs, source) ? null : {
			patterns: pairs.map(p -> p.pattern),
			values: pairs.map(p -> p.value),
			nullThrows: pairs.map(p -> p.nullThrows),
			body: body,
			branch: branch,
			discs: pairs.map(p -> p.disc)
		};
	}

	/**
	 * Whether any token of `comments` starts within `[from, to)` — the flagged chain's own
	 * span. The list is collected ONCE per file by `editsOf`, because
	 * `RefactorSupport.collectCommentTokens` re-tokenises the whole source and asking it per
	 * flagged head would rescan the file once per finding; every sibling check (`JoinReturn`,
	 * `CondAssignMerge`, `MemberOrder`, `JoinDeclarationAssignment`) hoists it the same way.
	 * That scanner is string-aware, so a `//` inside a string literal is correctly not
	 * counted.
	 */
	private static function carriesComment(comments: Array<{ from: Int, to: Int, isLine: Bool }>, from: Int, to: Int): Bool {
		return comments.exists(token -> token.from >= from && token.from < to);
	}

	/**
	 * The scanned pieces as a `ChainScan`, or null when the chain as a whole is rejected: fewer than two rungs (a lone
	 * conditional is not a chain, and a one-arm switch reads worse than what it replaced), a value tuple not proved distinct
	 * (gate 9), or a part with no coordinate. `first` and `last` bound what the switch replaces: the head alone for a chain,
	 * the outer guards of a run.
	 */
	private static function completeScan(
		first: QueryNode, last: QueryNode, rungs: Array<ChainRung>, elseBranch: Null<QueryNode>, guardRun: Bool
	): Null<ChainScan> {
		if (rungs.length < 2 || !distinctValues(rungs)) return null;
		final from: Span = first.span ?? return null;
		final to: Span = last.span ?? return null;
		final discs: Array<Span> = discriminantSpans(rungs[0].discs) ?? return null;
		return {
			span: new Span(from.from, to.to),
			guardRun: guardRun,
			discs: discs,
			rungs: rungs,
			elseBranch: elseBranch,
			nullSlots: nullSlotsOf(rungs)
		};
	}

	/** The parts at `spans` as one operand — a lone one verbatim, several as the delimited tuple; null when the grammar spells none. */
	private static function groupText(spans: Array<Span>, source: String, seams: ChainSeams): Null<String> {
		final parts: Array<String> = spans.map(spanText.bind(source));
		if (parts.length == 1) return parts[0];
		final tuple: Null<{ open: String, close: String }> = seams.tuple;
		return tuple == null ? null : '${tuple.open}${parts.join(', ')}${tuple.close}';
	}

	/**
	 * Whether evaluation-safety CANNOT be proved for the discriminants of `pairs` — gate 5,
	 * which keeps a per-rung evaluation from collapsing into one. True when a discriminant
	 * contains any `seams.mutationKinds` node (a call, a construction, an assignment or an
	 * increment), and true when the grammar declares no `callKind` at all: an unprovable
	 * answer rejects the chain rather than waving it through unchecked.
	 *
	 * The write half is load-bearing, not defensive. `callKind` alone let
	 * `arr[i++] == 1 ? 'one' : arr[i++] == 2 ? 'two' : 'other'` through, and the switch it
	 * produced reads `arr[i++]` once where the chain read it per rung — a different answer
	 * for `arr = [9, 2]` (`'two'` before, `'other'` after), with nothing downstream able to
	 * notice, the rewrite compiling either way.
	 */
	private static function cannotProveEvaluationSafe(pairs: Array<EqPair>, seams: ChainSeams): Bool {
		return seams.callKind == null || pairs.exists(p -> seams.mutationKinds.exists(k -> MemberKinds.subtreeContainsKind(p.disc, k)));
	}

	/** The source range of each of `discs`, or null when one lacks a coordinate. */
	private static function discriminantSpans(discs: Array<QueryNode>): Null<Array<Span>> {
		return [ for (disc in discs) disc.span ?? return null ];
	}

	/** Whether `pairs` tests exactly the `known` discriminants, positionally — the uniform-tuple gate. */
	private static function sameDiscriminants(known: Array<QueryNode>, pairs: Array<EqPair>, source: String): Bool {
		if (pairs.length != known.length) return false;
		for (i => pair in pairs) if (!MemberKinds.sameSource(known[i], pair.disc, source)) return false;
		return true;
	}

	/**
	 * `eachChain`'s recursion, carrying the parent and whether `node` sits in a chain's else-slot. A chain is scanned from its
	 * HEAD — a `chainKinds` node NOT reached as another chain node's else-slot, so an inner rung is never re-reported as its
	 * own head — and only under a PARENT kind `hostAccepts`, null at the root only.
	 */
	private static function walkChains(node: QueryNode, parent: Null<QueryNode>, index: Int, inElseSlot: Bool, walk: ChainWalk): Void {
		final seams: ChainSeams = walk.seams;
		final isChain: Bool = seams.chainKinds.contains(node.kind);
		if (isChain && !inElseSlot && walk.hostAccepts(parent?.kind)) {
			final scanned: Null<ChainScan> = scan(walk.source, node, closesWithWildcard(parent, index, seams), seams, walk.scope);
			if (scanned != null) walk.visit(scanned);
		}
		final guardRuns: Null<GuardRunSeams> = seams.guardRuns;
		if (guardRuns != null && walk.hostAccepts(node.kind)) visitGuardRuns(node, guardRuns, walk);
		final elseSlot: Int = isChain ? BranchChain.ELSE_BRANCH_INDEX : -1;
		for (i in 0...node.children.length) walkChains(node.children[i], node, i, i == elseSlot, walk);
	}

	/**
	 * Hand every guard run among the children of `list` to `walk.visit`. A run is taken whole or not at all, as a chain is: the
	 * guards of a refused one are not tried as a shorter run.
	 */
	private static function visitGuardRuns(list: QueryNode, guardRuns: GuardRunSeams, walk: ChainWalk): Void {
		final kids: Array<QueryNode> = list.children;
		var at: Int = 0;
		while (at < kids.length) {
			final rungs: Array<ChainRung> = guardRungs(kids, at, guardRuns, walk);
			final last: Int = at + rungs.length - 1;
			final scanned: Null<ChainScan> = rungs.length != 0 && closesWithWildcard(list, last, walk.seams)
				? completeScan(kids[at], kids[last], rungs, null, true) : null;
			if (scanned != null && !guardRuns.claimed(kids, at, last, walk.source)) walk.visit(scanned);
			at += rungs.length == 0 ? 1 : rungs.length;
		}
	}

	/** The guards standing one after another from `kids[at]`: else-less conditionals of one discriminant whose bodies all leave. */
	private static function guardRungs(kids: Array<QueryNode>, at: Int, guardRuns: GuardRunSeams, walk: ChainWalk): Array<ChainRung> {
		final rungs: Array<ChainRung> = [];
		for (i in at ... kids.length) {
			final guard: QueryNode = kids[i];
			final isGuard: Bool = walk.seams.chainKinds.contains(guard.kind)
				&& BranchChain.hasThen(guard)
				&& !BranchChain.hasElse(guard)
				&& LeaveScan.leaves(BranchChain.thenOf(guard), guardRuns.leaves);
			final rung: Null<ChainRung> = isGuard ? rungOf(guard, rungs, walk.source, walk.seams, walk.scope) : null;
			if (rung == null) break;
			rungs.push(rung);
		}
		return rungs;
	}

	/**
	 * One rung's condition as a positional list of `(pattern, discriminant)` pairs — the
	 * flattened `andKind` conjunction with every conjunct read as an equality against a
	 * pattern-valid constant — or null when any conjunct fails that shape.
	 */
	private static function conditionPairs(cond: QueryNode, seams: ChainSeams, scope: ChainScope, source: String): Null<Array<EqPair>> {
		final out: Array<EqPair> = [];
		for (conjunct in flattenConjunction(cond, seams)) {
			final pair: Null<EqPair> = eqPair(conjunct, seams, scope, source);
			if (pair == null) return null;
			out.push(pair);
		}
		return out;
	}

	/**
	 * `node`'s operands as a flat left-to-right list, splitting every nested `andKind`
	 * (`a && b && c` parses left-associatively) and stripping `parenKind` wrappers on the
	 * way. A node that is not a conjunction yields itself, so the caller's per-conjunct
	 * shape test is the single place a bad condition is rejected.
	 */
	private static function flattenConjunction(node: QueryNode, seams: ChainSeams): Array<QueryNode> {
		final n: QueryNode = BoolExprShape.unwrapParens(node, seams.parenKind);
		final andKind: Null<String> = seams.andKind;
		return andKind != null && n.kind == andKind && NodeShape.hasBinaryShape(n)
			? flattenConjunction(n.children[0], seams).concat(flattenConjunction(n.children[1], seams)) : [n];
	}

	/**
	 * `node` read as `D == C` (either operand order): the constant's `case`-pattern range
	 * paired with the discriminant node, or null when `node` is not an equality or its
	 * operands are both / neither pattern-valid constants.
	 */
	private static function eqPair(node: QueryNode, seams: ChainSeams, scope: ChainScope, source: String): Null<EqPair> {
		if (node.kind != seams.eqKind || !NodeShape.hasBinaryShape(node)) return null;
		final a: QueryNode = node.children[0];
		final b: QueryNode = node.children[1];
		final aConstant: Null<CasePattern> = patternOf(a, seams, scope, source);
		final bConstant: Null<CasePattern> = patternOf(b, seams, scope, source);
		final neither: Bool = aConstant == null && bConstant == null;
		final aPattern: Null<CasePattern> = neither ? constructorPattern(a, b, false, scope) : aConstant;
		final bPattern: Null<CasePattern> = neither ? constructorPattern(b, a, true, scope) : bConstant;
		return if (aPattern != null && bPattern == null)
			{
				pattern: aPattern.span,
				value: aPattern.value,
				disc: b,
				patternBuiltin: aPattern.builtinEq,
				nullThrows: aPattern.nullThrows
			}
		else if (bPattern != null && aPattern == null)
			{
				pattern: bPattern.span,
				value: bPattern.value,
				disc: a,
				patternBuiltin: bPattern.builtinEq,
				nullThrows: bPattern.nullThrows
			}
		else
			null;
	}

	/**
	 * `node` as a `case` pattern when it is a pattern-valid constant (gate 6 of the type doc): its
	 * source range and its `CaseValueKey` (gate 9), else null. A constant MEMBER's value is read off
	 * every declaration the index resolves it to, and is known only when they all agree.
	 */
	private static function patternOf(node: QueryNode, seams: ChainSeams, scope: ChainScope, source: String): Null<CasePattern> {
		final span: Null<Span> = node.span;
		if (span == null) return null;
		final text: String = spanText(source, span);
		if (seams.stringFold?.literalOf(node, source) != null || seams.litKinds.contains(node.kind)) return {
			span: span,
			value: CaseValueKey.of(node.kind, text, seams.values),
			builtinEq: true,
			nullThrows: false
		};
		final decls: Null<Array<MemberDeclaration>> = constantReferenceDecls(node, seams, scope)
			?? bareConstantDecls(node, span, seams, scope);
		return decls == null ? null : {
			span: span,
			value: agreedValue(decls, seams),
			builtinEq: decls.foreach(d -> selectsBuiltinEq(d, seams)),
			nullThrows: false
		};
	}

	/**
	 * The declarations of `T.M` when `node` is a `T.M` reference the index proves usable as a `case` pattern, else null: a
	 * `fieldAccessKind` over a bare `identKind` receiver whose `T.M` the index resolves to at
	 * least one member declaration, every one of which passes `isPatternConstant`. An empty
	 * resolution means "unknown", never "absent", so it is a rejection too. Every structural
	 * test runs BEFORE the index is demanded, so a chain with no such candidate never
	 * triggers the build.
	 */
	private static function constantReferenceDecls(node: QueryNode, seams: ChainSeams, scope: ChainScope): Null<Array<MemberDeclaration>> {
		final accessKind: Null<String> = seams.fieldAccessKind;
		if (accessKind == null || node.kind != accessKind || node.children.length != 1) return null;
		final memberName: Null<String> = node.name;
		final typeName: Null<String> = node.children[0].name;
		return memberName == null || typeName == null || node.children[0].kind != seams.identKind
			? null : constantMemberDecls(typeName, memberName, seams, scope);
	}

	/**
	 * The declarations `node` binds to when it is a BARE identifier the resolver proves usable as a `case` pattern, else null: an
	 * `identKind` leaf whose occurrence BINDS to a `fieldKinds` declaration
	 * (`TypeResolver.bareFieldOwner`), that declaration's owning type resolving through the
	 * index to members that all pass `isPatternConstant`.
	 *
	 * The binding proof is the whole point, and it is POSITIVE. Written bare, a `case` pattern
	 * that names a static inline field COMPARES against it, while one that names a LOCAL is a
	 * capture variable that matches everything and silently kills every later arm: `case target:`
	 * over a local leaves `pick('a','a')` and `pick('zzz','a')` both returning the first arm,
	 * with nothing louder than a `WUnusedPattern` on the dead `case _`.
	 * A name-keyed lookup cannot tell the two apart: a local SHADOWING a same-named constant
	 * reads identically. Asking what the occurrence binds to answers both at once, and answers
	 * null — a refusal — for every reference the per-file resolver cannot place (an
	 * import-static, an inherited or a cross-file constant), which is the safe direction.
	 *
	 * Structurally cheap first: the leaf test rejects every discriminant before the resolver is
	 * touched, and the resolver runs against `shape.refsCache` in a real lint run, so the walk
	 * is one memoised `Refs.findMulti` per file rather than one per candidate.
	 */
	private static function bareConstantDecls(
		node: QueryNode, span: Span, seams: ChainSeams, scope: ChainScope
	): Null<Array<MemberDeclaration>> {
		if (node.kind != seams.identKind || node.children.length != 0) return null;
		final name: Null<String> = node.name;
		if (name == null) return null;
		final owner: Null<String> = TypeResolver.bareFieldOwner(name, span, scope.root, seams.shape, seams.fieldKinds);
		return owner == null ? null : constantMemberDecls(owner, name, seams, scope);
	}

	/**
	 * The declarations of `T.M` when the index resolves it to at least one, EVERY one of which
	 * `isPatternConstant` accepts; else null. An empty resolution means "unknown", never "absent", so
	 * it is a rejection too. Shared by the qualified and the bare arm so the two spellings of one
	 * constant can never disagree about whether it is a legal pattern.
	 */
	private static function constantMemberDecls(
		typeName: String, memberName: String, seams: ChainSeams, scope: ChainScope
	): Null<Array<MemberDeclaration>> {
		final index: Null<SymbolIndex> = scope.resolveIndex();
		if (index == null) return null;
		final decls: Array<MemberDeclaration> = index.typing.members.memberDeclarationsOf(typeName, memberName);
		return decls.length != 0 && decls.foreach(decl -> isPatternConstant(decl.type, decl.member, seams)) ? decls : null;
	}

	/**
	 * Whether ONE resolved declaration of `T.M` is a compile-time constant the language
	 * accepts in a `case` pattern: an unguarded field that is either an enum-abstract value
	 * (a non-`static` member of an `enumAbstractDeclKind`) or a `static inline` field. The
	 * `inline` modifier is the proof: Haxe refuses it on a non-constant initializer (`Inline
	 * variable initialization must be a constant value`), so an inline field's value is a
	 * constant by construction. A plain `static final` is NOT enough — it may hold anything,
	 * and a non-scalar one (`public static final A:Array<Int> = [1];`) is `Incompatible
	 * pattern` at the case site. A guarded (`#if`) declaration is branch-dependent while the
	 * index is branch-blind.
	 */
	private static function isPatternConstant(type: TypeDeclInfo, member: MemberInfo, seams: ChainSeams): Bool {
		if (member.guarded || !seams.fieldKinds.contains(member.kind)) return false;
		final enumAbstractKind: Null<String> = seams.enumAbstractDeclKind;
		// An enum-abstract VALUE carries no `static` modifier — the hosting type's kind is
		// what makes it a compile-time constant.
		if (enumAbstractKind != null && type.kind == enumAbstractKind && !member.isStatic) return true;
		return member.isStatic && member.isInline;
	}

	/**
	 * Gate 9: whether every rung's patterns have a KNOWN value and no two rungs test the same value tuple.
	 * A tuple is keyed by its values length-prefixed, so no two different tuples can spell one key.
	 */
	private static function distinctValues(rungs: Array<ChainRung>): Bool {
		final seen: Array<String> = [];
		for (rung in rungs) {
			var key: String = '';
			for (value in rung.values) {
				if (value == null) return false;
				key += '${value.length}:$value';
			}
			if (seen.contains(key)) return false;
			seen.push(key);
		}
		return true;
	}

	/**
	 * The `CaseValueKey` every one of `decls` agrees on, or null when one is unknown or two differ: a name the
	 * index resolves to several declarations (one per same-named type) denotes whichever the compiler binds,
	 * so only a value they all share is known.
	 */
	private static function agreedValue(decls: Array<MemberDeclaration>, seams: ChainSeams): Null<String> {
		final values: Array<Null<String>> = decls.map(decl -> CaseValueKey.ofMember(decl.type, decl.member, seams.values));
		final first: Null<String> = values[0];
		return first != null && values.foreach(v -> v == first) ? first : null;
	}

	/**
	 * Gate 10's pattern half: whether a constant declared as `decl` leaves the language's `==` selected. Its
	 * declaring type must overload no `==` and carry no build macro (whose members no index sees), and the
	 * constant's own TYPE must be one that cannot overload — the enum abstract itself for a value, a built-in
	 * type for a `static inline` field: written, or inferred from the literal initializer gate 9 demands.
	 */
	private static function selectsBuiltinEq(decl: MemberDeclaration, seams: ChainSeams): Bool {
		final type: TypeDeclInfo = decl.type;
		if (type.hasBuild || type.members.exists(m -> m.operatorOverloads.contains(seams.eqKind))) return false;
		if (type.kind == seams.enumAbstractDeclKind && !decl.member.isStatic) return true;
		final written: Null<String> = decl.member.typeSource;
		return written == null ? decl.member.initializerKind != null : seams.builtinTypeNames.contains(written);
	}

	/**
	 * Gate 7: whether a chain head standing at `index` among `parent`'s children may close an else-less
	 * chain with an empty `case _:`. The parent must be a statement list (`ElselessHosts`) — a chain that
	 * is a brace-less body could lend its missing `else` to an enclosing `if` once it is a switch — and the
	 * next sibling must not be a conditional-compilation region: `if (n == 1) a(); else if (n == 2) b();
	 * #if js else c(); #end` projects the guarded `else` as that sibling, never as the chain's else-slot.
	 */
	private static function closesWithWildcard(parent: Null<QueryNode>, index: Int, seams: ChainSeams): Bool {
		final hosts: Null<ElselessHosts> = seams.elselessHosts;
		if (hosts == null || parent == null) return false;
		final next: Null<QueryNode> = index + 1 < parent.children.length ? parent.children[index + 1] : null;
		if (next != null && CondRegionScan.isConditionalKind(next.kind, seams.shape)) return false;
		return hosts.anywhere.contains(parent.kind) || (next != null && hosts.beforeAnother.contains(parent.kind));
	}

	/**
	 * The statement lists the statement rule closes an else-less chain in: a function's block body
	 * (`RefShape.blockBodyKind`) anywhere, and every other statement list (`ControlFlowSupport.blockKinds`)
	 * only before another statement, its last one possibly being the list's value.
	 */
	private static function elselessHostsOf(plugin: GrammarPlugin): ElselessHosts {
		final body: Null<String> = plugin.refShape().blockBodyKind;
		return { anywhere: body == null ? [] : [body], beforeAnother: plugin.controlFlowSupport()?.blockKinds() ?? [] };
	}

	/**
	 * The switch for `scan`, a statement or a value as `seams.valued` says, built by the grammar of the discriminants, patterns and
	 * bodies copied from the source,
	 * its wildcard running the else-slot's body or nothing for an else-less chain (gate 7). Null when the grammar builds no
	 * such construct or refuses a part.
	 */
	private static function built(scan: ChainScan, source: String, build: Constructs, seams: ChainSeams): Null<Built> {
		final bodyKind: ConstructKind = seams.valued ? Expression : Statements;
		final subject: Built = groupBuilt(scan.discs, source, build) ?? return null;
		final arms: Array<MatchArm> = [
			for (rung in scan.rungs) {
				patterns: [groupBuilt(rung.patterns, source, build) ?? return null],
				body: copied(rung.body, source, bodyKind, build) ?? return null
			}
		];
		final elseBody: Null<Span> = scan.elseBranch?.span;
		final otherwise: Null<Built> = elseBody == null ? null : copied(elseBody, source, bodyKind, build) ?? return null;
		final named: Array<Built> = nullPatterns(scan, build, seams) ?? return null;
		return build.matching(subject, arms, otherwise, named);
	}

	/** The expressions at `spans` as one operand — a lone one as it stands, several as a tuple. */
	private static function groupBuilt(spans: Array<Span>, source: String, build: Constructs): Null<Built> {
		final parts: Array<Built> = [];
		for (span in spans) {
			final part: Null<Built> = copied(span, source, Expression, build);
			if (part == null) return null;
			parts.push(part);
		}
		return parts.length == 1 ? parts[0] : build.arrayOf(parts);
	}

	/** The trimmed fragment at `span` as a construct of `kind`: a node's own span may reach over the layout after it. */
	private static function copied(span: Span, source: String, kind: ConstructKind, build: Constructs): Null<Built> {
		final text: String = spanText(source, span);
		return build.copied(text, new Span(0, text.length), kind);
	}

	/**
	 * `node` as a `case` pattern when it is an argument-less constructor of the plain enum `tested`, the other operand, is proved to
	 * hold (gate 6d), else null. `expected` tells that `node` is typed against `tested`, as a right operand is.
	 */
	private static function constructorPattern(node: QueryNode, tested: QueryNode, expected: Bool, scope: ChainScope): Null<CasePattern> {
		final span: Span = node.span ?? return null;
		final name: String = node.name ?? return null;
		final slots: CaseSlotTypes = scope.slots() ?? return null;
		final type: SlotType = slots.subjectType(tested) ?? return null;
		return slots.namesConstructor(type, node, expected) ? {
			span: span,
			value: CaseValueKey.ofConstructor(name),
			builtinEq: true,
			nullThrows: !slots.admitsNull(type)
		} : null;
	}

	/**
	 * The discriminant positions whose null the closing arm names (gate 7), in order: those a null throws at in some rung. A lone
	 * discriminant a rung tests for null needs none; in a tuple such a rung constrains the other positions too, so it takes
	 * only some of the nulls.
	 */
	private static function nullSlotsOf(rungs: Array<ChainRung>): Array<Int> {
		final width: Int = rungs[0].patterns.length;
		return width == 1 && rungs.exists(rung -> rung.values[0] == CaseValueKey.NULL_KEY)
			? [] : [ for (at in 0...width) if (rungs.exists(rung -> rung.nullThrows[at])) at ];
	}

	/**
	 * The patterns the closing arm of `scan` names ahead of its wildcard: null for a lone discriminant, and for a tuple one
	 * pattern per position of `nullSlots`, null there and wild elsewhere. Null when the grammar cannot build one.
	 */
	private static function nullPatterns(scan: ChainScan, build: Constructs, seams: ChainSeams): Null<Array<Built>> {
		if (scan.nullSlots.length == 0) return [];
		final absent: Built = build.absent() ?? return null;
		if (scan.discs.length == 1) return [absent];
		final name: String = seams.shape.wildcardPatternName ?? return null;
		final wild: Built = build.reference(name) ?? return null;
		return ([
			for (slot in scan.nullSlots) build.arrayOf([ for (at in 0...scan.discs.length) at == slot ? absent : wild ]) ?? return null
		]: Array<Built>);
	}

	/**
	 * Gate 11: whether a switch in the place of `scan` may drop a null narrowing that code of `tree` reads: one of a discriminant
	 * not proved a local that keeps it (`UnchangedLocal`). The language narrows a named expression alone, so an unnamed one has none.
	 */
	private static function dropsNarrowing(scan: ChainScan, tree: QueryNode, leaves: Null<LeaveSeams>, seams: ChainSeams): Bool {
		final locals: UnchangedLocal = new UnchangedLocal(tree, seams.shape);
		for (at => written in scan.rungs[0].discs) {
			final disc: QueryNode = BoolExprShape.unwrapParens(written, seams.parenKind);
			final name: Null<String> = disc.name;
			if (name != null && !locals.survivesCalls(disc) && readsNarrowed(scan, at, name, tree, leaves, seams)) return true;
		}
		return false;
	}

	/**
	 * Whether code names the discriminant `name`, at position `at` of `scan`, where the chain narrowed it: in the branch of a rung
	 * testing it against a constant, in the else-slot behind a lone null test, or past the chain when every branch a null takes
	 * leaves or fills the discriminant.
	 */
	private static function readsNarrowed(
		scan: ChainScan, at: Int, name: String, tree: QueryNode, leaves: Null<LeaveSeams>, seams: ChainSeams
	): Bool {
		final names: QueryNode -> Bool = MemberKinds.subtreeContainsName.bind(_, name);
		final onNull: Array<ChainRung> = scan.rungs.filter(rung -> rung.values[at] == CaseValueKey.NULL_KEY);
		if (scan.rungs.exists(rung -> !onNull.contains(rung) && names(rung.branch))) return true;
		final elseBranch: Null<QueryNode> = scan.elseBranch;
		// Beside other conditions a null test lets some nulls past, so the else-slot takes one too.
		final nullTaken: Bool = scan.discs.length == 1 && onNull.length != 0;
		if (nullTaken && elseBranch != null && names(elseBranch)) return true;
		if (!nullTaken && (elseBranch == null || !mayLeave(elseBranch, leaves))) return false;
		return onNull.foreach(rung -> mayLeave(rung.branch, leaves) || names(rung.branch))
			&& namedFrom(BinderScan.enclosingFunctionSubtree(tree, scan.span.from, seams.shape), scan.span.to, name);
	}

	/** Whether code of `node` standing at or after the offset `from` names `name`. */
	private static function namedFrom(node: QueryNode, from: Int, name: String): Bool {
		final span: Null<Span> = node.span;
		return span != null && span.from >= from
			? MemberKinds.subtreeContainsName(node, name)
			: node.children.exists(namedFrom.bind(_, from, name));
	}

}
