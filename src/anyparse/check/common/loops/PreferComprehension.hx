package anyparse.check.common.loops;

import anyparse.check.common.control.BranchChain;
import anyparse.check.common.loops.ComprehensionFills.ArmSeams;
import anyparse.check.scan.NegationScan;
import anyparse.query.BinderScan;
import anyparse.query.BooleanLogic.BooleanLogicSupport;
import anyparse.query.CanonicalEdit;
import anyparse.query.CtorFieldFold;
import anyparse.query.CtorFieldWrite;
import anyparse.query.ElementSpan;
import anyparse.query.LexicalRegions;
import anyparse.query.NodeShape;
import anyparse.query.OccurrenceScan;
import anyparse.query.ParenGuard;
import anyparse.query.SourceComments;
import anyparse.query.SourceText;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeSyntax;
import anyparse.util.Compare;

using anyparse.util.Strings;

/** The `RefShape` kinds `PreferComprehension` reads, bundled once so the walkers take one argument. */
typedef ComprehensionSeams = {

	var forStmtKind: String;
	var whileStmtKind: Null<String>;
	var localDeclKinds: Array<String>;
	var callKind: String;
	var fieldAccessKind: String;
	var exprStmtKind: String;
	var blockStmtKind: String;
	var identKind: String;
	var ifKinds: Array<String>;
	var intervalKind: Null<String>;
	var assignKind: Null<String>;
	var opaqueKinds: Array<String>;
	var interpIdentKind: Null<String>;
	var valueBinderKinds: Array<String>;
	var mutableDeclKinds: Array<String>;
	var continuationKinds: Array<String>;
	var nullSafeKind: Null<String>;
	var newExprKind: Null<String>;
	var parenKind: Null<String>;
	var arrayLiteralKind: Null<String>;
	var indexAccessKind: Null<String>;
	var objectFieldKind: Null<String>;

	/** The `continue` statement kind, and the condition inversion a kept guard-continue needs. */
	var continueKind: Null<String>;

	var negation: NegationSeams;
	var support: Null<BooleanLogicSupport>;
	var elementTypeParams: Map<String, Int>;

	/** `GrammarPlugin.typeSyntax` — how an annotation's element type is read. */
	var typeSyntax: TypeSyntaxReader;

	/** How the arms of a `switch` are read and rewritten, null when the grammar names no such arms or builds no code. */
	var arms: Null<ArmSeams>;

	var atomKinds: Array<String>;
	var pureKinds: Array<String>;
	var eagerKinds: Array<String>;

}

/**
 * A flagged declaration-plus-loop pair: the span it is REPORTED at (declaration start to loop end,
 * which is also the key the fix looks its edits up by) and the edits that realise it — one for an
 * adjacent pair, two for a gapped one.
 */
private typedef Match = {
	var span: Span;
	var edits: Array<{ span: Span, text: String }>;
	var holes: Array<Span>;
	var message: String;
}

/** Per-file inputs the walkers share: the source, the resolved seams and the file's comment tokens (lexed once). */
typedef ComprehensionCtx = {

	var source: String;
	var seams: ComprehensionSeams;
	var comments: Array<{ from: Int, to: Int, isLine: Bool }>;

	/** The file's lexical regions: what a comment gate over a span reads, so a `//` inside a string is no comment. */
	var regions: Array<LexRegion>;

	/** The file's tree and ref shape — the write scan that decides `var` vs `final` needs both. */
	var tree: QueryNode;

	var shape: RefShape;

	/** The written type of an expression, null when the file's typing cannot say; built on first use. */
	var typeOf: (node: QueryNode) -> Null<String>;

}

/** The declared key and value types of a `Map<K, V>` binding, as written. */
typedef MapTypes = { var key: String; var value: String; }

/**
 * Per-match accumulators: nodes the self-reference gate must scan, comment texts to hoist above the
 * result, and the ARRAY declaration's ELEMENT type — the one thing that can restate a link sitting at
 * the whole-push-argument position, letting it drop its own annotation. `keyed` marks a MAP fill and holds the declared key
 * and value types: the terminal statement is `name[k] = v` and the produced element is `k => v`, whose length is
 * `pairLength` and in which `pairHoles` are the ranges spliced from the source, for `ParenGuard` to group.
 */
typedef ComprehensionAcc = {
	var checks: Array<QueryNode>;
	var hoisted: Array<{ from: Int, text: String }>;
	var elementType: Null<String>;
	var keyed: Null<MapTypes>;
	var pairHoles: Array<Span>;
	var pairLength: Int;
}

/**
 * One link of the inlining chain: the declared local, its initializer, the single use the initializer
 * replaces, and whether that use is the ENTIRE push argument — the one position where the array
 * declaration's own annotation restates the link's.
 */
private typedef ChainLocal = {
	var name: String;
	var init: QueryNode;
	var initSpan: Span;
	var annotation: Null<String>;
	var useSpan: Span;
	var useParent: Null<QueryNode>;
	var useIndex: Int;
	var wholeArgument: Bool;
}

/**
 * One identifier occurrence found by the chain's use scan, with the slot it would be inlined into and
 * whether every ancestor down to it is an eager host.
 */
private typedef Use = {
	var node: QueryNode;
	var parent: Null<QueryNode>;
	var index: Int;
	var eager: Bool;
}

/**
 * Flags an empty-array local declaration followed by a `for` or `while`
 * loop whose only effect is `a.push(<expr>)`, which an array comprehension replaces —
 * `final a = []; for (x in xs) a.push(e);` collapses to `final a = [for (x in xs) e];`,
 * and `final a = []; while (c) a.push(e);` to `final a = [while (c) e];`.
 * `Severity.Info` (a modernization cleanup toward the idiomatic comprehension),
 * with an autofix. Grammar-agnostic over `RefShape`.
 *
 * ## The shape it accepts
 *
 * Two statements in one block — adjacent, or separated by an admissible GAP (see below):
 * a local `var` / `final` whose initializer
 * is EXACTLY the empty array literal `[]` (a `new Array()` is left to
 * `prefer-array-literal`; after its `--fix` produces `[]` this check catches it on
 * the next run), then a `for` or `while` whose body — descending through braces, nested loops of
 * either kind and ONE trailing `if` guard — bottoms out in exactly one `a.push(e)`
 * call statement. The comprehension is assembled by transcribing each `for (...)` /
 * `while (...)` header and the `if (cond)` guard verbatim from source (so a key-value
 * `for (k => v in m)` and a nested `for (a) for (b)` transfer intact), with the push
 * argument as the produced element. `do … while` is NOT a comprehension form and
 * misses on its own kind.
 *
 * A `while` CONDITION goes through the same self-reference gate as a `for` iterable,
 * and that is what carries the form: `while (a.length < 11) a.push('')` reads the
 * array being accumulated, and no comprehension can express it — the comprehension's
 * own array is not that binding, so the rewrite would silently change the result.
 *
 * ## The chain form
 *
 * A braced body may also hold a CHAIN of single-use `final` locals feeding the final
 * `a.push(e)`; each local's initializer is inlined into its one use, so
 *
 * ```
 * for (o in sel) if (isLineTool(o.data.type)) {
 *     final tool:PathToolBase = cast o;
 *     final cmd:Command = new ChangeShapeStrokeCommand(tool, stroke);
 *     commands.push(cmd);
 * }
 * ```
 *
 * becomes `[for (o in sel) if (isLineTool(o.data.type)) new ChangeShapeStrokeCommand((cast o : PathToolBase), stroke)]`.
 *
 * The inlining is EVALUATION-ORDER PRESERVING because each link is used exactly
 * once; that use lies in a LATER sibling statement than the declaration (so the
 * recursion terminates); every ancestor of the use, from that statement's root down,
 * is an EAGER HOST, which is a WHITELIST — an unknown construct refuses; nothing
 * impure in the host's VALUE REGION lies ENTIRELY BEFORE the use, since inlining
 * moves the initializer to the use position and whatever that region evaluated first
 * would otherwise now run before it; and sorting the uses by source position must
 * reproduce declaration order — `out.push(h(b, a))` after
 * `final a = f(); final b = g();` would run `g` before `f` and is refused.
 *
 * An inlined initializer keeps its declaration's type annotation as an ASCRIPTION
 * (`(cast o : PathToolBase)`) unless the boundary provably restates it. The
 * annotation can be what TYPES the initializer — an unchecked `cast e` takes its
 * result type from the CONTEXT, `final d:Dynamic = x` widens, and
 * `final m:Map<String, Int> = new Map()` binds the type parameters — so dropping it
 * changes the expression's type, or fails to compile outright. The ONE position
 * where the boundary restates it is the whole push argument of an array declaration
 * whose annotation names an ELEMENT type textually equal to the link's: the fix
 * preserves that annotation verbatim, so an `Array<Command>` around a `cmd:Command`
 * link pins exactly what the link declared. A DIFFERENT element type restates
 * nothing — an `Array<Dynamic>` around a `m:Map<String, Int>` link would leave a
 * bare `new Map()` whose type parameters are unknown — so the ascription stays.
 *
 * An inlined initializer gains PARENTHESES when the use position is not already
 * delimited (a call or `new` argument, an array element, a grouping paren, an
 * object-literal value, an index subscript) and the initializer is not itself
 * self-delimiting — which is what keeps `final a = p + q; out.push(a * 2);` correct
 * as `(p + q) * 2` rather than the mis-parsing `p + q * 2`. A local declaration's
 * INITIALIZER is not a delimited position: this very fix dissolves it, so it
 * delimits nothing.
 *
 * ## Kept statements
 *
 * What the chain refuses — a local read twice, a local off the eager spine, a leading or mid-body
 * `if (c) continue;`, an else-less `if (c) out.push(y);` as the ending — is KEPT instead of inlined
 * (`ComprehensionFills.keptBlock`): `for (x in xs) { final y = f(x); if (y == null) continue; out.push(y); }` and
 * `for (x in xs) { final y = f(x); if (y != null) out.push(y); }` both become
 * `for (x in xs) { final y = f(x); if (y != null) y; }`. The body is admitted only when every statement ahead of
 * the ending is a single-assignment `final` local or a bare `if (c) continue;`, so nothing runs between them that the
 * comprehension would reorder; a `var`, a second push or any other statement declines. A guard turns into the
 * negated `if` around the statements after it, and the locals' initializers and the conditions
 * go through the self-reference gate below.
 *
 * ## A switch as the body
 *
 * A body that is a `switch`, or ends in one after kept statements, folds when every arm ends in the push or is empty
 * (`ComprehensionFills.switchText`): `case A(v): a.push(v); case _:` becomes `case A(v): v; case _: continue;`.
 *
 * ## A switch or an if around the loop
 *
 * A `switch` or an `if` whose every arm is one such loop or does nothing is itself the array (`ComprehensionArms`):
 * `switch s { case A(xs): for (x in xs) a.push(x); case _: }` becomes `final a = switch s { case A(xs): [for (x in xs) x]; case _: []; }`.
 *
 * ## Comment hoisting
 *
 * A comment sitting in a GAP of the dissolved body's statement list — before the
 * first statement, between two of them, or after the last — is lifted ABOVE the
 * resulting declaration at its indent, rather than dropped. So is one sitting inside
 * the terminal push STATEMENT but outside its ARGUMENT, since the element text is
 * sliced from the argument span alone. Three refusals come with it: a comment
 * INTERSECTING a chain link's declaration (dissolving the statement would strand the
 * comment inside an expression), a comment inside a transcribed `for` / `if` HEADER
 * (the header is copied verbatim, so a `//` there would comment out the rest of the
 * comprehension), and a declaration that does not start its own line (a hoisted
 * comment there would comment out whatever shares the line). A comment inside the
 * push ARGUMENT keeps today's behaviour — it rides along in the verbatim argument
 * text.
 *
 * ## Index fill and nested build
 *
 * Two more loop shapes build the same array. A SEQUENTIAL INDEX FILL `for (j in 0...n) a[j] = v;` into the still-empty
 * `a` appends at every step, since the write at step `k` lands at `a.length == k` — so it folds to `[for (j in 0...n)
 * v]` (`ComprehensionFills.indexFill`), and only as the WHOLE loop of a match, from the literal `0`, at exactly `a[j]`. A NESTED BUILD
 * body `final inner = []; <fill>; a.push(inner);` folds to `[for (…) [<fill>]]` (`ComprehensionFills.nestedBuild`), where the fill is any
 * loop this rule itself folds, with `inner` as its array; both arrays go through the self-reference gate against every
 * element, bound and guard, and an inner annotation the outer element type does not restate stays as an ascription.
 *
 * ## Soundness gates
 *
 * - **Empty literal only.** The initializer's source, whitespace-stripped, must be
 *   `[]` — an array with elements, a `new Array()` or anything else is skipped.
 * - **Push-only body.** Every layer is a `for`, a braced block, a single-branch `if`
 *   (no `else`), a `switch` as above, or the terminal `a.push(e)`; a second statement is admitted only as
 *   the chain form or the kept-statement form above, and an `else`, a non-push call or an
 *   assignment breaks the match. A `break` and a `continue` other than the bare guard
 *   `if (c) continue;` decline.
 * - **Inlining stops at a guard.** The chain form needs the push itself as the last statement: a local
 *   ahead of `if (a > 0) out.push(a);` would move inside the guard if inlined, so that ending goes to the
 *   kept-statement form, which moves nothing.
 * - **Chain links are single-assignment.** A `var` link (reassignable between its
 *   declaration and the push) and a multi-variable list (`final a = 1, b = 2;`) are
 *   both refused — the latter by the declaration's single-child requirement, since
 *   Haxe projects the continuation as a CHILD; the continuation KIND gate is
 *   cross-grammar defence, for a grammar that projects it as a SIBLING instead.
 * - **Chain links run exactly once, in place.** A link used twice is refused (its
 *   initializer would run twice), as is one used anywhere OFF the eager-host spine —
 *   a lambda, a local function, an `if` / `switch` / `try` expression, a block
 *   expression, an expression loop (the array comprehension included), a ternary, a
 *   short-circuiting operator, a compound assignment, or any binding construct that
 *   could REBIND the link's name, which matters because the use scan matches on NAME
 *   with no scope awareness. A `$name` STRING INTERPOLATION counts as a use that can
 *   never be rewritten in place, and a reification subtree refuses outright — that is
 *   the one region where nothing can be proven. A link is refused too when anything
 *   impure in its use's VALUE REGION runs before it, when that region holds a `?.`
 *   anywhere (which makes a whole argument list conditional from a position neither
 *   walk reaches), or when the link is named after the array itself.
 * - **No self-reference.** `a` must not appear in the produced element `e`, any
 *   iterable, a guard condition, or a chain link's initializer (`final n = a.length;
 *   a.push(n);` would read the array being built) — whether as a plain identifier or
 *   as a `$a` string interpolation; only the push receiver is the bound name, and it
 *   is not scanned.
 * - **Read after the loop.** `a` must be referenced somewhere after the `for`
 *   within its scope, else the comprehension feeds no one (`unused-local`'s
 *   territory).
 * - **No comment in the region the edit deletes.** That is the declaration's own LINE, for both pairs. For an adjacent
 *   pair a comment on a line of its own between the two is HOISTED above the result,
 *   like a body comment; a gapped pair leaves its gap statements untouched.
 *
 * ## The gap
 *
 * The loop need not be the declaration's immediate sibling: demanding that finds nothing on
 * real code, and the shape it misses is the ordinary one — the intervening statement DECLARES
 * the loop's subject:
 *
 * ```
 * final substrArr:Array<CodePoint> = [];
 * var iter = Unifill.uIterator(substr);
 * while (iter.hasNext()) substrArr.push(iter.next());
 * ```
 *
 * So the DECLARATION moves down to the loop, rather than the gap moving up:
 * `var iter = …;` then `final substrArr:Array<CodePoint> = [while (iter.hasNext()) iter.next()];`.
 * That direction is what makes declaration order safe for free — the statement being moved
 * reads NOTHING (its initializer is exactly `[]`, and a type annotation names types, not
 * values), while the comprehension's whole read set stays at the loop's own position, where
 * it was already in scope. Moving the gap UP would have to prove the opposite for every
 * statement in it, and here it is false.
 *
 * Three gates carry the gap, and the walk stops at the first statement failing one — so the
 * NUMBER of statements crossed is not a parameter, and no count bounds it:
 *
 * - **Admissible statements only** (`admissibleGapStatement`): a whitelist of a local
 *   declaration and an expression statement. That refuses every control-flow break and every
 *   construct that can hold one, by kind rather than by a blacklist that leaks by category.
 * - **No occurrence of the array's name**, textually, anywhere in the gap — a read, a write,
 *   or a SHADOWING redeclaration, which in Haxe makes the loop's `a` a different binding.
 * - **Each statement owns its line**: the declaration's, because the fix deletes it whole;
 *   the loop's, because the replacement is spliced at its start.
 *
 * ## Autofix
 *
 * An ADJACENT pair is replaced, both statements at once, by
 * `final a<:T?> = [<comprehension>];`, preceded by each hoisted body comment on its own line
 * at the declaration's indent. A GAPPED pair takes TWO disjoint edits instead — the
 * declaration's line deleted, the loop replaced by that same text at the loop's own indent —
 * because the statements between them are not part of the rewrite and must not be re-emitted.
 * The binding becomes single-assignment, so the keyword is emitted as `final` regardless of the
 * original `var` / `final` (consistent with `prefer-final`); the declaration's own
 * type annotation, if written, is preserved verbatim.
 *
 * ## Grammar-agnostic
 *
 * `readSeams` names the REQUIRED seams — the loop, local-declaration, call,
 * field-access, expression-statement, block and identifier kinds — and returns null
 * when any of them is unset, which makes the check a no-op. Every other seam it
 * reads is OPTIONAL and costs only REACH: an unset one narrows what the check can
 * recognise, or leaves a redundant pair of parentheses, never a wrong rewrite.
 *
 * The two evaluation-order gates read DERIVED vocabularies, assembled by
 * `readPureKinds` and `readEagerKinds` from existing seams rather than from new
 * ones. Both are WHITELISTS, so an unset seam costs REACH and never soundness —
 * which is why a blacklist of deferring constructs does not do: it leaks by
 * category, and every leak is a silent miscompile. The two are built from SEPARATE
 * lists on purpose: "can evaluation be observed?" and "does this evaluate its
 * children exactly once, in place?" are orthogonal questions, and a field access, an
 * index access and a checked cast answer yes to the second while answering no to the
 * first.
 */
@:nullSafety(Strict) final class PreferComprehension extends RuleBase {

	/** The declaration keyword the fix always emits, and its length for the `var`→`final` swap. */
	private static final VAR_KEYWORD: String = 'var';

	public function new() {
		super(
			'prefer-comprehension',
			'an empty-array local plus a loop that only fills it (push, sequential index write, nested build) '
			+ 'replaceable with an array comprehension',
			RuleCategory.Loops
		);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final index: () -> Null<SymbolIndex> = IndexScope.lazySymbolIndex(files, plugin);
		return RunScan.collectWith(files, plugin, readSeams(plugin), (entry, tree, seams, violations) -> {
			final typeOf: (QueryNode) -> Null<String> = LoopScan.lazyPathTypes(entry.source, plugin, tree, entry.file, index);
			for (m in collectMatches(tree, entry.source, seams, plugin.refShape(), plugin.lexicalRegions(entry.source), typeOf))
				violations.push({
					file: entry.file,
					span: m.span,
					rule: 'prefer-comprehension',
					severity: Severity.Info,
					message: m.message
				});
		});
	}

	/**
	 * Replace each flagged declaration-plus-loop pair with the assembled comprehension declaration.
	 *
	 * A match carries a LIST of edits rather than one span of text, which `CheckScan.applyTextMatches`
	 * cannot express: an ADJACENT pair is one replacement over both statements, but a GAPPED one is
	 * two disjoint edits — the declaration's line deleted, the loop rewritten — because the statements
	 * between them are not part of the rewrite and must not be re-emitted. Narrow edits are the better
	 * shape for the adjacent case too: `computeFileLintEdits` drops a whole check's edits when any one
	 * of them overlaps an earlier check's, and a span reaching across the gap would collide with every
	 * other rule firing inside it. The skeleton around that loop repeats `applyTextMatches`'s, and
	 * `duplicate-code` says so: the shared home is a `CheckScan` sibling taking an edit LIST, deferred
	 * because `CheckScan` already stands at the 50-member `oversized-type` budget, so adding it there
	 * today trades a report-only info for a warning.
	 */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {
			final file: String = violations.length > 0 ? violations[0].file : '';
			final typeOf: (QueryNode) -> Null<String> = LoopScan.lazyPathTypes(source, plugin, tree, file, () -> index);
			final byKey: Map<String, Match> = [
				for (m in collectMatches(tree, source, seams, plugin.refShape(), plugin.lexicalRegions(source), typeOf))
					'${m.span.from}:${m.span.to}' => m
			];
			final out: Array<{ span: Span, text: String }> = [];
			final guarded: Array<GuardedEdit> = [];
			RunScan.eachMatched(violations, byKey, (m, _) -> {
				final tail: FixEdit = m.edits[m.edits.length - 1];
				for (e in m.edits) if (e != tail || m.holes.length == 0) out.push(e);
				if (m.holes.length > 0) guarded.push({ span: tail.span, text: tail.text, holes: m.holes });
			});
			// A bare key lands where `=>` binds looser than some key shapes (`cast x`), which only the parser knows.
			return CanonicalEdit.dropContainedEdits(guarded.length == 0 ? out : out.concat(ParenGuard.guard(source, guarded, plugin)));
		});
	}

	/** Append every comment token lying FULLY inside `span` to `acc.hoisted`, with its offset. */
	public static function hoistCommentsIn(span: Span, ctx: ComprehensionCtx, acc: ComprehensionAcc): Void {
		for (tok in commentsIn(span, ctx)) acc.hoisted.push({ from: tok.from, text: ctx.source.substring(tok.from, tok.to) });
	}

	/** The one answer to "which comment tokens lie fully inside this span". */
	public static function commentsIn(span: Span, ctx: ComprehensionCtx): Array<CommentTok> {
		return [ for (tok in ctx.comments) if (tok.from >= span.from && tok.to <= span.to) tok ];
	}

	/** Whether `node` is a loop the rule folds: a `for` or a `while`. */
	public static function isLoop(node: QueryNode, s: ComprehensionSeams): Bool {
		return node.kind == s.forStmtKind || node.kind == s.whileStmtKind;
	}

	/** The comprehension the loop `loop` fills `name` with, or null when the rule folds no such loop. */
	public static function loopValue(
		loop: QueryNode, name: String, annotation: Null<String>, ctx: ComprehensionCtx, acc: ComprehensionAcc
	): Null<String> {
		final inner: Null<String> = ComprehensionFills.loopText(loop, name, annotation, ctx, acc);
		return inner == null ? null : '[$inner]';
	}

	/** The value `node`, a loop or a branching statement, fills `name` with, or null when it does anything else. */
	private static function filledValue(
		node: QueryNode, name: String, annotation: Null<String>, ctx: ComprehensionCtx, acc: ComprehensionAcc
	): Null<String> {
		return isLoop(node, ctx.seams)
			? loopValue(node, name, annotation, ctx, acc)
			: ComprehensionArms.valueText(node, name, annotation, ctx, acc);
	}

	/** Bundle the required + optional `RefShape` kinds, or null when a required one is unset (the check is then a no-op). */
	private static function readSeams(plugin: GrammarPlugin): Null<ComprehensionSeams> {
		final shape: RefShape = plugin.refShape();
		final forStmtKind: Null<String> = shape.forStmtKind;
		if (forStmtKind == null) return null;
		final localDeclKinds: Array<String> = shape.localDeclKinds ?? [];
		if (localDeclKinds.length == 0) return null;
		final callKind: Null<String> = shape.callKind;
		if (callKind == null) return null;
		final fieldAccessKind: Null<String> = shape.fieldAccessKind;
		if (fieldAccessKind == null) return null;
		final exprStmtKind: Null<String> = shape.exprStatementKind;
		if (exprStmtKind == null) return null;
		final blockStmtKind: Null<String> = shape.blockStmtKind;
		return blockStmtKind == null ? null : {
			forStmtKind: forStmtKind,
			whileStmtKind: shape.whileStmtKind,
			localDeclKinds: localDeclKinds,
			callKind: callKind,
			fieldAccessKind: fieldAccessKind,
			exprStmtKind: exprStmtKind,
			blockStmtKind: blockStmtKind,
			identKind: shape.identKind,
			ifKinds: shape.ifStatementKinds ?? [],
			intervalKind: shape.intervalKind,
			assignKind: shape.assignKind,
			opaqueKinds: shape.opaqueKinds ?? [],
			interpIdentKind: shape.stringInterpIdentKind,
			valueBinderKinds: shape.iterationValueBinderKinds ?? [],
			mutableDeclKinds: shape.mutableLocalDeclKinds ?? [],
			continuationKinds: shape.localDeclContinuationKinds ?? [],
			nullSafeKind: shape.nullSafeAccessKind,
			newExprKind: shape.newExprKind,
			parenKind: shape.parenKind,
			arrayLiteralKind: shape.arrayLiteralKind,
			indexAccessKind: shape.indexAccessKind,
			objectFieldKind: shape.objectFieldKind,
			continueKind: shape.continueStatementKind,
			negation: NegationScan.negationSeams(shape),
			support: plugin.booleanLogicSupport(),
			elementTypeParams: shape.indexedElementTypeParams ?? [],
			typeSyntax: plugin.typeSyntax,
			arms: ComprehensionFills.readArmSeams(plugin),
			atomKinds: readAtomKinds(shape),

			pureKinds: readPureKinds(shape),
			eagerKinds: readEagerKinds(shape)
		};
	}

	/**
	 * Walk `tree` and return every declaration-plus-loop pair that qualifies, each with its
	 * replacement span and text. The file's comment tokens are lexed ONCE here and carried in the
	 * `Ctx` — `collectCommentTokens` re-lexes the whole source on every call.
	 */
	private static function collectMatches(
		tree: QueryNode, source: String, s: ComprehensionSeams, shape: RefShape, regions: Array<LexRegion>,
		typeOf: (QueryNode) -> Null<String>
	): Array<Match> {
		final ctx: ComprehensionCtx = {
			source: source,
			seams: s,
			comments: SourceComments.collectCommentTokens(regions),
			regions: regions,
			tree: tree,
			shape: shape,
			typeOf: typeOf
		};
		final out: Array<Match> = [];
		walk(tree, ctx, out);
		return out;
	}

	/**
	 * Descend `node`, testing each child pair `(decl, loop)` and recursing. `node` doubles as
	 * the enclosing scope for the read-after gate (the pair are its direct children). A
	 * reification subtree (`opaqueKinds`) is skipped wholesale.
	 *
	 * The loop need not be the declaration's immediate sibling: the scan walks forward from a
	 * qualifying declaration while every statement it passes is an ADMISSIBLE GAP STATEMENT
	 * (`admissibleGapStatement`), stopping at the first match or at the first statement that is
	 * not one. Stopping is exact rather than conservative — the gap gates are cumulative, so a
	 * statement that disqualifies the gap disqualifies every longer one too, and the loop kind
	 * itself is not admissible, which is what keeps a second loop from being reached past the
	 * first. The declaration side is tested ONCE per `i`, before the walk forward, so a block of
	 * ordinary statements costs one span slice each rather than a quadratic sweep.
	 */
	private static function walk(node: QueryNode, ctx: ComprehensionCtx, out: Array<Match>): Void {
		if (ctx.seams.opaqueKinds.contains(node.kind)) return;
		final kids: Array<QueryNode> = node.children;
		for (i in 0...kids.length - 1) if (isEmptyArrayLocal(kids[i], ctx)) {
			final m: Null<Match> = scanForward(kids, i, node, ctx);
			if (m != null) out.push(m);
		}
		for (c in kids) walk(c, ctx, out);
	}

	/**
	 * The match for the declaration at `kids[from]`, found by walking forward over admissible gap
	 * statements, or null when the walk hits an inadmissible statement (or the end of the list)
	 * before a loop that qualifies.
	 */
	private static function scanForward(kids: Array<QueryNode>, from: Int, scope: QueryNode, ctx: ComprehensionCtx): Null<Match> {
		var j: Int = from + 1;
		while (j < kids.length) {
			final m: Null<Match> = tryMatch(kids[from], kids[j], scope, ctx, j > from + 1);
			if (m != null) return m;
			if (!admissibleGapStatement(kids[j], ctx)) return null;
			j++;
		}
		return null;
	}

	/**
	 * Whether `decl` is a local declaration whose initializer source is EXACTLY the empty array
	 * literal `[]`, whitespace ignored — the declaration-side precondition, hoisted out of
	 * `tryMatch` so the gap walk tests it once per candidate instead of once per
	 * (declaration, statement) pair.
	 */
	private static function isEmptyArrayLocal(decl: QueryNode, ctx: ComprehensionCtx): Bool {
		if (!ctx.seams.localDeclKinds.contains(decl.kind) || decl.children.length != 1 || decl.name == null) return false;
		final initSpan: Null<Span> = decl.children[0].span;
		return initSpan != null && SourceText.withoutSpace(ctx.source.substring(initSpan.from, initSpan.to)) == '[]';
	}

	/**
	 * May `node` stand BETWEEN the empty-array declaration and its loop? A WHITELIST of two kinds —
	 * a local declaration and an expression statement — and a whitelist on purpose: the property
	 * that has to hold is "moving the declaration below this statement changes nothing", and its
	 * negation is a category (`return`, `throw`, `break`, `continue`, and every conditional, loop,
	 * `switch` or `try` that can HOLD one) that a blacklist leaks by exactly the constructs a new
	 * grammar spells differently. Both admitted kinds are jump-free by construction: a jump is its
	 * own statement kind, and one nested inside a lambda in an initializer leaves that lambda, not
	 * this block. An unset seam therefore costs REACH, never soundness.
	 *
	 * `throw` is the one construct this refuses that would in fact be safe — the moved declaration
	 * is `[]`, which is pure, and the gap may not read it — but a `throw` reaches the block through
	 * its own statement kind anyway, and admitting the expression forms buys nothing measurable.
	 */
	private static function admissibleGapStatement(node: QueryNode, ctx: ComprehensionCtx): Bool {
		return ctx.seams.localDeclKinds.contains(node.kind) || node.kind == ctx.seams.exprStmtKind;
	}

	/**
	 * Whether `decl` is an empty-array local followed by the qualifying push-only loop `forNode`
	 * inside `scope`; returns the match — its reported span plus the edits that realise it — when
	 * so, else null. `gapped` says whether statements stand between the two, which decides BOTH the
	 * extra gates and the SHAPE of the fix (see `gappedEdits`).
	 */
	private static function tryMatch(
		decl: QueryNode, forNode: QueryNode, scope: QueryNode, ctx: ComprehensionCtx, gapped: Bool
	): Null<Match> {
		final s: ComprehensionSeams = ctx.seams;
		final source: String = ctx.source;
		if (!isEmptyArrayLocal(decl, ctx)) return null;
		if (!isLoop(forNode, s) && !ComprehensionArms.isBranching(forNode, s)) return null;
		final declName: Null<String> = decl.name;
		final declSpan: Null<Span> = decl.span;
		final initSpan: Null<Span> = decl.children[0].span;
		final forSpan: Null<Span> = forNode.span;
		final scopeSpan: Null<Span> = scope.span;
		if (declName == null || declSpan == null || initSpan == null || forSpan == null || scopeSpan == null) return null;
		if (!gapAdmits(source, ctx.regions, declName, declSpan, forSpan, gapped)) return null;
		final annotation: Null<String> = CtorFieldFold.declaredTypeAnnotation(source, decl);
		final element: Null<String> = annotation == null
			? null : NominalTypes.elementTypeSourceOf(annotation, s.elementTypeParams, [], s.typeSyntax);
		final acc: ComprehensionAcc = {
			checks: [],
			hoisted: [],
			elementType: element,
			keyed: null,
			pairHoles: [],
			pairLength: 0
		};
		// A comment on its own line between an ADJACENT pair documents the loop the fix dissolves, so it
		// is hoisted above the result like a body comment; one trailing the declaration still refuses
		// (`gapAdmits`), and a gapped pair leaves its gap untouched.
		if (!gapped) hoistCommentsIn(new Span(declSpan.to, forSpan.from), ctx, acc);
		final value: Null<String> = filledValue(forNode, declName, annotation, ctx, acc);
		if (value == null) return null;
		for (cn in acc.checks) if (referencesName(cn, declName, s)) return null;
		if (!OccurrenceScan.referencedInRange(source, declName, forSpan.to, scopeSpan.to, [])) return null;
		final lead: Null<String> = hoistLeadOrRefuse(gapped ? forSpan : declSpan, ctx, acc);
		if (lead == null) return null;
		final prefix: String = source.substring(declSpan.from, initSpan.from);
		final keyword: String = source.substring(declSpan.from, declSpan.from + VAR_KEYWORD.length);
		// The comprehension initialises the binding once, which is why `var` normally becomes
		// `final` — but only when nothing REASSIGNS it later. `cmd = cmd.concat(extra)` below
		// the loop turned into `Cannot assign to final` on a tree that compiled. The read gate
		// above already proves the name is referenced after the loop; it does not say whether
		// that reference is a read or a write, and only the second one matters here.
		//
		// The write scan is `prefer-final`'s, for the same reason it uses it: `Refs.find` is
		// COMPLETE for writes (every write is a structural assignment / `++` / `--` node), and
		// attributing by POSITION-in-scope rather than by the resolver's binding is immune to
		// the same-named-sibling-branch collision. Conservative in the safe direction — a
		// sibling scope's write of the same name keeps `var`.
		final upgrade: Bool = keyword == VAR_KEYWORD && !CtorFieldWrite.reassignedInScope(declName, ctx.tree, ctx.shape, scopeSpan);
		final normalized: String = upgrade ? 'final${prefix.substring(VAR_KEYWORD.length)}' : prefix;
		final text: String = '$lead$normalized$value';
		return assemble(source, declSpan, forSpan, '$text;', gapped, ComprehensionFills.keyHoles(text, acc), messageOf(forNode, s, acc));
	}

	/**
	 * The region between the two statements, gated. The comment test names the region the edit
	 * DELETES — for an adjacent pair the whole decl-to-loop gap, which the merge swallows; for a
	 * gapped pair only the declaration's own LINE, since the gap statements are left exactly where
	 * they are and their own comments travel nowhere. The name test is gapped-only and TEXTUAL, so
	 * it refuses a read, a write and a SHADOWING redeclaration alike — in Haxe a second `var a` in
	 * the same block makes the loop's `a` a different binding, and the declaration must not cross it.
	 */
	private static function gapAdmits(
		source: String, regions: Array<LexRegion>, declName: String, declSpan: Span, forSpan: Span, gapped: Bool
	): Bool {
		final lineEnd: Int = source.lineEnd(declSpan.to);
		final commentTo: Int = gapped || lineEnd < forSpan.from ? lineEnd : forSpan.from;
		return !LexicalRegions.commentIntersects(declSpan.to, commentTo, regions)
			&& (!gapped || !OccurrenceScan.referencedInRange(source, declName, declSpan.to, forSpan.from, []));
	}

	/** The match for an assembled replacement `text`: one edit over both statements, or the two of `gappedEdits`. */
	private static function assemble(
		source: String, declSpan: Span, forSpan: Span, text: String, gapped: Bool, holes: Array<Span>, message: String
	): Null<Match> {
		final span: Span = new Span(declSpan.from, forSpan.to);
		final edits: Null<Array<{ span: Span, text: String }>> = gapped
			? gappedEdits(source, declSpan, forSpan, text)
			: [{ span: span, text: text }];
		return edits == null ? null : {
			span: span,
			edits: edits,
			holes: holes,
			message: message
		};
	}

	/**
	 * The TWO edits a gapped match needs — delete the declaration's own line, and rewrite the loop
	 * into the declaration-plus-comprehension — or null when either line is not the statement's own.
	 *
	 * The declaration moves DOWN to the loop rather than the gap moving up, and that direction is
	 * what makes declaration order safe for free: the statement being moved reads NOTHING (its
	 * initializer is exactly `[]`, and a type annotation names types, not values), while the
	 * comprehension's whole read set — subject, condition, guard, element — stays at the loop's own
	 * position, where it was already in scope. Moving the gap up instead would have to prove the
	 * opposite for every statement in it, and in the motivating site it is false: the gap statement
	 * DECLARES the loop's subject.
	 *
	 * Both lines must belong to their statement alone. The declaration's, because the edit deletes
	 * it whole (`lineExtendedSpan` hands back the span unchanged when the element shares its line,
	 * which is the refusal); the loop's, because the replacement text starts at the declaration
	 * keyword and would otherwise be spliced after whatever shares that line.
	 */
	private static function gappedEdits(source: String, declSpan: Span, forSpan: Span, text: String): Null<Array<FixEdit>> {
		final line: Span = ElementSpan.lineExtendedSpan(source, declSpan);
		final declOwnsLine: Bool = line.from != declSpan.from || line.to != declSpan.to;
		final loopOwnsLine: Bool = source.substring(source.lineStart(forSpan.from), forSpan.from).trim() == '';
		return declOwnsLine && loopOwnsLine ? [{ span: line, text: '' }, { span: forSpan, text: text }] : null;
	}

	/**
	 * Transcribe the comprehension body of a qualifying `for` — recursing through `for` headers, braced
	 * bodies and one no-`else` `if` guard down to the terminal `<name>.push(e)` — returning the text
	 * between the comprehension brackets, or null when any layer is off-shape. Appends every iterable,
	 * guard condition and the produced element to `acc.checks` (for the self-reference gate); the push
	 * receiver, being the bound name itself, is never appended.
	 *
	 * A comment on the LAST line of either transcribed HEADER refuses the match — see
	 * `transcribeHeader` for why only that line is the hazard.
	 */
	private static function buildInner(node: QueryNode, name: String, ctx: ComprehensionCtx, acc: ComprehensionAcc): Null<String> {
		final s: ComprehensionSeams = ctx.seams;
		if (node.kind == s.forStmtKind) {
			final operands: Array<QueryNode> = BinderScan.loopOperands(node, s.valueBinderKinds);
			return LoopScan.hasForShape(operands)
				? buildHeaderLayer(node, LoopScan.forHead(operands), LoopScan.forBody(operands), name, ctx, acc) : null;
		}
		if (node.kind == s.whileStmtKind)
			return LoopScan.hasWhileShape(node) && acc.keyed == null
				? buildHeaderLayer(node, LoopScan.whileCondition(node), LoopScan.whileBody(node), name, ctx, acc) : null;
		if (node.kind == s.blockStmtKind) return buildBlock(node, name, ctx, acc);
		if (s.ifKinds.contains(node.kind))
			return BranchChain.hasElse(node)
				? null : buildHeaderLayer(node, BranchChain.condOf(node), BranchChain.thenOf(node), name, ctx, acc);
		if (acc.keyed != null) return ComprehensionFills.keyedPair(node, name, ctx, acc);
		final arms: Null<ArmSeams> = s.arms;
		if (arms != null && arms.switchKinds.contains(node.kind)) return ComprehensionFills.switchText(node, name, arms, ctx, acc);
		final arg: Null<QueryNode> = pushArgument(node, name, ctx, acc);
		if (arg == null) return null;
		final argSpan: Null<Span> = arg.span;
		return argSpan == null ? null : ctx.source.substring(argSpan.from, argSpan.to);
	}

	/**
	 * The comprehension text for ONE header layer — a `for`, a `while` or an `if` guard — assembled
	 * the same way for all three: `node`'s header transcribed verbatim up to `body`'s start, the
	 * scanned `check` node (the iterable, or the condition) appended to `acc.checks` for the
	 * self-reference gate, and `body`'s own transcription appended after it. Null when the header
	 * carries a comment on its LAST line (see `transcribeHeader`) or when the body is off-shape.
	 */
	private static function buildHeaderLayer(
		node: QueryNode, check: QueryNode, body: QueryNode, name: String, ctx: ComprehensionCtx, acc: ComprehensionAcc
	): Null<String> {
		final nodeSpan: Null<Span> = node.span;
		final bodySpan: Null<Span> = body.span;
		if (nodeSpan == null || bodySpan == null) return null;
		final header: Null<String> = transcribeHeader(nodeSpan.from, bodySpan.from, ctx);
		if (header == null) return null;
		acc.checks.push(check);
		final rest: Null<String> = buildInner(body, name, ctx, acc);
		return rest == null ? null : '$header $rest';
	}

	/**
	 * The verbatim header text `source[from … to)`, right-trimmed, or null when its LAST line carries a
	 * comment marker. The comprehension appends the rest of the body to this text, so only a marker on
	 * that final line can swallow what follows; an EARLIER line's comment is followed by a newline
	 * inside the copied text and transfers intact — which is what keeps a multi-line iterable whose
	 * elements carry trailing `// …` notes eligible. Refusing matters more than a loud failure here:
	 * the reparse validator does catch a broken emission, but it then skips the WHOLE FILE, discarding
	 * every other rule's fix in it. String-blind like every other consumer of the marker scan, and it
	 * also refuses a `/* … *\/` on that line, which would in fact transcribe safely — both are the
	 * conservative direction.
	 */
	private static function transcribeHeader(from: Int, to: Int, ctx: ComprehensionCtx): Null<String> {
		final header: String = ctx.source.substring(from, to).rtrim();
		final lastLine: Int = header.lastIndexOf('\n');
		return LexicalRegions.commentIntersects(from + lastLine + 1, from + header.length, ctx.regions) ? null : header;
	}

	/**
	 * The single argument NODE of a terminal `<name>.push(e)` statement — the produced
	 * element — appended to `acc.checks`, or null when `node` is not exactly that call.
	 * Returning the node rather than its text is what lets the chain arm rewrite inside it.
	 *
	 * The statement's two NON-argument regions are comment-hoisted here, so both the single-
	 * statement arm and the chain arm get it: the element text is `source[argSpan]`, so a comment
	 * sitting inside the push CALL but outside its ARGUMENT would otherwise be dropped — the exact
	 * failure this arm set out to remove. A comment INSIDE the argument span still rides along in
	 * that verbatim text.
	 */
	private static function pushArgument(node: QueryNode, name: String, ctx: ComprehensionCtx, acc: ComprehensionAcc): Null<QueryNode> {
		final arg: Null<QueryNode> = pushCallArgument(node, name, ctx.seams);
		if (arg == null) return null;
		final argSpan: Null<Span> = arg.span;
		final stmtSpan: Null<Span> = node.span;
		if (argSpan == null || stmtSpan == null) return null;
		hoistCommentsIn(new Span(stmtSpan.from, argSpan.from), ctx, acc);
		hoistCommentsIn(new Span(argSpan.to, stmtSpan.to), ctx, acc);
		acc.checks.push(arg);
		return arg;
	}

	/**
	 * Whether any identifier in `node`'s subtree carries `name` — the self-reference test. A `$name`
	 * string interpolation counts: it projects as its own identifier kind, and `out.push('$out-$x')` reads
	 * the array being built exactly as a bare `out` would. A reification subtree answers TRUE, since
	 * nothing about its contents can be proven.
	 */
	private static function referencesName(node: QueryNode, name: String, s: ComprehensionSeams): Bool {
		return s.opaqueKinds.contains(node.kind)
			|| (node.name == name && (node.kind == s.identKind || node.kind == s.interpIdentKind))
			|| node.children.exists(c -> referencesName(c, name, s));
	}

	/**
	 * Whether the array declaration's own annotation PROVABLY restates `annotation` at this link's
	 * position — the link must be the whole push argument, and the array's ELEMENT type must be
	 * textually the same type. "The array carries SOME annotation" does not imply that it restates
	 * THIS one: `final out:Array<Dynamic> = []` fed by `final m:Map<String, Int> = new Map()` would
	 * emit a bare `new Map()`, whose type parameters are then unknown and which does not compile.
	 */
	private static function restatesElementType(l: ChainLocal, annotation: String, acc: ComprehensionAcc): Bool {
		final element: Null<String> = acc.elementType;
		return l.wholeArgument && element != null && SourceText.withoutSpace(element) == SourceText.withoutSpace(annotation);
	}

	/**
	 * The comprehension body of a braced block. A single-statement block descends as before
	 * (a nested `for`, one `if` guard, or the terminal push); a longer one is accepted only as
	 * a CHAIN of single-use `final` locals feeding the final `<name>.push(e)`, each local's
	 * initializer inlined into its one use. Every gate refuses by returning null.
	 */
	private static function buildBlock(node: QueryNode, name: String, ctx: ComprehensionCtx, acc: ComprehensionAcc): Null<String> {
		final kids: Array<QueryNode> = node.children;
		final blockSpan: Null<Span> = node.span;
		final firstSpan: Null<Span> = kids.length == 0 ? null : kids[0].span;
		if (firstSpan == null || blockSpan == null || (acc.keyed != null && kids.length != 1)) return null;
		final lead: Span = new Span(blockSpan.from, firstSpan.from);
		hoistGapComments(kids, blockSpan, ctx, acc, true);
		if (kids.length == 1) {
			hoistCommentsIn(lead, ctx, acc);
			return buildInner(kids[0], name, ctx, acc);
		}
		final nested: Null<String> = ComprehensionFills.nestedBuild(kids, name, ctx, acc);
		if (nested != null) {
			hoistCommentsIn(lead, ctx, acc);
			return nested;
		}
		final locals: Null<Array<ChainLocal>> = chainLocals(kids, name, ctx);
		if (locals == null) return ComprehensionFills.keptBlock(kids, name, ctx, acc, lead);
		hoistCommentsIn(lead, ctx, acc);
		final arg: Null<QueryNode> = pushArgument(kids[kids.length - 1], name, ctx, acc);
		if (arg == null) return null;
		final argSpan: Null<Span> = arg.span;
		if (argSpan == null) return null;
		for (l in locals) {
			l.wholeArgument = l.useSpan.from == argSpan.from && l.useSpan.to == argSpan.to;
			acc.checks.push(l.init);
		}
		return renderSpan(argSpan, locals, ctx, acc);
	}

	/**
	 * Append every comment token sitting in a GAP of the block's statement list — before the
	 * first child, between two adjacent children, or after the last — to `acc.hoisted`. Such a
	 * comment documents the body being dissolved into the comprehension, so the fix lifts it above
	 * the declaration instead of dropping it (which is what the merge did before, silently, even
	 * for a single-statement body). Each token carries its offset: a nested block contributes its
	 * own gaps after this one, so source order is restored by sorting, not by append order.
	 */
	private static function hoistGapComments(
		kids: Array<QueryNode>, blockSpan: Span, ctx: ComprehensionCtx, acc: ComprehensionAcc, skipLead: Bool = false
	): Void {
		var at: Int = blockSpan.from;
		for (kid in kids) {
			final kidSpan: Null<Span> = kid.span;
			if (kidSpan == null) continue;
			if (!skipLead || at != blockSpan.from) hoistCommentsIn(new Span(at, kidSpan.from), ctx, acc);
			at = kidSpan.to;
		}
		hoistCommentsIn(new Span(at, blockSpan.to), ctx, acc);
	}

	/**
	 * The chain links of a multi-statement block — `kids` minus its last statement — or null when
	 * any of them fails a `chainLink` gate, or when the uses do not appear in DECLARATION order.
	 * Ordering the links against EACH OTHER is only half of evaluation-order preservation:
	 * `out.push(h(b, a))` after `final a = f(); final b = g();` would run `g` before `f` and is
	 * refused here, while a link overtaking code that is not a link at all — `out.push(next() + a)`
	 * after `final a = pop();` — is `chainLink`'s preceding-purity gate.
	 */
	private static function chainLocals(kids: Array<QueryNode>, name: String, ctx: ComprehensionCtx): Null<Array<ChainLocal>> {
		final locals: Array<ChainLocal> = [];
		for (i in 0...kids.length - 1) {
			final link: Null<ChainLocal> = chainLink(kids, i, name, ctx, locals);
			if (link == null) return null;
			locals.push(link);
		}
		for (i in 1...locals.length) if (locals[i].useSpan.from <= locals[i - 1].useSpan.from) return null;
		return locals;
	}

	/**
	 * `kids[i]` as one chain link — a single-use `final` local whose initializer may be inlined into its
	 * one use somewhere in `kids[i + 1 …]` — or null when a gate refuses: a `var` (reassignable between
	 * declaration and use), a multi-variable list (whose continuation projects as a second child), a name
	 * already `taken` or equal to the array's own, a comment INTERSECTING the declaration (dissolving it
	 * would strand the comment inside an expression — a comment inside the terminal push statement is
	 * fine, it rides along in the verbatim argument text), or a use count other than one.
	 *
	 * Three gates then guard the ONE use's evaluation, against `kids[j]`, the sibling statement the use
	 * lives in, and specifically its VALUE REGION: every ancestor from that statement's root down must be
	 * an EAGER HOST, so the use runs exactly once, in place; the region must hold no `?.` anywhere, since
	 * a safe-nav call makes its whole argument list conditional from a position the spine walk cannot see;
	 * and nothing impure in the region may lie ENTIRELY BEFORE the use, because inlining moves the
	 * initializer there and everything the region evaluated first would then run ahead of it.
	 */
	private static function chainLink(
		kids: Array<QueryNode>, i: Int, name: String, ctx: ComprehensionCtx, taken: Array<ChainLocal>
	): Null<ChainLocal> {
		final s: ComprehensionSeams = ctx.seams;
		final decl: QueryNode = kids[i];
		if (!s.localDeclKinds.contains(decl.kind) || s.mutableDeclKinds.contains(decl.kind)) return null;
		if (s.continuationKinds.contains(decl.kind) || decl.children.length != 1) return null;
		final declName: Null<String> = decl.name;
		final declSpan: Null<Span> = decl.span;
		final init: QueryNode = decl.children[0];
		final initSpan: Null<Span> = init.span;
		if (declName == null || declSpan == null || initSpan == null || declName == name) return null;
		for (l in taken) if (l.name == declName) return null;
		if (LexicalRegions.commentIntersects(declSpan.from, declSpan.to, ctx.regions)) return null;
		final uses: Array<Use> = [];
		var useHost: Null<QueryNode> = null;
		for (j in i + 1...kids.length) {
			final before: Int = uses.length;
			collectUses(kids[j], null, 0, declName, true, s, uses);
			if (useHost == null && uses.length > before) useHost = kids[j];
		}
		if (uses.length != 1) return null;
		final useSpan: Null<Span> = uses[0].node.span;
		final host: Null<QueryNode> = useHost;
		if (useSpan == null || host == null || !useRunsInPlace(host, uses[0], useSpan, name, s)) return null;
		// Re-bound as non-null locals: field narrowing does not reach an anonymous struct literal.
		final boundName: String = declName;
		final initRange: Span = initSpan;
		final useRange: Span = useSpan;
		return {
			name: boundName,
			init: init,
			initSpan: initRange,
			annotation: CtorFieldFold.declaredTypeAnnotation(ctx.source, decl),
			useSpan: useRange,
			useParent: uses[0].parent,
			useIndex: uses[0].index,
			wholeArgument: false
		};
	}

	/**
	 * Collect every identifier named `name` in `node`'s subtree, each with the tree parent and child index
	 * its inlining would land in, and whether EVERY ancestor from the scanned statement down to it is an
	 * eager host — only then does the use run exactly once, right where the declaration ran.
	 *
	 * Two shapes are recorded as NON-eager uses, so they refuse the link either on the count or on the
	 * spine gate. A `$name` string interpolation projects as its own identifier kind and is a real read
	 * that can never be rewritten in place; a reification subtree is the one region where nothing can be
	 * proven, so it refuses wholesale rather than being skipped (a `macro` anywhere in a later sibling
	 * therefore refuses the chain — conservative, and the kind is rare).
	 */
	private static function collectUses(
		node: QueryNode, parent: Null<QueryNode>, index: Int, name: String, eager: Bool, s: ComprehensionSeams, out: Array<Use>
	): Void {
		if (s.opaqueKinds.contains(node.kind) || (node.kind == s.interpIdentKind && node.name == name)) {
			out.push({
				node: node,
				parent: parent,
				index: index,
				eager: false
			});
			return;
		}
		if (node.kind == s.identKind && node.name == name) {
			out.push({
				node: node,
				parent: parent,
				index: index,
				eager: eager
			});
			return;
		}
		final inner: Bool = eager && s.eagerKinds.contains(node.kind);
		final kids: Array<QueryNode> = node.children;
		for (i in 0...kids.length) collectUses(kids[i], node, i, name, inner, s, out);
	}

	/**
	 * Whether inlining a link's initializer into its single `use` — which lives in the sibling statement
	 * `host` — leaves it running exactly once, in the same order. Three independent hazards, each closed
	 * by its own walk:
	 *
	 * - an ancestor of the use that is not an EAGER HOST defers, skips, repeats or REBINDS it;
	 * - a `?.` anywhere in the host's value region makes a whole argument list conditional from a position
	 *   the ancestor walk cannot see — the safe-nav node is a SIBLING of the use, not an ancestor;
	 * - anything impure lying ENTIRELY BEFORE the use ran AFTER the declaration and would now run in front
	 *   of it.
	 *
	 * Both walks run over the host's VALUE REGION rather than the whole statement, so the push callee —
	 * which is before the argument by construction and provably harmless — cannot refuse them.
	 */
	private static function useRunsInPlace(host: QueryNode, use: Use, useSpan: Span, name: String, s: ComprehensionSeams): Bool {
		if (!use.eager) return false;
		final region: Null<QueryNode> = valueRegion(host, name, s);
		if (region == null) return false;
		final nullSafeKind: Null<String> = s.nullSafeKind;
		if (nullSafeKind != null && LoopScan.containsKind(region, nullSafeKind, s)) return false;
		return precedingNodesPure(region, useSpan.from, s);
	}

	/**
	 * The part of `host` whose evaluation an inlined use must not overtake: a local declaration's
	 * INITIALIZER, or the terminal push statement's ARGUMENT. A host of neither shape refuses.
	 *
	 * The push CALLEE is deliberately outside the region. It is a field access lying entirely before
	 * the argument, so scanning it would refuse every match once a field access stopped counting as
	 * pure — and it is no hazard: its receiver is the array LOCAL by construction, which
	 * `pushArgument` proves before any of this runs.
	 */
	private static function valueRegion(host: QueryNode, name: String, s: ComprehensionSeams): Null<QueryNode> {
		return s.localDeclKinds.contains(host.kind)
			? (host.children.length == 1 ? host.children[0] : null)
			: pushCallArgument(host, name, s);
	}

	/**
	 * Whether every node of `node`'s subtree lying ENTIRELY before offset `at` is pure. Inlining
	 * moves a link's initializer from before the whole statement to the use position, so everything
	 * the target evaluates first now runs before it — which the declaration-order gate, ordering the
	 * links only against EACH OTHER, says nothing about. A flat walk suffices: an impure child of a
	 * pure parent is itself entirely-before and is caught. Nodes that merely CONTAIN the use are
	 * ancestors, which the eager-host spine gate covers instead.
	 */
	private static function precedingNodesPure(node: QueryNode, at: Int, s: ComprehensionSeams): Bool {
		final span: Null<Span> = node.span;
		if (span != null && span.to <= at && !s.pureKinds.contains(node.kind)) return false;
		return node.children.foreach(c -> precedingNodesPure(c, at, s));
	}

	/** `source[span]` with every chain local's single use replaced by its (recursively rendered) initializer. */
	private static function renderSpan(span: Span, locals: Array<ChainLocal>, ctx: ComprehensionCtx, acc: ComprehensionAcc): String {
		final inside: Array<ChainLocal> = [ for (l in locals) if (l.useSpan.from >= span.from && l.useSpan.to <= span.to) l ];
		inside.sort((a, b) -> Compare.compareInt(a.useSpan.from, b.useSpan.from));
		final buf: StringBuf = new StringBuf();
		var at: Int = span.from;
		for (l in inside) {
			buf.add(ctx.source.substring(at, l.useSpan.from));
			buf.add(renderLocal(l, locals, ctx, acc));
			at = l.useSpan.to;
		}
		buf.add(ctx.source.substring(at, span.to));
		return buf.toString();
	}

	/**
	 * One local's inlined text: its rendered initializer, ASCRIBED with the declaration's type annotation
	 * unless the boundary provably restates it, and parenthesised when the use position is not already
	 * delimited and the initializer is not self-delimiting.
	 *
	 * An annotation can be what TYPES the initializer — an unchecked `cast e` takes its result type from
	 * the context, `final d:Dynamic = x` widens, `final m:Map<String,Int> = new Map()` binds the type
	 * parameters — so dropping it changes the expression's type or fails to compile outright.
	 */
	private static function renderLocal(l: ChainLocal, locals: Array<ChainLocal>, ctx: ComprehensionCtx, acc: ComprehensionAcc): String {
		final inner: String = renderSpan(l.initSpan, locals, ctx, acc);
		final annotation: Null<String> = l.annotation;
		if (annotation != null && !restatesElementType(l, annotation, acc)) return '($inner : $annotation)';
		final delimited: Bool = ctx.seams.atomKinds.contains(l.init.kind) || isDelimitedUse(l, ctx.seams);
		return delimited ? inner : '($inner)';
	}

	/**
	 * Whether the use sits in a position the surrounding construct already brackets — a call
	 * argument, a `new` argument, an array element, a grouping paren, an object-literal value or an
	 * index subscript — so no operator outside can bind into what replaces it. An incomplete list
	 * only costs a redundant pair of parentheses, which is the safe direction.
	 *
	 * A local declaration's INITIALIZER is deliberately not among them: that position is DISSOLVED
	 * by this very fix, so it delimits nothing. Treating it as delimited let `final a = x + 1;
	 * final b = a; out.push(b * 2);` render as `x + 1 * 2` — a silently wrong value, since `b`'s
	 * own kind is an atom and the outer test then declines to wrap too.
	 */
	private static function isDelimitedUse(l: ChainLocal, s: ComprehensionSeams): Bool {
		final parent: Null<QueryNode> = l.useParent;
		if (parent == null) return false;
		final kind: String = parent.kind;
		if (kind == s.callKind) return l.useIndex >= 1;
		final bracketed: Bool = kind == s.newExprKind || kind == s.parenKind || kind == s.arrayLiteralKind || kind == s.objectFieldKind;
		return bracketed || (kind == s.indexAccessKind && l.useIndex == 1);
	}

	/**
	 * The SELF-DELIMITING expression kinds: the grammar's own atom vocabulary plus every
	 * bracket-closed form it publishes (a call, a `new`, an index access, a grouping paren, an
	 * array literal and the typed casts). An initializer rooted at one of these needs no
	 * parentheses in any operand position.
	 */
	private static function readAtomKinds(shape: RefShape): Array<String> {
		final out: Array<String> = (shape.atomExprKinds ?? []).concat(shape.atomChainKinds ?? []);
		pushNonNull(out, [
			shape.callKind,
			shape.newExprKind,
			shape.indexAccessKind,
			shape.parenKind,
			shape.arrayLiteralKind
		]);
		return out.concat(shape.typedCastKinds ?? []);
	}

	/**
	 * The PURE expression vocabulary: kinds whose evaluation cannot be observed, so moving code across
	 * them changes nothing — identifiers, literals, grouping parens, array and structure literals and
	 * their fields, the unary operators, the arithmetic / equality / value-comparison operators, the `is`
	 * test and the UNCHECKED cast. Assembled from EXISTING `RefShape` seams; an unset one only costs
	 * reach, because an unlisted kind REFUSES.
	 *
	 * Deliberately NOT here, though each is EAGER: a field access (which may be a property getter), an
	 * index access (which may be `Map.get` or an `@:arrayAccess` abstract) and a CHECKED cast (which
	 * throws on a non-null mismatch). The two vocabularies answer orthogonal questions and are built from
	 * separate lists for that reason. `comparisonKinds` stays out too: it lumps the short-circuiting `&&`
	 * / `||` in with the value comparisons, while `comparisonOperandHostKinds` is the same tier without
	 * them.
	 *
	 * The RESIDUAL is named rather than claimed away: a property getter behind a BARE identifier and an
	 * `@:op` overload behind an operator can still hide an effect. This is a bounded, known gap, not a
	 * proof of purity.
	 */
	private static function readPureKinds(shape: RefShape): Array<String> {
		final out: Array<String> = [shape.identKind]
			.concat(shape.numericLiteralKinds ?? [])
			.concat(shape.stringLiteralKinds ?? [])
			.concat(shape.atomExprKinds ?? [])
			.concat(shape.structureFieldHostKinds ?? [])
			.concat(shape.numericOperatorKinds ?? [])
			.concat(shape.equalityKinds ?? [])
			.concat(shape.additiveKinds ?? [])
			.concat(shape.unaryMinusKinds ?? [])
			.concat(shape.comparisonOperandHostKinds ?? []);
		pushNonNull(out, [
			shape.boolLitKind,
			shape.nullLiteralKind,
			shape.parenKind,
			shape.arrayLiteralKind,
			shape.objectFieldKind,
			shape.isExprKind,
			shape.notKind,
			shape.negationKind,
			shape.uncheckedCastKind
		]);
		return out;
	}

	/**
	 * The EAGER HOST vocabulary: kinds that evaluate their children exactly once, in place. A use whose
	 * whole ancestor spine is one of these runs precisely where its declaration ran. Everything else
	 * refuses BY ABSENCE: a lambda, a local function, an `if` / `switch` / `try` expression, a block
	 * expression, an expression loop (the array comprehension included), a ternary, a short-circuiting
	 * operator, a compound assignment, and every binding construct that could REBIND the link's name (the
	 * use scan matches on name, with no scope awareness).
	 *
	 * Built from its OWN seam list, NOT from `pureKinds`. "Can evaluation be observed?" and "does this
	 * evaluate its children exactly once, in place?" are orthogonal questions, and the overlap of the two
	 * answers is a coincidence of vocabularies: a field access, an index access and a checked cast are
	 * eager but NOT pure, so deriving one list from the other would force a wrong answer on one side.
	 */
	private static function readEagerKinds(shape: RefShape): Array<String> {
		final out: Array<String> = [shape.identKind]
			.concat(shape.numericLiteralKinds ?? [])
			.concat(shape.stringLiteralKinds ?? [])
			.concat(shape.atomExprKinds ?? [])
			.concat(shape.atomChainKinds ?? [])
			.concat(shape.structureFieldHostKinds ?? [])
			.concat(shape.typedCastKinds ?? [])
			.concat(shape.numericOperatorKinds ?? [])
			.concat(shape.equalityKinds ?? [])
			.concat(shape.additiveKinds ?? [])
			.concat(shape.unaryMinusKinds ?? [])
			.concat(shape.comparisonOperandHostKinds ?? [])
			.concat(shape.localDeclKinds ?? []);
		pushNonNull(out, [
			shape.boolLitKind,
			shape.nullLiteralKind,
			shape.fieldAccessKind,
			shape.forceFieldAccessKind,
			shape.indexAccessKind,
			shape.parenKind,
			shape.arrayLiteralKind,
			shape.objectFieldKind,
			shape.isExprKind,
			shape.notKind,
			shape.negationKind,
			shape.uncheckedCastKind,
			shape.callKind,
			shape.newExprKind,
			shape.exprStatementKind
		]);
		return out;
	}

	/** Append every non-null entry of `kinds` to `out` — the optional-seam idiom the vocabulary builders share. */
	private static function pushNonNull(out: Array<String>, kinds: Array<Null<String>>): Void {
		for (kind in kinds) if (kind != null) out.push(kind);
	}

	/**
	 * The text prefixing the replacement: each hoisted body comment on its own line at the
	 * indent of `anchor` — the statement the replacement is spliced at, which is the declaration
	 * for an adjacent pair and the LOOP for a gapped one — in source order, or the empty string
	 * when none was hoisted. Null REFUSES the match: that statement does not start its line, so a comment placed above it
	 * would also comment out whatever shares that line; or two hoisted comments were separated by code.
	 */
	private static function hoistLeadOrRefuse(anchor: Span, ctx: ComprehensionCtx, acc: ComprehensionAcc): Null<String> {
		if (acc.hoisted.length == 0) return '';
		final lineStart: Int = ctx.source.lineStart(anchor.from);
		final indent: String = ctx.source.substring(lineStart, anchor.from);
		if (indent.trim() != '') return null;
		acc.hoisted.sort((a, b) -> a.from - b.from);
		// Two hoisted comments that CODE separated would land welded together, and the linter's weld guard
		// then drops every edit this rule has for the file — so the one match refuses instead.
		for (i in 1...acc.hoisted.length) {
			final before: { from: Int, text: String } = acc.hoisted[i - 1];
			if (ctx.source.substring(before.from + before.text.length, acc.hoisted[i].from).trim() != '') return null;
		}
		final buf: StringBuf = new StringBuf();
		for (comment in acc.hoisted) {
			buf.add(comment.text);
			buf.add('\n');
			buf.add(indent);
		}
		return buf.toString();
	}

	/**
	 * The single argument NODE of a `<name>.push(e)` expression statement, or null when `node` is
	 * not exactly that call — the shape test alone, with no side effects, so both the transcriber
	 * and the evaluation-order gate can ask it.
	 */
	private static function pushCallArgument(node: QueryNode, name: String, s: ComprehensionSeams): Null<QueryNode> {
		if (node.kind != s.exprStmtKind || node.children.length != 1) return null;
		final call: QueryNode = node.children[0];
		if (call.kind != s.callKind || !NodeShape.hasOneArgCallShape(call)) return null;
		final callee: QueryNode = call.children[0];
		if (callee.kind != s.fieldAccessKind || callee.name != 'push' || callee.children.length != 1) return null;
		final receiver: QueryNode = callee.children[0];
		return receiver.kind == s.identKind && receiver.name == name ? call.children[1] : null;
	}

	/** What a match reports: the statement that fills the binding, and what the two can be. */
	private static function messageOf(filling: QueryNode, s: ComprehensionSeams, acc: ComprehensionAcc): String {
		return if (!isLoop(filling, s))
			'this empty-array declaration and the branches filling it can be one value, each branch an array comprehension or []'
		else if (acc.keyed != null)
			'this map declaration and the loop filling it by key can be a map comprehension ([for … k => v])'
		else
			'this empty-array declaration and the loop filling it can be an array comprehension ([for] / [while])';
	}

}
