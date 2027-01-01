package anyparse.query;

import anyparse.query.BooleanLogic.BooleanLogicSupport;
import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.ControlFlow.ControlFlowSupport;
import anyparse.query.LexicalRegions.LexDirective;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.NamingPolicy.NamingSupport;
import anyparse.query.Pattern.KindEquivalence;
import anyparse.query.StringFold.StringFoldSupport;
import anyparse.query.TokenSpans.TokenSpan;
import anyparse.runtime.Input;
import anyparse.runtime.Span;

/**
 * Plugin-declared contract for `apq refs`. The walker reads these slots and never inspects
 * grammar-specific node types.
 *
 * `identKind` is the `QueryNode.kind` value the plugin produces for a bare identifier
 * reference (`'IdentExpr'` for Haxe). Each such node contributes its `name` slot as a
 * candidate reference.
 *
 * `declHostKinds` is the set of kinds whose own `name` slot is a binding declaration —
 * variables, functions, parameters, types. The walker emits each as a `decl` hit, and
 * decl-host detection takes precedence over identifier detection when a kind is in both sets.
 *
 * `scopeKinds` is the set of kinds that introduce a fresh lexical scope (function body,
 * block, for-loop, class body, …). The walker pushes a frame on entering one and pops on
 * exit; declarations inside it shadow same-named bindings in enclosing frames. A kind can be
 * a scope-introducer, a decl-host and an ident at once — the three roles are orthogonal.
 *
 * `writeParentKinds` is the set of kinds whose FIRST POSITIONAL CHILD, when an `identKind`
 * node, is a write target rather than a read; the walker reclassifies that child's hit from
 * `Read` to `Write`. The first-positional-child rule is sufficient for assign-style ctors in
 * curly-brace grammars (`Assign(left, right)`, `AddAssign(left, right)`), where the LHS is
 * the binding being modified. A nested LHS shape (`FieldAccess`, `IndexAccess`,
 * paren-wrapped) deliberately does NOT reclassify its inner identifiers, which is what the
 * semantics say: `arr[i] = v` reads `arr` and `i` and writes `arr[i]`; `obj.x = 1` reads
 * `obj` and writes `obj.x`. A compound assignment (`x += 1`) classifies as `Write` alone —
 * `RefKind` carries one classification per hit, and the read-then-write reading folds into
 * the `--writes` query intent.
 *
 * `selfScopeDeclKinds` is the set of scope-introducer kinds whose own `name` slot binds into
 * THEIR OWN frame — the iterator-on-the-scope-node pattern (Haxe `for (i in xs) …`). Such a
 * kind emits a `Decl` hit like `declHostKinds`, but the binding is visible only INSIDE the
 * construct: a read of `i` after the loop does not resolve to it. A kind here must also
 * appear in `scopeKinds` (the walker self-declares only where it pushes a frame) and must NOT
 * appear in `declHostKinds` (the two bind into different frames). Catch-clause and
 * lambda-parameter bindings are NOT covered: they sit on transparent typedef-structs carrying
 * no runtime span, so no correct per-clause / per-param binding span is derivable here.
 *
 * A class, not a structure typedef: as one it outgrew the JVM constructor-argument limit
 * (`unit.JvmStructureWidthTest`). The six slots above are its constructor's arguments.
 */
@:nullSafety(Strict) final class RefShape {

	public final identKind: String;
	public final declHostKinds: Array<String>;
	public final scopeKinds: Array<String>;
	public final writeParentKinds: Array<String>;
	public final selfScopeDeclKinds: Array<String>;

	/**
	 * Module-level kinds that declare a VALUE binding — Haxe's top-level `var` / `function` (4.2+)
	 * and the inner form of the `final` spelling. A member operation asks THIS, never
	 * `declHostKinds`, when its question is "does this module bind that NAME to a value": that
	 * vocabulary names every TYPE-declaration kind, and a module-level type does not shadow a
	 * value. A module-level TYPE is inert here in every spelling: with `enum abstract Colour { var
	 * File = 3; }` and a reader module declaring `class File`, `function pick(): Colour return
	 * File;` still yields the enum value, so refusing that file would lose a correct rewrite.
	 *
	 * A module-level VALUE does shadow, in both spellings: `var same: Colour` and `final same:
	 * Colour` each beat the expected type. The `final` one is why `VarForm` is listed rather than
	 * `FinalDecl` — Haxe projects it as `FinalDecl(VarForm same …)` with the name one level down,
	 * while a `final class` projects as `FinalDecl(ClassForm …)` through the SAME wrapper. The
	 * inner kind draws the value/type line the outer one erases, and it is NOT a member of
	 * `declHostKinds` — the two vocabularies overlap, neither contains the other.
	 *
	 * REQUIRED, unlike most of what follows. An optional entry would need a fallback, and the only
	 * candidate — `declHostKinds` — is wrong in BOTH directions: it refuses every module-level type
	 * and it misses `VarForm`, so an un-audited grammar would inherit the exact wrong-rewrite hole
	 * this entry exists to close. A default nobody can state correctly belongs at the producer.
	 */
	public var moduleValueDeclKinds: Array<String>;

	/**
	 * Kinds that open a scope frame for their OWN body while hosting no declaration of their own — a
	 * `switch` arm (Haxe `CaseBranch` / `DefaultBranch`). A local declared inside one dies at the arm's
	 * end, so the arm needs a frame of its own AND must stop the enclosing frame from adopting its
	 * declarations; without both, the first arm's local shadows the field it was named after and every
	 * sibling arm's same-named binding. A `case` pattern capture binds into
	 * the same frame: `Refs` declares it there itself (`CaptureIndex`).
	 *
	 * Deliberately separate from `scopeKinds`: that vocabulary is read by a dozen checks as "lexical
	 * container of a declaration", which an arm is not. It is also NOT the same as the branch-aware
	 * `CondBranch`, whose declarations stay visible past `#end` — an arm's do not, and `Refs` treats the
	 * two asymmetrically for exactly that reason. Optional; unset leaves arm bodies in their enclosing
	 * frame, as before this field existed.
	 */
	public var branchScopeKinds: Null<Array<String>>;

	/**
	 * Scope kinds whose declarations take effect only from their own position in the source
	 * onward, instead of for the whole frame — a function body, a block, a `switch` arm. A
	 * reference that PRECEDES such a declaration binds to whatever was in effect there, which
	 * for most languages is what the compiler does with a local: it is not hoisted.
	 *
	 * A TYPE body must NOT be listed. Members ARE forward-visible there — a method may read a
	 * field declared below it and the compiler binds it — so a type frame stays hoisting.
	 *
	 * The field names the NON-hoisting set rather than the hoisting one so that leaving it
	 * unset is the pre-existing all-hoisting behaviour, and no grammar that has not been
	 * audited changes. Naming the hoisting set would default to "nothing hoists", silently
	 * un-resolving every forward reference to a type member in every other grammar — a
	 * default that breaks by omission rather than by commission.
	 *
	 * Keyed by kind, not by which vocabulary declared the kind: an entry of `branchScopeKinds`
	 * belongs here too when the construct is a statement list. Optional; unset hoists
	 * everything, as before this field existed.
	 *
	 * KNOWN GAP, deliberately left open. A declaration written as the BRACE-LESS body of an
	 * `if` / `while` / `do` / `try` (and of an `else` — see `OrphanElseStmt`) still binds into
	 * the enclosing frame, where the compiler scopes it to the construct. Wrong, and harmless:
	 * such a declaration is dead by construction — it IS the whole body, so
	 * nothing can read it — and the construct does not occur in real Haxe source.
	 *
	 * Both mechanisms that would close it cost more than the defect. Listing the constructs in `scopeKinds`
	 * widens a vocabulary a dozen checks read as "lexical container of a declaration", and merges the two
	 * arms of `if (c) var a = 1; else var a = 2;` into one frame. Capping the body slot inside `Refs` was
	 * built, and every site it fired on was WRONG — a real braced `untyped { … }` block
	 * (`UntypedBlockStmt`, absent from `scopeKinds`) had its declarations split one frame apart, and a
	 * multi-statement `#if` region in a body slot took the whole region as the body, because the plain tree
	 * folds every branch into ONE `Conditional` with no branch boundary to take the first statement of. The
	 * second has no fix at this layer; it needs the branch-aware projection, whose reachability from
	 * `Refs.find` on the `rename` / `CrossRename` / CLI paths is unestablished.
	 */
	public var positionScopedKinds: Null<Array<String>>;

	/**
	 * Type-declaration kinds whose DATA members are static WITHOUT carrying the modifier —
	 * Haxe's `abstract` and `enum abstract`, where an instance variable is not merely unusual
	 * but rejected by the compiler (`Cannot declare member variable in abstract`), so every
	 * value an `enum abstract` lists is a static one. Only DATA members are covered
	 * (`RefactorSupport.DATA_FIELD_KINDS`); an abstract's METHODS may be either, and there the
	 * modifier still decides.
	 *
	 * Read by the member operations to pick the STATIC resolution path — qualified `Type.member`
	 * accesses across the scope — instead of the instance one, which looks for a receiver bound
	 * to a value of the type and therefore finds nothing for a type used as a namespace.
	 * Optional; unset means the modifier alone decides, as before this field existed.
	 */
	public var implicitStaticFieldHostKinds: Null<Array<String>>;

	/**
	 * Whether an identifier whose initial is UPPER-CASE can never BIND in a `case` pattern.
	 * Haxe rejects one outright (`pattern variables must be lower-case or with `var ` prefix`),
	 * so `case RED:` is a reference to a constant and never a capture. Reading it as a capture
	 * is what refused every rename of an `enum abstract` value that its own type spells in a
	 * `switch` — the idiomatic shape. A leading `_` does NOT count as upper-case initial:
	 * `case _Upper:` binds, and Haxe accepts it.
	 * Optional; unset treats every pattern identifier as a possible binding, as before this
	 * field existed.
	 */
	public var upperInitialNeverCaptures: Null<Bool>;

	/**
	 * Run-scoped reference-resolution cache. A caching plugin wrapper attaches its
	 * per-run `RefsCache` here so `Refs.find` resolves against a memoized full-file
	 * index instead of walking the tree per query. Optional — a bare grammar shape
	 * leaves it unset and `Refs.find` walks directly, byte-identical behavior.
	 */
	public var refsCache: Null<RefsCache>;

	/**
	 * Node kinds whose SUBTREE is a REIFICATION — source the surrounding program treats as data
	 * rather than as code it runs (Haxe's `macro { … }` / `macro …`, surfaced as `MacroExpr`).
	 * Optional — a grammar with no reification leaves it unset (treated as empty). Two jobs, and
	 * every check that touches such a subtree needs one of them:
	 *
	 *  - REFERENCE ANALYSIS cannot see inside. A binding declared there may be used by a splice
	 *    from anywhere, invisible to a source scan, so `unused-local` and its kin must not flag it.
	 *  - A REWRITE inside changes the tree the program BUILDS, not the behaviour of the file it sits
	 *    in — and the two are not the same edit. `macro switch x { case A | B: … }` reifies its
	 *    label as ONE `EBinop(OpOr, …)` value while `case A, B:` reifies as TWO, and
	 *    `default:` reifies as `ESwitch.edef` where `case _:` becomes another entry of `cases`. So a
	 *    source-equivalent respelling silently hands a macro different data, with nothing rejecting
	 *    the result. A finding there is also un-actionable even report-only: the reader cannot act
	 *    on it without changing what the macro emits.
	 *
	 * A check with a plain recursive walk stops at the kind (`if (opaqueKinds.contains(node.kind))
	 * return;` — `redundant-case-body`, `empty-case-arm`, `unused-case-binder`,
	 * `collapse-nested-switch`, `case-pattern-separator`); one whose collector is not a plain walk
	 * drops the findings instead, through `ReificationScan.withoutQuoted`. Same kind set, same intent.
	 *
	 * Not to be confused with `parenOpaqueSubtreeKinds`, which carries this kind AND `Plain` — the
	 * case-pattern wrapper the case rules must still process.
	 */
	public var opaqueKinds: Null<Array<String>>;

	/**
	 * The FIXED type the value of each quotation kind has, fully qualified — Haxe's `macro …` is a
	 * `haxe.macro.Expr`, `macro : T` a `haxe.macro.Expr.ComplexType`, `macro class { … }` a
	 * `haxe.macro.Expr.TypeDefinition`, whatever is quoted. A kind of `opaqueKinds` absent here has no
	 * type a reader may rely on. `explicit-type` reads it to type a `macro` function's returns, where
	 * the display oracle is blind. Optional; unset means no quotation is typed.
	 */
	public var quotationTypes: Null<Map<String, String>>;

	/**
	 * Node kinds whose text is a MODULE PATH rather than a reference to any binding — Haxe's
	 * `PackageDecl` and `ImportDecl`. A word-boundary occurrence of an identifier inside one names
	 * a package segment or a type in a dotted path; it cannot be a use of a local or a member, and
	 * no rename of one can affect it. A completeness gate that counts such an occurrence as an
	 * unattributed reference refuses correct renames outright — a field named after its own package
	 * (`package touches;` beside `var touches`) or after a package another import traverses.
	 * Optional; unset leaves those spans in the scan, as before this field existed.
	 */
	public var modulePathKinds: Null<Array<String>>;

	/** Kinds that each add one decision point to a function's cyclomatic complexity. */
	public var branchKinds: Null<Array<String>>;

	/**
	 * Function-declaration kinds — each is a measured cyclomatic-complexity unit;
	 * branch counting stops at a nested one (it is measured on its own).
	 */
	public var functionKinds: Null<Array<String>>;

	/**
	 * Binary-operator kinds for which identical operands are suspicious — the
	 * `identical-operands` check flags `a == a` / `a != a` / `a < a` / `a && a` and
	 * the like. Optional; a grammar that leaves it unset makes the check a no-op.
	 */
	public var comparisonKinds: Null<Array<String>>;

	/**
	 * The assignment node kind — the `self-assignment` check flags a bare-identifier
	 * assignment to itself (`x = x`). Optional; unset makes the check a no-op.
	 */
	public var assignKind: Null<String>;

	/**
	 * The `+=` compound-assignment node kind (Haxe `AddAssign`) — the
	 * `join-string-append` check folds a run of consecutive `x += e;` statements on
	 * the same target (optionally preceded by one plain `x = e0;`, `assignKind`) into
	 * a single `x += e1 + e2 + …;`. Optional; unset makes the check a no-op.
	 */
	public var addAssignKind: Null<String>;

	/**
	 * The function-call node kind — lets the `identical-operands` check EXCLUDE an
	 * operand that contains a call (so `g() == g()`, whose two calls may differ, is
	 * not flagged). Optional.
	 *
	 * SEAM: `redundant-parens` reads it (with `arrayLiteralKind` / `newExprKind`) as
	 * a SPLICING host — see `spliceSensitiveExprKinds`.
	 */
	public var callKind: Null<String>;

	/**
	 * The switch case-branch node kind — the `duplicate-case` check flags a second
	 * unguarded branch whose pattern source repeats an earlier one. Optional; unset
	 * makes the check a no-op.
	 */
	public var caseBranchKind: Null<String>;

	/**
	 * The `switch` arm whose LABEL is raw text and whose children are its body statements alone (Haxe
	 * `CondSpliceCase`: `#if a case 1, 2: #else case 1: #end body`). An arm like any other for control flow and
	 * scope (`ShapeVocab.switchArmKinds`), kept apart from `caseBranchKind` because no pattern can be read or
	 * rewritten there: it is never provably a catch-all, may match null, and may bind or write any name its bytes
	 * spell. Optional; unset for a grammar whose every label is a node.
	 */
	public var rawLabelCaseKind: Null<String>;

	/**
	 * The OR-PATTERN node kind (Haxe `BitOr` — `case A | B:` projects as ONE case
	 * pattern whose direct child is this, a 3+ chain nesting left-associatively) — the
	 * `case-pattern-separator` check normalises a case label's TOP-LEVEL alternatives
	 * to one separator, this or the multi-pattern comma. Optional; unset makes the
	 * check a no-op.
	 */
	public var orPatternKind: Null<String>;

	/**
	 * The parenthesized-expression node kind — the `redundant-parens` check flags a
	 * redundant double wrap (`((e))`), and `prefer-ternary-expression` counts it as a
	 * delimited slot (a grouping paren bounds its child on both sides). Optional; unset
	 * makes `redundant-parens` a no-op and drops that one slot from
	 * `prefer-ternary-expression`.
	 */
	public var parenKind: Null<String>;

	/**
	 * How to SPELL a grouping node — the pair `ParenGuard` writes around a spliced
	 * fragment whose parse the splice would otherwise change (`apq rewrite`'s captured
	 * metavariable landing in an operator context). `parenKind` says what such a node
	 * looks like once parsed; this says what to type to get one, which no kind name can
	 * answer. Optional, and read only together with `parenKind`: a grammar declaring
	 * either alone leaves the splice raw, exactly as before the guard existed.
	 */
	public var parenDelimiters: Null<{ open: String, close: String }>;

	/**
	 * The token that, ending an expression, ends it for good: the language continues no operator, member access, call or
	 * index after it, though this grammar's parser reads the continuation (Haxe `}` — a block, a `switch`, a braced `if` /
	 * `try` / loop or function body). `ParenGuard` gives a splice ending with it that something continues the pair the
	 * compiler needs. Optional; unset means every expression may be continued.
	 */
	public var exprEndingCloser: Null<String>;

	/**
	 * The boolean-literal node kind — lets the `constant-condition` check
	 * recognise a literal `true` / `false` used as a condition. Optional; unset
	 * makes the check a no-op.
	 */
	public var boolLitKind: Null<String>;

	/**
	 * The nominal name of the NON-NULLABLE boolean type (Haxe `Bool`). Its ONE job is to
	 * read a function's declared return type as a proof that the function's returned
	 * expression is a non-null boolean — the proof `RefactorSupport.provablyBoolOperand`
	 * cannot supply from a node kind, and the seam behind
	 * `RefactorSupport.declaresNonNullBool`.
	 *
	 * The match is on the WHOLE printed return type after trimming, deliberately: `Bool`
	 * admits, and `Null<Bool>`, `Dynamic`, `Any` and a missing annotation all refuse,
	 * without this seam needing to know what any of those mean. A name-suffix or
	 * substring match would admit `Null<Bool>`, which is exactly the case the proof does
	 * not cover.
	 *
	 * Optional; unset makes every consumer fall back to its kind-only proof.
	 */
	public var nonNullBoolTypeName: Null<String>;

	/**
	 * Conditional node kinds whose `children[0]` is the condition — the
	 * `constant-condition` check flags a `boolLitKind` condition here (`if (true)`
	 * / `if (false)`: a branch always or never taken). Loops are intentionally
	 * excluded (`while (true)` is an idiomatic infinite loop). Optional; unset
	 * makes the check a no-op.
	 */
	public var branchConditionKinds: Null<Array<String>>;

	/**
	 * The statement-scope empty-statement node kind — a stray `;` inside a body.
	 * The `empty-statement` check flags every one and its `--fix` deletes it.
	 * Optional; unset makes the check ignore statement-scope strays.
	 */
	public var emptyStmtKind: Null<String>;

	/**
	 * The statement terminator (Haxe `;`). A conditional-compilation region
	 * (`conditionalMemberKind`) in statement position may end unterminated
	 * (`else #if d b() #else c() #end;`), and then the terminator after its closer belongs to the
	 * region although its PARENT's span owns it; `RegionTerminator` reads it so a fix moving the
	 * region carries it along. Optional; unset makes every region own nothing past its span.
	 */
	public var statementTerminator: Null<String>;

	/**
	 * The member-scope empty-statement node kind — a stray `;` after a class
	 * member (e.g. `function f():Void {};`). Flagged by the same `empty-statement`
	 * check alongside `emptyStmtKind`. Optional; unset makes the check ignore
	 * member-scope strays.
	 */
	public var emptyMemberKind: Null<String>;

	/**
	 * Statement-position local declaration kinds — a plain local `var` / `final`
	 * (not params, `for` iterators, `catch` vars, or class fields). Used by
	 * reference-analysis checks to tell a local binding from a field: `unused-local`
	 * indexes these as deletable declarations, and `self-assignment` flags `x = x`
	 * only when `x` resolves to one (a field's `x = x` may invoke a property setter,
	 * so it is left alone). Optional — unset makes both treat it as empty.
	 */
	public var localDeclKinds: Null<Array<String>>;

	/**
	 * EXPRESSION-position local declaration kinds — the same local `var` / `final`
	 * bindings when they parse as expressions rather than statements (Haxe:
	 * `VarExpr` / `FinalExpr`, e.g. under a metadata wrapper
	 * `@:nullSafety(Off) var x = …` or inside a macro quotation). A scope- or
	 * collision-scan that walks `localDeclKinds` must usually also recognise
	 * these (reaching through the wrapper) or it under-counts declared names —
	 * `guard-continue`'s shadowing gate is the motivating consumer. Optional —
	 * unset treats the set as empty.
	 */
	public var localDeclExprKinds: Null<Array<String>>;

	/**
	 * STATIC local declaration kinds — a local binding whose storage outlives the call
	 * (Haxe 4.3: `static var x = …` / `static final x = …` inside a function body,
	 * `StaticVarStmt` / `StaticFinalStmt`). It binds its name in the enclosing function
	 * exactly like a plain local, so every SHADOW scan must see it; it is NOT in
	 * `localDeclKinds` because the consumers of that set reason about per-call storage
	 * (dead stores, init-at-declaration, type inference on a fresh slot). Optional —
	 * unset treats the set as empty.
	 */
	public var staticLocalDeclKinds: Null<Array<String>>;

	/**
	 * Statement-position `if` kinds — the `redundant-else-after-return` check flags
	 * an `else` on one of these whose then-branch always exits. Expression-position
	 * `if` (`var x = if (c) a else b`) is excluded: its `else` is required. Optional;
	 * unset makes the check a no-op.
	 */
	public var ifStatementKinds: Null<Array<String>>;

	/**
	 * EXPRESSION-position `if` kinds (Haxe `IfExpr`) — the same `if` when it parses as a
	 * VALUE rather than a statement (`var x = if (c) a else b`, `return if (c) a else b`,
	 * `f(if (c) a else b)`), children `[cond, then, else]` exactly like the statement
	 * form. Disjoint from `ifStatementKinds` by construction, and kept apart because the
	 * two positions differ in what a rewrite may emit: a value-position chain has to stay
	 * exhaustive, a statement chain need not.
	 *
	 * Consumers: `prefer-ternary-expression` rewrites a 2-branch one into a ternary;
	 * `prefer-switch-expression` walks a right-nested chain of these (and of
	 * `ternaryKind`) and rewrites it to a switch expression.
	 *
	 * The kind proves the node YIELDS a value; it does NOT prove the surrounding slot
	 * tolerates an expression of `?:` precedence. An `if`-expression is self-delimiting —
	 * `a || if (c) x else y` groups as `a || (…)` — so a check that rewrites one INTO a
	 * ternary (`prefer-ternary-expression`) must still gate on the parent slot
	 * (`delimitedAllChildKinds` / `delimitedTailChildKinds`), or it silently re-associates.
	 * Optional; unset leaves the if-expression shape unmatched for those checks (a bare
	 * `ternaryKind` chain still converts to a switch).
	 */
	public var ifExpressionKinds: Null<Array<String>>;

	/**
	 * STATEMENT-position `try` / `catch` kinds (Haxe `TryCatchStmt`, plus the bare-body
	 * `TryCatchStmtBare`) — `children[0]` is the try body, every following child a
	 * `catchClauseKind`. The `prefer-try-expression-assignment` / `-return` checks collapse
	 * one whose body and every catch body is a single assignment / valued `return` into a
	 * try-EXPRESSION; `prefer-try-expression-assignment` additionally reads it (with
	 * `tryExpressionKinds`) to know when it is INSIDE a handled region. Optional; unset
	 * makes both checks a no-op.
	 */
	public var tryStatementKinds: Null<Array<String>>;

	/**
	 * EXPRESSION-position `try` kinds (Haxe `TryExpr`) — the value form the
	 * `prefer-try-expression-*` checks PRODUCE.
	 *
	 * NOT inert when unset: `prefer-try-expression-assignment` folds it into the ancestor
	 * set that tells it whether a declaration + `try` pair sits inside an enclosing handled
	 * region, which is what licenses dropping the declaration's initializer. Leaving it
	 * unset for a grammar that HAS a try-expression silently weakens that soundness gate;
	 * `TryExpressionShape` also reads it to know which emitted value needs parentheses so a
	 * following `catch` cannot re-parent onto it. Optional only for a grammar with no
	 * expression-position `try` at all.
	 */
	public var tryExpressionKinds: Null<Array<String>>;

	/**
	 * Equality-operator kinds — the `comparison-to-boolean` check flags a comparison
	 * against a boolean literal (`x == true` / `x != false`). Optional; unset makes the
	 * check a no-op.
	 */
	public var equalityKinds: Null<Array<String>>;

	/**
	 * The null-safe field-access node kind (`a?.b`) — lets `comparison-to-boolean` SKIP an
	 * operand reached through `?.`, whose value may be `Null<Bool>`, so the `== true` is
	 * load-bearing under strict null-safety rather than redundant. Optional.
	 */
	public var nullSafeAccessKind: Null<String>;

	/**
	 * The logical-not node kind — the `double-negation` check flags `!!x` (a `notKind`
	 * node directly wrapping another). Optional; unset makes the check a no-op.
	 */
	public var notKind: Null<String>;

	/**
	 * The statement-block node kind — lets `collapsible-if` unwrap a single-statement
	 * `{ … }` then-branch to reach a nested `if`. Optional; unset means only a brace-free
	 * nested `if` is collapsed.
	 */
	public var blockStmtKind: Null<String>;

	/**
	 * Condition node kinds that bind no tighter than `&&` on their RIGHT side — every operator looser than `&&`, plus the ones
	 * that bind tight on the left but take a whole expression on the right (Haxe `->`, `in`, `=>`), plus the conditions that
	 * are no operator and either end in a whole expression or let no operator follow (`if … else …`, `switch`) — so they
	 * need parentheses when merged — `collapsible-if` wraps an outer/inner condition of one of these (`||`, ternary, assignment; NOT
	 * `??`, which binds tighter than `&&`) so `if (a || c) if (b)` collapses to `if ((a || c) && b)`, not the
	 * mis-precedenced `if (a || c && b)`. Optional.
	 */
	public var andLowerPrecedenceKinds: Null<Array<String>>;

	/**
	 * The logical-and operator text — the joiner `collapsible-if` emits between the two
	 * merged conditions. Optional; unset disables the `collapsible-if` autofix.
	 */
	public var andOperatorText: Null<String>;

	/**
	 * The ternary / conditional-expression node kind (`cond ? a : b`) — the
	 * `prefer-null-coalescing` check rewrites a null-guarding ternary to `??`.
	 * Optional; unset makes the check a no-op.
	 */
	public var ternaryKind: Null<String>;

	/**
	 * Parent kinds in which a value-position chain may be rewritten to a switch
	 * EXPRESSION — the positions where a multi-line `switch { … }` reads at least as
	 * well as the chain it replaces (Haxe: a `return`, a local / member initializer, an
	 * assignment r-value). Deliberately a WHITELIST rather than "any expression
	 * position": a switch spliced into a call argument parses but reads worse than the
	 * ternary it replaced. The `prefer-switch-expression` check requires a chain head's
	 * PARENT kind to be one of these. Optional; unset makes that check a no-op. Two Haxe
	 * hosts are deliberately NOT listed yet and are follow-ups: a static member
	 * initializer (`StaticVarStmt`) and a compound-assignment r-value.
	 */
	public var switchExpressionHostKinds: Null<Array<String>>;

	/**
	 * Parent kinds in which a value-position conditional chain may be rewritten to an
	 * if-EXPRESSION chain (`if (c1) v1 else if (c2) v2 else v3`) — the positions where the
	 * multi-line if-chain reads at least as well as the nested ternary it replaces (Haxe: a
	 * `return`, a local / member initializer, an assignment r-value, an arrow-lambda body, a
	 * `switch` ARM's value).
	 * A SUPERSET of `switchExpressionHostKinds`, which lists the same value hosts for the
	 * heavier `switch` rewrite; the lambda bodies and the arms are added here because a
	 * comparator written as an if-chain, and a ladder in an arm, are the established shapes
	 * while a `switch` in either slot is not.
	 *
	 * An ARM kind listed here is reached THROUGH the grammar's expression-statement wrapper:
	 * `prefer-if-expression-chain` treats `exprStatementKind` as transparent when its parent is
	 * a `caseBranchKind` / `defaultBranchKind`, and only there — a bare expression statement in
	 * an ordinary block keeps its own kind and is no host.
	 *
	 * Deliberately a WHITELIST rather than "any expression position", for the same reason the
	 * switch seam is one: an if-chain spliced into a call argument or into a construct's own
	 * `(` … `)` condition slot parses (an `if`-expression is a legal expression atom
	 * everywhere a ternary is, and its else-arm is parsed at the same precedence, so no
	 * position re-associates) but reads WORSE than the ternary it replaced. The
	 * `prefer-if-expression-chain` check requires a chain head's PARENT kind to be one of
	 * these. Optional; unset makes that check a no-op.
	 */
	public var ifExpressionChainHostKinds: Null<Array<String>>;

	/**
	 * The null-literal node kind (`null`) — lets `prefer-null-coalescing`
	 * recognise the `… != null` / `… == null` guard. Optional.
	 */
	public var nullLiteralKind: Null<String>;

	/**
	 * The equality (`==`) operator kind — `prefer-null-coalescing` needs to tell
	 * `==` from `!=` to know which branch holds the guarded value. Optional.
	 */
	public var eqKind: Null<String>;

	/**
	 * The inequality (`!=`) operator kind — the `!=`-form counterpart of `eqKind`
	 * for `prefer-null-coalescing`. Optional.
	 */
	public var notEqKind: Null<String>;

	/**
	 * The logical-AND (`&&`) node kind — its two operands are `children[0]` /
	 * `children[1]`. The condition-simplification autofixes (`dead-null-guard`,
	 * `unnecessary-null-check`, `redundant-is-check`) drop an always-TRUE conjunct
	 * from one of these (`Y && true` ≡ `Y`). Optional; unset disables the `&&`-drop
	 * shape of those fixes.
	 */
	public var logicalAndKind: Null<String>;

	/**
	 * The logical-OR (`||`) node kind — the `||`-counterpart of `logicalAndKind`.
	 * The same autofixes drop an always-FALSE disjunct from one of these
	 * (`Y || false` ≡ `Y`). Optional; unset disables the `||`-drop shape.
	 */
	public var logicalOrKind: Null<String>;

	/**
	 * The `new T(...)` node kind — `prefer-array-literal` / `prefer-map-literal`
	 * recognise a `new Array()` / `new Map()` replaceable by the `[]` literal. The
	 * node's `name` is the constructed type; its children are the type parameters
	 * FOLLOWED BY the constructor arguments (`new Array<Int>((1))` projects as
	 * `NewExpr Array (Named Int) (ParenExpr …)`), so a consumer that cares about one
	 * group must tell them apart by kind. Optional; unset makes both checks a no-op.
	 *
	 * SEAM: `redundant-parens` reads it (with `callKind` / `arrayLiteralKind`) as a
	 * SPLICING host — see `spliceSensitiveExprKinds`.
	 */
	public var newExprKind: Null<String>;

	/**
	 * The field-access node kind (`a.b`) — lets `prefer-interpolation` recognise the
	 * `Std.string(...)` call it rewrites to string interpolation. Optional; unset makes
	 * the check a no-op.
	 */
	public var fieldAccessKind: Null<String>;

	/**
	 * The anonymous function-literal expression kind (`function(args) { … }`) —
	 * `prefer-arrow-callback` flags one in call-argument position and rewrites it
	 * to an arrow lambda. Optional; unset makes the check a no-op.
	 */
	public var fnExprKind: Null<String>;

	/**
	 * The NAMED function-literal expression kind (`function name(args) { … }` in value
	 * position — Haxe's `NamedFnExpr`). It is a function VALUE like `fnExprKind`, but it
	 * also BINDS its own name inside its body, which is why the two are separate seams: a
	 * check that replaces the whole literal by something else (`redundant-lambda-wrapper`)
	 * must refuse this one, while a check that only asks "is this a nested function scope"
	 * must accept it.
	 *
	 * It exists because nothing else in this shape names it, and `lambdaKinds` deliberately does not list
	 * it: a named literal is not interchangeable with a lambda, because eta-reducing it is a two-site
	 * rewrite and the name may be the only binding a self-recursive body has. The projection itself draws
	 * no such line — `function nn(a) …` projects as `NamedFnExpr nn (Required a) (BlockBody …)`, the name
	 * on the node's own `name` slot and the parameter at `children[0]`, exactly like every anonymous
	 * spelling. Read it through `ShapeVocab.nestedFunctionKinds`, never on its own. Optional — a
	 * grammar with no named function literal leaves it unset.
	 */
	public var namedFnExprKind: Null<String>;

	/**
	 * Node kinds that are TYPE annotations, never argument expressions — a `new T<…>`
	 * type argument, a function literal's return-type hint (`Named` / `Anon` /
	 * function-type forms). `prefer-arrow-callback` excludes them when indexing call
	 * arguments and uses them to spot a literal's return hint. Optional; unset makes
	 * that check a no-op.
	 *
	 * SEAM: `Refs` reads it as "this subtree declares no VALUE binding". An anonymous-structure
	 * type spells its field labels on the very ctors a parameter or a class field uses
	 * (`{p:Int}` projects as `Anon(Required p)`), so without the gate every such annotation
	 * declares its labels into the surrounding frame — the class frame for a field annotation,
	 * poisoning every method of the type. A kind listed here must therefore host no real
	 * binding — `ApqRefsTest.testEveryTypeAnnotationKindIsAGrammarTypeVariant` checks that, since
	 * the invariant is stronger than what the other consumers need and would otherwise be prose.
	 * References inside one are still reported: a metadata argument on an anon field
	 * (`{ @:m(foo) var f:Int; }`) is a genuine identifier read.
	 *
	 * The gate is on EMISSION and on the enclosing frame's pre-collect, not on frame creation: a
	 * scope opened INSIDE such a subtree would still prime itself, so a read there could carry a
	 * `bindingSpan` naming a span that no `[decl]` row reports. Harmless (resolution is correct and
	 * `rename` refuses the shape) and unreachable in the Haxe grammar, where no `scopeKinds` ctor
	 * occurs under a type.
	 */
	public var typeAnnotationKinds: Null<Array<String>>;

	/**
	 * The force-unwrap field-access node kind (`a!.b`) — same child shape as
	 * `fieldAccessKind` (the receiver is `children[0]`); `null-dereference` flags
	 * one whose receiver is provably null by flow. Optional.
	 */
	public var forceFieldAccessKind: Null<String>;

	/**
	 * The index-access node kind (`a[i]`) — the receiver is `children[0]`, the
	 * index expression the second child; `null-dereference` flags one whose
	 * receiver is provably null by flow. Optional.
	 */
	public var indexAccessKind: Null<String>;

	/**
	 * Mutable statement-position local declaration kinds — a plain local `var`
	 * (NOT `final`, params, `for` iterators, `catch` vars, or class fields). The
	 * `prefer-final` check flags one never reassigned in its scope and rewrites it
	 * to `final`. A subset of `localDeclKinds`, which also lists the already-`final`
	 * form. Optional — unset makes the check a no-op.
	 */
	public var mutableLocalDeclKinds: Null<Array<String>>;

	/**
	 * The value-returning `return` statement kind (`return e;`) — the
	 * `prefer-ternary-return` check collapses an `if (c) return a;` immediately
	 * followed by a `return b;` into `return c ? a : b;`. A value-less `return;`
	 * is a distinct kind and is excluded (it has no ternary value). Optional;
	 * unset makes the check a no-op.
	 */
	public var returnStatementKind: Null<String>;

	/**
	 * The `return` in EXPRESSION position (Haxe `ReturnExpr`, the child of an expression-bodied function), the twin of
	 * `returnStatementKind` — the two together are the value returns a body ends on. Optional.
	 */
	public var returnExpressionKind: Null<String>;

	/**
	 * Conditional kinds whose condition is `children[0]` (`if` / `while`) — the
	 * `assignment-in-condition` check looks at that child for an `assignKind` node
	 * (`if (a = b)`). Optional; unset (with `conditionLastChildKinds`) → no-op.
	 *
	 * SEAM: `redundant-parens` reads the same slot as a DELIMITED position — the
	 * construct writes its own `(` `)` around the condition, so a `parenKind` node
	 * there is a second, redundant pair. A kind belongs here only if its condition
	 * really is bracketed by the construct and really is `children[0]`.
	 */
	public var conditionFirstChildKinds: Null<Array<String>>;

	/**
	 * Conditional kinds whose condition is the LAST child (`do … while`) — the
	 * `assignment-in-condition` check looks at that child for an `assignKind` node.
	 * Separate from `conditionFirstChildKinds` because the condition position differs
	 * per construct. Optional.
	 *
	 * SEAM: read by `redundant-parens` as a delimited position too — see
	 * `conditionFirstChildKinds`.
	 */
	public var conditionLastChildKinds: Null<Array<String>>;

	/**
	 * The parenthesized arrow-lambda kind (`() -> body`) — the `prefer-bind` check
	 * rewrites a `() -> f(a, b)` (a single wrapped `callKind`, no parameters) to
	 * `f.bind(a, b)`. Optional; unset makes the check a no-op.
	 */
	public var parenLambdaKind: Null<String>;

	/**
	 * The `for` statement kind — the `redundant-map-iter-key` check flags a key-value
	 * loop that discards its key (`for (_ => v in m)`), reading the iterator variable
	 * from the node name. Optional; unset makes the check a no-op.
	 */
	public var forStmtKind: Null<String>;

	/**
	 * Function-parameter node kinds (Haxe `Required` / `Optional` / `Rest`) — the
	 * `unused-parameter` check inspects a function's direct children of these kinds.
	 * Optional; unset makes the check a no-op.
	 */
	public var paramKinds: Null<Array<String>>;

	/**
	 * Supertype-clause node kinds (`extends` / `implements`) — the
	 * `unused-parameter` check treats a function whose PARENT carries one of these
	 * as a contract candidate (an override / interface implementation, whose
	 * signature is fixed elsewhere) and skips its parameters. Optional.
	 */
	public var supertypeClauseKinds: Null<Array<String>>;

	/**
	 * The `extends` clause kind alone (Haxe `ExtendsClause`), one member of `supertypeClauseKinds` — a check asking whether
	 * a class has a superclass at all reads this one. Optional.
	 */
	public var extendsClauseKind: Null<String>;

	/**
	 * The `implements` clause kind alone (Haxe `ImplementsClause`), one member of `supertypeClauseKinds` — a check asking
	 * which interfaces a class promises reads this one. Optional.
	 */
	public var implementsClauseKind: Null<String>;

	/**
	 * The body-less function marker kind (Haxe `NoBody`, for an interface / abstract
	 * method declaration) — the `unused-parameter` check skips a function carrying
	 * one, having no body to reference its parameters in. Optional.
	 */
	public var noBodyKind: Null<String>;

	/**
	 * The catch-clause node kind (Haxe `CatchClause`, carrying the exception
	 * variable as its `name` and the handler block as its last child) — the
	 * `swallowed-exception` check inspects each one. Optional; unset makes the check
	 * a no-op.
	 */
	public var catchClauseKind: Null<String>;

	/**
	 * Deliberate control-exit node kinds (Haxe `ThrowStmt` / `ThrowExpr` /
	 * `ReturnStmt` / `VoidReturnStmt`) — the `swallowed-exception` check treats a
	 * catch body containing one as deliberate escalation / recovery (a rethrow
	 * or a fallback return), not a silent swallow, and skips it. TWO MORE
	 * consumers ask a soundness question of the same set, so its COMPLETENESS
	 * is load-bearing here, not only its usefulness as an exemption:
	 * `RefactorSupport.guardReachedIntact` asks whether a constructor can exit
	 * before a statement it is about to move code past, and
	 * `RefactorSupport.ctorPrefixUnconditional` asks whether a constructor
	 * statement is reached at all — a kind missing from this set makes EITHER
	 * one accept a hoist across an early exit, silently. Both therefore refuse
	 * outright when the set is unset, since an empty set would turn their
	 * subtree scan into a no-op that accepts every early return. Optional;
	 * unset disables the swallowed-exception exemption.
	 */
	public var controlExitKinds: Null<Array<String>>;

	/**
	 * Literal-expression node kinds usable verbatim as a switch `case` pattern
	 * (int / float / bool / null; interpolation-free strings are matched via
	 * `stringFoldSupport` instead) — the `prefer-switch` check needs to tell
	 * a comparison against a constant (convertible to `case <lit>:`) from one against
	 * an arbitrary expression. Optional; unset makes the check a no-op.
	 */
	public var caseLiteralKinds: Null<Array<String>>;

	/**
	 * The delimiters a switch over a TUPLE of discriminants writes around its subject
	 * and around each `case` pattern (Haxe `[` / `]` — `switch [a, b] { case [X, Y]: … }`).
	 * Both switch checks read them to convert a rung condition that is a
	 * `logicalAndKind` conjunction of equalities over SEVERAL discriminants; with one
	 * discriminant no delimiter is written and the field is not consulted. Optional;
	 * unset means the grammar offers no tuple form and both checks stay on the
	 * single-discriminant shape.
	 */
	public var tuplePatternDelimiters: Null<{ open: String, close: String }>;

	/**
	 * Declaration kinds whose members require an explicit visibility modifier — a
	 * class / abstract (NOT an interface, whose members are implicitly public, nor
	 * an enum abstract, whose values are). The `missing-visibility` check scans each
	 * one's members. Optional; unset makes the check a no-op.
	 */
	public var visibilityContainerKinds: Null<Array<String>>;

	/**
	 * Class / abstract member-host kinds (Haxe `VarMember` / `FinalMember` /
	 * `FnMember` / `FinalModifiedMember`) — a modifier run attaches to one of these.
	 * The `missing-visibility` and `modifier-order` checks tell a member from the
	 * modifier siblings that precede it; `explicit-type` splits them into fields
	 * (`fieldDeclKinds`) and the rest (functions). Optional.
	 */
	public var memberDeclKinds: Null<Array<String>>;

	/**
	 * The visibility-modifier sibling kinds (Haxe `Public` / `Private`) — the
	 * `missing-visibility` check treats a member-host preceded by none of these in
	 * its modifier run as lacking explicit visibility. Optional; unset → no-op.
	 */
	public var visibilityModifierKinds: Null<Array<String>>;

	/**
	 * The canonical modifier order — a modifier's rank is its index here. The
	 * `modifier-order` check flags a member's run of these whose ranks are not
	 * non-decreasing (`override` → `public` / `private` → `static` → `inline` →
	 * `final`). The trailing `Final` entry (`finalModifierRankKind`) ranks a method's
	 * `final` keyword, which the grammar folds into `finalModifierMemberKind` rather
	 * than emitting as a sibling modifier node. Modifiers absent from the list carry
	 * no documented order and are ignored. Optional; unset makes the check a no-op.
	 */
	public var modifierOrderKinds: Null<Array<String>>;

	/**
	 * EVERY node kind the grammar projects as a leading modifier sibling before a
	 * declaration — a membership SET, and a DIFFERENT question from `modifierOrderKinds`,
	 * which is a ranking. A modifier the language documents no canonical position for is
	 * absent from the ranking by design and still precedes the declaration it modifies, so
	 * a walk that derives "is this sibling a modifier?" from the ranking plus the named
	 * single-modifier seams stops at it and reads the declaration as un-modified and
	 * un-annotated. Haxe's `overload` and `abstract` were exactly that: `@:keep overload
	 * function f` read as carrying no annotation and `unused-private --fix` deleted it.
	 *
	 * `CheckScan.modifierKinds` returns this when set. Unset, it falls back to assembling
	 * the ranked and named seams — the historical answer, and a SUBSET of this one.
	 * Optional.
	 */
	public var modifierKinds: Null<Array<String>>;

	/**
	 * The field member-host kinds (Haxe `VarMember` / `FinalMember`) — the subset of
	 * `memberDeclKinds` that declare a value, checked by `explicit-type` for a type
	 * annotation. The remaining `memberDeclKinds` are the function hosts whose
	 * parameters and return type it checks. Optional; unset → no-op.
	 */
	public var fieldDeclKinds: Null<Array<String>>;

	/**
	 * The function-body marker kinds (Haxe `BlockBody` / `ExprBody` / `NoBody`) — `explicit-type`
	 * treats a function child that is neither a parameter (`paramKinds`) nor one of these as the
	 * return type, so a function with no such child has no explicit return type. Optional.
	 *
	 * MUST BE DISJOINT from `functionKinds`: a grammar listing one kind in both makes
	 * "is this node a function?" and "is this node a function's body?" answerable YES at once, and a
	 * consumer deriving the function boundary from "carries a body child" then reads a conditional
	 * BODY as a nested function with no return type of its own.
	 */
	public var functionBodyKinds: Null<Array<String>>;

	/**
	 * The declaration kinds whose block body (`blockBodyKind`) the grammar's writer lays out from the body's own text and its
	 * indentation alone, reading nothing around it, while the text around it reads of the body only that it is a non-empty
	 * block over several lines. `UntouchedBodies` then keeps the bodies an edit did not reach instead of printing them again.
	 * Optional: a grammar that cannot promise both leaves it unset, and every edit re-emits the whole file.
	 */
	public var selfLaidBodyHostKinds: Null<Array<String>>;

	/**
	 * The subset of `functionBodyKinds` whose SINGLE child IS the expression the function
	 * evaluates to (Haxe `ExprBody`, the wrapper around `function f() return e` and
	 * `function f() { … }`'s expression-bodied sibling). A block body is deliberately NOT
	 * one of these: its value is a statement list, and a check that unwraps to reach "the
	 * body expression" must keep refusing it.
	 *
	 * `redundant-lambda-wrapper` reads it to look through the wrapper the `function` spelling
	 * of a lambda is REQUIRED to carry — `function(v) return f(v)` projects as
	 * `FnExpr(param, ExprBody(ReturnExpr(Call)))`, so a consumer demanding the body BE the
	 * call can never fire on it while the identical arrow `(v) -> f(v)` does. Unset degrades
	 * to that refusal, never to a wrong accept.
	 */
	public var expressionBodyKinds: Null<Array<String>>;

	/**
	 * The enum-abstract declaration kind (Haxe `EnumAbstractDecl`) — `explicit-type`
	 * exempts its value members from the field type-annotation rule, their type being
	 * the abstract's underlying type. Optional.
	 */
	public var enumAbstractDeclKind: Null<String>;

	/**
	 * The clause of an abstract declaration converting a value of another type into it implicitly (Haxe `from T`,
	 * `FromClause`): with `abstractToClauseKind`, the edges of the cast graph `AbstractCasts` reads. Optional; unset reads
	 * every abstract's casts as unknown.
	 */
	public var abstractFromClauseKind: Null<String>;

	/**
	 * The clause of an abstract declaration converting a value of it into another type implicitly (Haxe `to T`,
	 * `ToClause`): with `abstractFromClauseKind`, the edges of the cast graph `AbstractCasts` reads. Optional; unset reads
	 * every abstract's casts as unknown.
	 */
	public var abstractToClauseKind: Null<String>;

	/**
	 * The type annotations under which an abstract's `from` / `to` clauses allow a further abstract cast (Haxe `@:coreType`,
	 * `@:transitive`; `tUnification.ml`, `get_abstract_context`): through any other abstract's clause, the type at the far
	 * end must unify with no abstract cast of its own. Optional; unset makes no abstract transitive.
	 */
	public var transitiveCastTypeMetaNames: Null<Array<String>>;

	/**
	 * The type annotation of an abstract whose casts the compiler picks by its type arguments (Haxe `@:multiType`, `Map`;
	 * a static extension on one is bound by a cast, not by unification): the cast graph does not model one. Optional.
	 */
	public var typeSelectedAbstractMetaName: Null<String>;

	/**
	 * The paths of the abstracts the compiler unifies by hand rather than by their clauses (`tUnification.ml`, Haxe 4.3.7:
	 * `Void`, `EnumValue`, `Class`, `Enum`, `haxe.NotVoid`, `haxe.FlatEnum`, `haxe.Function`, `haxe.Constructible`): a
	 * unification one of them takes part in is not decided by the cast graph. Optional; unset lists none.
	 */
	public var handUnifiedAbstractPaths: Null<Array<String>>;

	/**
	 * The ANNOTATION name that turns an ordinary abstract declaration into an enum
	 * abstract (Haxe's deprecated `@:enum abstract` spelling, still legal). Such a
	 * declaration projects as the PLAIN abstract kind with the annotation as a preceding
	 * SIBLING, so `enumAbstractDeclKind` alone does not recognise it and a consumer
	 * reasoning about enum-abstract VALUES would fold them. Optional — unset means the
	 * grammar has only the dedicated kind.
	 */
	public var enumAbstractMetaName: Null<String>;

	/**
	 * The underlying type NAMES whose enum-abstract values the language fills in when a value is written
	 * WITHOUT an initializer: a `counting` one gives such a value the previous value plus one (the first
	 * value `0`), a `naming` one gives it the value's own name. Haxe: `Int` / `UInt` count and `String`
	 * names. The count follows the PREVIOUS value, not the largest — under
	 * `enum abstract E(Int) { var A = 5; var B = 1; var C; }`, `C` is `2` — and a `Float` underlying
	 * refuses a value with no initializer at all (`Value required`).
	 *
	 * `prefer-switch` reads it to know what an uninitialized value EQUALS, which is what decides whether two
	 * `case` patterns it would emit denote one value. Optional; unset leaves every uninitialized value
	 * unknown, so a chain testing one is refused rather than proved distinct.
	 */
	public var enumAbstractImplicitValues: Null<{ counting: Array<String>, naming: Array<String> }>;

	/**
	 * The sigil(s) a metadata name is written with — Haxe `@:` for a compiler annotation and `@`
	 * for a user one. A name slot holding one of these followed by an identifier path is a
	 * metadata NAME: a compile-time symbol, not a binding and not a reference to one.
	 *
	 * Read by `CondQuery` so `apq cond --names` counts a metadata name. Without it that census
	 * was incoherent WITHIN one construct: `@:access(pkg.Other)` under a `#if` contributed
	 * `IdentExpr pkg` and `FieldAccess Other` — its ARGUMENT — while the annotation deciding what
	 * those two mean contributed nothing, and `@:native('x')` contributed nothing at all. The
	 * sigil is the grammar's, not the reader's: an identifier-shape test rejects a leading `@` and
	 * cannot tell a metadata name from a diagnostic message. Optional; unset keeps a metadata name
	 * out of every symbol listing, as before this field existed.
	 */
	public var metadataNamePrefixes: Null<Array<String>>;

	/**
	 * The paren-less annotation kind (Haxe `Meta`, `@:name`) — the form a flag-like annotation (`@:isVar`, a configured
	 * exclusion) takes; never the verbatim catch-all (Haxe `PlainMeta`). The annotation kinds as a whole are
	 * `MetaShape.metaKinds`. Optional.
	 */
	public var bareMetaKind: Null<String>;

	/**
	 * The ANNOTATION name a declaration carries to OVERLOAD an operator — Haxe `@:op`, whose
	 * single argument is the overloaded form written with placeholder operands (`@:op(A + B)`,
	 * `@:op(!A)`). `SymbolIndexBuilder` records the KIND that argument projects as, on every
	 * member carrying the annotation (`SymbolIndex.MemberInfo.operatorOverloads`), so a check asks
	 * the question with the very node kind it is already holding — no operator SYMBOL is spelled
	 * anywhere, and the two forms that share one symbol (`A - B` and `-A`) are told apart by the
	 * grammar rather than by a text rule.
	 *
	 * That is what lets a check ask whether the operator it is about to rewrite is the built-in
	 * one or a type overload of it. Unset makes `OperatorSelection` inert, so every consumer keeps
	 * the pre-seam behaviour of assuming the built-in operator.
	 */
	public var operatorOverloadMetaName: Null<String>;

	/**
	 * The annotation that lets an operator overload (`operatorOverloadMetaName`) take its two operands in either order — Haxe
	 * `@:commutative`: when the operands do not fit its parameters as written, the compiler tries them swapped
	 * (`operators.ml`, `find_abstract_binop_overload`). Unset: `OperatorOverloads` cannot tell whether a candidate whose
	 * operands do not fit as written is tried swapped, and decides nothing past it.
	 */
	public var commutativeOperatorMetaName: Null<String>;

	/**
	 * The annotation NAME that adds a further SIGNATURE to a function (Haxe `@:overload`): a call
	 * may select that signature, and its return type, instead of the written one. Recorded as
	 * `SymbolIndex.MemberInfo.hasOverloadMeta`, so a reader of a member's written return type can
	 * tell when it is not the only candidate. Unset means the grammar has no such annotation.
	 */
	public var signatureOverloadMetaName: Null<String>;

	/**
	 * The modifier kind that declares a member as one of several same-named OVERLOADS (Haxe
	 * `overload`). Recorded as `SymbolIndex.MemberInfo.isOverload`: a reference to such a member
	 * names no single function, so it cannot be taken as a value. Unset means the grammar has none.
	 */
	public var overloadModifierKind: Null<String>;

	/**
	 * The annotation name that makes a function GENERIC — compiled once per type argument, so it
	 * has no single function value to close over (Haxe `@:generic`: `Cannot create closure on
	 * generic function`). Read off `SymbolIndex.MemberInfo.metaNames`. Unset means none.
	 */
	public var genericFunctionMetaName: Null<String>;

	/**
	 * The ANNOTATION names that make a member COMPILER-DISPATCHED — one the compiler selects and
	 * calls by the STATIC TYPE of its operands rather than by a written call: Haxe `@:from`, `@:op`,
	 * `@:arrayAccess` and `@:resolve`. Every such member's parameter type IS the dispatch key, so a
	 * rewrite that narrows one changes which expressions in the whole program select it, at sites
	 * that name neither the member nor its type.
	 *
	 * A superset of `execution.implicitConversionMetaName`, and deliberately a separate seam: that one answers
	 * what a TYPE does to a value crossing into it, this one what a MEMBER's signature is load-bearing
	 * for. Unset makes every member read as ordinarily called.
	 */
	public var dispatchedMemberMetaNames: Null<Array<String>>;

	/**
	 * The metadata tags whose presence on a TYPE declaration means a MACRO generates that type's
	 * member set (Haxe `@:build`, `@:autoBuild`, `@:genericBuild`) — the question a rule must ask
	 * before it acts on the members the declaration happens to hold, since the builder's are not
	 * in the text. `unused-private --fix` asks it through the leading-run walk
	 * (`AnnotatedDeclScan.typeStartsAny`) before deleting a private member: a generated member may
	 * be that private's only reference.
	 *
	 * The SAME list `MemberWriteScan.carriesBuildMacro` reads off a module's metadata nodes, so every
	 * consumer asks the grammar instead of spelling a Haxe tag inside a check — two answers to one
	 * question is how `@:genericBuild` stayed missing from one of them.
	 * `@:autoBuild` is in the list for the conservative reason the file-scoped answer keeps it: it builds
	 * SUBTYPES rather than the declaration carrying it, so counting it here at worst keeps a dead
	 * private. Optional; unset → no declaration reads as macro-built, which is the right default
	 * for a grammar that has no build macros.
	 */
	public var typeBuildMacroMetaNames: Null<Array<String>>;

	/**
	 * The metadata tag that PINS a declaration and its members against removal (Haxe `@:keep`, which
	 * exempts the type from dead-code elimination and keeps every member reachable by name through
	 * reflection). `unused-private --fix` refuses to delete a private member of a type carrying it —
	 * the finding is still reported. Optional; unset → no declaration is pinned.
	 */
	public var retainedDeclMetaName: Null<String>;

	/**
	 * The metadata tag that EXPORTS a declaration under its name to code outside the program (Haxe `@:expose`, which
	 * publishes a type or a field to the host's JavaScript), so a reader no project scan and no compile sees may reach it.
	 * `unused-enum-abstract-value` weighs no value it or its type carries. Optional; unset → no declaration is exported.
	 */
	public var exportedDeclMetaName: Null<String>;

	/**
	 * The metadata tag that declares a type is emitted as a PLAIN NATIVE type for the host
	 * platform rather than as a runtime object of the language's own model (Haxe `@:nativeGen`,
	 * which is what makes a `cs` / `java` class usable directly by foreign code — the Unity
	 * MonoBehaviour idiom). The question it answers for a check is not "how is this stored" but
	 * "who can reach these members": a type carrying it exists PRECISELY so that code outside
	 * the compilation — a C# script, a serializer, an editor inspector — holds it and reads and
	 * writes its fields. That consumer is invisible to every scan here AND to the project's own
	 * compiler oracle, so a rewrite it would break fails SILENTLY, where a Haxe consumer's would
	 * fail loudly.
	 *
	 * `inline-constant` is the one caller: the value of an inlined constant is baked into every read site,
	 * so a foreign write to the field it leaves behind stops being observed. What scopes this to `inline`
	 * alone: changing `var` to `final`, or to `var(default, null)`, emits the same C# on a `@:nativeGen`
	 * class, so no gate is warranted there; the detail is recorded on `InlineConstant`. Optional; unset →
	 * no declaration is foreign-facing, the right default for a grammar with no native-interop annotation.
	 */
	public var nativeInteropDeclMetaName: Null<String>;

	/**
	 * The metadata tag that makes a type a target's REPLACEMENT for a standard-library core type (Haxe
	 * `@:coreApi`), whose member shape the compiler pins against a declaration in its own std path — one
	 * no report or resolution scope holds. A rewrite changing a member's property access, visibility or
	 * static-ness in such a module cannot be proved safe and is declined
	 * (`MemberWriteScan.coreApiPinsMemberShape`). Optional; unset → no type is a core replacement.
	 */
	public var coreTypeReplacementMetaName: Null<String>;

	/**
	 * The metadata tags whose presence on a TYPE declaration means a macro generates the members of
	 * that type's DESCENDANTS rather than its own (Haxe `@:autoBuild`, which runs on every subclass
	 * and every implementor). A subset of `typeBuildMacroMetaNames`, and the line an INDEX has to
	 * draw where a file-scoped text scan does not: a per-type flag is read while climbing a chain
	 * UPWARD, so "a macro rewrote MY members" and "a macro rewrote my descendants' members" have to
	 * be two flags or the climb answers the wrong one. `SymbolIndexBuilder` derives both from these
	 * two lists — the own-ward set being `typeBuildMacroMetaNames` minus this one — so a tag added
	 * to the union and to nothing else lands on the own-ward side, which can only make a consumer
	 * more conservative. Optional; unset means every build-macro tag is own-ward.
	 */
	public var descendantBuildMacroMetaNames: Null<Array<String>>;

	/**
	 * The metadata tag that makes a type's members reachable at RUNTIME BY NAME through reflected
	 * type information (Haxe `@:rtti`, which emits the `haxe.rtti.Rtti` description a serializer
	 * reads back). A DIFFERENT question from `retainedDeclMetaName`, and the two are easy to fold
	 * together because both end in "leave this member alone": retention says a declaration must
	 * survive dead-code elimination, this says its member NAMES are data some consumer looks up. So
	 * a rewrite that keeps the member and merely changes its name, its storage or where its value
	 * lives is unsound here and sound there. `inline-constant` and `static-constant` decline such a
	 * type's fields; `TypeTraits.transitivelyCarriesRtti` propagates it down a hierarchy for the
	 * naming autofix. Optional; unset → no declaration is reflected.
	 */
	public var reflectedDeclMetaName: Null<String>;

	/**
	 * The metadata tag by which a declaration TAKES access to another type's private members (Haxe
	 * `@:access(pkg.Type)`), naming that type in its arguments. Privacy waivers are DIRECTED, and this
	 * is the reaching-IN half: the carrier gets to read what the named type keeps private, so a scan
	 * asking which files legitimately touch a private member reads the names out of it.
	 * `SymbolIndexBuilder` collects them per file into `FileInfo.accessGrants`.
	 *
	 * The opposite direction — a declaration handing its OWN privates to another type (Haxe
	 * `@:allow`) — is deliberately NOT seamed here yet. It is a different question with a different
	 * consumer shape: its arguments are unenumerable, so its ONE reader
	 * (`RefactorSupport.carriesAllowGrant`, which `Naming` and `privateMemberScanIsSound` both call
	 * since they drifted apart in what a hit meant) only asks whether it is PRESENT, and reaching it
	 * means threading a `RefShape` through predicates called once per member. Optional; unset → a
	 * declaration takes no access it does not already have.
	 */
	public var takesPrivateAccessMetaName: Null<String>;

	/**
	 * The metadata tag that WAIVES every privacy check inside the expression it annotates (Haxe `@:privateAccess`). It names no
	 * type, so the only questions a scan can ask of a file are whether it carries the tag and whether it then spells a member's
	 * name — `RawSourceScan.waiverFilesOf` reads the first out of the source text, so a declarations-only parse and an unparsed file
	 * answer it too. Optional; unset → no expression waives privacy.
	 */
	public var waivesPrivacyMetaName: Null<String>;

	/**
	 * The metadata tag that makes a wrapper type FORWARD member access to the type it wraps (Haxe
	 * `@:forward` on an abstract, which republishes the underlying type's members as the wrapper's
	 * own). A member reached on such a type is declared by neither the wrapper nor anything the
	 * wrapper's own body holds, so a resolution index has to follow the underlying type instead of
	 * answering "not declared". Optional; unset → a declaration forwards nothing.
	 */
	public var forwardingDeclMetaName: Null<String>;

	/**
	 * The metadata tag that turns a type's FIELDS into its constructor's parameters (Haxe
	 * `@:structInit`, which lets the type be built from an object literal, every initialized `final`
	 * field becoming an OPTIONAL argument). The field declarations are then part of a signature every
	 * construction site is written against, so moving one off the instance deletes an argument — a
	 * question neither retention nor reflection asks, and the third gate `static-constant` needs.
	 * Optional; unset → a field declaration is part of no constructor signature.
	 */
	public var implicitConstructorDeclMetaName: Null<String>;

	/**
	 * How the grammar SPELLS an enum-abstract declaration — the emission seam
	 * `prefer-enum-abstract`'s autofix writes through when it converts a constant-only
	 * class into one. Unset (the default for every grammar that does not fill it) leaves
	 * that check report-only, exactly as it was before the fix existed; the DETECTOR reads
	 * none of this.
	 */
	public var enumAbstractSyntax: Null<EnumAbstractSyntax>;

	/**
	 * The type-declaration kinds whose NAME the compiler erases — no runtime lookup, serializer or
	 * class-name read can ever see it (Haxe `typedef`, `abstract`, `enum abstract`). The positive list
	 * `naming`'s compiler-verified cross-file rename arm admits types from: a class, an interface or an
	 * enum keeps its name at run time (`Type.getClassName`, `Type.resolveClass`, serialized data), where
	 * a rename changes behaviour no typecheck sees. Optional; unset admits no type.
	 */
	public var compileTimeTypeDeclKinds: Null<Array<String>>;

	/**
	 * The underlying types of an enum abstract whose IMPLICIT values do not depend on the value's name
	 * (Haxe `Int`: an implicit value is the previous one plus one). An implicit `String` value IS the
	 * name, so renaming the value changes it. The cross-file rename arm admits a value written without
	 * an initializer only over one of these. Optional; unset admits only explicitly-valued values.
	 */
	public var indexValuedEnumAbstractUnderlyings: Null<Array<String>>;

	/**
	 * Type metadata that changes how the compiler treats a declaration and that no tool, macro or runtime
	 * resolves by the type's NAME (Haxe `@:forward`, `@:nullSafety`, `@:enum`, …). Every OTHER metadata on a
	 * type refuses `naming`'s cross-file rename arm. Optional; unset makes every metadata refuse.
	 */
	public var nameInertTypeMetaNames: Null<Array<String>>;

	/**
	 * The grammar's raw dynamic-type name (Haxe `Dynamic`) — the `avoid-dynamic`
	 * check flags a whole-word occurrence of it in a declared type position (field,
	 * parameter, return, type argument, or annotated local). A typed abstraction whose
	 * name merely starts with it (`DynamicAccess`) is excluded by the whole-word match;
	 * the sanctioned top type (`Any`) is a different name and never flagged. Optional;
	 * unset makes the `avoid-dynamic` check a no-op.
	 */
	public var rawDynamicTypeName: Null<String>;

	/**
	 * The value-less `return` statement kind (Haxe `VoidReturnStmt`) — the
	 * `redundant-void-return` check flags one that is the last statement of a
	 * function body, where falling off the end is equivalent. Distinct from the
	 * value-returning `returnStatementKind`. Optional; unset makes the check a no-op.
	 */
	public var voidReturnKind: Null<String>;

	/**
	 * Mutable field member-host kinds (Haxe `VarMember`) — a class `var` field, the
	 * subset of `fieldDeclKinds` excluding the already-`final` `FinalMember`. The
	 * `prefer-final-field` check flags one whose initializer is never reassigned and
	 * rewrites `var` to `final`. Optional; unset makes the check a no-op.
	 */
	public var mutableFieldDeclKinds: Null<Array<String>>;

	/**
	 * The visibility keyword whose insertion preserves behaviour — the language's
	 * default member visibility (Haxe `private`). The `missing-visibility` check
	 * inserts it to fix a member lacking explicit visibility; a grammar whose default
	 * cannot be safely auto-inserted leaves it unset (report-only). Optional.
	 */
	public var defaultVisibilityModifierText: Null<String>;

	/**
	 * The `override` modifier kind (Haxe `Override`) — the `missing-visibility`
	 * autofix skips inserting a default visibility on an overriding member, whose
	 * effective visibility is inherited from the supertype (forcing `private` on an
	 * override of a public method would lower visibility below the superclass — a
	 * compile error). Optional; unset disables that exemption.
	 */
	public var overrideModifierKind: Null<String>;

	/**
	 * The `dynamic` modifier kind (Haxe `Dynamic`) — a function carrying it is a
	 * reassignable callback slot whose signature external assigners rely on. The
	 * `unused-parameter` check skips such a function wholesale: an unreferenced
	 * parameter in its (often trivial / no-op) body is by design, not dead code,
	 * and removing it would break every external assignment. Optional; unset does
	 * not exempt dynamic functions.
	 */
	public var dynamicModifierKind: Null<String>;

	/**
	 * The extern-modifier node kind (Haxe `Extern`) that, as a preceding sibling of a
	 * visibility container, marks the members implicitly public. The
	 * `missing-visibility` autofix must not insert `private` there — it would lower an
	 * externally-public member to private. Optional; unset disables the exemption.
	 */
	public var externModifierKind: Null<String>;

	/**
	 * Meta names on a visibility container that make its members public by default
	 * (Haxe `@:publicFields`). Like an extern class, such a container's members are
	 * implicitly public, so the `missing-visibility` autofix leaves them report-only
	 * rather than forcing `private`. Optional; unset → empty (no such meta).
	 */
	public var publicDefaultMetaNames: Null<Array<String>>;

	/**
	 * Operand kinds whose value may be null or whose non-nullness the analyzer
	 * cannot prove without a typechecker — `comparison-to-boolean` skips a
	 * comparison whose non-literal operand subtree reaches any of these, since
	 * `expr == true` on a `Null<Bool>` is load-bearing under strict null-safety.
	 * (Haxe: `Call`, `FieldAccess`, `SafeFieldAccess`.) The veto is about UNKNOWN
	 * nullability, so that check's two `SymbolIndex`-backed arms override it for
	 * the one operand each RESOLVES — a field access whose member is declared
	 * plain `Bool`, a method call annotated to return one. Optional; unset falls
	 * back to the legacy `nullSafeAccessKind`-only skip.
	 */
	public var nullableOperandKinds: Null<Array<String>>;

	/**
	 * Numeric-literal node kinds (`IntLit` / `FloatLit` / `HexLit`) — the
	 * `magic-number` check flags one used in executable code (inside a
	 * `functionKinds` unit) whose value is not in the small exempt set.
	 * Optional; a grammar that leaves it unset makes the check a no-op.
	 */
	public var numericLiteralKinds: Null<Array<String>>;

	/**
	 * Nested-function kinds (local `function` declarations) that fold into their
	 * enclosing measured function for the `complexity` check instead of being
	 * measured as separate units. Prevents a block from evading the metric by
	 * being wrapped in a local function. Unset -> every `functionKinds` entry is an
	 * independent unit. NOT subtracted by the other checks that read `functionKinds`.
	 */
	public var localFunctionKinds: Null<Array<String>>;

	/**
	 * Function-declaration kinds that are `inline` BY KIND rather than by a modifier
	 * sibling — Haxe's local `inline function` (`LocalInlineFnStmt`), which the grammar
	 * gives its own ctor instead of a `Inline` + `LocalFnStmt` pair. A check that must
	 * know whether a body is spliced into its call sites (`prefer-safe-nav-comparison`,
	 * whose rewrite would drop the narrowing an inlined boolean guard grants its
	 * callers) reads this alongside `inlineModifierKind`. Optional — a grammar whose
	 * inline-ness is always a modifier leaves it unset.
	 */
	public var inlineFunctionKinds: Null<Array<String>>;

	/**
	 * Lambda / anonymous-function kinds — expression-position function values
	 * (`x -> …`, `(a, b) -> …`, `function(…) { … }`).
	 * The call-graph layer registers each as an anonymous function node (a `Contains`
	 * edge from its enclosing function) and a `Ref` edge when passed as a call argument.
	 * Unset → lambdas are invisible to the call graph.
	 *
	 * SEAM: `prefer-local-function` reads it alongside `fnExprKind` as the set of literals whose
	 * binding to a local it may hoist into a local function declaration.
	 */
	public var lambdaKinds: Null<Array<String>>;

	/**
	 * Object-literal field kind — a numeric literal that is the DIRECT value of such
	 * a field (`{ value: 30 }`) is declarative DATA, not logic, so `magic-number`
	 * exempts it. A computed field value (`{ value: 30 * k }`) keeps the literal
	 * under the operator node (not the field), so it stays flagged. Unset → no
	 * object-field exemption.
	 */
	public var objectFieldKind: Null<String>;

	/**
	 * Kinds INSIDE an `opaqueKinds` reification subtree that RE-OPEN normal
	 * reference resolution: macro interpolation — `${…}` (`DollarBlockExpr`) and
	 * `$v{…}`/`$i{…}`/`$p{…}` (`DollarReifExpr`). A plain identifier under a
	 * reified node is a runtime emit (NOT a reference to the enclosing scope), but
	 * an identifier under an interpolation IS a real compile-time reference.
	 * Optional — unset leaves a reification subtree fully opaque.
	 */
	public var interpolationKinds: Null<Array<String>>;

	/**
	 * The identifier that qualifies an instance-member access with the enclosing
	 * object — `this` in curly-brace families, `self` in Python. Used by the
	 * `redundant-this` check to recognise a self-qualified access (`this.field`)
	 * reducible to a bare reference when no local shadows the name. Optional —
	 * unset disables the check.
	 */
	public var selfReferenceText: Null<String>;

	/**
	 * The identifier that denotes the BASE object — `super` in curly-brace
	 * families. The `field-init-at-declaration` check reads it to recognise an
	 * explicit base-constructor call (`super(…)`), across which no declaration
	 * initializer may be hoisted: the prologue runs ahead of the base
	 * constructor. Optional — unset, and identically with `callKind` unset,
	 * that gate falls back to the coarser `supertypeClauseKinds` test,
	 * which refuses MORE — but only while THAT seam is itself declared:
	 * with it unset too the fallback answers false for every container
	 * and the gate is ABSENT, not coarser.
	 */
	public var superReferenceText: Null<String>;

	/**
	 * Type-declaration kinds whose `this` is the underlying value rather than an
	 * instance — a compile-time `abstract A(T)` / `enum abstract`, where a
	 * `this.field` accesses the underlying type's member and the `this.` qualifier
	 * is MANDATORY (there is no implicit-this). The `redundant-this` check skips
	 * members of these types. An OOP `abstract class` is a real class and is NOT
	 * listed. Optional — unset means no such types exist.
	 */
	public var underlyingThisTypeKinds: Null<Array<String>>;

	/**
	 * The `static` modifier kind (Haxe `Static`) — the `member-order` check uses it to
	 * tell a static field/method (a constant / static-method-section member) from an
	 * instance one. Optional; unset makes the check treat every member as instance.
	 */
	public var staticModifierKind: Null<String>;

	/**
	 * The `inline` modifier kind (Haxe `Inline`) — the `inline-constant` check reads it
	 * to skip a field that is ALREADY inline, and (paired with the member host span) to
	 * place an inserted `inline` keyword after `static` and before `final` in canonical
	 * modifier order. Optional; unset makes the check a no-op.
	 */
	public var inlineModifierKind: Null<String>;

	/**
	 * The literal node kinds whose `static final` constant can be safely and beneficially
	 * rewritten to `static inline final` — the `inline-constant` check inlines only an
	 * initializer of one of these kinds (or a `negationKind` wrapping a numeric one). The
	 * grammar owns the policy: the Haxe grammar lists the basic scalar kinds (`IntLit` /
	 * `HexLit` / `FloatLit` / `BoolLit`) and DELIBERATELY OMITS the string kinds. Evidence
	 * (hxcpp codegen): an inlined String re-emits its full literal (`HX_("...")`) at every
	 * use site, duplicating the string bytes once per use across translation units, whereas
	 * a non-inline `static final` keeps a single shared copy — with no compensating runtime
	 * benefit (both are static-backed, allocation-free). A scalar instead folds to an
	 * immediate at each use with zero duplication. Optional; unset makes the check a no-op.
	 */
	public var inlineConstantLiteralKinds: Null<Array<String>>;

	/**
	 * The constructor's member name (Haxe `new`) — the `member-order` check ranks the
	 * constructor between the fields and the instance methods. Optional; unset means no
	 * constructor is recognised (it sorts as an ordinary instance method).
	 */
	public var constructorName: Null<String>;

	/**
	 * Name prefixes of property accessor methods (Haxe `get_` / `set_`) — the
	 * `member-order` check ranks them immediately after the constructor, ahead of the
	 * other instance methods. Optional; unset means accessors sort as ordinary methods.
	 */
	public var accessorMethodPrefixes: Null<Array<String>>;

	/**
	 * The conditional-compilation member kind (Haxe `Conditional`, a `#if … #end`
	 * region wrapping whole member declarations). The `member-order` check descends
	 * into it to collect a guarded member with the condition it is declared under,
	 * and the reorder autofix re-wraps the sorted members in `#if`/`#end`. Optional;
	 * unset means the grammar has no conditional members (no descent).
	 *
	 * The kind is NOT member-only despite the name: the same node projects a statement- or
	 * case-arm-level `#if` region, as a SIBLING of the statements or arms it guards. `empty-case-arm`
	 * relies on that, refusing a switch whose arm list holds one — the region may hide a catch-all,
	 * and the arms outside it may be the only ones a given build keeps.
	 */
	public var conditionalMemberKind: Null<String>;

	/**
	 * Where a conditional-compilation region that leaves no `if` open ends, `at` when it may leave one open - read from right
	 * behind its opening keyword, and generated by a plugin from the region text its grammar declares. Asked of a region the
	 * parser kept raw (`opaqueCondRegionKinds`), no node of which shows an `if`. Optional; unset proves no such region closed.
	 */
	public var pairedIfRegionEnd: Null<(input: Input, at: Int) -> Int>;

	/** The `#if` directive keyword (Haxe `#if`) opening a conditional region — read to recover its condition text. Optional. */
	public var conditionalIfKeyword: Null<String>;

	/**
	 * The `#else` / `#elseif` directive keywords. The `member-order` reorder cannot yet
	 * split a conditional's then-body from its else-body (both project as flat
	 * children), so it bails a container whose member gaps contain one; `CondDirectives`
	 * reads them as the branch half of its keyword vocabulary. Optional.
	 */
	public var conditionalElseKeywords: Null<Array<String>>;

	/**
	 * The `#end` directive keyword (Haxe `#end`) closing a conditional region. Read by
	 * `CondDirectives` so a directive scan reports a region's closer alongside its opener,
	 * and so the closer is never mistaken for a condition-bearing keyword; unset leaves the
	 * closer out of the scanned set. Optional.
	 */
	public var conditionalEndKeyword: Null<String>;

	/**
	 * Where a conditional-compilation condition starting at `at` ends, `at` when none — the reader `CondDirectives`
	 * delimits every directive's condition with. A plugin publishes its generated walker's `conditionEnd`, derived from
	 * the grammar's condition terminal, so a scan over source the parser never saw reads the parser's condition.
	 * Optional; unset means a directive carries no condition.
	 */
	public var conditionEnd: Null<(input: Input, at: Int) -> Int>;

	/**
	 * Where the blank before or after a conditional-compilation condition starting at `at` ends, `at` when none — the
	 * reader `CondDirectives` steps over between a directive keyword and its condition. A plugin publishes its generated
	 * walker's `conditionBlankEnd`, named by the grammar's condition terminal. Set whenever `conditionEnd` is.
	 */
	public var conditionBlankEnd: Null<(input: Input, at: Int) -> Int>;

	/**
	 * What one conditional-compilation condition says, read from its delimited text (`conditionEnd`), or null when that
	 * text is no condition the grammar's compiler evaluates — the reader `CondRegionLiveness` evaluates every condition
	 * through. Optional; unset leaves every condition unknown, so no branch is ever proved live or dead.
	 */
	public var conditionExpr: Null<(condition: String) -> Null<CondExpr>>;

	/**
	 * The parentheses of one conditional-compilation condition that hold a single flag and can go without changing how the
	 * condition reads, in source order, read from its delimited text (`conditionEnd`). Which pairs those are is the grammar's
	 * answer. Optional; unset means no pair is known to be redundant.
	 */
	public var conditionFlagPairs: Null<(condition: String) -> Array<CondFlagPair>>;

	/**
	 * Every occurrence of a directive keyword (`conditionalIfKeyword`, `conditionalElseKeywords`,
	 * `conditionalEndKeyword`) in a source, in source order — the generated lexical pass's `directives`. Comments and
	 * literals are not masked here; `CondDirectives` applies its caller's mask. Optional; unset means no directive.
	 */
	public var conditionalDirectives: Null<(source: String) -> Array<LexDirective>>;

	/**
	 * The DECLARATION-STARTING keyword kinds a conditional-compilation region may contribute
	 * to the declaration that FOLLOWS its `#end` (Haxe `EnumKw` / `AbstractKw` / `FinalKw`,
	 * the `@:kw` arms of `HxCondDeclPrefix`). They are not ordinary modifier siblings because
	 * each can itself introduce a type — `enum E {}`, `abstract A(Int) {}`, `final class C {}`
	 * — so the grammar captures them as bare tokens inside the region rather than letting the
	 * parser commit to a whole declaration there.
	 *
	 * A consumer deciding whether a region belongs to the NEXT declaration's leading run needs
	 * them beside the annotation and modifier kinds. `#if (haxe_ver >= 4.2) enum #else @:enum
	 * #end` carries no metadata at all in its true branch, so an annotation-only test reads the
	 * region as a declaration of its own: `misplaced-type-doc` then reported the type's doc as
	 * stranded in the import gap and hoisted the region ABOVE it, inverting the accepted
	 * doc → metadata and modifiers → type order.
	 *
	 * Optional; unset leaves such a region indistinguishable from a sibling declaration, which
	 * is correct for a grammar whose conditional regions cannot carry one.
	 */
	public var condDeclPrefixKeywordKinds: Null<Array<String>>;

	/**
	 * The node kinds that SWALLOW a conditional-compilation region as a RAW byte capture — the
	 * fallback ctors a grammar reaches when the region is not a balanced subtree in its position
	 * (Haxe: the `CondSplice*` family plus `CondSharedBodyDecl` and `MetaCondStmt`, each holding
	 * an `HxCondSpliceRaw`-style terminal). The bytes such a ctor captures project NO nodes — the
	 * whole region for most of the family, the unbalanced HEAD alone for the few that keep a
	 * modelled tail (`CondSpliceOpExpr`'s operands, `CondSpliceBlockTail`'s block) — and an
	 * identifier written in them is invisible to `Refs`, to every check, and to every rewriting
	 * op, so a name-driven mutation would part-apply and leave the region on the old spelling —
	 * valid-looking source that miscompiles only in the build defining the condition.
	 *
	 * EXACT names, and no grammar should write them by hand. The list is a DERIVATION: a
	 * conditional region can only be captured raw through a terminal, so a grammar marks its
	 * raw-capture TERMINALS (`@:condRegionRaw`) and the query-walker macro walks each ctor's own
	 * production to the terminals it reaches. `HaxeQueryWalker.opaqueCondRegionKinds()` is that
	 * output, and `HaxeQueryPlugin` hands it straight to this field.
	 *
	 * Both spellings this replaces failed the same way, in the fail-OPEN direction. A hand-written list of
	 * ctor names goes stale the moment the grammar gains another raw-capture ctor, and `rename` then
	 * rewrites a declaration while leaving its references inside the new shape untouched, with no
	 * diagnostic. Reading the list as ctor-name PREFIXES is no better: a ctor breaking the naming
	 * convention is invisible to the gate AND to the pin guarding it, since the pin checks the same
	 * convention. Deriving from the terminal has no convention to break — renaming one ctor and nothing
	 * else flips the prefix gate from a loud refusal to a silent rewrite and leaves this derivation
	 * unmoved.
	 *
	 * The structural conditional kind (`conditionalMemberKind`) is deliberately absent: it keeps
	 * its guarded material as real children, which every consumer resolves. A kind here whose
	 * interior the grammar DOES model is harmless — the list only decides which nodes the GAP
	 * analysis examines, and a modelled interior leaves no gap to read. `CondSpliceOpExpr` is the
	 * standing proof: it is on the list and its operands rename correctly today.
	 *
	 * Read by `CondRegionScan.opaqueCondRegions`, which serves both consumers of the fact: the
	 * fail-closed gate the mutating ops consult, and the note `fmt` prints for a region it
	 * leaves byte-for-byte while reformatting around it. Optional; unset leaves those ops with
	 * no such gate — correct for a grammar with no conditional compilation, silent corruption
	 * for one that has it, and a formatter that declines regions without saying so.
	 */
	public var opaqueCondRegionKinds: Null<Array<String>>;

	/**
	 * Every node kind that denotes a conditional-compilation region, whether or not its interior
	 * is modelled — the `opaqueCondRegionKinds` SUPERSET, adding the balanced regions (Haxe
	 * `Conditional`, `ConditionalExpr` and their per-position siblings).
	 *
	 * Read by `CondRegionScan.isConditionalKind`, the question a dozen checks and rewrites ask before they
	 * descend, collect a span, or decide a statement completes normally. Without it the grammar-agnostic
	 * core would hard-code the Haxe spellings — two sources of truth for one family, of which only the
	 * other could be overridden by a grammar.
	 *
	 * Derived, like its subset, from terminals the grammar marks: `@:condRegionCondition` names
	 * the atom a directive's condition is captured as, and every conditional production carries
	 * one. Optional; unset makes the predicate answer false everywhere, which is correct for a
	 * grammar with no conditional compilation.
	 */
	public var conditionalRegionKinds: Null<Array<String>>;

	/**
	 * Node kinds of an ORPHAN CONTINUATION — a clause the grammar accepts on its own although
	 * the language only allows it after the construct it continues (Haxe `OrphanElseStmt`: an
	 * `else` with no `if` in front of it). The grammar admits it for conditional compilation, where
	 * a `#if` seam can cut an if-chain in half (`if (a) f(); #if x else g(); #end`), and the parser
	 * cannot tell that from an `else` an edit stranded. `OrphanContinuation` can: one is JUSTIFIED
	 * only next to such a seam, and the writer-emit gate refuses a result holding more unjustified
	 * ones than its input. Optional; unset makes that gate inert.
	 */
	public var orphanContinuationKinds: Null<Array<String>>;

	/**
	 * Node kinds of an OPERAND-RUN conditional-compilation splice — a region whose
	 * fragment is a run of complete operands each followed by an operator, and whose
	 * children project as those operands followed by ONE post-directive TAIL operand
	 * (Haxe `CondSpliceOpExpr`: `#if <cond> (<operand> <op>)* #end <tail>`).
	 *
	 * The distinction the name carries is the whole reason a consumer needs it: every
	 * child but the LAST is inside the conditional branch, the last is outside it, and
	 * the operators BETWEEN them are not nodes at all — the region is a token splice,
	 * not a precedence tree. A rewriter that merges two operands across that last seam
	 * moves text into a branch that one of the two builds does not compile, and the
	 * corpus never catches it because it is built with one flag state.
	 *
	 * Read by `fold-adjacent-string-literals`, which folds only among the IN-BRANCH
	 * operands. Optional; unset leaves such a region as one opaque operand of whatever
	 * encloses it, which is what every consumer did before the kind existed.
	 */
	public var condOperandRunKinds: Null<Array<String>>;

	/**
	 * Type names that are provably non-nullable on static targets — Haxe value
	 * types (`Int` / `Float` / `Bool` / `UInt`) whose `!= null` comparison is
	 * constant regardless of null-safety. The `unnecessary-null-check` check
	 * flags a comparison against `null` whose other operand resolves (via
	 * `TypeInfoProvider.declaredTypes`) to one of these. Optional; unset removes
	 * the value-type half of that check.
	 */
	public var nonNullableTypeNames: Null<Array<String>>;

	/**
	 * The metadata name (including the `@:` prefix, e.g. `@:nullSafety`) that marks
	 * a type declaration as null-checked. When present on the enclosing type,
	 * `unnecessary-null-check` treats any non-`Null<…>` nominal local/param/field
	 * (present in `declaredTypes`) as non-null. Optional; unset disables the
	 * null-safety half of that check, leaving only `nonNullableTypeNames`.
	 */
	public var nullSafetyMetaName: Null<String>;

	/**
	 * Typed-cast / type-check expression kinds whose target type the
	 * `redundant-cast` check compares against its operand's declared type —
	 * Haxe `cast(expr, T)` (`TypedCastExpr`) and `(expr : T)` (`ECheckTypeExpr`).
	 * The untyped `cast expr` (no target type) is excluded. The target type is
	 * recovered via `TypeInfoProvider.castTargetTypes`. Optional; unset makes the
	 * check a no-op.
	 */
	public var typedCastKinds: Null<Array<String>>;

	/**
	 * Nominal type names that stay nullable even under a null-safety meta — the
	 * explicit `Null<…>` wrapper (recovered as its outer name `Null`) and the
	 * null-safety escape hatches (`Dynamic` / `Any`). `unnecessary-null-check`
	 * never treats one of these as non-null, so a `!= null` on it is reported as
	 * load-bearing, not redundant. Optional; unset adds no exclusions.
	 */
	public var nullableWrapperTypeNames: Null<Array<String>>;

	/**
	 * Nominal type names whose MEMBER SET is exactly their type argument's — a wrapper
	 * that is transparent to a member lookup, so `W<T>.m` resolves to `T.m`. Haxe's
	 * `Null` is the one entry: `@:forward @:coreType abstract Null<T> from T to T {}`,
	 * whose `@:forward` IS this fact.
	 *
	 * DELIBERATELY NOT `nullableWrapperTypeNames`, which answers a different question
	 * ("does this stay nullable under a null-safety meta") and holds `Dynamic` / `Any`
	 * for it. `Dynamic<T>` is not member-transparent — EVERY field of it is typed `T`,
	 * so unwrapping it to `T` and then looking `T.m` up would be wrong.
	 *
	 * Read ONLY where the question is which member a name resolves to, never to decide what is legal to DO
	 * with the value: a `Null<Int>` is still not an `Int` for an arithmetic or ordered-comparison purpose.
	 * `null` is not a value `<` orders, and what the raw comparison DOES with it is TARGET-SPECIFIC: `null
	 * > 0` is `false` on js and `true` on `-cpp`. That the wrap and the flip agree for a null `Null<Int>`
	 * on js, `-cpp` and `--interp` alike settles nothing — a null `String` operand DISAGREES on js and
	 * `--interp` while agreeing on `-cpp`. Optional; unset disables the unwrap.
	 */
	public var memberTransparentWrapperTypeNames: Null<Array<String>>;

	/**
	 * The argument identifier of the null-safety meta that DISABLES checking
	 * (Haxe `@:nullSafety(Off)`). When the enclosing type's null-safety meta
	 * carries it, `unnecessary-null-check` does not treat the type as null-checked.
	 * Optional; unset means any presence of `nullSafetyMetaName` counts as enabled.
	 */
	public var nullSafetyDisableArg: Null<String>;

	/**
	 * The conditional-compilation flag set only while the compiler runs the code of a macro (Haxe `macro`). A type
	 * compiled under no other condition is checked by no null-safety pass, so `null-safety-strict` does not ask it for
	 * strictness. Optional; unset disables that exemption.
	 */
	public var macroContextFlag: Null<String>;

	/**
	 * The node kind of an OPTIONAL parameter (Haxe `?x: T`, projected as
	 * `Optional`), whose value is nullable despite a nominal `:Type` annotation
	 * (which `declaredTypes` records). A parameter with a NON-null default (`x: T = d`)
	 * projects as the required kind and is non-null; a NULL default (`x: T = null`) is
	 * nullable per Haxe null-safety and is exempted separately via `paramKinds` +
	 * `nullLiteralKind`. `unnecessary-null-check` skips an operand bound to an optional
	 * parameter. Optional; unset disables the skip.
	 */
	public var optionalParamKind: Null<String>;

	/**
	 * The node kind of a REST parameter (Haxe `...x: T`, projected as `Rest`), whose
	 * body type is `haxe.Rest<T>` — NOT the written `T`. Lets a check that copies a
	 * parameter's written type source (`explicit-local-type`) exempt a rest parameter,
	 * whose source `T` differs from its effective type. Optional; unset disables the skip.
	 */
	public var restParamKind: Null<String>;

	/**
	 * The type the language gives the VALUE of an optional declaration — a parameter of `optionalParamKind`, or a structure
	 * field of that kind or carrying `optionalFieldMetaName` (Haxe `Null`: 4.3.7 types a read of `?x: T` as `Null<T>` with or
	 * without a default, `?x: Null<T>` as itself, a structure's `?a: T` / `@:optional var b: T` as `Null<T>`, while a class or
	 * interface field carrying the annotation keeps `T`). The typing service wraps such a read in it. Optional; unset wraps nothing.
	 */
	public var optionalValueTypeName: Null<String>;

	/** The annotation that makes a structure field optional (Haxe `@:optional`), beside the `optionalParamKind` form. Optional. */
	public var optionalFieldMetaName: Null<String>;

	/**
	 * How the language runs code no call site names, and what a reachability analysis may assume about code it reads:
	 * implicit calls and conversions, reflection, pure library calls, fresh values, modelled kinds (`ExecutionShape`).
	 * Nested so this structure stays within the constructor arity a static target allows. Optional; unset reads as
	 * every one of its fields unset.
	 */
	public var execution: Null<ExecutionShape>;

	/**
	 * Node kinds whose direct children name a STRUCTURE FIELD rather than a lexical
	 * binding — an anonymous-structure type body and an object literal (Haxe `Anon` /
	 * `ObjectLit`, the latter covering a structure PATTERN `case { x: n }` too). Such a
	 * name is a member of the type / value, reachable only through a receiver, so a
	 * scope-collision proof must not read it as a binding of that name — the same
	 * exclusion `isMemberNamePosition` makes for the dotted `o.x` slot. Optional; unset
	 * leaves the exclusion off.
	 */
	public var structureFieldHostKinds: Null<Array<String>>;

	/**
	 * The `var` field of a structure TYPE (Haxe `VarField`, `{ var x: T; }`) — the long-form field whose declared type a
	 * check reads like a class field's. Optional.
	 */
	public var structureVarFieldKind: Null<String>;

	/**
	 * The `final` field of a structure TYPE (Haxe `FinalField`, `{ final x: T; }`) — the long-form field that cannot be
	 * written, the counterpart of `structureVarFieldKind`. Optional.
	 */
	public var structureFinalFieldKind: Null<String>;

	/**
	 * Node kinds that CONTINUE a variable declaration — every binding after the first in
	 * `var a = 1, b = 2;` (Haxe `VarMore`). Each is a declaration node in its own right,
	 * nested right-recursively inside the head declaration, so a consumer enumerating a
	 * statement's bound names must walk the chain rather than read the head's name alone.
	 * Optional; unset means the grammar has no such continuation form.
	 */
	public var localDeclContinuationKinds: Null<Array<String>>;

	/**
	 * The null-coalescing operator node kind (`a ?? b`, Haxe `NullCoal`) — the
	 * `redundant-null-coalescing` check flags one whose left operand is provably
	 * non-null (`TypeResolver.isProvablyNonNull`), making the right operand dead.
	 * Optional; unset makes the check a no-op.
	 */
	public var nullCoalesceKind: Null<String>;

	/**
	 * The null-coalescing operator TEXT (`??`) — the emitter counterpart of
	 * `nullCoalesceKind`, used by `RefactorSupport.ctorConditionalDefaultFinalEdits`
	 * to build the `<param> ?? <default>` assignment that folds a null-guarded
	 * constructor default into a `final` field. Optional; unset makes that fold a
	 * no-op (and with it the `prefer-final-field` / `prefer-final-public-field`
	 * conditional-default arm), so a grammar without a coalescing operator is
	 * byte-inert.
	 */
	public var nullCoalesceOperatorText: Null<String>;

	/**
	 * The `is` type-check expression kind (`x is T`) — the `redundant-is-check`
	 * check flags one whose value operand is a plain identifier of declared type
	 * `T` (and provably non-null), so the test is always true. The node's
	 * `children[0]` is the value operand, `children[1]` the checked type (its span
	 * covers the full written type, generics included). Optional; unset makes the
	 * check a no-op.
	 */
	public var isExprKind: Null<String>;

	/**
	 * The qualified static call (`Type.function`) an `isExprKind` node is the sugar of, taking the value then the type
	 * (Haxe `Std.isOfType`): `prefer-is-operator` rewrites such a call whose second argument names a type into the
	 * operator (`isOperatorText`). Optional; unset makes that check a no-op.
	 */
	public var isExprCall: Null<String>;

	/** The keyword an `isExprKind` node spells between its operands (Haxe `is`). Optional; unset means no rewrite writes one. */
	public var isOperatorText: Null<String>;

	/**
	 * Type names that, as an EARLIER catch-clause exception type, catch every thrown
	 * value (Haxe `Dynamic` / `Any`), making any later clause unreachable. The
	 * `unreachable-catch` check reads these. Optional; unset → only same-type and
	 * subtype-after-supertype unreachability is detected.
	 */
	public var catchAllTypeNames: Null<Array<String>>;

	/**
	 * The fully-qualified path of the language's canonical exception TYPE — the wrapper a raw
	 * thrown value should be boxed in (Haxe `haxe.Exception`). The `prefer-typed-throw` check
	 * rewrites `throw <string literal>` to `throw new <this type>(<literal>)`, spelling the
	 * reference through `TypeRefPrinter` (short name plus an import when free, else the
	 * fully-qualified path). Optional; unset makes that check a no-op — a grammar without a
	 * canonical exception type has nothing to box into.
	 */
	public var exceptionTypePath: Null<String>;

	/**
	 * The fully-qualified path of the type a raw (unboxed) thrown value is WRAPPED in by the
	 * runtime — Haxe's `haxe.ValueException`, the `Exception` subclass its unified-exception
	 * model builds for `throw 'boom'`. A `catch` clause typed this way matches a raw throw but
	 * NOT a boxed one, so `prefer-typed-throw` adds its simple name to the clause types that
	 * degrade the rule to report-only. Optional; unset just drops that one name from the gate.
	 */
	public var rawThrowWrapperTypePath: Null<String>;

	/**
	 * The runtime-CHECKED cast node kind (Haxe `cast(x, T)` — `TypedCastExpr`), which does a
	 * runtime type test and throws on mismatch — distinct from the compile-time `(x : T)`
	 * ascription. The `impossible-cast` check reads it. Optional; unset makes the check a no-op.
	 */
	public var checkedCastKind: Null<String>;

	/**
	 * The single-argument UNCHECKED cast expression kind — Haxe `cast expr`, no target type
	 * (`CastExpr`) — which performs no runtime test and takes its result type from the CONTEXT
	 * rather than from the expression itself. The form that carries its own type AND throws on a
	 * non-null mismatch is `checkedCastKind`; it shares `typedCastKinds` with the compile-time
	 * `checkTypeKind` ascription, which carries a type but never throws — so `typedCastKinds` as a
	 * whole is not a "throws" set. Three read sites across two consumers, and they do NOT share one
	 * fact. `TypeResolver.isDeletionPure` and `prefer-comprehension`'s `pureKinds` both read the
	 * "nothing is tested, nothing can throw" purity fact — it is a transparent single-child wrapper.
	 * `prefer-comprehension`'s `readEagerKinds` reads a separate one, that the wrapper evaluates its
	 * child exactly once in place; see that check's own doc for why deriving either list from the
	 * other would force a wrong answer on one side. It is also the motivating example of a
	 * LOAD-BEARING type annotation — `final t:T = cast e` is what gives the cast its result type
	 * — but the annotation decision does not consult this seam: every inlined local keeps its
	 * annotation as an ascription unless the target position provably restates it. Optional; unset
	 * means the wrapper arm never fires (an unchecked cast falls through to the conservative
	 * default) and costs that purity reach.
	 */
	public var uncheckedCastKind: Null<String>;

	/**
	 * The compile-time type-check / ascription node kind (Haxe `(x : T)` — `ECheckTypeExpr`),
	 * distinct from the runtime-CHECKED `checkedCastKind`. The `redundant-ascription` check reads
	 * it (with `newExprKind`) to flag a `(new T(...) : T)` whose ascribed type only restates the
	 * construction it wraps. Optional; unset makes the check a no-op.
	 */
	public var checkTypeKind: Null<String>;

	/**
	 * Identifier names that project as a plain identifier expression but denote a
	 * loop jump (Haxe `break` / `continue` surface as `IdentExpr` nodes named so,
	 * not as dedicated kinds) — the `dead-store` check treats one as jumping to an
	 * unknown point, conservatively making every variable live. Optional; unset
	 * loses that protection only for grammars that project jumps this way.
	 */
	public var loopJumpNames: Null<Array<String>>;

	/**
	 * The string-interpolation identifier kind (Haxe `Ident` — a simple `$name` inside a
	 * single-quoted string projects as this, not as `identKind`). `Refs` classifies it as a
	 * READ, so the resolution index — and with it `rename`, `safe-delete`, `inline` and every
	 * other index consumer — sees an interpolated-only use. A check that answers the same
	 * question by its OWN scan does NOT inherit that and still reads this seam to recognise the
	 * node: a tree walk (e.g. `dead-store`'s liveness pass, `collapse-nested-switch`'s
	 * binder-isolation count) or, for the `unused-*` family, a raw scope-bounded text scan that
	 * never consults the index at all. Optional.
	 */
	public var stringInterpIdentKind: Null<String>;

	/**
	 * The string-interpolation BLOCK kind (Haxe `Block` — a `${ … }` segment inside a
	 * single-quoted string, spanning the `$` through the closing `}`) — the only
	 * string-literal child that can own a subtree, so it is what tells `redundant-tostring`
	 * that an expression sits in a position the language ALREADY stringifies. It owns the
	 * one expression the compiler slices out of it WHEN THE PARSER READ THE INTERPOLATION
	 * DIRECTLY; a rescanned, escape-spelled `${ … }` synthesizes a CHILDLESS `Block`
	 * instead (see `HxInterpProjection`), so a consumer must check the child count rather
	 * than assume one. Optional; unset makes that check's interpolation arm inert.
	 */
	public var stringInterpBlockKind: Null<String>;

	/**
	 * The plain-TEXT fragment kind of an interpolating string literal (Haxe `Literal` — one
	 * `HxStringLitSegment` run, the stretch between two interpolation triggers). Its `name` slot
	 * carries the literal's raw CONTENT, never a symbol, so a consumer listing what a region
	 * TOUCHES has to drop it by KIND: the content is arbitrary text and no test on the text can
	 * tell a file name from an identifier. `apq cond --names` reported
	 * `Literal probe.hx` rows among the declarations for exactly that reason.
	 *
	 * Third of the segment triple, beside `stringInterpIdentKind` and `stringInterpBlockKind`, and the only
	 * one of the three whose name is content rather than a reference. A grammar's non-interpolating string
	 * is one terminal already named by `stringLiteralKinds`, so the same consumer drops it there — and that
	 * pairing is what makes the two spellings of one literal answer alike, instead of the double-quoted one
	 * being kept out only by the quote marks its raw `name` happens to carry. Optional; unset leaves such a
	 * consumer reporting literal content.
	 */
	public var stringInterpTextKind: Null<String>;

	/**
	 * The language's reserved words — identifiers no binding may be named. A check that
	 * DERIVES a new identifier (`no-underscore-prefix` strips a leading `_`) must refuse a
	 * result that lands on one, or it emits source the parser rejects. A naming policy cannot
	 * stand in for this: a policy adapted from a project config carries no normalizer, and
	 * every camelCase format matches `dynamic` / `is` / `macro` just as it matches `event`.
	 * Optional; unset means a deriving check has no reserved-word veto.
	 */
	public var reservedWords: Null<Array<String>>;

	/**
	 * Node kinds a local declaration projects for its TYPE ANNOTATION (Haxe `Anon`
	 * for a top-level anonymous-struct annotation, `TypeRef` for the field types an
	 * anon-struct field carries; every other nominal and function type is dropped)
	 * — a decl's initializer is its last child EXCLUDING these, so flow engines
	 * must not mistake the type for the init. Optional.
	 */
	public var declTypeChildKinds: Null<Array<String>>;

	/**
	 * The subset of `declTypeChildKinds` that sits INSIDE the annotation's own
	 * source text rather than replacing it (Haxe `TypeRef` — `f:Map<A, B>` in an
	 * anon struct projects `(Required f (TypeRef Map) (TypeRef A) (TypeRef B))`,
	 * every one of them inside `Map<A, B>`).
	 *
	 * The distinction matters to a check that reads the annotation as TEXT bounded
	 * by the declaration's first child: an `Anon` child ENDS the region (its body is
	 * walked as declarations of its own, so re-scanning the text would double
	 * count), while a `TypeRef` child must be scanned THROUGH — stopping at it
	 * leaves an empty region and the check silently reports nothing. Optional;
	 * unset means every type child ends the region, which is the pre-`TypeRef`
	 * behaviour.
	 */
	public var typeRefChildKinds: Null<Array<String>>;

	/**
	 * The node kind of an ANONYMOUS STRUCTURE TYPE body (Haxe `Anon` — `{ x:Int }`
	 * in a type position, and the body of a `typedef`). Distinct from
	 * `structureFieldHostKinds`, which also covers the object-literal VALUE form:
	 * this names the TYPE only, so a check reasoning about structural type identity
	 * never picks up a literal. Its direct children are the field nodes
	 * (`paramKinds`, with `optionalParamKind` marking `?name:T`), each carrying its
	 * own type as `typeRefChildKinds` children or a nested body of this same kind.
	 * Optional; unset makes `anon-type-dup` a no-op.
	 */
	public var anonTypeKind: Null<String>;

	/**
	 * The `default:` branch kind of a `switch` (Haxe `DefaultBranch` — a distinct
	 * kind from `caseBranchKind`, with the branch body as its children) — the
	 * null-flow engine joins it as an always-matching branch. Optional.
	 */
	public var defaultBranchKind: Null<String>;

	/**
	 * The case-pattern wrapper kind (Haxe `Plain` — a `CaseBranch`'s first child;
	 * a guard does NOT change the wrapper — it projects as a bare parenthesized
	 * expression sibling between the pattern and the body statements). A lone
	 * wildcard is not this wrapper but its own `wildcardPatternKind` node. Optional.
	 */
	public var plainCasePatternKind: Null<String>;

	/**
	 * The wildcard pattern identifier (Haxe `_`): the spelling of a wildcard nested
	 * inside a pattern (`Some(_)`, `_ | X`) and the one a fix writes. A whole-pattern
	 * wildcard is its own node, `wildcardPatternKind`. Optional.
	 */
	public var wildcardPatternName: Null<String>;

	/**
	 * The whole-pattern wildcard node (Haxe `Wildcard`, `case _:`): a case pattern
	 * element beside `plainCasePatternKind`, childless; an unguarded case of it
	 * matches every subject. Optional; unset means no grammar node for it.
	 */
	public var wildcardPatternKind: Null<String>;

	/**
	 * The expression-statement wrapper kind (Haxe `ExprStmt`) — a loop jump
	 * (`loopJumpNames`) appears as this wrapping a lone identifier, which the
	 * null-flow engine treats as a branch exit. Optional.
	 */
	public var exprStatementKind: Null<String>;

	/**
	 * The null-coalescing assignment kind (Haxe `x ??= e` — `NullCoalAssign`) —
	 * assigning a definitely non-null value through it leaves the target non-null
	 * on every path, which the null-flow engine narrows on. Optional.
	 */
	public var nullCoalAssignKind: Null<String>;

	/**
	 * The write kinds (a subset of `writeParentKinds`) that store what an OPERATOR makes of the target's own value — every
	 * compound assignment but `??=`, an increment, a decrement (Haxe `AddAssign` … `PostDecr`): a value of the target's
	 * declared type, and for a target of a catch-all type (`Dynamic`) a number, a string or a boolean, never an object the
	 * write hands in. `thread-safety` reads it for what a write to a parameter stores (`ReflectiveValues`). Optional; unset
	 * makes every such write one that may store anything.
	 */
	public var operatorWriteKinds: Null<Array<String>>;

	/**
	 * The `macro`-modifier node kind. A function declared with it runs at
	 * COMPILE time — its body is not runtime code, so the call graph skips the
	 * declaration entirely (a runtime call site expands in place instead of
	 * dispatching to it). Optional — unset treats every function as runtime.
	 */
	public var macroModifierKind: Null<String>;

	/**
	 * Operator node kinds that consume their operands as non-null numbers —
	 * arithmetic (`+ - * / %`), relational (`< > <= >=`), bitwise (`& | ^`),
	 * shift (`<< >> >>>`) and the unary `-` / `~`. The `unchecked-nullable`
	 * check flags a `nullableNumericReturnCalls` result appearing directly as an
	 * operand of one of these. Null-tolerant `==` / `!=` and the type-incompatible
	 * logical `&&` / `||` are intentionally excluded. Optional; unset makes the
	 * check a no-op.
	 */
	public var numericOperatorKinds: Null<Array<String>>;

	/**
	 * Dotted `Receiver.method` signatures of calls whose result is a nullable
	 * number (Haxe `Std.parseInt` / `Std.parseFloat`, both `Null<Int>` /
	 * `Null<Float>`) — the nullable sources the `unchecked-nullable` check
	 * recognises. Matched structurally: a `callKind` whose callee is a
	 * `fieldAccessKind` named `method` on an `identKind` receiver named
	 * `Receiver`. Optional; unset makes the check a no-op.
	 */
	public var nullableNumericReturnCalls: Null<Array<String>>;

	/**
	 * String-literal node kinds (Haxe `SingleStringExpr` / `DoubleStringExpr`) — every
	 * kind whose whole span IS a string literal, however the grammar spells the quotes.
	 *
	 * Written for `unchecked-nullable`, which skips a numeric-operator node bearing one as an operand (`+`
	 * there is string concatenation, `n + "x"`, not a numeric use), and read widely across the check layer
	 * since — so treat it as the general seam it became, not as that one check's carve-out. Two readings it
	 * now has to serve at once: "this operand is a string" and, paired with `stringInterpTextKind`, "this
	 * node's name slot carries literal TEXT and not a symbol". Optional; unset makes each consumer fall
	 * back to its own default, which for `unchecked-nullable` is losing the carve-out.
	 */
	public var stringLiteralKinds: Null<Array<String>>;

	/**
	 * The `stringLiteralKinds` members that project their content as SEGMENTS rather than
	 * carrying it in their own `name` slot — Haxe's single-quoted, interpolating literal
	 * (`SingleStringExpr`), whose text lives in `stringInterpTextKind` children and whose
	 * `${ … }` holes are real expressions.
	 *
	 * The split matters to any consumer that walks INTO a literal: the segmented spelling has to
	 * be handled child by child (some segments are text, some are references), while the other
	 * spelling is one leaf. `InertRegions` reads exactly this distinction to decide whether a
	 * literal is masked whole or segment by segment. Optional; unset means no string kind
	 * segments, so every one of them is read as a single leaf.
	 */
	public var interpolatingStringKinds: Null<Array<String>>;

	/**
	 * The segment kinds of an `interpolatingStringKinds` literal, BESIDE `stringInterpTextKind`,
	 * whose bytes are literal text rather than a reference — Haxe's `$$` escape (`Dollar`) and a
	 * `$` that no interpolation follows (`LoneDollar`).
	 *
	 * Named so the segment split is EXHAUSTIVE, not to change an answer: their spans hold `$`
	 * characters only, which no identifier match can start inside, so no fixture discriminates
	 * them from being left out. What leaving them out does is make the enumeration read as if a
	 * `$$` were code — and their bytes are covered by no neighbouring text segment, because the
	 * split cuts a fragment at every interpolation trigger. The reference segments
	 * (`stringInterpIdentKind`, `stringInterpBlockKind`) are deliberately not here: a name read
	 * through one is a real read. Optional; unset leaves the text segments alone.
	 */
	public var stringInterpInertSegmentKinds: Null<Array<String>>;

	/**
	 * Literal kinds whose WHOLE span can neither BIND nor READ a name — Haxe's double-quoted
	 * string (which never interpolates) and its regex literal, whose body is pattern syntax and
	 * not Haxe. `InertRegions` masks each of these entire, where an
	 * `interpolatingStringKinds` literal is masked segment by segment.
	 *
	 * NOT the same set as `stringLiteralKinds` in either direction: a regex is no string literal,
	 * and the interpolating string literal is no inert span. Neither is it derivable from the two
	 * — the regex kind is named nowhere else in this shape. Optional; unset masks no literal,
	 * which is the conservative direction for its one consumer: an unmasked literal costs a
	 * refused import, never a wrong one.
	 */
	public var inertTextLiteralKinds: Null<Array<String>>;

	/**
	 * The string-literal kinds whose `name` slot carries the RAW source slice INCLUDING its quote
	 * characters, mapped to the delimiter text each end of that slice holds — Haxe
	 * `DoubleStringExpr` => `"`. Its keys are `stringLiteralKinds` minus
	 * `interpolatingStringKinds`: a segmented literal's own name slot holds nothing.
	 *
	 * Read by `Lit` so a content query answers the two spellings of one literal ALIKE. Without it, `apq lit
	 * needle` over a directory holding `'needle'` and `"needle"` prints the single-quoted hit alone — the
	 * auto-widen that would find the other fires only at ZERO hits — and `--exact` can never match the
	 * quoted spelling. The delimiter cannot be guessed from the kind name, which is why this is a map and
	 * not a key set: a leading-and-trailing-non-identifier-character rule is the same spelling heuristic
	 * that hid `HexLit` from two other lists.
	 *
	 * Optional; unset makes every string kind's name slot read verbatim, quotes and all, which is
	 * the behaviour before this field existed.
	 */
	public var stringLiteralDelimiters: Null<Map<String, String>>;

	/**
	 * Nominal type names whose index-access `x[k]` yields a nullable value (Haxe's
	 * `Map` family — `Map` / `StringMap` / `IntMap` / `ObjectMap` / `EnumValueMap`
	 * / `WeakMap`, all returning `Null<V>`) — as opposed to `Array` / `String`,
	 * whose index yields a non-null `T`. The `possible-null-dereference` check
	 * flags a deref of an index-access whose receiver's declared type (outer
	 * nominal, via `TypeResolver.identTypeName`) is one of these. Optional; unset
	 * makes the check a no-op.
	 */
	public var nullableIndexTypeNames: Null<Array<String>>;

	/**
	 * Nominal type names whose `.get(key)` / `.set(key, value)` calls are INTERCHANGEABLE
	 * with index access `x[key]` / `x[key] = value` — Haxe's `Map` ABSTRACT only. Its
	 * `@:arrayAccess` operators back the index syntax; the concrete `haxe.ds.StringMap` /
	 * `IntMap` / `ObjectMap` classes carry `.get` / `.set` but NO array access, so this seam
	 * is narrower than `nullableIndexTypeNames` (which also lists the concrete maps). The
	 * `prefer-index-access` check flags a `get` / `set` call whose receiver's declared
	 * outer-nominal type (via `TypeResolver.identTypeName`, or a `Null<Map<…>>` wrapper
	 * unwrapped from `TypeInfoProvider.declaredTypeSources`) is one of these. Optional; unset
	 * makes the check a no-op.
	 */
	public var mapAbstractTypeNames: Null<Array<String>>;

	/**
	 * Dotted `Type.method` signatures of INSTANCE calls whose result is nullable
	 * (Haxe `Array.pop` / `Array.shift` / `List.pop`, each returning `Null<T>`) —
	 * the call-result nullable sources the `possible-null-dereference` check
	 * recognises alongside `nullableIndexTypeNames`. Matched structurally: a
	 * `callKind` whose callee is a `fieldAccessKind` named `method` on an
	 * `identKind` receiver whose declared outer-nominal type (via
	 * `TypeResolver.identTypeName`) is `Type`. Optional; unset drops the
	 * call-result half of the check.
	 */
	public var nullableInstanceReturnCalls: Null<Array<String>>;

	/**
	 * Return-type outer-nominal names that mark a function's result as nullable —
	 * Haxe's explicit `Null<T>` wrapper (outer name `Null`). The
	 * `possible-null-dereference` check flags a deref of a call whose callee is a
	 * plain identifier binding to a function whose `TypeInfoProvider.returnTypes`
	 * entry is one of these, and `unguarded-nullable-deref` reads the same set for a
	 * DECLARATION side it is equally the answer to — a `var x: Null<T>` binding, via
	 * `NullableSource.declaredNullable`. The name is historical; the fact is "the
	 * outer nominal of the explicit nullable wrapper", wherever it is written.
	 * `Dynamic` / `Any` are intentionally excluded — a deref of an untyped value is
	 * not a clear NPE. Optional; unset drops the call-return half of the check.
	 */
	public var nullableReturnMarkerTypes: Null<Array<String>>;

	/**
	 * Dotted `Type.method` instance-call sources EXCLUDED from the flow-sensitive
	 * `unguarded-nullable-deref` seed — the length-guarded collection accessors
	 * (`Array.pop` / `Array.shift` / `List.pop` / `List.first` / `List.last`), whose
	 * dominant real-world idiom (`while (c.length > 0) c.pop()`) is provably safe by a
	 * guard flow cannot model, so seeding them as `MaybeNull` produces systematic false
	 * positives at `Warning` severity. The point-wise `possible-null-dereference` still
	 * flags them at `Info` (advisory). Optional; unset excludes nothing.
	 *
	 * `Reflect.copy` is here for a DIFFERENT reason, and it is a name rather than a rule
	 * on purpose. Its signature is `Reflect.copy<T>(o: Null<T>): Null<T>` — identity-nullable
	 * by SEMANTICS — and no predicate over that signature derives it: parametricity admits
	 * `function f<T>(x: Null<T>): Null<T> return null;` with the same type. The sound
	 * alternative, gating on a `@:nullSafety` annotation through
	 * `TypeResolver.isProvablyNonNull`, needs the mode active at BOTH ends and moves none
	 * of the real sites, whose host files carry none at all. So the honest cut is the name.
	 */
	public var nullableFlowExcludedCalls: Null<Array<String>>;

	/**
	 * Callee spellings (matched on their trailing dotted segments) whose call may list, test or render the fields of
	 * an object at run time, so it sees a field's PRESENCE — mapped to the index of the argument naming one member,
	 * whose plain literal makes the call no enumeration, or `-1` when the call enumerates whatever its arguments.
	 * Optional; unset proves no scope enumeration-free.
	 */
	public var objectEnumeratingCalls: Null<Map<String, Int>>;

	/**
	 * Dotted `Type.method` calls that ASSERT their single plain-identifier argument is
	 * non-null (they throw otherwise) — e.g. the test framework's `Assert.notNull`. The
	 * flow engine clears the argument's `MaybeNull` fact after such a call (`maybe`-only —
	 * the six flow checks are unaffected), so a `var u = f(); Assert.notNull(u); u.field`
	 * guard is honoured. A project lists its own precondition helpers here. Optional; unset
	 * models no assertion narrowing.
	 */
	public var nullAssertionCalls: Null<Array<String>>;

	/**
	 * Dotted `Type.method` calls asserting their first argument (a boolean
	 * expression) is TRUE — e.g. the test framework's `Assert.isTrue`. When that
	 * argument narrows a plain own-name ident non-null on its truth path
	 * (`u != null`, or a conjunction of such — parens / De-Morgan `!` honoured),
	 * the flow engine clears the ident's `MaybeNull` fact after the call
	 * (`maybe`-only — the six base flow checks are byte-identical, and it never
	 * adds a `NonNull` fact, so it cannot delete a guard), honouring an
	 * `Assert.isTrue(u != null); u.field` precondition. Optional; unset models none.
	 */
	public var assertTrueCalls: Null<Array<String>>;

	/**
	 * Dotted `Type.method` calls asserting their first argument (a boolean
	 * expression) is FALSE — e.g. `Assert.isFalse`. The mirror of `assertTrueCalls`:
	 * a plain own-name ident the argument proves non-null when FALSE (`u == null`,
	 * or a disjunction of such) has its `MaybeNull` fact cleared after the call
	 * (`maybe`-only). Optional; unset models none.
	 */
	public var assertFalseCalls: Null<Array<String>>;

	/**
	 * Dotted `Type.method` calls that RECORD a test outcome (`Assert.pass`, `Assert.fail`) — the `swallowed-exception` check reads a
	 * catch body made only of them as handling the exception: the failure became the test result, observable in the run's tally. Optional;
	 * unset treats none as handling.
	 */
	public var outcomeRecordingCalls: Null<Array<String>>;

	/**
	 * Map membership-test method names (`exists`) — the calls the flow engine reads as
	 * a membership guard.
	 *
	 * An `m.exists(k)` test of the polarity a branch holds marks that (map, key) pair
	 * PRESENT for the branch, so the guard reaches every shape a narrowing does: BOTH
	 * arms of an `if` (a positive conjunct in the then-arm, a negated disjunct in the
	 * else-arm — hence the fall-through of `if (!m.exists(k)) return;`), either side of
	 * a short-circuit `&&` / `||`, and the body of a pre-test loop. Both operands may
	 * be any PURE REF PATH (`m`, `this.m`, `a.b.model.subactions`, `outer[i]`) or a
	 * constant, identified by their verbatim source text rather than by name, and no
	 * identifier either operand mentions may be closure-captured.
	 *
	 * Under that fact a following `var u = m[k]` binding of the SAME map and key is not
	 * seeded `MaybeNull`, and an `m[k].f` read there is not reported point-wise: one
	 * exists-guard model, both mechanisms reading it. `maybe`-only, so the six base
	 * flow checks are unaffected. Optional; unset disables the exists-guard
	 * suppression.
	 */
	public var mapExistsMethods: Null<Array<String>>;

	/**
	 * The map-literal ENTRY node kind — the `key => value` pair inside a map literal
	 * (Haxe `Arrow` inside an `arrayLiteralKind`). `redundant-map-exists` reads a map
	 * literal's stored VALUES through it, so that a whole-map assignment can be proven
	 * to store no null. Optional; unset leaves a non-empty map literal unprovable, and
	 * the check then reports without fixing.
	 */
	public var mapLiteralEntryKind: Null<String>;

	/**
	 * Field names that denote a collection's element count (`length`) — the
	 * `magic-number` check exempts a numeric literal compared against such a
	 * field access (`args.length == 3`), a self-documenting structural arity
	 * check, while a threshold comparison against a domain value (`score ==
	 * 100`) stays flagged. Optional; unset removes the carve-out.
	 */
	public var sizeFieldNames: Null<Array<String>>;

	/**
	 * Type-declaration kinds whose CONSTRUCTORS/values are referenceable as bare
	 * identifiers (Haxe `EnumDecl` / `EnumAbstractDecl`) — an `import pkg.Enum;`
	 * of such a type is used when one of its constructors appears bare
	 * (expected-type resolved), even though the type name never does. Lets
	 * `unused-import` avoid deleting a needed enum import. Optional; unset drops
	 * the carve-out.
	 */
	public var bareConstructorTypeKinds: Null<Array<String>>;

	/**
	 * The names every module reads without an import statement (Haxe `trace` and the std root types): a declaration renamed
	 * onto one takes it over wherever the declaration is in scope. Optional; unset means none is known.
	 */
	public var implicitValueNames: Null<Array<String>>;

	/**
	 * Type-declaration kinds whose values carry a RUNTIME CONSTRUCTOR TAG that a
	 * `switch` reads off the value itself (Haxe `EnumDecl`) — so a `switch` over a
	 * null subject of such a type dereferences null before any pattern is tried,
	 * unless a wildcard arm makes the compiler emit a null check first. The
	 * `nullable-switch-missing-null` check uses it to flag exactly that shape. An
	 * `enum abstract` is deliberately NOT such a kind: its values ARE the underlying
	 * primitives and a switch over them compiles to plain comparisons, which a null
	 * subject simply fails to match. Optional; unset makes the check a no-op.
	 */
	public var runtimeTaggedTypeKinds: Null<Array<String>>;

	/**
	 * Method names that take or return a STRING POSITION / offset (`substr`,
	 * `substring`, `charAt`, `charCodeAt`, `indexOf`, `lastIndexOf`, StringTools'
	 * `hex`) — the `magic-number` check exempts a numeric literal that reaches such a
	 * call's argument, directly or through `+`/`-` offset arithmetic (`s.charCodeAt(i
	 * + 5)`, `s.substr(0, 4)`): the number is a position, not a hidden quantity.
	 * Optional; unset removes the carve-out.
	 */
	public var positionMethodNames: Null<Array<String>>;

	/**
	 * Additive-operator node kinds (`Add` / `Sub`) — let the `magic-number` check see
	 * through `x + N` / `x - N` offset arithmetic when deciding whether a literal sits
	 * in a size (`s.length - 3`) or string-position (`charCodeAt(i + 5)`) context.
	 * Optional; unset removes those carve-outs.
	 */
	public var additiveKinds: Null<Array<String>>;

	/**
	 * Switch node kinds (`SwitchStmt` / `SwitchStmtBare` / `SwitchExpr` /
	 * `SwitchExprBare` for Haxe) — the `complexity` check counts a switch as ONE
	 * decision (cognitive-complexity model) rather than one per `case`. Identified by
	 * kind, not by "has a case child", so an `#if`-guarded case run wrapped in a
	 * conditional node is not mistaken for a second switch. Optional; unset falls back
	 * to per-`case` cyclomatic counting.
	 */
	public var switchKinds: Null<Array<String>>;

	/**
	 * STATEMENT-position `switch` kinds (Haxe `SwitchStmt` / `SwitchStmtBare`) — the
	 * subset of `switchKinds` whose arms need not yield a value, so the arm list need
	 * not be exhaustive. Mirrors the `ifStatementKinds` / `ifExpressionKinds` and
	 * `tryStatementKinds` / `tryExpressionKinds` splits, and exists for the same
	 * reason: a rewrite that is sound on a statement switch can break an expression
	 * one. The `prefer-case-guard` check converts a case body into a case GUARD, and a
	 * guard that evaluates false resumes matching — sound only where the arm list may
	 * leave a value unmatched. Optional; unset makes that check a no-op.
	 */
	public var switchStatementKinds: Null<Array<String>>;

	/**
	 * Subject TYPE names whose statement `switch` the compiler never
	 * exhaustiveness-checks (Haxe `Int` / `UInt` / `Float` / `Single` / `String`) — the whitelist
	 * `empty-case-arm` proves its deletion against. Every `enum` / `enum abstract` /
	 * `Bool` subject IS checked: its arm list is part of the compile, so deleting an
	 * arm there can turn a compiling switch into a non-compiling one, and those names
	 * must stay OUT of this list. A whitelist rather than a blacklist on purpose — a
	 * type nobody has thought of fails closed. Optional; unset makes `empty-case-arm` a
	 * no-op.
	 */
	public var openSwitchSubjectTypes: Null<Array<String>>;

	/**
	 * The unary-negation node kind (`Neg`) — a `-1` initializer parses as a negation
	 * wrapping a non-negative literal (`Neg(IntLit 1)`). Lets `prefer-enum-abstract`
	 * see a negative-literal constant (`X_UNKNOWN = -1`) as numeric. Optional; unset
	 * treats a negation-wrapped value as non-numeric.
	 */
	public var negationKind: Null<String>;

	/**
	 * Maps a literal-expression node kind to the name of the type it denotes —
	 * `IntLit` gives `Int`, a string-literal kind gives `String`. The `explicit-type`
	 * autofix reads it to annotate a field / parameter whose initializer is a literal
	 * of a statically-certain type. Optional; unset gives the autofix nothing to infer
	 * from literals.
	 */
	public var literalTypeNames: Null<Map<String, String>>;

	/**
	 * The language's core value types, as a typer decides which parameter a call binds an argument to by them
	 * (`ArgumentSlots`): `names` are types each of which means the one built-in type in every file that declares no type
	 * of that name (Haxe `Bool`, `String`, `Int`, `Float`), two of which unify only when they are the same or `widens`
	 * says so (`Int` to `Float`, proved on Haxe 4.3.7: `f(?x:Float, ?s:String)` called `f(1)` binds `x`, called `f(true)`
	 * skips both); arithmetic over core numbers (`arithmeticKinds`) yields the `integer` type or the `real` one. Every
	 * other type — an abstract converting through `@:from` / `@:to`, a type parameter, `Dynamic` — is undecided.
	 * Optional; unset decides nothing.
	 */
	public var coreValueTypes: Null<CoreValueTypes>;

	/**
	 * The binary operators whose result over core numbers (`coreValueTypes`) is a core number: the `integer` type when
	 * every operand is one and the operator is not one of `realArithmeticKinds`, the `real` type otherwise (Haxe 4.3.7
	 * `$type`: `Int + Int`, `Int % Int` are `Int`, `Int / Int` and any `Float` operand `Float`); `negationKind` keeps its
	 * operand's type. Optional; unset types no arithmetic.
	 */
	public var arithmeticKinds: Null<Array<String>>;

	public var realArithmeticKinds: Null<Array<String>>;

	/**
	 * The binary operators whose result over core value types (`coreValueTypes`) is the `boolean` type whatever their
	 * operands — a comparison, a logical operator (Haxe 4.3.7 `$type`: `i < f`, `s == s`, `b && nb` are `Bool`); `notKind`
	 * is their unary sibling. An abstract may overload any of them, so over another type the result is undecided.
	 * Optional; unset types none.
	 */
	public var booleanOperatorKinds: Null<Array<String>>;

	/**
	 * The kinds of an anonymous structure's PLAIN fields: written with a type, readable and writable, no accessor, not
	 * final (Haxe's short syntax, `a: Int` and `?b: String`). A structure of them alone prints as its fields and their
	 * types, which is what an object literal typed against it is (`typer.ml`, `type_object_decl`). Optional; unset reads
	 * none.
	 */
	public var plainStructureFieldKinds: Null<Array<String>>;

	/**
	 * The static extensions that test the ends of a string, as a guard over a string the analysis knows is decided:
	 * `module` declares them (Haxe `StringTools`), `suffix` tests the end (`endsWith`), `prefix` the start
	 * (`startsWith`). Optional; unset decides no such guard.
	 */
	public var stringAffixTests: Null<{ module: String, suffix: String, prefix: String }>;

	/**
	 * The std structure a value is iterable as (Haxe `Iterable`), and the std types that unify with it, each by the type
	 * parameter that is its element there — what binds `A` when such a value is handed to a parameter written as that
	 * structure of a type parameter (`Lambda.iter<A>(it:Iterable<A>, …)`). Proved on Haxe 4.3.7: `Lambda.iter(xs, c -> …)`
	 * types `c` as the element of an `Array<T>` (0), a `List<T>` (0), an `Iterable<T>` (0) and the VALUE of a `Map<K, V>`
	 * (1); a `haxe.ds.Vector` has no `iter` (it is no `Iterable`), and an `Iterator` is none either. Optional; unset binds
	 * nothing.
	 */
	public var iterableTypeName: Null<String>;

	public var iterableElementTypeParams: Null<Map<String, Int>>;

	/**
	 * The array-literal node kind (Haxe `ArrayExpr`, whose children are the element
	 * expressions) — the `explicit-local-type` autofix annotates a local whose
	 * initializer is a NON-EMPTY array literal of one KNOWN literal element type as
	 * `Array<T>` (a non-empty literal pins the element type, so the annotation
	 * re-states the compiler's inference). Optional; unset disables array inference.
	 *
	 * SEAM: `redundant-parens` reads it (with `callKind` / `newExprKind`) as a SPLICING host —
	 * see `spliceSensitiveExprKinds`. `string-literal-dup` reads it as the DATA-TABLE host: a
	 * collection literal whose entries are all plain string literals is a vocabulary, and its
	 * entries are exempt from the repeated-literal advisory. That consumer needs the kind and
	 * not a shape test, because the shapes that merely LOOK like one (a constructor call, a
	 * conditional-compilation expression) leak — see `StringLiteralDup.isTable`.
	 */
	public var arrayLiteralKind: Null<String>;

	/**
	 * The object-literal node kind (Haxe `ObjectLit`, whose children are the
	 * `objectFieldKind` fields) — `try-catch-null-guard` reads it as one of the
	 * expression shapes that are NON-NULL by construction, the gate that lets it
	 * move a null guard into the catch clauses. Optional; unset just narrows that
	 * whitelist by one shape.
	 */
	public var objectLiteralKind: Null<String>;

	/**
	 * The DELIMITED container kinds — nodes whose source ends at their own closing delimiter and whose
	 * children are entries a new one can be appended to. `add-element --append` addresses one
	 * (`AddElement.appendElement`, which finds the closer by scanning back from the span's end). Haxe:
	 * the array / object literals, a call and `new T(...)`, a block and the brace-bodied switches; type
	 * bodies are recognised separately (`RefactorSupport.typeDeclOf`). JSON: `Array` and `Object`.
	 * Optional; unset leaves `--append` with the type bodies only.
	 */
	public var delimitedContainerKinds: Null<Array<String>>;

	/**
	 * The COMMA container kinds — the delimited containers whose entries are separated by `,`, so an
	 * insert next to an entry splices `, x` and a removal takes one `,` with the entry
	 * (`AddElement`, `ElementSpan.elementCut`). Read where an entry's separator cannot be seen in the
	 * source, a single-entry list; with two or more entries the adjacent `,` already answers. A subset
	 * of `trailingCommaHostKinds` that is NOT that list: a Haxe anonymous structure type accepts a
	 * trailing `,` after a `name:Type` field but separates `var` fields with `;`, so the shape alone
	 * cannot say which an insert needs. Haxe: `ArrayExpr`, `ObjectLit`, `Call`, `NewExpr`. JSON:
	 * `Array`, `Object`. Optional; unset makes only an adjacent `,` count.
	 */
	public var commaContainerKinds: Null<Array<String>>;

	/**
	 * The token that separates two entries of a comma container, for a grammar that builds no `Constructs` (a data format):
	 * an insert into such a list splices it. A grammar with `Constructs` answers through `Constructs.listSeparator` and leaves
	 * this unset. Unset in both makes an insert into a comma list refuse.
	 */
	public var listSeparator: Null<String>;

	/**
	 * Node kinds whose span ENDS with the closing delimiter of a comma-separated list
	 * whose elements are the node's own children, so a `,` between the LAST child and
	 * that delimiter is a redundant trailing comma. The parser absorbs such a comma
	 * into the host's own span - no node marks it - which is why
	 * `redundant-trailing-comma` finds it by span arithmetic rather than by a tree
	 * walk, and requiring the closer to be the host's own last byte is what separates
	 * a trailing comma from a separator (a separator always has an element after it).
	 * Haxe: the array / map literal (`ArrayExpr`), the object literal (`ObjectLit`),
	 * the anonymous structure type (`Anon`), a call (`Call`), `new T(...)` (`NewExpr`)
	 * and a metadata argument list (`MetaCall`). A PARAMETER list is deliberately not
	 * listed - its host's span runs on past the `)` over a return type and a body, so
	 * that check reaches it through `paramKinds` instead; a kind in BOTH lists is read
	 * as a host (this arm answers first).
	 *
	 * Two conditions a host must meet. No child of it may END after the list's last
	 * element - a child that is not an element is fine as long as it comes first, as
	 * Haxe's `Call` callee does. And its list must accept a trailing separator after
	 * EVERY element kind it can end with; when only some qualify, list the host here
	 * and declare the rest in `mandatoryTrailingCommaChildKinds` (Haxe's `Anon` mixes
	 * both). Optional; unset leaves the check with only its parameter-list arm.
	 */
	public var trailingCommaHostKinds: Null<Array<String>>;

	/**
	 * Node kinds an ELEMENT of a comma-separated list may have whose following `,` is
	 * MANDATORY rather than redundant, vetoing `redundant-trailing-comma` for the list
	 * that ends in one. Haxe: `ExtendsField`, the `> Base` entry of an anonymous
	 * structure type - `{> Base,}` compiles and `{> Base}` is `Expected ,`, and with
	 * two entries only `{> A, > B,}` is accepted. The veto is keyed on the LAST
	 * ELEMENT, not on the host, because the same host mixes both: `{> Base, x:Int,}`
	 * ends in an ordinary field and its comma IS redundant. The writer knows the same
	 * fact from the other side (`anyparse.format.TrailingCommaPolicy` - such a
	 * construct never carries the removable flag), so the two layers must agree; a
	 * kind missing here is a `--fix` that produces source the compiler rejects.
	 * Optional; unset vetoes nothing.
	 */
	public var mandatoryTrailingCommaChildKinds: Null<Array<String>>;

	/**
	 * Maps a String method name to the FIXED type its call returns on a String
	 * receiver (`split` → `Array<String>`; `substr` / `substring` / `charAt` /
	 * `toUpperCase` / `toLowerCase` / `toString` → `String`; `indexOf` /
	 * `lastIndexOf` → `Int`). The `explicit-local-type` autofix annotates a local
	 * whose initializer is `recv.method(...)` where `recv` is provably a String — a
	 * string literal, or a variable whose declared type resolves to `String` (a
	 * `Null<String>` narrowed in a guard included) — with the tabled return type. A
	 * method whose return depends on generics / inference (`map` / `filter`) or that
	 * returns a nullable (`charCodeAt` → `Null<Int>`) is deliberately ABSENT, so it
	 * stays report-only — coverage never trumps soundness. Optional; unset disables
	 * the string-receiver method-return inference.
	 */
	public var stringLiteralMethodReturns: Null<Map<String, String>>;

	/**
	 * Maps a simple `Type.method` name of a stdlib / macro-API STATIC function to the
	 * FIXED, non-generic type its call returns (`Context.resolvePath` → `String`,
	 * `Context.currentPos` → `haxe.macro.Expr.Position`, `Date.now` → `Date`). The
	 * `explicit-local-type` autofix annotates a local whose initializer is
	 * `Type.method(...)` — the receiver a genuine TYPE reference (not a value binding),
	 * unshadowed by a same-named indexed project type — with the tabled return type; the
	 * display oracle is BLIND inside a macro function, so this table is the only route to a
	 * sound annotation there. A call whose return depends on generics / inference is
	 * deliberately ABSENT, so it stays report-only. Optional; unset disables the
	 * static-method-return inference.
	 */
	public var staticMethodReturns: Null<Map<String, String>>;

	/**
	 * Maps a simple `Type.method` name of a stdlib INSTANCE method to the FIXED,
	 * non-generic type its call returns, for the methods whose std source leaves the
	 * return type INFERRED — `haxe.ds.Map`'s abstract wrappers are written
	 * `public inline function exists(key:K) return this.exists(key);`, so
	 * `TypeInfoProvider.returnTypes` has no entry and `MemberLookup.returnNominalOf`
	 * answers null however wide the resolution scope is. The value is the type the
	 * forwarded-to underlying declares (`haxe.Constraints.IMap.exists(k:K):Bool`), which
	 * is fixed on every target.
	 *
	 * A consumer reads it as a FALLBACK behind the index — a written annotation always
	 * wins — and must gate it on `NominalTypes.shadowedByNonStdType`, exactly as
	 * `staticMethodReturns` is gated: the moment the receiver's simple name may mean a non-std
	 * file's type where it is written, the table is the WRONG answer, and an index that merely failed to
	 * answer is no evidence that it was not (a project `Map` whose own `exists` is
	 * unannotated resolves to null too). A method whose return depends on generics /
	 * inference (`Map.get` → `Null<V>`) is deliberately ABSENT. Optional; unset disables
	 * the fallback.
	 */
	public var instanceMethodReturns: Null<Map<String, String>>;

	/**
	 * Node kinds that constitute a value-returning `return <expr>` — both the statement
	 * form (`ReturnStmt`) and the expression form (`ReturnExpr`, e.g. a `return` inside
	 * a ternary or an expression-bodied function). The `explicit-type` autofix infers a
	 * `: Void` return type only when a function's own scope holds NONE of these; a bare
	 * `return;` (the separate `voidReturnKind`) does not count. Optional; unset disables
	 * the Void return-type inference.
	 *
	 * SEAM: must be a SUPERSET — it has to contain `returnStatementKind`'s kind plus
	 * every expression-form return kind. `explicit-type`'s Void inference (this field)
	 * and `prefer-ternary-return` (`returnStatementKind`) must agree on what a value
	 * return is: a plugin that sets one without the other makes the two checks disagree.
	 */
	public var valueReturnKinds: Null<Array<String>>;

	/**
	 * Node kinds that constitute a `throw` (Haxe `ThrowStmt` / `ThrowExpr`). The
	 * `explicit-type` autofix skips its `: Void` inference for a function whose own
	 * scope contains one: a throw-only body unifies with any return type, so
	 * annotating `: Void` would break a caller that uses the call as a value.
	 * Optional; unset disables the throw guard.
	 */
	public var throwKinds: Null<Array<String>>;

	/**
	 * The block-body node kind (`BlockBody`) — a function whose body is a `{ … }` block.
	 * The `explicit-type` autofix infers a `: Void` return type only for such functions;
	 * an expression-bodied (`function f() expr;`) or bodyless (interface / extern) member
	 * is left report-only, its return type being uncertain. Optional; unset disables the
	 * Void return-type inference.
	 *
	 * SEAM: must be one of `functionBodyKinds` — the block flavor of that function-body
	 * marker set (`BlockBody`, alongside `ExprBody` / `NoBody`).
	 */
	public var blockBodyKind: Null<String>;

	/**
	 * The language's unit / void type NAME exactly as it is written in a return-type
	 * annotation (Haxe `Void`). `guard-return`'s implicit-tail arm compares a function's
	 * DECLARED return type's source text to it to prove that a value-less `return;`
	 * compiles before inserting one. Optional; unset → a function carrying ANY declared
	 * return type is refused and only the un-annotated / no-value-return inference path
	 * remains.
	 */
	public var voidTypeName: Null<String>;

	/**
	 * The metadata tag requesting a final class (Haxe `@:final`) — the
	 * `prefer-final-class` check flags it on a class declaration and its `--fix`
	 * replaces the meta with the `final` class modifier. Optional; unset (or a
	 * missing class-decl kind) makes the check a no-op.
	 */
	public var finalClassMetaName: Null<String>;

	/**
	 * The metadata tags whose presence on a type declaration means the language forbids STATIC
	 * members there — Haxe `@:generic`, which rejects them outright ("A generic class can't have
	 * static fields", verified on 4.3.7). A fix that would ADD a static member to a type must ask
	 * this first; `naming`'s constant-hoist arm does. Optional; unset → no type is refused, which
	 * is the right default for a grammar whose statics are unconditional.
	 */
	public var staticlessTypeMetaNames: Null<Array<String>>;

	/**
	 * The plain class-declaration node kind (Haxe `ClassDecl`) — a `finalClassMetaName`
	 * meta on one is a `@:final class` the modifier replaces; the `prefer-final-class`
	 * fix removes the meta and inserts `final ` before the class keyword. Optional.
	 */
	public var plainClassDeclKind: Null<String>;

	/**
	 * The already-`final` class-declaration node kind (Haxe `FinalDecl`, the `final
	 * class` projection) — a `finalClassMetaName` meta on one is a REDUNDANT `@:final
	 * final class`; the `prefer-final-class` fix removes the meta only. Optional.
	 */
	public var finalClassDeclKind: Null<String>;

	/**
	 * The member-host kind of a `final`-modified method (Haxe `FinalModifiedMember`).
	 * The grammar folds a method's `final` modifier into this wrapper instead of
	 * emitting it as a sibling modifier node, and nests any modifier written after
	 * `final` as the wrapper's children. The `modifier-order` check ranks the
	 * wrapper's leading `final` keyword by `finalModifierRankKind` and treats those
	 * nested modifiers as the tail of the modifier run, so `final` is enforced last
	 * (`override -> public/private -> static -> inline -> final`). Optional; unset
	 * makes the check ignore method `final`.
	 */
	public var finalModifierMemberKind: Null<String>;

	/**
	 * The sentinel entry in `modifierOrderKinds` that ranks a `final`-modified
	 * method's `final` keyword. No real node carries this kind — the `final` modifier
	 * is folded into `finalModifierMemberKind` — so it exists only to give `final` a
	 * rank in the order table. Optional; paired with `finalModifierMemberKind`.
	 */
	public var finalModifierRankKind: Null<String>;

	/**
	 * The declaration kinds that fold a modifier in, each to the kind the declaration has without it (Haxe
	 * `AbstractClassDecl` to `ClassDecl`, `LocalInlineFnStmt` to `LocalFnStmt`; the class inside a `final` wrapper to
	 * `ClassDecl`). The modifier is the first token the kind, or its wrapper, matches itself. Optional; an op that replaces
	 * a declaration then answers for no folded modifier.
	 */
	public var foldedModifierPlainKinds: Null<Map<String, String>>;

	/**
	 * The `break` statement node kind — lets `prefer-find` confirm the second statement
	 * of a `{ r = x; break; }` first-match loop body is a `break` (not a `continue`,
	 * which finds the last match). Optional; unset disables `prefer-find`'s break form.
	 */
	public var breakStatementKind: Null<String>;

	/**
	 * The `continue` statement node kind (Haxe `ContinueStmt`) — lets `loop-guard`
	 * recognise a leading `if (c) continue;` loop-body guard. Optional; unset makes the
	 * check a no-op.
	 */
	public var continueStatementKind: Null<String>;

	/**
	 * The `break` node kind in EXPRESSION position (Haxe `BreakExpr`) — what a statement written without its
	 * semicolon projects (`if (c) break else continue;` holds `ExprStmt(BreakExpr)`), so a flow reader finds
	 * the jump behind the statement wrapper. Optional; unset leaves such a jump a plain statement.
	 */
	public var breakExpressionKind: Null<String>;

	/** The `continue` node kind in EXPRESSION position (Haxe `ContinueExpr`), as `breakExpressionKind` says. Optional. */
	public var continueExpressionKind: Null<String>;

	/**
	 * Loop-statement kinds whose LAST child is the loop body (Haxe `ForStmt` /
	 * `WhileStmt`) — `loop-guard` reads the body off the last child to flag a leading
	 * `if`-continue guard liftable to the loop header. A `do … while` is excluded (its
	 * body is not the last child; it lives in `doWhileLoopKinds`).
	 *
	 * A SECOND consumer asks a SOUNDNESS question of the same set, so its COMPLETENESS
	 * is load-bearing here and not only its usefulness to `loop-guard`:
	 * `RefactorSupport.ctorPrefixUnconditional` scans a constructor prefix for a loop,
	 * a loop being the one statement shape that cannot be proven to COMPLETE. A kind
	 * missing from this set lets a NESTED loop of that kind slip through that scan —
	 * `DoWhileStmt` is missing on the Haxe grammar, by the body-position split above; a
	 * TOP-LEVEL one is still refused, by the predicate's own kind whitelist. Unlike
	 * `controlExitKinds`, this seam does NOT make that predicate fail closed when unset:
	 * the loop half of its scan simply goes inert.
	 *
	 * Optional; unset makes `loop-guard` a no-op.
	 */
	public var loopStatementKinds: Null<Array<String>>;

	/**
	 * Loop kinds whose FIRST child is the loop body and whose condition is the LAST
	 * child (Haxe `DoWhileStmt`, the `do … while` statement, and `DoWhileExpr`, the same
	 * loop in expression position: a lambda body, an `if` branch) — the body-first
	 * counterpart of `loopStatementKinds`. The `guard-continue` check reads the body
	 * off `children[0]` to de-nest a trailing `if (c) { … }` into an `if (!c) continue;`
	 * guard. Optional; unset makes `guard-continue` skip do-while loops.
	 */
	public var doWhileLoopKinds: Null<Array<String>>;

	/**
	 * The range / interval node kind (`a...b`) — lets `prefer-find` skip a loop over a
	 * range: its `IntIterator` is not an `Iterable`, so a `Lambda.find` rewrite would
	 * not compile. Optional; unset means range loops are not specially excluded.
	 */
	public var intervalKind: Null<String>;

	/**
	 * The `while` statement node kind (Haxe `WhileStmt`) — lets `prefer-range-loop`
	 * recognise a `while (i < B)` counter loop adjacent to its `var i = A;`
	 * declaration. Optional; unset makes the check a no-op.
	 */
	public var whileStmtKind: Null<String>;

	/**
	 * The kind of a `while` in EXPRESSION position — the header of a `while` array comprehension
	 * (`[while (c) e]`), which the Haxe grammar projects as a different kind from the statement
	 * form. Optional: a grammar without a while-comprehension leaves it unset, and the checks that
	 * read it then see the statement form only.
	 */
	public var whileExprKind: Null<String>;

	/**
	 * The strict less-than comparison node kind (Haxe `Lt`) — `prefer-range-loop`
	 * flags only the `i < B` condition form (`<=` / reversed / `!=` are not an
	 * `A...B` range). Optional; unset makes the check a no-op.
	 */
	public var ltKind: Null<String>;

	/**
	 * The post-increment node kind (Haxe `PostIncr`, `i++`) — `prefer-range-loop`
	 * requires the loop body's trailing statement to be exactly `i++`. Optional;
	 * unset makes the check a no-op.
	 */
	public var postIncrKind: Null<String>;

	/**
	 * The less-than-or-equal comparison node kind (Haxe `LtEq`) — `prefer-range-loop` reads
	 * it for the `while (i++ <= B)` / `while (++i <= B)` step-in-condition forms. Optional;
	 * unset turns those two forms off.
	 */
	public var lteKind: Null<String>;

	/**
	 * The pre-increment node kind (Haxe `PreIncr`, `++i`) — `prefer-count` accepts it beside
	 * `postIncrKind` as the counter's step. Optional; unset narrows that rule to `i++` / `i += 1`.
	 */
	public var preIncrKind: Null<String>;

	/**
	 * Top-level type-declaration kinds that constitute a documentable public API
	 * surface (Haxe `ClassDecl` / `FinalDecl` / `AbstractClassDecl` / `AbstractDecl`
	 * / `InterfaceDecl` / `EnumDecl` / `TypedefDecl`). The `doc-coverage` check flags
	 * one declared at module scope without a leading doc comment (unless a preceding
	 * `private` modifier makes it module-private). Optional; unset makes the check's
	 * type-level requirement a no-op.
	 */
	public var typeDeclKinds: Null<Array<String>>;

	/** The type-ALIAS declaration kind (Haxe `TypedefDecl`, `typedef A = B`), one of `typeDeclKinds`. Optional. */
	public var typeAliasDeclKind: Null<String>;

	/**
	 * The module's own package / namespace declaration kind (Haxe `PackageDecl`) — the
	 * ONE top-level child that names the module rather than importing into it, and always
	 * its first. `misplaced-type-doc` uses it to tell a FILE header (a block above the
	 * package statement, which belongs to the file) from a doc written for the module's
	 * type but stranded above the imports. Optional; unset makes that check a no-op.
	 */
	public var packageDeclKind: Null<String>;

	/**
	 * Member-host container kinds whose members are IMPLICITLY public (Haxe
	 * `InterfaceDecl`) — as opposed to `visibilityContainerKinds`, where a member is
	 * public only with an explicit `public` modifier. The `doc-coverage` check treats
	 * every member of one of these as public API. Optional; unset means no such
	 * container exists.
	 */
	public var interfaceDeclKinds: Null<Array<String>>;

	/**
	 * The public-visibility modifier kind (Haxe `Public`) — the entry of
	 * `visibilityModifierKinds` that grants public access. The `doc-coverage` check
	 * treats a `visibilityContainerKinds` member whose modifier run carries one as
	 * public API. Optional; unset makes the check treat class/abstract members as
	 * never explicitly public.
	 */
	public var publicModifierKind: Null<String>;

	/** The `private` visibility modifier kind (Haxe `Private`), the twin of `publicModifierKind`. Optional. */
	public var privateModifierKind: Null<String>;

	/**
	 * Type-declaration kinds that are PLAIN CLASSES — nominal types with no
	 * implicit-conversion semantics (no `@:from` casts, no aliasing), as they
	 * appear in the `SymbolIndex` (Haxe `ClassDecl`; a `final class` is
	 * normalised to it by `typeDeclOf`). `FieldWriteIndex.hasUnresolvedWriteTargeting`
	 * frees a candidate field only when its declared type resolves to exactly one
	 * of these — any other kind (abstract, interface, typedef, enum) could accept
	 * a builtin-typed value through an implicit conversion or aliasing, so the
	 * candidate stays poisoned. Optional; unset disables the targeting bail.
	 */
	public var classDeclKinds: Null<Array<String>>;

	/**
	 * The type a type NAME read as a value carries, by the kind of the declaration it names: the name given here applied
	 * to the type (Haxe 4.3.7 `type_module_type`: a class or an interface is a `Class<T>`, an enum an `Enum<T>`). A kind
	 * it does not list names no value the typer spells. Optional; unset types no type name read as a value.
	 */
	public var typeValueTypeNames: Null<Map<String, String>>;

	/**
	 * The word a configuration names each top-level type-declaration kind by, keyed by the kind
	 * `RefactorSupport.typeDeclOf` reports (Haxe `TypedefDecl` -> `typedef`, a `final class` under
	 * `ClassDecl` -> `class`). Several kinds may share one word. `module-type-order` reads its
	 * `kindOrder` option through it, so a configuration spells what a reader of the source sees and
	 * never a node kind. Optional; unset leaves every declaration unranked by kind.
	 */
	public var typeDeclKindWords: Null<Map<String, String>>;

	/**
	 * Maps a container type's SIMPLE name to the index of the type parameter that
	 * its index-access `x[k]` yields (Haxe `Map<K, V>` → 1, `Array<T>` → 0).
	 * `FieldWriteIndex` uses it to resolve the receiver of a
	 * `container[key].field = …` write to the container's ELEMENT type. Only
	 * containers whose index access provably yields the listed parameter belong
	 * here; any other container type leaves the write unresolved. Optional; unset
	 * makes every index-access receiver unresolved.
	 */
	public var indexedElementTypeParams: Null<Map<String, Int>>;

	/**
	 * SIMPLE names of the ARRAY type — the sequential container whose `push` appends one element
	 * at the END and whose literal notation is the empty-array initializer (Haxe `['Array']`).
	 *
	 * The question a rewrite over `[]` + `push` must ask before it fires: a user `abstract` over
	 * `Array<T>` may declare its own `push` with entirely different semantics (`this.unshift(v)`
	 * prepends), so `final s:Stack<Int> = []; s.push(1); s.push(2);` is NOT the literal `[1, 2]`.
	 * Only a binding whose declared type names one of these is provably the plain array; an
	 * UNANNOTATED `= []` infers its type from the literal and needs no entry.
	 *
	 * Optional; unset leaves every ANNOTATED binding unprovable, which costs REACH — a consumer
	 * then fires only on the inferred form.
	 */
	public var arrayTypeNames: Null<Array<String>>;

	/**
	 * Scope-introducing node kinds whose OWN name binds the ITERATION KEY-OR-ELEMENT and whose
	 * FIRST NON-BINDER child is the iterable expression (Haxe `ForStmt` / `ForExpr`). Lets a
	 * consumer answer the type of a `for` binder, which no `:Type` annotation covers: the binder
	 * has none, so `TypeInfoProvider.declaredTypes` has no entry for it and the element type can
	 * only come from the iterable.
	 *
	 * "First NON-binder child" rather than `children[0]`: a key-value iteration carries its VALUE
	 * binder as an `iterationValueBinderKinds` node ahead of the iterable, so a consumer that
	 * indexes `children[0]` blindly reads the binder where it wanted the iterable.
	 *
	 * DISTINCT from the singular `forStmtKind`, which names the STATEMENT kind
	 * `redundant-map-iter-key` reads a discarded key off: this is the BINDER question, so it
	 * also lists the comprehension / expression form of the loop, whose binder scopes exactly
	 * the same way. Optional; unset makes the for-binding element-type arm a no-op (every
	 * binder stays unresolved, which is the conservative direction).
	 */
	public var iterationBindingKinds: Null<Array<String>>;

	/**
	 * Node kinds carrying the VALUE binder of a key-value iteration — the `v` in Haxe's
	 * `for (k => v in m)` (`KeyValueBinder`). The node is a direct child of an
	 * `iterationBindingKinds` loop, sits BEFORE the iterable child, carries the bound name on
	 * itself and spans exactly that identifier.
	 *
	 * Two independent jobs. A consumer reading the loop's OPERANDS must skip these to reach the
	 * iterable (see `iterationBindingKinds`). A consumer collecting BOUND NAMES must include
	 * them: the loop node's own `name` is the KEY only, so a scan keyed on it alone misses every
	 * value binder — the blindness that made shadow scans read the loop's header TEXT instead.
	 *
	 * Optional; unset means the grammar has no separate value binder. OBLIGATION on a grammar that
	 * DOES have key-value iteration: publish the kind here. Consumers read an unset field as "no
	 * loop binds two names", so a grammar that binds two and names neither kind here leaves them
	 * unable to tell a KEY binder (`iterationKeyTypes`) from a VALUE one
	 * (`iterationElementTypeParams`) and would type a key as the element. Unset is only safe when
	 * no loop in the grammar binds a second name.
	 */
	public var iterationValueBinderKinds: Null<Array<String>>;

	/**
	 * Maps a container type's SIMPLE name to the index of the type parameter a `for` iteration
	 * over it YIELDS (Haxe `Array<T>` → 0, `Map<K, V>` → 1, since iterating a map yields its
	 * VALUES). Only containers whose iteration provably yields the listed parameter belong
	 * here; any other container leaves the binder unresolved.
	 *
	 * The same entry answers for a key-value loop's VALUE binder, which is the same yield — so an
	 * entry is admissible only when the container's single-binder element type and its key-value
	 * VALUE type coincide. They can diverge in principle (a type is free to declare unrelated
	 * `iterator()` and `keyValueIterator()`), and a consumer of this map may license a rewrite off
	 * the answer, so a divergent container must be left out rather than approximated.
	 *
	 * A DIFFERENT question from `indexedElementTypeParams`, which answers what INDEX ACCESS
	 * `x[k]` yields. The two happen to agree on the three container names they share, but the
	 * questions are independent — a container can be iterable without being indexable and vice
	 * versa — so they must not be merged. Optional; unset makes the for-binding element-type
	 * arm a no-op.
	 */
	public var iterationElementTypeParams: Null<Map<String, Int>>;

	/**
	 * What the KEY binder of a key-value iteration over a container is typed as, keyed by the container's SIMPLE name
	 * (Haxe `Map<K, V>` → its argument 0; `Array<T>` → the integer position, which no argument names). A container whose
	 * key type is not one of the two stays out, as does one with no key-value iteration. Optional; unset leaves every key
	 * binder untyped.
	 */
	public var iterationKeyTypes: Null<Map<String, IterationKey>>;

	/**
	 * The paths a container name of `indexedElementTypeParams` / `iterationElementTypeParams` denotes as the STANDARD type
	 * those maps describe, keyed by that simple name (Haxe `List` -> `List`, `haxe.ds.List`): a project or library type
	 * bearing the name is another type, whose element only its own `iterator()` / `next()` say. A reader whose name is not
	 * provably one of these paths (`CallGraphImports.isStandard`) leaves the listed parameter alone. Optional; unset
	 * makes the call graph read no container's listed parameter.
	 */
	public var standardContainerPaths: Null<Map<String, Array<String>>>;

	/**
	 * The containers whose single-binder iteration yields EXACTLY the values its key-value
	 * iteration does — in order, and under mutation of the container — keyed by SIMPLE name, each
	 * mapped to the fully-qualified path an `import` of the standard type would spell. A key-value
	 * loop over one of them may drop its unread key (`unused-loop-binder`, `redundant-map-iter-key`,
	 * through `NominalTypes.valueIterationProvable`); the path is how an import rebinding the name
	 * to another type is told apart from one naming the standard type. A container whose
	 * key-value iterator re-reads by key (a map) does not belong here. Optional; unset admits none.
	 */
	public var valueIterationTypes: Null<Map<String, String>>;

	/**
	 * The containers, by SIMPLE name, that an empty collection literal stands for — `[]` in Haxe is an `Array`. A loop
	 * over `e ?? []` whose `e` resolves to another container is not a plain "skip when null" (`prefer-null-guarded-loop`
	 * leaves it report-only). Optional; unset makes that check a no-op.
	 */
	public var emptyLiteralTypes: Null<Array<String>>;

	/**
	 * The containers whose key-value iteration RE-READS each value by key (a map), keyed by SIMPLE
	 * name and mapped to the standard path exactly as `valueIterationTypes` is. Their single-binder
	 * iteration yields the same values in the same order only while nothing changes the container:
	 * an entry the body removes, or a value it replaces, reads differently through the two. A
	 * key-value loop over one may drop its unread key when `MemberReach` proves the body cannot
	 * change it (`ValueIterationProof`). A class a value of such a type may be at run time must not be
	 * extended outside the standard library — `NominalTypes.keyedIterationContainer` vetoes it, since
	 * a subclass may override the iterators. Optional; unset admits none.
	 */
	public var keyedIterationTypes: Null<Map<String, String>>;

	/**
	 * For a `keyedIterationTypes` entry that is not itself the class its values are — an abstract over
	 * several (Haxe `Map`, whose value is an `IntMap`, a `StringMap`, an `ObjectMap` or an
	 * `EnumValueMap`) — the simple names of the classes it may hold, whose subclasses
	 * `NominalTypes.keyedIterationContainer` vetoes. A type with no entry holds only itself. Optional.
	 */
	public var keyedIterationHolders: Null<Map<String, Array<String>>>;

	/**
	 * Module-level declarations that bind an imported type under a LOCAL name — Haxe's
	 * `import a.B as C;` and `import a.B in C;` — whose node `name` is that local name. A question
	 * about which type a SIMPLE name denotes in a file must consult them: the alias hides any
	 * standard type of the same name. Optional; unset means the grammar has no import alias.
	 */
	public var importAliasKinds: Null<Array<String>>;

	/**
	 * The keyword each `importAliasKinds` kind writes before its alias — Haxe `ImportAliasDecl` → `as`,
	 * `ImportAliasInDecl` → `in` — for a rewriter that re-emits a repointed alias statement in its own
	 * spelling. Every `importAliasKinds` kind needs one: a statement whose keyword is unknown cannot be
	 * re-emitted, so a rewrite of it refuses.
	 */
	public var importAliasKeywords: Null<Map<String, String>>;

	/**
	 * Expression kinds whose SUBTREE escapes the type system (Haxe `untyped` —
	 * `UntypedExpr`). A write inside one has neither a trustworthy receiver type
	 * nor a trustworthy RHS type, so `FieldWriteIndex` treats the subtree like an
	 * opaque reification: every write target there is an unresolved write with an
	 * unknown RHS. Optional; unset means no such escape hatch exists.
	 */
	public var untypedKinds: Null<Array<String>>;

	/**
	 * Case-pattern BINDER kinds that carry the bound name on the node itself with
	 * no identifier child (Haxe `case var x:` — `Capture`). Pattern binders are
	 * invisible to the scope resolver, so `FieldWriteIndex` collects these names
	 * (with every name inside a `plainCasePatternKind` subtree) as potential
	 * shadowers that disable identifier-receiver resolution for the file.
	 * Optional; unset means only `plainCasePatternKind` subtrees are scanned.
	 */
	public var casePatternBinderKinds: Null<Array<String>>;

	/**
	 * Case-pattern node kinds that EVALUATE an expression while MATCHING — the Haxe
	 * extractor `Arrow` (`case f(_) => p:` calls `f` on the subject, then matches `p`
	 * against the result). A rewrite that makes a previously-unreachable arm reachable
	 * has to refuse these: reaching one newly RUNS its expression, exactly what a case
	 * guard would. Optional; unset models a family whose patterns evaluate nothing.
	 */
	public var casePatternExtractorKinds: Null<Array<String>>;

	/**
	 * The operator that joins an extractor's call to the pattern its result must match (Haxe
	 * `f(_) => p`), written without surrounding spaces. A rewrite that moves a call into a
	 * pattern slot needs this spelling, and `wildcardPatternName` as the placeholder for the
	 * matched value. Optional; unset closes every rewrite that would have to write an extractor.
	 */
	public var casePatternExtractorArrow: Null<String>;

	/**
	 * Type-declaration kinds with ALIASING semantics — a value's field access does
	 * not target the declared name itself: a typedef (an alias of another type) and
	 * an abstract (whose `@:forward` field access reaches the UNDERLYING type).
	 * `FieldWriteIndex` refuses to record a resolved write under such an owner —
	 * the write would be filed away from the type it actually mutates — and falls
	 * back to the unresolved bail. Optional; unset rejects nothing.
	 */
	public var aliasingDeclKinds: Null<Array<String>>;

	/**
	 * Node kinds EVERY child of which sits in a DELIMITED expression slot — one the
	 * surrounding construct bounds on both sides with its own hard tokens (bracket,
	 * separator, terminator or keyword) and parses at the loosest precedence, so no
	 * operator can bind across the boundary. A lone `parenKind` node there cannot be
	 * load-bearing and `redundant-parens` flags it. Haxe: the var / final
	 * initializer hosts (`VarStmt` / `FinalStmt` / `VarExpr` / `FinalExpr` /
	 * `VarMember` / `FinalMember` — `= expr` up to `;` or `,`), the value returns
	 * (`ReturnStmt` / `ReturnExpr` — the `return` keyword parses its value as a full
	 * expression), the array / map literal (`ArrayExpr` — `[` `,` … `,` `]`), the
	 * object-literal field (`Field` — `:` … `,` or `}`), `new T(args)`
	 * (`NewExpr`) and the `${ … }` string interpolation (`Block` — `${` … `}`,
	 * whose one expression child the compiler slices out on brace count and parses
	 * standalone). A host may also carry non-expression children (a type annotation,
	 * a type argument); those never project as `parenKind`, so listing the host is
	 * still exact. Read by `redundant-parens` and by `prefer-ternary-expression`, which asks
	 * the same question from the other side — a bare `?:` may only LAND in such a slot.
	 * Optional; unset leaves `redundant-parens` with only its double-paren arm and makes
	 * `prefer-ternary-expression` (with `delimitedTailChildKinds` / `parenKind` also unset)
	 * accept no slot at all, i.e. inert.
	 */
	public var delimitedAllChildKinds: Null<Array<String>>;

	/**
	 * Node kinds whose children are delimited EXCEPT the first — a head plus a
	 * delimited tail. Haxe: `Call` (the callee at child 0 is NOT delimited —
	 * `(a ? b : c)(x)` needs its parens — while every argument after it is bounded
	 * by `(` / `,` … `,` / `)`), `IndexAccess` (the receiver at child 0 is likewise
	 * an operand position, while the index at child 1 is bounded by the `[` and `]`
	 * themselves and parses at the loosest precedence — `arr[untyped i]`,
	 * `arr[if (c) 1 else 2]`, `arr[@:privateAccess q.v]` all compile bare), and the
	 * assignment family (`Assign` and the compound `*Assign` forms: the target at
	 * child 0 is an operand position, the right-hand side is not — those operators
	 * are the loosest precedence tier AND right-associative, so their right operand
	 * is parsed as a full expression that already reaches the slot's terminator).
	 * Read by `redundant-parens` together with `delimitedAllChildKinds`, and by
	 * `prefer-ternary-expression` for the slot a bare `?:` may land in (child 0
	 * excluded there too). Optional; unset lists no such host.
	 */
	public var delimitedTailChildKinds: Null<Array<String>>;

	/**
	 * Expression kinds whose own syntax can CONSUME the separator that ends a
	 * delimited slot, so a `parenKind` wrapping one must KEEP its parentheses even
	 * there. Haxe: the expression-position declarations `VarExpr` / `FinalExpr` —
	 * their multi-declaration form (`var a = 1, b = 2`) reaches past the `,` that
	 * separates a call argument, an array element, an object field or a second
	 * declarator. The reachable case in practice is a `macro` quotation around one,
	 * which re-enters the unrestricted expression parse that allows the
	 * continuation: `f((macro final w = 1), x)` unwrapped becomes
	 * `f(macro final w = 1, x)`, where the compiler reads `x` as a second declarator
	 * and rejects the whole call.
	 *
	 * The hazard is positional, not structural: it exists only while the greedy
	 * construct is the RIGHTMOST thing inside the parens, with no bracket of its own
	 * closing after it. `redundant-parens` therefore walks the interior's LAST child
	 * while that child ends where its parent ends — which reaches through a metadata
	 * wrapper (`@:m macro final w = 1`), a ternary / `if`-`else` whose last branch is
	 * one, and a trailing binary operand, and correctly stops at a bracket-closed
	 * host (`q(macro final w = 1)`, `[macro final w = 1]`, `{k: macro final w = 1}`),
	 * whose closing token already bounds the construct. Optional; unset excludes
	 * nothing.
	 */
	public var separatorGreedyExprKinds: Null<Array<String>>;

	/**
	 * Expression kinds whose meaning is POSITION-SENSITIVE — the construct expands to
	 * a different ARITY when it is directly an argument / element of a splicing host
	 * than when anything, a `parenKind` included, wraps it. Removing that paren is a
	 * silent rewrite: it changes the call, not the syntax, so nothing rejects it.
	 * Haxe: `DollarReifExpr`, the `$x{…}` macro-reification kind. Its `$a{}` form
	 * splices an `Array<Expr>` into the surrounding argument / element list, so
	 * `macro g(($a{args}))` builds a ONE-argument call and `macro g($a{args})` a
	 * two-argument one; wrapping it in a paren is what suppresses the splice.
	 *
	 * `redundant-parens` tests it at the paren's DIRECT child, and only in the slots
	 * of a splicing host — the existing `callKind` / `arrayLiteralKind` /
	 * `newExprKind` seams. Nothing else splices, so an object-literal field value or
	 * a var initializer is left to the ordinary rules. The sibling `$b{}` / `$v{}` /
	 * `$i{}` / `$p{}` forms share this one kind and are arity-neutral, so listing the
	 * kind is deliberately conservative there: it costs a missed cleanup, never a
	 * wrong rewrite. Optional; unset excludes nothing.
	 */
	public var spliceSensitiveExprKinds: Null<Array<String>>;

	/**
	 * Expression kinds that stand, inside an `opaqueKinds` quotation, for an AST spliced in at build time
	 * (Haxe: `$e`, `$e{…}`, `${…}` and the other `$x{…}` forms). A check that reads only shape inside a
	 * quotation cannot see what one holds - a declaration, a block - so it treats a statement made of one as
	 * unknown and leaves it alone. Optional; unset makes no statement a splice.
	 */
	public var spliceKinds: Null<Array<String>>;

	/**
	 * Expression kinds that bind STRICTLY TIGHTER than the ternary `?:` operator, so a
	 * `parenKind` wrapping one as a ternary CONDITION (`(e) ? a : b`) is redundant —
	 * unwrapping it re-parses to the same tree. A fail-closed WHITELIST: a kind absent
	 * from it keeps its parentheses, because the loose / right-greedy kinds (assignment,
	 * a nested ternary, an arrow lambda, `untyped` / `macro` / a metadata wrapper, a
	 * block-like `if` / `switch` expression) would otherwise ABSORB the `? … : …` on
	 * unwrap and change the parse. Haxe: the comparison / boolean / null-coalescing /
	 * arithmetic / bitwise / shift binary operators, the interval and `is` operators,
	 * the unary prefixes and in/decrement, and the primary atoms (identifier, literal,
	 * call, field / index access, array literal, `new`). Object literals and casts are
	 * deliberately omitted (a leading `{` is block-ambiguous; a cast condition is rare)
	 * — both cost only a missed cleanup.
	 *
	 * TWO consumers, asking two related questions of one list. `redundant-parens` reads it
	 * with `ternaryKind` for the CONDITION slot (which ends at the `?`);
	 * `prefer-ternary-expression` reads it for the two ARM slots (which end at the `:` and at
	 * the enclosing terminator), where the property needed is "no unsealed top-level `:`" and
	 * "not separator-greedy". Both hold for every kind listed, but the two properties are NOT
	 * the same: an object literal is a safe ARM (`c ? {k: 1} : {k: 2}` compiles) yet is
	 * excluded for the condition's leading-`{` ambiguity, and a hypothetical unsealed-`:`
	 * kind would be a fine condition and a broken arm. Split the list before adding a kind
	 * that satisfies only one side.
	 *
	 * Optional; unset drops `redundant-parens`' ternary-condition arm AND makes
	 * `prefer-ternary-expression` a no-op (it has no other source of accepted branch kinds).
	 */
	public var ternaryConditionUnwrapKinds: Null<Array<String>>;

	/**
	 * Expression kinds that are ATOMIC on their own — SELF-DELIMITING, so no operator
	 * outside can bind into them and a `parenKind` wrapping one is inert in EVERY
	 * expression position. Their children, if any, are internal structure rather than
	 * operands and are NOT re-examined: a Haxe single-quoted string projects its
	 * segments and its `${…}` interpolations as children, all of them sealed inside the
	 * quotes. Haxe: `IdentExpr` (`this` included — the grammar spells it as an
	 * identifier) and the int / float / hex / bool / null / string literals.
	 *
	 * `RegexLit` is deliberately ABSENT: it ends in `/`, which welds onto a following
	 * `/` into a line comment (`(~/x/)/a` -> `~/x//a`). Read by `redundant-parens` for
	 * its opt-in `atoms` arm, with `atomChainKinds`; optional, unset drops that arm.
	 */
	public var atomExprKinds: Null<Array<String>>;

	/**
	 * Expression kinds that are TRANSPARENT LINKS — atomic exactly when every child is
	 * itself atomic, which is what admits a whole dotted chain (`a.b.c`) as one atom
	 * while rejecting a chain broken by something that is not (`f().b`, `arr[i].b`).
	 * Haxe: `FieldAccess`.
	 *
	 * Deliberately ABSENT: `Call` / `IndexAccess` (an argument or index subtree is not
	 * part of the name, and a call is not a pure read) and `SafeFieldAccess` — `(a?.b).c`
	 * and `a?.b.c` disagree on what the null short-circuit covers, so the pair is
	 * load-bearing. Read by `redundant-parens` with `atomExprKinds`; optional, unset
	 * leaves the atom vocabulary to the self-delimiting kinds alone.
	 */
	public var atomChainKinds: Null<Array<String>>;

	/**
	 * Operator kinds that compute a value from their operands and do NOTHING ELSE — no store,
	 * no increment, no call, no allocation. An expression subtree built from these plus the
	 * grammar's constant literals, its identifier kind and its grouping kind may be DROPPED
	 * (nothing observable is lost) or DUPLICATED (each copy computes the same value), which is
	 * the one property `inline` / `inline-method` / `unused-local` all gate their rewrites on.
	 *
	 * Purity here is about the OPERATOR, not about what its operands turn out to be: the
	 * consumers walk the whole subtree and every node in it must be admitted, so an operand
	 * that is a call fails on the call's own kind rather than on its parent's.
	 *
	 * The enumeration is an AUDIT, and must stay one. A name-convention widening
	 * (`kind.endsWith('Lit')`) stood in for the literal half of this vocabulary and readmitted
	 * two allocating literals the grammar declares no constant; the cost is recorded in
	 * `LiteralClassificationTest`'s doc. So a grammar gaining a pure operator adds it HERE, and
	 * a kind that is merely spelled like one stays out.
	 *
	 * Optional; unset leaves the derived vocabulary to literals, identifiers and grouping —
	 * fewer rewrites, never a wrong one.
	 */
	public var pureOperatorKinds: Null<Array<String>>;

	/**
	 * The members of `pureOperatorKinds` that can still FAIL at run time on some operand values — the integer remainder by
	 * zero the host target raises — so an expression built from the other pure operators cannot throw. Unset means any
	 * operator may fail: `ThrowFreeScan` then admits no operator at all.
	 */
	public var faultingOperatorKinds: Null<Array<String>>;

	/**
	 * Expression kinds whose ROOT binds tighter than every operator the grammar has, so an
	 * expression with such a root can be substituted into ANY operator context without
	 * parentheses: no surrounding operator can bind into it and steal an operand.
	 *
	 * The complement of `atomExprKinds` rather than an extension of it. Those kinds are
	 * SELF-DELIMITING — a paren around one is inert everywhere — while these carry
	 * operand-bearing structure at their edges (a callee, a receiver, an index) and are
	 * parenthesis-free only because nothing outranks them. Both answer "does this root need
	 * wrapping", which is why the substituting ops read them together and `redundant-parens`,
	 * whose question is the stricter self-delimiting one, reads only the first.
	 *
	 * A kind whose parenthesisation changes MEANING rather than precedence does not belong
	 * here however tightly it binds: Haxe's `SafeFieldAccess` is left out because `(a?.b).c`
	 * and `a?.b.c` disagree on what the null short-circuit covers, so dropping the parens
	 * there is not a precedence-preserving edit.
	 *
	 * Optional; unset leaves the self-delimiting atoms as the only unwrapped roots — the
	 * substitution then parenthesises more than it must, which is always safe.
	 */
	public var maximalPrecedenceRootKinds: Null<Array<String>>;

	/**
	 * Groups of binary operator kinds that share ONE precedence tier and associate to
	 * the LEFT. Within a group the grammar already parses `a OP1 b OP2 c` as
	 * `(a OP1 b) OP2 c`, so a `parenKind` around the LEFT operand of a group member
	 * whose content is another member of the SAME group re-parses to the identical
	 * tree. Haxe: `['Mul', 'Div']` and `['Add', 'Sub']`.
	 *
	 * `Mod` is deliberately in NO group: Haxe binds `%` tighter than `*` and `/`
	 * (`2 * 7 % 4` evaluates to 6, i.e. `2 * (7 % 4)`), and the Haxe grammar models that
	 * as a prec-10 tier of its own for `%` — so `%` shares a tier with no other operator
	 * and no group can hold it. A single-member `['Mod']` group would be sound but is not
	 * admitted. Read by `redundant-parens` for its opt-in
	 * `sameOperatorLeft` arm; optional, unset drops that arm. The RIGHT operand is never
	 * a candidate under any grouping — `a / (b * c)` is a different computation.
	 */
	public var leftAssociativeBinaryFamilies: Null<Array<Array<String>>>;

	/**
	 * Binary operator kinds of the COMPARISON tier — the hosts whose parenthesized
	 * operands the opt-in `redundant-parens` arm `comparisonOperands` may unwrap. Haxe:
	 * `Eq`, `NotEq`, `Lt`, `LtEq`, `Gt`, `GtEq` — the six `@:infix(…, 5)` ctors that
	 * compare two VALUES.
	 *
	 * NOT the same list as `comparisonKinds` above, and not interchangeable with it:
	 * that one names the operators for which IDENTICAL OPERANDS are suspicious
	 * (`identical-operands`) and therefore includes the boolean `&&` / `||`, which are a
	 * looser tier and would be wrong hosts here. This one is a PRECEDENCE fact
	 * confined to one tier's value comparisons.
	 *
	 * The tier's two other members are deliberately ABSENT. `Is` takes a TYPE on its
	 * right, so its operand slots are not symmetric and a paren on that side is not an
	 * expression pair at all; `Interval` spells its operator `...`, which abuts the `.`
	 * lexing of a numeric literal or a field access on either side, an edge this check
	 * has no reason to walk into. Both cost a missed cleanup, never a wrong rewrite.
	 * Read by `redundant-parens` with `comparisonOperandUnwrapKinds`; optional, unset
	 * drops that arm.
	 */
	public var comparisonOperandHostKinds: Null<Array<String>>;

	/**
	 * The operand slots where this grammar groups a BARE operand differently from the C-family precedence a reader
	 * carries over: under each host operator kind, the operand kinds that diverge and the slots (0 left, 1 right) where
	 * they do. Read by `c-precedence-trap`, which parenthesizes such an operand the way the parser already groups it;
	 * optional, unset makes that rule a no-op.
	 */
	public var cPrecedenceDivergences: Null<Array<PrecedenceDivergence>>;

	/**
	 * The operand slots where a bare operand is correct as written yet reads better parenthesized, in the same row shape as
	 * `cPrecedenceDivergences`: `a && b || c` groups `a && b` first in every C-family grammar, but a reader forgets which
	 * logical operator binds tighter. Read by `mixed-logical-parens`; optional, unset makes that rule a no-op.
	 */
	public var mixedLogicalOperands: Null<Array<PrecedenceDivergence>>;

	/**
	 * The ARITHMETIC CORE of the kinds that bind strictly tighter than the comparison
	 * tier, plus the POSTFIX in/decrements: those that also parse identically across the
	 * C-family languages, so a `parenKind` wrapping one as an operand of a
	 * `comparisonOperandHostKinds` operator is redundant on every reading. A fail-closed
	 * WHITELIST in the manner of `ternaryConditionUnwrapKinds`: a kind absent from it
	 * keeps its parentheses. Haxe: the arithmetic `Add` / `Sub` (tier 8), `Mul` / `Div`
	 * (tier 9), `Mod` (tier 10) and `PostIncr` / `PostDecr`. The unary `Neg` is NOT on it
	 * — `unaryMinusKinds` refuses a leading minus at any depth, which subsumes the bare
	 * `Neg` root.
	 *
	 * A POSTFIX in/decrement is the one content shape both EDGE gates answer for by
	 * construction, which is why it needs no vocabulary of its own: its `++` / `--` token
	 * closes the content, so the right-spine walk stops at that boundary and no greedy
	 * tail inside can reach past the pair; and its leftmost token is the OPERAND, so
	 * there is no leading operator for the readability rule to refuse. `(a++) < 36` is
	 * the shape it was admitted for. The PREFIX `PreIncr` / `PreDecr` are equally
	 * provable and stay off the whitelist on READABILITY grounds — bare, `(++b) < 36`
	 * reads `++b < 36`. That is a ROOT-only exclusion and NOT the ground that keeps `Neg`
	 * out: `unaryMinusKinds` refuses a leading minus at any depth, and there is no such
	 * gate for a prefix in/decrement, so content that merely BEGINS with one still drops
	 * (`(--b * c) > d` has a `Mul` root and is flagged). Widening the reach would mean a
	 * left-spine vocabulary of its own; the narrow form is what shipped.
	 *
	 * A DELIBERATE SUBSET, not an exhaustive one — the tighter-binding kinds left out are
	 * choices, each for its own reason. The BITWISE kinds (`BitAnd` / `BitOr` / `BitXor`,
	 * tier 6) are out for CORRECTNESS: Haxe binds them tighter than a comparison but C
	 * binds `&` / `|` / `^` LOOSER than `==` and `!=`, so `(x & m) != 0` reads
	 * differently there once the pair is gone, and that pair is cross-language insurance
	 * an author writes on purpose. The SHIFT kinds (`Shl` / `Shr` / `UShr`, tier 7) bind
	 * tighter than a comparison in C exactly as they do here and WOULD be provable on
	 * both readings; they are out on READABILITY alone, since a shift operand is
	 * habitually parenthesized. The remaining unary and primary kinds (`Not` / `BitNot`
	 * and the atoms) are out because this arm has no need of them: `atoms` owns the
	 * atomic content and the two arms converge over `lint --fix` passes, while the rest
	 * buy a rarity. Admitting any of them later is additive and breaks nothing. Read by
	 * `redundant-parens` with `comparisonOperandHostKinds`; optional, unset drops that
	 * arm.
	 */
	public var comparisonOperandUnwrapKinds: Null<Array<String>>;

	/**
	 * Binary operator kinds of the ADDITIVE tier — the hosts whose parenthesized operands
	 * the opt-in `redundant-parens` arm `additiveOperands` may unwrap. Haxe: `Add` and
	 * `Sub`, the two `@:infix(…, 8)` ctors.
	 *
	 * The additive tier ALONE, deliberately — never the multiplicative one just above it.
	 * Haxe binds `%` a whole tier tighter than `*` and `/`, so `a * (b % c)` would be
	 * provable HERE; but C makes the three ONE tier, where a bare `a * b % c` reads
	 * `(a * b) % c`, so the pair is what makes the two readings agree. The same class of
	 * cross-language trap as the bitwise exclusion on `comparisonOperandUnwrapKinds`, and
	 * kept out the same way. The bitwise and shift tiers are not hosts either, and NOT
	 * because a drop there would be wrong — `(a * b) & c` bare re-parses to the tree it
	 * already had, in this language and in C alike. They are out on the same READABILITY
	 * ground that keeps the shift tier off `comparisonOperandUnwrapKinds`: a bitwise or
	 * shift operand is habitually parenthesized. Admitting either later is additive and
	 * breaks nothing. Read by `redundant-parens` with `additiveOperandUnwrapKinds`;
	 * optional, unset drops that arm.
	 */
	public var additiveOperandHostKinds: Null<Array<String>>;

	/**
	 * The kinds binding STRICTLY tighter than the additive tier that also parse alike
	 * across the C family, so a `parenKind` wrapping one as an operand of an
	 * `additiveOperandHostKinds` operator is redundant on every reading. A fail-closed
	 * WHITELIST in the manner of `comparisonOperandUnwrapKinds`: a kind absent from it
	 * keeps its parentheses. Haxe: `Mul` / `Div` (tier 9), `Mod` (tier 10) and the
	 * postfix `PostIncr` / `PostDecr` — C agrees that all five bind tighter than `+` and
	 * `-`, which is what the `%` exclusion on the HOST side does not get to assume.
	 *
	 * The SAME-TIER kinds (`Add` / `Sub`) are the reason this is a whitelist rather than a
	 * tier test: dropping the pair around one RE-ASSOCIATES the expression
	 * (`a + (b - c)` becomes `(a + b) - c`), a different rounding for floats and a
	 * different value outright under `-`. The unary `Neg` IS provable — `a - (-b)` binds
	 * the same either way — and is out on READABILITY alone, since the bare form reads
	 * `a - -b`. The PREFIX `PreIncr` / `PreDecr` are left off on that same READABILITY
	 * ground (`a - (--b)` bare reads `a - --b`) but by a WEAKER mechanism — mere absence
	 * from this root whitelist, where `Neg` has `unaryMinusKinds` refusing it at any
	 * depth — so a prefix in/decrement nested under whitelisted content is NOT refused
	 * (`a - (--b * c)` has a `Mul` root and still drops). What stays on the list is the
	 * POSTFIX spelling: it puts the operand first, and its own `++` / `--` token closes
	 * the content against a greedy tail. Everything looser (bitwise, shift,
	 * comparison and below) is excluded by construction: such content re-associates
	 * outward on unwrap. Read by `redundant-parens` with `additiveOperandHostKinds`;
	 * optional, unset drops that arm.
	 */
	public var additiveOperandUnwrapKinds: Null<Array<String>>;

	/**
	 * Expression kinds that CAPTURE EVERYTHING TO THEIR RIGHT — a construct whose extent
	 * ends only where its enclosing bracket does, so a `parenKind` around content that
	 * ends in one is load-bearing however tight the content's ROOT binds. Haxe: the
	 * prefix keywords whose operand is a whole expression (`untyped`, `macro`, `cast`,
	 * `throw`, `return`, `inline`, a metadata annotation), the function literals and
	 * arrow lambdas, the block-like expressions whose trailing branch is open
	 * (`if … else`, `for`, `while`, `try … catch`) and the ternary's else branch.
	 *
	 * Read by `redundant-parens` for EVERY precedence-gated slot — the three opt-in operand arms and the
	 * shipped, default-on ternary condition — because all four judge the content's root kind alone: `a + (b
	 * * untyped c) - d` has an arithmetic root over a tail that swallows the `- d`, so dropping the pair
	 * changes the value. The DELIMITED slots do not need it; their own separator bounds the capture, which
	 * is what the narrower `separatorGreedyExprKinds` is for.
	 *
	 * ERR INCLUSIVE. A kind wrongly listed costs a missed cleanup; a kind wrongly omitted
	 * is a rewrite that changes the parse, and the tree-shape oracle CANNOT catch it —
	 * this parser's own model of `cast` and of a metadata annotation disagrees with the
	 * compiler about exactly this extent, so both trees look equivalent while the real
	 * ones are not. Optional; unset leaves every slot judging the root alone.
	 */
	public var rightGreedyExprKinds: Null<Array<String>>;

	/**
	 * The UNARY MINUS kinds. Content whose leftmost token is one of them keeps its
	 * parentheses in the `comparisonOperands` / `additiveOperands` slots, whatever its
	 * root: `a + (-b * c)` has a `Mul` root and still reads `a + -b * c` bare, the defect
	 * those arms exclude a bare `Neg` root for. Haxe: `Neg`.
	 *
	 * A READABILITY gate, not a correctness one — every such drop is provable. Read by
	 * `redundant-parens`; optional, unset judges the root alone, which is what those arms
	 * did before.
	 */
	public var unaryMinusKinds: Null<Array<String>>;

	/**
	 * Kinds that PREFIX an expression with an annotation binding to whatever that
	 * expression starts with. A `parenKind` on the LEFT EDGE beneath one is what holds the
	 * annotation over its own content, so it keeps its parentheses. Haxe: `MetaExpr` (the
	 * `@:m expr` wrapper; the `@:m(args)` annotation itself is a `MetaCall` CHILD of it,
	 * and its arguments are the separate concern `parenRequiredHostKinds` covers).
	 *
	 * A CORRECTNESS gate rather than an operand-arm concern, so it is read whether or not a
	 * project opted an arm in: this parser models `@:m` as wrapping everything that
	 * follows, while the compiler binds it to the immediate primary, and the difference is
	 * a compile error (`@:privateAccess (A.s * B.s) + 1` compiles, the bare form does not).
	 *
	 * NOT the same list as `parenRequiredHostKinds`, and deliberately narrower. That one answers for a
	 * DIRECT paren child and holds statement hosts (`CaseBranch`, the `switch` subjects) whose header ends
	 * in a hard token — nothing binds across a `case … :`, so a pair further inside is ordinary. Reading
	 * this rule off that list instead over-suppresses: a ternary condition written as `case _: (v <= 2) ? a
	 * : b;` stops being reported. Optional, unset excludes nothing.
	 */
	public var prefixAnnotationKinds: Null<Array<String>>;

	/**
	 * Host kinds whose DIRECT `parenKind` child keeps its parentheses — either the
	 * grammar requires the pair there or the project declines to own the idiom. Haxe:
	 * `CaseBranch` (its direct paren child is the mandatory `case X if (g)` guard — a
	 * branch BODY arrives wrapped in a statement kind, so it is still reached),
	 * the `switch` subject kinds (the construct carries its own `(` `)`, so a paren
	 * child there is a second pair whose presence is a style choice), and the metadata
	 * kinds (`MetaCall` arguments, a `MetaExpr` annotated expression).
	 *
	 * Read by `redundant-parens` for a DIRECT `parenKind` child and, for the metadata kinds, along the LEFT
	 * EDGE of the annotated expression: this parser models `@:m` as wrapping everything that follows, while
	 * the compiler binds it to the immediate primary, so `@:privateAccess (a * b) + c` needs its pair to
	 * hold the annotation over the multiplication (the bare form fails with `Cannot access private field`).
	 * That makes this list a CORRECTNESS gate for the shipped, default-on arms rather than an operand-arm
	 * concern, so — unlike `parenOpaqueSubtreeKinds` — it is read whether or not a project opted an arm in.
	 * Optional, unset excludes nothing.
	 */
	public var parenRequiredHostKinds: Null<Array<String>>;

	/**
	 * Kinds whose ENTIRE SUBTREE the opt-in `redundant-parens` operand arms leave alone,
	 * because a parenthesis inside is not merely grouping. Haxe: `MacroExpr` — inside a
	 * quotation a pair reifies as an `EParenthesis` node, so dropping it rewrites the
	 * expression the macro builds with nothing rejecting it — and `Plain`, the case
	 * PATTERN body, whose syntax is matched structurally rather than by expression
	 * precedence. Optional; unset suppresses nothing.
	 */
	public var parenOpaqueSubtreeKinds: Null<Array<String>>;

	/**
	 * The metadata tag by which a declaration GRANTS its own private members to another type or package (Haxe `@:allow`),
	 * the opposite direction of `takesPrivateAccessMetaName`. A module relocation reads both: a grant naming a PACKAGE
	 * reaches the modules under it, so a module leaving that package loses access no rewrite can restore. Optional; unset →
	 * the grammar has no such grant.
	 */
	public var grantsPrivateAccessMetaName: Null<String>;

	/**
	 * Whether a TYPE name begins upper-case and a package segment never does (Haxe's convention, which the compiler leans
	 * on to read `a.b.C.d` as package, type, member). Optional; unset → every identifier may name a type.
	 */
	public var typeNamesUpperInitial: Null<Bool>;

	/**
	 * Whether a qualified sub-type spelling `Mod.Sub` resolves by MODULE PATH only — the module `Mod` looked up in the
	 * writer's package, then in each parent package, then at the top level — and never through an import of `Mod` (Haxe).
	 * A module relocation then owes such a spelling its full path wherever the writer's package no longer reaches the
	 * module. Optional; unset → a qualified spelling resolves like the bare name it starts with.
	 */
	public var qualifiedSubTypeByModulePath: Null<Bool>;

	/**
	 * The pattern one package segment must match (Haxe: a lower-case or `_` initial). Optional; unset → any identifier.
	 */
	public var packageSegmentPattern: Null<String>;

	/**
	 * Whether a document of the grammar IS a value tree (JSON: objects, arrays, scalars) rather than code, so a change to it
	 * is read by KEY PATH — `apq changed` names each added, removed or changed value — and not by declaration. Needs
	 * `objectLiteralKind` or `arrayLiteralKind`. Optional; unset → a document is read by the declarations it names.
	 */
	public var dataDocument: Null<Bool>;

	/**
	 * The grammar's safe top type (Haxe `Any`) — the `avoid-any` check flags a whole-word occurrence of it in a
	 * declared type position, through the walk `avoid-dynamic` runs for `rawDynamicTypeName`. Optional; unset makes
	 * `avoid-any` a no-op.
	 */
	public var topTypeName: Null<String>;

	/**
	 * The metadata tags whose carrier is not the type it is written on but a type the macro makes per instantiation (Haxe
	 * `@:genericBuild`): the declaration shows a plain class, and what an instantiation IS — an abstract that rebinds `this`
	 * included — is the macro's to say. A subset of `typeBuildMacroMetaNames`, drawn apart from `@:build`, which rewrites a
	 * declaration's members and cannot change what kind of type it is. `SymbolIndexBuilder` records it per type as
	 * `TypeDeclInfo.isMacroMade`. Optional; unset means no declaration is macro-made.
	 */
	public var macroMadeTypeMetaNames: Null<Array<String>>;

	public function new(
		identKind: String, declHostKinds: Array<String>, moduleValueDeclKinds: Array<String>, scopeKinds: Array<String>,
		writeParentKinds: Array<String>, selfScopeDeclKinds: Array<String>
	) {
		this.identKind = identKind;
		this.declHostKinds = declHostKinds;
		this.moduleValueDeclKinds = moduleValueDeclKinds;
		this.scopeKinds = scopeKinds;
		this.writeParentKinds = writeParentKinds;
		this.selfScopeDeclKinds = selfScopeDeclKinds;
	}

}

/** The language's core value types (`RefShape.coreValueTypes`, which says what each field means). */
typedef CoreValueTypes = {

	final names: Array<String>;
	final widens: Map<String, Array<String>>;
	final integer: String;
	final real: String;

	/** The truth-value type a comparison or a logical operator yields (`RefShape.booleanOperatorKinds`, Haxe `Bool`). */
	@:optional
	final boolean: String;

	/**
	 * The largest DECIMAL literal of the `integer` type, spelled (Haxe `2147483647`): 4.3.7 types a decimal literal past it
	 * as the `real` type, so no such literal is typed as `integer`. Optional; unset bounds none.
	 */
	@:optional
	final integerMax: String;

	/**
	 * The prefix of a hexadecimal integer literal (Haxe `0x`). An integer literal is typed as the `integer` type only when its
	 * text, `_` separators dropped, is decimal digits or this prefix and hex digits — anything else carries a suffix the
	 * compiler types otherwise (`1i64` is a `haxe.Int64`, `1u32` a `UInt`). Optional; unset admits decimal digits only.
	 */
	@:optional
	final hexLiteralPrefix: String;

	/**
	 * The `names` the language declares as classes (Haxe `String`); every other one is an abstract the compiler represents
	 * itself (`@:coreType`), declaring no `@:from` / `@:to` member — the arm of an implicit cast (`abstractCast.ml`) a pair
	 * takes depends on which side is an abstract.
	 */
	final classNames: Array<String>;

}

/** Where the type of a container's iteration KEY is read from (`RefShape.iterationKeyTypes`). */
enum IterationKey {

	/** The container's type argument at `at`. */
	Argument(at: Int);

	/** The position in the container: the integer type (`CoreValueTypes.integer`). */
	Position;

}

/** What a call answers when its receiver is an empty container, whatever else it is handed. */
enum EmptyAnswer {

	/** A fixed truth value (Haxe `Lambda.exists` answers false, `Lambda.foreach` true). */
	Flag(value: Bool);

	/** A fixed number (Haxe `Lambda.count` answers 0). */
	Number(value: Int);

}

/**
 * A callee by its written name: `member` read off the type whose simple name is `host`, however far that type is qualified
 * (`js.Syntax.code`), or the bare identifier `member` when `host` is null (`__js__`).
 */
typedef NamedCallee = { final host: Null<String>; final member: String; };

/** The execution facts of `RefShape` (`RefShape.execution`): what runs code no call site names, and what reach may assume. */
typedef ExecutionShape = {

	/**
	 * The static function NAMES the language runs while a type initialises, before any static field's own initializer
	 * (Haxe `__init__`): such a function reads a field its statics have not yet assigned. Optional; unset means none.
	 */
	@:optional
	var staticInitFunctionNames: Array<String>;

	/**
	 * The declared types whose parameter the COMPILER fills at a call that omits it (Haxe `haxe.PosInfos`, spelled
	 * qualified or not): such a parameter is never passed by hand, so "no call passes it" says nothing about it. Optional;
	 * unset means no parameter type is compiler-supplied.
	 */
	@:optional
	var compilerSuppliedParamTypes: Array<String>;

	/**
	 * The calls whose FIRST argument the compiler pastes into the output as target code and so requires as a compile-time
	 * constant (Haxe `__js__`, `js.Syntax.code`); the text may write every argument after it (`UnseenCode`). Optional;
	 * unset means none.
	 */
	@:optional
	var targetCodeCalls: Array<NamedCallee>;

	/**
	 * The calls that take the ADDRESS of their argument (Haxe `cpp.Pointer.addressOf`): code running at any later time may
	 * read and write it (`UnseenCode`). Optional; unset means none.
	 */
	@:optional
	var addressTakingCalls: Array<NamedCallee>;

	/**
	 * The ABSTRACT types a value can have although no code writes their name, by the node kind whose syntax builds one:
	 * a rest parameter (Haxe `haxe.Rest`), a map literal's key-value pair (Haxe `Map`). `MemberReach` counts their
	 * implicitly-called members as visible to code holding such a node. Optional; unset means the language has none.
	 */
	@:optional
	var literalAbstractTypes: Map<String, String>;

	/**
	 * The type the compiler CONSTRUCTS where the text writes a literal of the node kind, by that kind: a regex literal
	 * (Haxe `RegexLit` -> `EReg`), an array literal a map is expected of (`ArrayExpr` -> `Map`). Whether a build compiled
	 * a type as its text reads such a construction at the literal as the text's own. Optional; unset makes none.
	 */
	@:optional
	var literalConstructions: Map<String, String>;

	/**
	 * The call the compiler makes for each element a comprehension yields, by the kind of the literal holding one — a
	 * literal whose one child is a loop (`iterationBindingKinds`, `whileExprKind`): Haxe `ArrayExpr` -> `Array.push`,
	 * positioned at the element, its receiver at the literal. Whether a build compiled a type as its text reads such a
	 * call as the literal's own. Optional; unset makes none.
	 */
	@:optional
	var comprehensionCalls: Map<String, String>;

	/**
	 * The simple name of the language's CLASS-VALUE type (Haxe `Class`): a member returning or taking one may produce
	 * an instance of a class no code names (`Type.resolveClass`, `Type.createInstance`). `MemberReach` reads the
	 * producers off the declarations with it. Optional; unset means no class may be instantiated from a value.
	 */
	@:optional
	var classValueTypeName: String;

	/**
	 * The operator kinds that may CONVERT an operand to a string (Haxe `+` and `+=`, which concatenate when either side
	 * is a string): a site where an operand's string-conversion method may run. Optional; unset means no operator does.
	 */
	@:optional
	var concatenationKinds: Array<String>;

	/**
	 * The implicitly-called method names (`implicitCallNames`) the language runs to convert a value to a string (Haxe
	 * `toString`); the others it runs to iterate one. Optional; unset means every implicitly-called name iterates.
	 */
	@:optional
	var stringConversionMethodNames: Array<String>;

	/**
	 * Qualified `Type.function` calls that convert their argument to a string the way the language's own conversion does
	 * (Haxe `Std.string`), running what a string-conversion site runs on it. The compiler's typed tree spells a
	 * concatenated object operand as such a call, so a reach walk over compiler facts reads one as a conversion site of its
	 * argument rather than as a call into library code. Optional; unset means none does.
	 */
	@:optional
	var stringConversionCalls: Array<String>;

	/**
	 * Type annotations that bring static extensions in wherever a value of the type is (Haxe `@:using`): a call no member
	 * of the type declares may run one no import names. Optional; unset means none does.
	 */
	@:optional
	var extensionTypeMetaNames: Array<String>;

	/**
	 * Member annotations that keep a static function out of the extension channel (Haxe `@:noUsing`): calling it on a
	 * receiver does not compile, whatever `using` is in scope. Optional; unset means none does.
	 */
	@:optional
	var extensionExcludingMetaNames: Array<String>;

	/**
	 * The implicit-call annotation (`implicitCallMetaNames`) under which the language runs a member for an INDEX
	 * access on its type (Haxe `@:arrayAccess`). Optional; unset means such a member runs from any site.
	 */
	@:optional
	var indexAccessMetaName: String;

	/**
	 * The node kind an operator-overload annotation's INDEX form projects as (Haxe `@:op([])`, an array-literal kind):
	 * such a member runs at an index access, like one under `indexAccessMetaName`. Optional; unset means there is none.
	 */
	@:optional
	var indexOperatorOverloadKind: String;

	/**
	 * The implicit-call annotation under which the language runs a member for a FIELD read of a name its type does not
	 * declare (Haxe `@:resolve`). Optional; unset means no annotation intercepts a field read.
	 */
	@:optional
	var fieldReadMetaName: String;

	/**
	 * The node kind an operator-overload annotation's FIELD form projects as (Haxe `@:op(a.b)`): such a member runs at a
	 * field read, like one under `fieldReadMetaName`. Optional; unset means there is none.
	 */
	@:optional
	var fieldReadOperatorOverloadKind: String;

	/**
	 * Compound-assignment kind -> the binary operator kind it applies (Haxe `AddAssign` -> `Add`): an overload of the
	 * binary operator runs at the compound form too. Optional; unset means a compound form runs only its own overloads.
	 */
	@:optional
	var compoundAssignOperators: Map<String, String>;

	/**
	 * Maps a qualified `Type.method` REFLECTIVE member accessor to the index of the argument that
	 * NAMES the member it reads, writes or tests (`Reflect.field` / `setField` / `getProperty` /
	 * `setProperty` → 1). A reachability analysis reads it to see a member touched by a string: a
	 * literal name is a touch it can attribute, a computed one is a blind spot it must admit.
	 * Optional; unset leaves reflection invisible to `MemberReach`'s name channel.
	 */
	@:optional
	var reflectiveNameCalls: Map<String, Int>;

	/**
	 * Qualified `Type.method` calls that CONSTRUCT an instance of a class value chosen at run time
	 * (Haxe `Type.createInstance`) — a constructor reached without any `new` naming it. Optional;
	 * unset leaves such a call an ordinary external leaf.
	 */
	@:optional
	var reflectiveInstantiationCalls: Array<String>;

	/**
	 * Qualified `Type.method` calls that answer the NAME of an enum value's constructor as a string (Haxe
	 * `Type.enumConstructor`): a literal compared with one spells a grammar constructor by name. Optional; unset means none.
	 */
	@:optional
	final reflectiveConstructorNameCalls: Array<String>;

	/**
	 * The method of the grammar's built-in array type that answers whether the array holds a value (Haxe `contains`): a
	 * chain of equalities against one operand asks the same question of a set. Optional; unset means none.
	 */
	@:optional
	final arrayMembershipMethod: String;

	/**
	 * The methods of the grammar's built-in array type (`arrayTypeNames`) that READ it and hand
	 * nothing out that could change it (`indexOf`, `copy`, `map`, …), and the ones that CHANGE it
	 * (`push`, `splice`, …). A name in neither list may be a static extension that receives the array
	 * itself, so an analysis that follows aliases treats it as the array escaping. Optional; unset
	 * makes every method call on an array a change and an escape.
	 */
	@:optional
	var nonMutatingArrayMethods: Array<String>;

	/** See `nonMutatingArrayMethods`. */
	@:optional
	var mutatingArrayMethods: Array<String>;

	/**
	 * The methods called on a function value to fix some of its arguments and hand on a new function (Haxe `f.bind(a, _)`):
	 * the call fills the function's parameters by position and hands the function itself on as a value. Optional; unset
	 * reads such a call as a call of a function named like the method.
	 */
	@:optional
	final partialApplicationMethods: Array<String>;

	/**
	 * The static extensions of the built-in container types, by the module a `using` brings them from (Haxe `Lambda`), that
	 * only READ the container handed as their receiver — walk it, answer a number, a flag or a new collection, keep nothing
	 * of it. A call of one on a container member counts as a read where the file's `using` of the module provably binds
	 * the name (no other `using` supplies it, no project type shadows the module). Optional; unset leaves every
	 * extension call on a container an escape.
	 */
	@:optional
	var nonRetainingExtensionMethods: Map<String, Array<String>>;

	/**
	 * The static extensions of the built-in container types whose answer over an EMPTY receiver is fixed, by the module a
	 * `using` brings them from and then by name: a call on a null fallback to the empty literal answers that value for a
	 * null receiver, so a null test can stand in for the fallback. Optional; unset leaves every such call unflagged.
	 */
	@:optional
	final emptyReceiverAnswers: Map<String, Map<String, EmptyAnswer>>;

	/**
	 * The fully qualified paths of the grammar's FIXED-LENGTH array types (Haxe `haxe.ds.Vector`): a
	 * construction `new T(n)` holds exactly `n` elements for as long as the value lives, and an index
	 * write never resizes it. A path, not a simple name, because the simple name is shared — OpenFL's
	 * `openfl.Vector` grows on `push` and on a write one past its end. Optional; unset makes no
	 * construction's length known.
	 */
	@:optional
	var fixedLengthArrayTypes: Array<String>;

	/**
	 * The fully qualified path of the grammar's READ-ONLY VIEW of its built-in array type (Haxe `haxe.ds.ReadOnlyArray`):
	 * an array converts to it implicitly and it offers every method of `nonMutatingArrayMethods`, none of
	 * `mutatingArrayMethods`, and no index write. Optional; unset leaves no declaration a read-only view to take.
	 */
	@:optional
	var readOnlyArrayType: String;

	/**
	 * The integer arithmetic a binary node kind performs, by kind, as one of `add`, `subtract`,
	 * `multiply`, `or` (bitwise) — what a check folding a constant (`0...N + 1`, `A | B`) evaluates. Named, not spelled as
	 * the operator: the value is a meaning, and a punctuation token here would be a token slot no parse
	 * captures. Optional; unset folds literals alone.
	 */
	@:optional
	var integerFoldOperators: Map<String, String>;

	/**
	 * The ordered comparison a binary node kind performs, by kind, as one of `lt`, `le`, `gt`, `ge` — what a check
	 * reading the integer bound a condition proves (`n > k ? s.substr(n - k) : s`) evaluates. Named like
	 * `integerFoldOperators`, for the same reason. Optional; unset makes no condition a bound.
	 */
	@:optional
	var orderedComparisonOperators: Map<String, String>;

	/**
	 * The SIMPLE names of the grammar's built-in map types (Haxe `Map`, `IntMap`, …), whose own methods
	 * `nonMutatingMapMethods` / `mutatingMapMethods` list exactly as the array lists do for the array type:
	 * a method in neither may be a static extension handed the map itself. Optional; unset makes every
	 * method call on a map a change and an escape.
	 */
	@:optional
	var mapTypeNames: Array<String>;

	/** See `mapTypeNames`. */
	@:optional
	var nonMutatingMapMethods: Array<String>;

	/** See `mapTypeNames`. */
	@:optional
	var mutatingMapMethods: Array<String>;

	/**
	 * The metadata that makes a function one the language calls IMPLICITLY — through an operator, an index
	 * access, a conversion or a field-name fallback (Haxe `@:op`, `@:arrayAccess`, `@:from`, `@:to`,
	 * `@:resolve`), at a site that names no call. A reachability analysis admits such a function from any
	 * code, since the site cannot be told apart from plain arithmetic without a typer. Optional; unset
	 * marks none.
	 */
	@:optional
	var implicitCallMetaNames: Array<String>;

	/**
	 * Method NAMES the language calls implicitly on a value whatever metadata they carry: string conversion
	 * (Haxe `toString`, run by `+` on a string, interpolation and `Std.string`) and the iteration protocol
	 * (`iterator`, `hasNext`, `next`, `keyValueIterator`, run by a `for` over anything but an interval). A
	 * reachability analysis admits every such function from any code. Optional; unset admits none.
	 */
	@:optional
	var implicitCallNames: Array<String>;

	/**
	 * Method NAMES library code calls on a value it reaches through reflection, whatever the member's visibility (Haxe
	 * `hxSerialize` / `hxUnserialize`, which `haxe.Serializer` / `Unserializer` run, and `resolve`, the field-access
	 * fallback of a class implementing `Dynamic`). Like `implicitCallNames`, no node of the name sits where such a call
	 * runs, so an analysis that follows a stored value to the occurrences of its field's name cannot see it. Optional;
	 * unset names none.
	 */
	@:optional
	var reflectivelyCalledNames: Array<String>;

	/**
	 * The iteration names among `implicitCallNames` a loop calls on the value it iterates for the iterator it then calls the
	 * others on (Haxe `iterator`, `keyValueIterator`): only what these return is iterated in turn — what `next` returns is
	 * an element, which the loop runs nothing on. Optional; unset means what any of them returns may be iterated.
	 */
	@:optional
	var iterableMethodNames: Array<String>;

	/**
	 * Type metadata under which the language CONSTRUCTS an instance without a `new` naming it (Haxe
	 * `@:structInit`: an object literal typed as the class runs its constructor and field initializers).
	 * Optional; unset leaves such construction unmodelled.
	 */
	@:optional
	var implicitConstructionTypeMetaNames: Array<String>;

	/**
	 * The member kinds an enum CONSTRUCTOR projects as (Haxe `SimpleCtor`, `ParamCtor`): a bare call to one
	 * builds a value and runs no code, while a bare call to any other name the graph cannot bind may be a
	 * function it did not see. Optional; unset makes every unbound bare call unresolved.
	 */
	@:optional
	var enumConstructorKinds: Array<String>;

	/**
	 * Every node kind whose run-time effect a reachability analysis MODELS: a kind it knows runs no code of
	 * its own, or whose code the call graph records (a call, a constructor, an accessor, an operator of an
	 * implicitly-called function). A WHITELIST — a reached body holding any kind NOT listed is a blind spot,
	 * so a kind a later grammar revision adds fails closed until someone decides what it runs. Optional;
	 * unset makes every reached body a blind spot.
	 */
	@:optional
	var modelledKinds: Array<String>;

	/**
	 * Qualified `Type.method` calls into LIBRARY code — an extern, a target intrinsic, or a
	 * library body — known to run no user code of its own: no callback, no dynamic dispatch, and no implicit
	 * call but those `implicitCallNames` lists (`StringBuf.add` converts its argument to a string, whose
	 * `toString` a reachability analysis admits from any code anyway). A reachability walk stops there
	 * instead of reading the body. Honoured only for a member the type's indexed
	 * declaration actually declares, so a static extension spelled like one is never taken for it. Optional;
	 * unset lists none, and every library call is then followed or refused.
	 */
	@:optional
	var pureLibraryCalls: Array<String>;

	/** Library types EVERY member of which qualifies as a `pureLibraryCalls` entry (Haxe `Math`, `String`, `StringTools`). */
	@:optional
	var pureLibraryTypes: Array<String>;

	/**
	 * Of the `pureLibraryCalls` / `pureLibraryTypes` members, those that read or advance state no field holds — a random
	 * generator — or change their receiver (Haxe `Std.random`, `Math.random`, `StringBuf.add`): a call of one runs no user
	 * code, yet two calls of it, or one and a call reading what it changed, do not commute. A walk proving that code changes
	 * nothing it did not build (`MemberReach.freshOnlyReads`) admits the other pure calls only. Optional; unset admits none
	 * of them — every library call is then followed or refused there.
	 */
	@:optional
	var statefulLibraryCalls: Array<String>;

	/**
	 * Per built-in type (the array type, the string type), the methods that type declares as returning a NEW
	 * object (Haxe `Array` => `copy`, `concat`, `map`, `filter`, `slice`; `String` => `split`): a local
	 * initialised from such a call on a value KNOWN to be of that type holds a value no other code shares. The
	 * type matters — a method of that name on another type is a `using` extension, which may return anything.
	 * Optional; unset makes only literals fresh.
	 */
	@:optional
	var freshReturningMethods: Map<String, Array<String>>;

	/**
	 * Per library type, by its full path, the STATIC functions it declares as returning a NEW object (Haxe `haxe.Json` =>
	 * `parse`): what a call of one returns, no other code holds. The counterpart of `freshReturningMethods` for a call with
	 * no receiver value. Optional; unset lists none.
	 */
	@:optional
	var freshReturningStatics: Map<String, Array<String>>;

	/**
	 * The ANNOTATION name a MEMBER carries to declare an IMPLICIT CONVERSION into its
	 * enclosing type — Haxe `@:from`, whose body is ordinary code the compiler inserts at
	 * every seam where a value of the source type is expected as this one.
	 * `SymbolIndexBuilder` records its presence per member (`SymbolIndex.MemberInfo.
	 * isImplicitConversion`), which is what `SymbolIndex.resolvesToConversionFreeType`
	 * answers with: retyping a binding from a top type to such an abstract compiles and then
	 * RUNS that member, where the wider type ran nothing. A header `from X` clause is NOT
	 * this — it declares a structural relation and generates no code — so only members count.
	 * Unset makes every abstract read as carrying no conversion.
	 */
	@:optional
	var implicitConversionMetaName: String;

	/**
	 * The ANNOTATION name a MEMBER carries to declare an implicit conversion OUT of its enclosing abstract into the type
	 * it returns (Haxe `@:to`) — the outward half of the cast graph's members (`AbstractCasts`), which an argument's
	 * implicit cast takes (`abstractCast.ml`) and a unification does not. Unset makes no member such a conversion.
	 */
	@:optional
	var implicitOutwardConversionMetaName: String;

	/**
	 * Qualified `pkg.Type.method` calls into the language's RUNTIME LIBRARY that block the calling thread on the world
	 * outside the process — a file, a process, a socket, a database, a sleep, a wait for another thread (Haxe
	 * `sys.io.File.getContent`, `sys.thread.Lock.wait`). A thread-context analysis counts a call of one as blocking
	 * wherever it runs, beside what the project's own configuration lists. Matched by the last two segments, on a target
	 * the run holds no body for. Optional; unset lists none.
	 */
	@:optional
	var blockingLibraryCalls: Array<String>;

	/** Library types EVERY member of which qualifies as a `blockingLibraryCalls` entry (Haxe `sys.io.FileInput`). */
	@:optional
	var blockingLibraryTypes: Array<String>;

	/**
	 * Member annotations under which a function declared in the PROJECT runs target code, not its body (Haxe `@:native`,
	 * `@:hlNative`, `@:functionCode`): a call of one runs code no analysis can read. Optional; unset marks none.
	 */
	@:optional
	var nativeCodeMetaNames: Array<String>;

	/**
	 * Qualified `Type.method` calls handing back a function of the target loaded at run time (Haxe `cpp.Lib.load`,
	 * `cpp.Prime.load`, `lime.system.CFFI.load`): a member whose initializer makes one holds a native function, and a
	 * call of that member runs target code. Optional; unset makes none.
	 */
	@:optional
	var nativeLoaderCalls: Array<String>;

	/**
	 * Qualified `Type.method` calls whose argument IS target code the call splices in (Haxe `cpp.Syntax.code`): the
	 * project's own native code, written as a library call. Optional; unset makes none.
	 */
	@:optional
	var nativeCodeCalls: Array<String>;

	/**
	 * The affix a bare name starts and ends with when it names the TARGET's own code (Haxe `__cpp__`, `__global__`, read
	 * under `untyped`): a call of such a name, or of a member read off one, runs target code. Optional; unset makes none.
	 */
	@:optional
	var targetCodeNameAffix: String;

}

/**
 * Plugin-declared contract for `apq meta`: `metaKinds` are the `QueryNode.kind` values a metadata
 * annotation carries, and `declHostKinds` the kinds that may host one. The meta walker reads these slots
 * and never inspects grammar-specific node types. `nameLeads` are the signs an annotation's name may open with, a longer one
 * before its own prefix (Haxe `@:` and `@`): what is left without the sign is the name a reader of either spelling asks for.
 */
@:nullSafety(Strict) typedef MetaShape = { var metaKinds: Array<String>; var declHostKinds: Array<String>; var ?nameLeads: Array<String>; }

/**
 * The writer's layout numbers for one config (`GrammarPlugin.layoutMetrics`).
 * `lineWidth` is the target column a rendered line should not exceed;
 * `indentWidth` is how many columns ONE indent character occupies (a tab's
 * `tabWidth`, or the space-indent size), so a caller can convert a source
 * position into a column without knowing the grammar's indent style.
 */
@:nullSafety(Strict) typedef LayoutMetrics = { final lineWidth: Int; final indentWidth: Int; }

/**
 * What `MemberGapPolicy` reads of one member: its leading comments in source order and whether its head carries
 * metadata (`@:meta`, read from the nodes, never from text) on a line of its own above the declaration, as a formatted
 * source stands where the writer puts it.
 */
@:nullSafety(Strict) typedef MemberGapHead = { final leading: Array<String>; final metaOwnLine: Bool; }

/**
 * The member-gap half of a writer's blank-line policy under one format config (`GrammarPlugin.memberGapPolicy`):
 * the blank lines the writer FORCES between two adjacent members of a type body, whatever the source holds there.
 * A check that demands blank lines between members asks this instead of keeping a policy of its own, so it never
 * demands a gap `fmt` would rewrite. A positive answer is a MINIMUM - the writer fills an EMPTY gap with that
 * many blank lines and keeps a non-empty one as the source has it - and 0 is exact; every answer is null when
 * the writer leaves the gap to the source, or when the policy cannot tell, which a caller reads the same way.
 *
 * `forKind(containerKind)` is the policy the writer runs on a body of that projected container kind (each kind may
 * read its own knobs), null when it runs none there or the policy cannot tell which.
 * `docBlanks(prev, next)` is what the doc-comment rule forces, given each member's head (`MemberGapHead`): its leading
 * comments in source order and whether its metadata list is non-empty, which the writer counts as doc-led under
 * `metadataCountsAsDoc`.
 * `multilineBlanks(prev, next)` is what the writer forces when, in addition, either member renders over several lines
 * (null when that rule is off) - a caller that would get a different answer from it asks `multiline` about each
 * member's slot (its leading comments plus its declaration): whether the writer renders it over several lines, null
 * when the slot cannot be read as a member.
 */
@:nullSafety(Strict) typedef MemberGapPolicy = {
	final forKind: (containerKind: String) -> Null<MemberGapPolicy>;
	final docBlanks: (prev: MemberGapHead, next: MemberGapHead) -> Null<Int>;
	final multilineBlanks: (prev: MemberGapHead, next: MemberGapHead) -> Null<Int>;
	final multiline: (slot: String) -> Null<Bool>;
}

/**
 * How a grammar spells an enum-abstract declaration (`RefShape.enumAbstractSyntax`) —
 * everything `prefer-enum-abstract`'s autofix has to WRITE, so the check itself spells no
 * target syntax and a grammar that leaves the slot unset keeps the rule report-only.
 *
 * `head` is the declaration head that replaces the source's own `<keyword> <Name>`, with `{name}` standing
 * for the type's name and `{under}` for the underlying primitive the constants share (Haxe: `enum abstract
 * {name}({under}) to {under}`). The `to` clause is part of the template rather than an option because it is
 * what makes the conversion source-compatible: without it every reference that flowed into a slot of the
 * underlying type stops compiling.
 *
 * `bodyOpen` is the character that opens a type body. The fix requires it to be the first
 * non-space character AFTER the type name, which is how it refuses a head carrying anything
 * the template would drop — type parameters above all, since those do NOT project as tree
 * children and are otherwise invisible to the check.
 */
@:nullSafety(Strict) typedef EnumAbstractSyntax = { final head: String; final bodyOpen: String; }

/**
 * Plugin-declared contract for `apq uses`. The walker reads this slot
 * and never inspects grammar-specific node types.
 *
 * `typeRefKinds` is the set of `QueryNode.kind` values the plugin emits
 * for a type-position reference on a `parseFileTypeRefs` tree (for Haxe:
 * `'TypeRef'` for the name-slot `type` annotations the default
 * projection drops, plus `'Named'` / `'NewExpr'` for type positions
 * already present in both trees — return types, type-param
 * constraints, `extends`/`implements`, `new T`). `Uses` emits every
 * node whose kind is in this set and whose `name` slot matches the
 * query target.
 */
@:nullSafety(Strict) typedef TypeRefShape = { var typeRefKinds: Array<String>; }

/**
 * One row of `RefShape.cPrecedenceDivergences`: a bare operand whose kind is in `operands`, sitting in one of `slots`
 * (0 left, 1 right) of a `hosts` operator, is grouped here the way a C-family reader would not group it.
 */
@:nullSafety(Strict) typedef PrecedenceDivergence = { var hosts: Array<String>; var operands: Array<String>; var slots: Array<Int>; }

/**
 * Lint-check option overrides a grammar discovered from its native config — for
 * Haxe, mapped from a project `checkstyle.json` (see `CheckstyleConfigLoader`).
 * Each field is the neutral form of one checkstyle option; an unset field means
 * the project did not configure that check, so the check keeps its own default.
 */
typedef CheckOverrides = {

	/** `magic-number` exempt values (checkstyle `MagicNumber.ignoreNumbers`). */
	@:optional
	var magicNumberIgnore: Array<Float>;

	/** `unused-import` never-flag module list (checkstyle `UnusedImport.ignoreModules`). */
	@:optional
	var unusedImportIgnoreModules: Array<String>;

	/** `modifier-order` canonical order, as RefShape modifier kinds (checkstyle `ModifierOrder.modifiers`). */
	@:optional
	var modifierOrder: Array<String>;

	/** `prefer-single-quotes` active — false when checkstyle `StringLiteral.policy` prefers double quotes. */
	@:optional
	var preferSingleQuotesEnabled: Bool;

	/** `explicit-type` exempts enum-abstract values (checkstyle `Type.ignoreEnumAbstractValues`). */
	@:optional
	var explicitTypeIgnoreEnumAbstract: Bool;

	/** `empty-block` active — false when checkstyle `EmptyBlock.option` allows empty blocks. */
	@:optional
	var emptyBlockEnabled: Bool;

};

/**
 * One ambient import source: the file whose import / using statements reach a module that does
 * not spell them, and that file's text.
 *
 * `source` travels with `file` because the engine must PARSE it with the same plugin that found
 * it, and a caller narrowed to one file would otherwise have no way to read a chain member
 * outside its own scope.
 */
typedef AmbientImportSource = { var file: String; var source: String; };

/**
 * The whole ambient chain of one module: its `sources` NEAREST FIRST, and whether the chain
 * could be `bounded` at the source root the grammar's layout defines.
 *
 * The two travel together because they are one answer: a chain read only part of the way up is
 * not a shorter chain, it is an unusable one — the names the missing part binds would outrank a
 * same-package declaration, so a consumer pinning a reference to one declaration must refuse on
 * `bounded == false` rather than resolve against what it did read.
 */
typedef AmbientImports = { var sources: Array<AmbientImportSource>; var bounded: Bool; };

/**
 * The modules ONE ambient import source governs: each `governs` entry is a module that receives the
 * source's statements without spelling them, with its text, and `bounded` says whether that set
 * could be established at all.
 *
 * The two travel together for the same reason `AmbientImports`' pair does — see
 * `GrammarPlugin.ambientImportGovernance`, which is where the false is read.
 */
typedef AmbientImportGovernance = { var governs: Array<AmbientImportSource>; var bounded: Bool; };

/**
 * The modules ONE ambient import source governs, by file name only — see
 * `GrammarPlugin.ambientImportGovernedFiles`, which is where it is read.
 */
typedef AmbientImportGovernedFiles = { var files: Array<String>; var bounded: Bool; };

/**
 * Plugin contract for a grammar that the query engine can operate on.
 *
 * The engine sees the AST exclusively through this interface: parse a
 * source string, get a `QueryNode` tree, walk it. The engine never
 * references grammar-specific types — adding a new language is a
 * matter of writing a `GrammarPlugin` implementation in that grammar's
 * package, never touching engine code.
 */
@:nullSafety(Strict) interface GrammarPlugin {

	/** Short name used by `--lang`. */
	public function langName(): String;

	/**
	 * Parse `source` and return a generic node tree. The plugin is
	 * responsible for choosing kind names and name slots — see
	 * `QueryNode` for the contract.
	 *
	 * Plugins may throw on parse failure; callers handle the
	 * exception. The engine itself never catches.
	 */
	public function parseFile(source: String): QueryNode;

	/**
	 * Parse a `apq search` pattern — language source extended with
	 * `$X` / `$_` metavariables.
	 *
	 * The plugin is free to substitute the metavariable token before
	 * invoking the grammar parser and to wrap the pattern in synthetic
	 * decl/stmt scaffolding so the grammar accepts it; the returned
	 * `Pattern.root` is the user's pattern subtree with all metavar
	 * leaves reclassified to `kind='Metavar'`. See `Pattern` and the
	 * pattern-syntax section of `docs/cli-query-tool.md`.
	 *
	 * Plugins throw on parse failure across every try-fallback attempt;
	 * the CLI catches and surfaces the most-informative error.
	 */
	public function parsePattern(source: String): Pattern;

	/**
	 * Declare which `QueryNode.kind` values the `Refs` walker should
	 * treat as identifier references and binding-declaration hosts.
	 * Plugin-supplied so the walker stays language-agnostic.
	 *
	 * See `docs/cli-query-tool.md` (`apq refs`) for the user-facing
	 * contract and `RefShape` for field semantics.
	 */
	public function refShape(): RefShape;

	/**
	 * Every `QueryNode.kind` this grammar's parser can project — its whole kind
	 * vocabulary, generated from the same shape the walk is emitted from rather
	 * than hand-listed.
	 *
	 * A kind is an `Array<String>` slot everywhere it is spelled, so a misspelling
	 * fails OPEN in both directions: a stale name in a plugin's own `RefShape`
	 * silently stops matching, and a typo in a user's `--select` silently matches
	 * nothing. This is the vocabulary both differentials read.
	 *
	 * EMPTY means the grammar publishes none, and every consumer must then skip its
	 * check rather than report the whole selector unknown. The projection's own
	 * synthetic root (`QueryNode.kind` of the tree `parseFile` returns) is NOT in
	 * here — it is minted by the plugin, not by the grammar — so a consumer that
	 * accepts a root segment admits it separately.
	 */
	public function projectedKinds(): Array<String>;

	/**
	 * Declare which `QueryNode.kind` values the `Meta` walker should
	 * treat as annotation nodes and which kinds are declaration hosts
	 * an annotation can attach to. Plugin-supplied so the walker stays
	 * language-agnostic.
	 *
	 * See `docs/cli-query-tool.md` (`apq meta`) for the user-facing
	 * contract and `MetaShape` for field semantics.
	 */
	public function metaShape(): MetaShape;

	/**
	 * Kind-equivalence relation for `apq ast --select`: groups
	 * `QueryNode.kind` values a `--select <Kind>` should treat as one, so
	 * a selector matches the grammar's wrapper-shaped variants of a decl.
	 * For Haxe this folds the `final` wrappers — `ClassDecl ≡ ClassForm`
	 * (a `final class`'s named inner node) and `FnMember ≡
	 * FinalModifiedMember` (a `final` method) — so `--select ClassDecl` /
	 * `--select FnMember` cover final declarations too. Deliberately
	 * SEPARATE from the search-only `SEARCH_KIND_EQUIVALENCE`: `--select`
	 * keeps its precise per-position kinds (`VarMember` ≠ `VarStmt`), only
	 * the final-wrapper folding is added. A plugin with no wrapper shapes
	 * returns an empty relation (every kind equivalent only to itself).
	 */
	public function selectKindEquivalence(): KindEquivalence;

	/**
	 * Parse `source` like `parseFile`, but additionally surface
	 * type-position references (field/var type annotations, enum-ctor
	 * parameter types, …) as addressable nodes. `parseFile` deliberately
	 * drops these to keep the tree lean for `ast`/`search`/`refs`/`meta`;
	 * this parallel projection is read by `uses` / `blast` / `mentions` and by
	 * the operations that REWRITE what it reports (`CrossRename`, `MoveSymbol`,
	 * `MoveMember`, `PreferMapType`, `ShortenTypeRef`) plus the completeness gate
	 * of `Naming` - never by those four, which stay byte-identical by construction.
	 *
	 * See `docs/cli-query-tool.md` (`apq uses`) and `TypeRefShape`.
	 */
	public function parseFileTypeRefs(source: String): QueryNode;

	/**
	 * The branch-aware projection of an ALREADY-PARSED `tree` of `source`: every
	 * conditional-compilation region that sits in a STATEMENT list is regrouped into one
	 * synthetic `CondBranch` node per branch.
	 *
	 * `parseFile` projects a `#if A … #elseif B … #else … #end` region as ONE node with
	 * every branch's statements flattened as siblings, which is not a statement list but N
	 * of them — so the checks that walk a statement list
	 * (`ControlFlowSupport.blockKinds`) deliberately skip it. This parallel projection
	 * recovers the branch boundaries from the directive text in the gaps between child
	 * spans and gives each branch its own list. Consumed ONLY by the checks that opt in via
	 * `CheckScan.parseBranchAwareOrNull`, so every other consumer stays byte-identical to
	 * `parseFile` by construction.
	 *
	 * A projection over a tree, not a parse, so a decorator can memoize it without parsing
	 * twice and a grammar can supply its own without owning the cache. The caller passes the
	 * tree it already has — `CheckScan.parseBranchAwareOrNull` pairs it with `parseFile`.
	 *
	 * A plugin whose grammar exposes no conditional seams — or whose
	 * `ControlFlowSupport.blockKinds()` does not name `CondBranch` — returns `tree` itself.
	 * Pure: `tree` is never mutated, and any subtree the rewrite does not touch is SHARED
	 * with it rather than copied.
	 */
	public function projectBranchAware(tree: QueryNode, source: String): QueryNode;

	/**
	 * Declare which `QueryNode.kind` values the `Uses` walker should
	 * treat as type references. Plugin-supplied so the walker stays
	 * language-agnostic. Only meaningful on a tree produced by
	 * `parseFileTypeRefs`.
	 */
	public function typeRefShape(): TypeRefShape;

	/**
	 * Optional: parse `source` with the grammar's pretty-printer-aware
	 * pipeline (the format that preserves comments / blank lines where
	 * available) and emit the formatted source back. Used by `apq ast
	 * --writer-output` for fast writer-bug iteration without round-trip
	 * through the project's test runner.
	 *
	 * Return `null` when the grammar plugin has no writer wired up — the
	 * CLI surfaces a "no writer for lang X" error.
	 *
	 * `optsJson` is an optional, language-defined JSON config string
	 * driving writer options (e.g. an `hxformat.json`-shaped payload for
	 * the Haxe plugin). `null` → plugin uses its built-in defaults; non-
	 * null → plugin parses and applies. Plugins that don't recognise the
	 * format may ignore the argument (the CLI threads `.hxtest` section-1
	 * here so a single fixture reproduces the corpus harness's writer
	 * settings without manually rebuilding options).
	 *
	 * Plugins may throw on parse failure; callers handle the exception.
	 *
	 * A plugin whose writer cannot round-trip every comment MUST throw
	 * `anyparse.format.comment.CommentLossException` rather than return
	 * output with a comment missing — `apq fmt` and every op that
	 * canonicalises through `RefactorSupport` treat that as the signal to
	 * leave the file's bytes alone. Returning lossy output instead makes
	 * those callers delete an author's comment with no diagnostic; there is
	 * no way for them to detect it after the fact.
	 * `CommentInventory.firstMissing` implements the check.
	 */
	public function writeRoundTrip(source: String, ?optsJson: String): Null<String>;

	/**
	 * The edit set `edits` laid into `source` by a FORMAT-PRESERVING writer, or null for a grammar whose
	 * writer RE-EMITS the whole file — the shape `CanonicalEdit.canonicalize` then finishes itself, by
	 * splicing the raw texts and running the writer to its fixed point.
	 *
	 * A grammar answers here when its writer keeps the file's own layout rather than imposing one:
	 * `writeRoundTrip` hands every parseable source back unchanged, so the fixed point would leave a
	 * spliced text exactly as spliced — an element appended to a one-per-line list as `, x` on the
	 * previous line. The answer is the spliced document with what the edits introduced laid out the way
	 * the surrounding source is, and every byte outside their reach untouched (JSON:
	 * `JsonLayoutWriter.layout`). Throws the parser's `ParseError` when the splice does not parse.
	 */
	public function layoutSplice(source: String, edits: Array<{ span: Span, text: String }>): Null<String>;

	/**
	 * Optional: the layout numbers the writer would use for `optsJson` — the
	 * target line width and the column width of one indent character. Lets a check
	 * reason about how wide a construct may be BEFORE paying for a
	 * `writeRoundTrip`, using the same configuration the writer itself would.
	 *
	 * `optsJson` follows the `writeRoundTrip` convention: a language-defined JSON
	 * config string (an `hxformat.json` payload for the Haxe plugin) or `null` for
	 * the plugin's built-in defaults. Return `null` when the grammar has no writer
	 * / no width concept — a width-aware check then no-ops for it.
	 */
	public function layoutMetrics(?optsJson: String): Null<LayoutMetrics>;

	/**
	 * Optional: the writer's member-gap policy for `optsJson` (`MemberGapPolicy`) - the blank lines it forces between
	 * two adjacent type members under that config. `optsJson` follows the `writeRoundTrip` convention. Return `null`
	 * when the grammar's writer forces none; a check reading it then keeps its own spacing rule.
	 */
	public function memberGapPolicy(?optsJson: String): Null<MemberGapPolicy>;

	/**
	 * Optional: parse `source` with the plain (non-trivia) parser and
	 * emit via the plain writer. Drops comments and source-layout
	 * newlines — flattens to the writer's canonical form. Used by `apq
	 * ast --writer-output-plain` and by `recon --probe --writer-equals-plain`
	 * because this is what unit tests like
	 * `HxModuleWriter.write(HaxeModuleParser.parse(src))` actually see.
	 *
	 * The trivia pipeline (`writeRoundTrip`) and the plain pipeline emit
	 * different bytes on the same input — unit-test expected strings
	 * MUST be probed via the plain entry. Return `null` when the
	 * grammar plugin has no plain writer (binary grammars, plugins with
	 * a single unified pipeline), or when this engine was built without it
	 * (the Haxe plugin compiles its plain pipeline only under
	 * `-D anyparse_plain_pipeline`).
	 *
	 * `optsJson` follows the same convention as `writeRoundTrip` — a
	 * language-defined JSON config or `null` for defaults.
	 *
	 * Plugins may throw on parse failure; callers handle the exception.
	 */
	public function writeRoundTripPlain(source: String, ?optsJson: String): Null<String>;

	/**
	 * Optional: strict trivia-mode parse used by `apq recon` for corpus
	 * skip-parse sweeps. Returns `true` on successful parse; throws
	 * `ParseError` (or other `Exception`) on parse failure so the caller
	 * can cluster by error locus; returns `false` when the plugin has no
	 * trivia parser wired up (CLI surfaces a `no recon parser for lang X`
	 * and exits).
	 *
	 * The trivia pipeline preserves comments / blank lines and matches
	 * the surface accepted by the writer's round-trip path, so a recon
	 * run mirrors what the corpus harness sees on each fixture.
	 */
	public function reconParse(source: String): Bool;

	/**
	 * `typeSource` — a type written as TEXT: an annotation's verbatim source, a span of a file, a
	 * type a rule composed — read as ONE type by this grammar's own parser, or null when it is not
	 * one: it does not parse, or a second token stands before or after the type. Comments around
	 * the type are trivia, as they are to the parser: the answer's span covers the type alone, so a
	 * consumer that splices `typeSource` back needs `text == typeSource` to know it is undecorated.
	 * Offsets in the answer are into `typeSource` itself.
	 *
	 * The query tree keeps a type only as far as its projection does, so a consumer asking for the
	 * SHAPE of a written type (its type arguments, a function's parameters and result, a structure's
	 * fields) has text in hand, and reading text is grammar knowledge: it belongs here, never to a
	 * bracket-counting loop in a check. A consumer declines on null — never guesses. A grammar with
	 * no type syntax returns null for everything.
	 */
	public function typeSyntax(typeSource: String): Null<TypeSyntax>;

	/**
	 * The type the catch clause whose keyword starts at `at` of `source` catches, as the type node this grammar's own parser
	 * hangs on the clause (`QueryNode.type`), or null when there is none to read: the clause names no type, its head is missing,
	 * left open or not one the grammar reads, or the grammar has no catch clause. Only the head is read, so a source that does
	 * not parse as a whole answers like any other. The node's spans do not index `source`.
	 */
	public function caughtType(source: String, at: Int): Null<QueryNode>;

	/**
	 * Optional: the grammar's naming-convention capability, consumed by the
	 * `naming` analysis check. Return null when the grammar has no naming
	 * concept (binary formats) — the check then no-ops for it, mirroring the
	 * optional writer methods above.
	 */
	public function namingSupport(): Null<NamingSupport>;

	/**
	 * Optional: the grammar's adjacent-string-literal folding capability, consumed
	 * by the `fold-adjacent-string-literals` check. Null when the grammar has no
	 * string-concatenation concept — the check then no-ops, like `namingSupport`.
	 */
	public function stringFoldSupport(): Null<StringFoldSupport>;

	/**
	 * The maximum cyclomatic complexity a function may have before the
	 * `complexity` check flags it, for the file at `path` — sourced from a
	 * project config (e.g. a `checkstyle.json`) when present, else null so the
	 * check keeps its built-in default. Grammars without such a config return null.
	 */
	public function maxComplexity(path: String): Null<Int>;

	/**
	 * Optional: the grammar's control-flow capability, consumed by the
	 * `dead-code` check. Null when the grammar has no statement / block concept
	 * (binary formats) — the check then no-ops, like `stringFoldSupport`.
	 */
	public function controlFlowSupport(): Null<ControlFlowSupport>;

	/**
	 * Every NON-CODE region of `source` — comment, string literal, regex literal — as
	 * `[from, to)` byte spans in source order, by THIS grammar's lexical rules.
	 *
	 * The sibling of `controlFlowSupport()` for the question "is this offset real code?", and
	 * the seam that keeps a comment scan out of the engine: what opens a comment, what quotes
	 * a string, whether a regex literal exists at all and what may hide inside its body are
	 * grammar facts, and the Haxe answers to them used to sit in `anyparse.query` where a
	 * second grammar could not reach them. Takes raw source and needs no parse, exactly as
	 * `parseFile` / `writeRoundTrip` do.
	 *
	 * A grammar with no comment and no literal concept returns an empty array, which reads as
	 * "every byte is code". That is the conservative answer for the masking consumers — an
	 * unmasked region only ever costs an extra occurrence, never a missed one — but NOT for
	 * `BodySlotGuard` / `Patch`, which use it to decide that a slot holding only a comment is
	 * empty. A grammar that HAS comments must answer them here.
	 *
	 * There is deliberately NO default implementation, and no way for one to be missing: this is an abstract interface member.
	 * `CliArgs.pickPlugin` knows two `--lang`s: `haxe`, and `json`, whose answer is every string literal (keys included) read off
	 * its own parse, since JSON has no comment. The `ar` and `sexpr` grammars ship a parser and a writer but no `GrammarPlugin`
	 * at all, so the question does not reach them. The hazard is a FUTURE plugin author satisfying the compiler with `[]`
	 * because it is the cheapest thing that type-checks, and the paragraph above is what that author
	 * has to read past.
	 *
	 * A grammar-agnostic default IS buildable when a second implementor arrives, and the ingredients
	 * are already declared rather than hypothetical: `Format.lineComment` and `Format.blockComment`
	 * are read at MACRO time into `FormatReader.commentPatterns`, and `TextFormat.stringQuote` names
	 * the quote characters. What such a default could NOT express is precisely what makes the Haxe
	 * answer non-trivial — an interpolation hole whose end needs brace-and-quote balancing, and a
	 * regex literal whose body may hold a comment opener — so a grammar with either must still
	 * override. Building it for one implementor would be a default nothing exercises; the check that
	 * the declaration and the hand scanner still agree is worth having now, and
	 * `unit.LexicalRegionAgreementTest` has it.
	 */
	public function lexicalRegions(source: String): Array<LexRegion>;

	/**
	 * Every token of `source` that starts in `[from, to)`, in source order, by THIS grammar's own declarations: a
	 * declared literal text, a terminal the grammar tags `@:token(<Kind>)`, or a whole non-code region of
	 * `lexicalRegions` as one token. A grammar with a generated lexical pass answers with its `tokens`; one that
	 * declares no token reader answers empty. `from` is read as a token boundary: a token that starts before it is
	 * not reported, and one it falls inside is read from `from` on.
	 */
	public function tokenSpans(source: String, from: Int, to: Int): Array<TokenSpan>;

	/**
	 * Optional: the grammar's boolean-expression simplification capability,
	 * consumed by the `simplify-boolean-ternary` check. Null when the grammar has
	 * no boolean-ternary concept — the check then no-ops, like the other optional
	 * support methods above.
	 */
	public function booleanLogicSupport(): Null<BooleanLogicSupport>;

	/**
	 * Optional: the grammar's construct builder, which a fix asks for new code by meaning instead of spelling it. Null when
	 * the grammar builds no constructs — a fix that needs one then refuses, like the other optional support methods above.
	 */
	public function constructs(): Null<Constructs>;

	/**
	 * Optional: the extension-method names a `using <modulePath>` brings into
	 * scope, for module paths the grammar knows from its standard library. The
	 * `unused-import` check uses this to verify that a `using` whose bound name is
	 * never referenced directly is still live via an extension call. Return null
	 * for an unknown module path (the check then leaves that `using` an
	 * unverifiable advisory) and for a grammar with no `using` concept.
	 */
	public function knownExtensionMethods(modulePath: String): Null<Array<String>>;

	/**
	 * Lint-check option overrides discovered from the grammar's native config
	 * near `path` (Haxe: `checkstyle.json`), or null when the grammar has no such
	 * config or none is found. The neutral counterpart of `maxComplexity` for the
	 * checks wired to honour a project's existing checkstyle config.
	 */
	public function checkOverrides(path: String): Null<CheckOverrides>;

	/**
	 * The AMBIENT import sources in scope for the module stored at `path` with package `pkg` —
	 * files whose import / using statements bind names in that module although the module spells
	 * none of them. A Haxe per-directory `import.hx`, a C# `global using` file and a language's
	 * prelude are all this shape; the file name and the rule that finds the chain are the
	 * grammar's, never the engine's.
	 *
	 * NEAREST FIRST: entry 0's bindings OUTRANK every later entry's for a simple name both bind,
	 * and the module's OWN statements outrank the whole chain. `pkg` is the package the index read
	 * off the module, for a grammar whose directory layout mirrors its package namespace and whose
	 * chain therefore stops at a source root it can compute.
	 *
	 * `bounded` is false when that stop point could not be established, which is the signal for a
	 * consumer that PINS a reference to one declaration to refuse instead — an ambient binding the
	 * engine cannot see outranks a same-package type, so an unbounded chain cannot be resolved
	 * against, only withheld from.
	 *
	 * A grammar with no ambient-import concept returns an empty, bounded chain.
	 */
	public function ambientImportSources(path: String, pkg: String): AmbientImports;

	/**
	 * When `path` is itself an AMBIENT import source, the modules it GOVERNS — every module that
	 * receives its statements without spelling them — each with its text; null when `path` is an
	 * ordinary module. The inverse of `ambientImportSources`, and what a rule judging such a file's
	 * OWN statements needs: their reader is never this file, whose text is nothing but the statements
	 * under judgement.
	 *
	 * `governs` carries the text for the reason `AmbientImportSource` does: the modules are read from
	 * disk, so a run narrowed to the ambient source alone can still see who reads it.
	 *
	 * `bounded` is false when the governed set could not be established — a directory that could not
	 * be listed, a module that could not be read. A short set is not a smaller one: a rule asking
	 * whether ANYTHING under here uses a binding would call it dead on the modules it never saw, so
	 * the only safe reading of a false is to withhold every verdict about this file.
	 *
	 * A grammar with no ambient-import concept answers null for every path.
	 */
	public function ambientImportGovernance(path: String): Null<AmbientImportGovernance>;

	/**
	 * The names-first answer of `ambientImportGovernance`: the modules `path` governs by FILE NAME
	 * alone, and null when `path` is an ordinary module. The one answer to "which modules does this
	 * ambient source govern, without reading them" — a caller that only counts, lists or null-tests
	 * the governed set must ask here, because the texts are most of what the other answer costs.
	 *
	 * `files` lists the modules `ambientImportGovernance` would carry a text for, in the same order,
	 * plus any module that is listed but cannot be read: a caller of this answer never reads one.
	 * `bounded` is false only when a directory could not be listed.
	 *
	 * A grammar with no ambient-import concept answers null for every path.
	 */
	public function ambientImportGovernedFiles(path: String): Null<AmbientImportGovernedFiles>;

	/**
	 * Every position an ambient import source COULD occupy for the module at `path`, NEAREST FIRST
	 * and whether or not a file is there — the chain `ambientImportSources` would read if all of
	 * them existed.
	 *
	 * What a rule that PROPOSES an ambient source needs, and the reason it is a seam rather than
	 * path arithmetic in the engine: where such a file lives and what it is called are the
	 * grammar's to say, and so is where the ladder stops. Nesting is decided from the ladders
	 * alone — one position is an ancestor of another exactly when some module lists both and the
	 * ancestor sits later — so the engine never walks a directory itself.
	 *
	 * Empty for a grammar with no ambient-import concept, and empty when the stop point cannot be
	 * established: there is no ladder to climb when its top is unknown.
	 */
	public function ambientImportSites(path: String, pkg: String): Array<String>;

	/**
	 * Optional: `source` with every call that loads a test's configuration document from a literal rewritten as the typed edit of the
	 * options kit `kit` (a qualified type), the imports that edit needs added, as `apq typed-options` writes it; `Ok(source, 0)` when the
	 * source holds no such call, `Err` naming what refused it. Null when the grammar has no configuration document to type. A call
	 * left on its document because the options it loads are the test's subject appends a note to `subjects`.
	 */
	public function typedOptionsRewrite(
		source: String, kit: String, reformat: Bool, ?optsJson: String, ?subjects: Array<String>
	): Null<EditResult>;

}
