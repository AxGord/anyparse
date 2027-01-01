package anyparse.check.common.unused;

import anyparse.check.scan.IfExpressionChain;
import anyparse.check.scan.NullFlow;
import anyparse.query.CondRegionScan;
import anyparse.query.ControlFlow.ControlFlowSupport;
import anyparse.query.MemberWriteScan;
import anyparse.query.OccurrenceScan;
import anyparse.query.ShapeVocab;
import anyparse.query.SwitchParts;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoProvider;
import anyparse.query.TypeResolver;
import anyparse.query.UnseenCode;

using anyparse.util.Groups;
using anyparse.util.Strings;
using StringTools;

/**
 * Per-function context for one `DeadStore` walk: the grammar-derived node-kind
 * sets, the unit's own narrowable names, the names excluded because a nested
 * closure uses them, and the reporting sink. Built once per analyzed function
 * body.
 */
private typedef LiveCtx = {

	var identKind: String;
	var interpIdentKind: Null<String>;
	var assignKind: Null<String>;
	var callKind: Null<String>;
	var safeNavKind: Null<String>;
	var writeKinds: Array<String>;
	var localDeclKinds: Array<String>;
	var mutableLocalDeclKinds: Array<String>;
	var declTypeChildKinds: Array<String>;
	var localDeclContinuationKinds: Array<String>;
	var exitClearKinds: Array<String>;
	var exitTopKinds: Array<String>;
	var opaqueKinds: Array<String>;

	/** The annotation kinds (`MetaShape.metaKinds`): their arguments are compile-time data, so the walk skips them. */
	var metaKinds: Array<String>;

	var nestedFnKinds: Array<String>;

	/** The two-armed conditionals (`ShapeVocab.conditionalKinds`): each arm is a path of its own. */
	var conditionalKinds: Array<String>;

	/** Every loop (`ShapeVocab.loopKinds`): its back edge carries what the body reads round again. */
	var loopKinds: Array<String>;

	/** Every `switch` (`RefShape.switchKinds`): each arm joins the same exit. */
	var switchKinds: Array<String>;

	/** Every `try` (`ShapeVocab.tryKinds`): the body and each catch clause join the same exit. */
	var tryKinds: Array<String>;

	/** The short-circuit binaries (`ShapeVocab.shortCircuitKinds`): the right operand's kills must not leak left. */
	var shortCircuitKinds: Array<String>;

	var scopeKinds: Array<String>;
	var shape: RefShape;

	/** What `IfExpressionChain.elseRebinds` reads: an `if` whose `else` some configuration gives to another `if`. */
	var dangling: ShieldSeams;

	var loopJumpNames: Array<String>;
	var ownNames: Array<String>;
	var excluded: Array<String>;
	var file: String;
	var source: String;
	var out: Array<Violation>;

}

/**
 * Per-`fix` context: the grammar seams — including the block kinds `empty-block` flags, which bound where a
 * deletion may empty a block — plus the type index and declared types the purity check needs, and the flagged
 * spans `run` produced. Built once, threaded through the edit walk.
 */
private typedef FixCtx = {

	var file: String;
	var source: String;
	var root: QueryNode;
	var shape: RefShape;
	var assignKind: Null<String>;
	var mutableDeclKinds: Array<String>;
	var declTypeChildKinds: Array<String>;
	var emptyFlagKinds: Array<String>;

	/** The blocks a standalone dead assignment may be deleted FROM (`ShapeVocab.statementBlockKinds`). */
	var deletableBlockKinds: Array<String>;

	var types: BindingTypes;
	var index: Null<SymbolIndex>;
	var flagged: Array<String>;

}

/**
 * Flags a **dead store**: an assignment to a local variable / parameter whose
 * value is provably never read — every path from the store reaches another
 * write to the name or the function exit without reading it. Two forms are
 * reported: a plain assignment (`x = e;` then never read) and a `var`
 * initializer reassigned before any read (`var x = e; x = f;`). Both waste the
 * computed value and usually indicate a logic slip (the wrong variable written,
 * a result computed and forgotten).
 *
 * ## Backward liveness, over-approximated
 *
 * The engine is an intra-procedural **backward liveness** walk — the dual of
 * `NullFlow`'s forward null lattice, so it lives inside this check rather than
 * extending that engine (the unit discovery, kind lists and decl helpers ARE
 * shared via `NullFlow` statics). The soundness direction is inverted
 * accordingly: every uncertainty makes MORE names live, so a report means
 * dead-on-all-paths and an uncertain store is a safe miss. Concretely:
 *
 * - **Branches** union their arms' liveness (a read in either arm keeps the
 *   store alive); an arm pair that both overwrite kills precisely.
 * - **Loops** have no fixpoint: every name read anywhere in the loop subtree
 *   stays live at the loop's boundaries and at every branch seam inside it
 *   (back-edge safety), and the pre-loop state also survives (a loop may run
 *   zero times). A reassign-then-reassign within one straight-line run is
 *   still caught. **`switch` / `try`** are seeded the same way.
 * - **`return`** clears the state (nothing after a function exit reads a
 *   local); **`throw`** instead makes every own name live — its continuation
 *   is an unmodeled `catch` that may read anything.
 * - **`break` / `continue`** (which project as plain identifier expressions
 *   named so — `RefShape.loopJumpNames`, not dedicated kinds) jump to a point
 *   this walk does not model, so they make every own name live.
 * - **Short-circuit operators** (`&&` / `||` / `??`) evaluate their right
 *   operand conditionally, so its kills never leak into the left path; the
 *   same guard covers the arguments of a call whose callee chain contains a
 *   null-safe access (`x?.m(a = 1)`, `x?.a.g(a = 1)`).
 * - **Closures**: a name a nested function value reads OR writes is excluded
 *   entirely — the closure may run at any later time.
 * - **Shadowing**: a name bound more than once in the unit (redeclaration, or
 *   a parameter shadowed by a local) is excluded entirely — name-keyed
 *   liveness cannot tell the bindings apart, and a kill on one binding could
 *   silence a read of the other.
 * - **Multi-binding declarations** (`var a = 1, b = 2;` — projected as ONE
 *   node named after the first binding) report nothing; their initializers
 *   are still folded so every read inside them counts.
 * - **Macro reification** (`RefShape.opaqueKinds`) can splice a read of
 *   anything, so it makes every own name live.
 * - **String interpolation**: a simple `'$name'` projects as a distinct
 *   identifier kind (`RefShape.stringInterpIdentKind`), counted as a read.
 *
 * Only a unit's own names (parameters plus locally-declared `var` / `final`s, excluding
 * closure-internal declarations) are ever reported — a field or captured outer local has
 * unknowable readers. Every function VALUE is its own unit (mirrors `NullFlow`): a lambda in any
 * spelling, the named literal, the local `function` and `inline function`. That is what makes a
 * store inside a callback reportable at all while a write to a name the callback CAPTURED stays
 * silent from both sides — see `NullFlow.forEachFunctionUnit`.
 *
 * ## Partition with `unused-local`
 *
 * `unused-local` owns the binding **never referenced at all** (its text scan
 * counts a write as a reference, so a written-then-never-read local is NOT its
 * finding — it is this check's). A dead `var` initializer is reported only when
 * the name IS referenced elsewhere in its enclosing scope
 * (`RefactorSupport.referencedInRange`, the same test `unused-local` uses
 * inverted) — a zero-reference binding stays `unused-local`'s finding, so no
 * store is ever double-reported. A `final` initializer is never flagged: with
 * no reassignment possible, a dead final init means zero reads, which is
 * `unused-local`'s case by construction.
 *
 * ## Partition with `empty-block`
 *
 * `fix` never leaves a construct standing over nothing. Deleting the deletable
 * assignments of a statement block is declined outright when NO statement would
 * survive them and the block is one `empty-block` flags
 * (`ControlFlowSupport.emptyFlagKinds()` — for Haxe the nested `{ … }` block,
 * which is what a branch or loop body is): `if (c) { x = 1; y = 2; }` keeps both
 * stores rather than becoming `if (c) {}`. The alternative — dropping the whole
 * `if` — is refused on three counts: it needs the condition proven pure, which
 * duplicates a judgement `empty-block` already owns; it has no answer for a
 * branch whose `else` is live code, where the residue is instead the unfixable
 * `if (c) {} else { … }`; and it would delete the leading comment that usually
 * explains what the branch was for, which is the only surviving record of the
 * logic slip the finding is reporting. Declining keeps the finding visible and
 * keeps `empty-block` from acting as the janitor for this check. A function body
 * is deliberately NOT covered — `emptyFlagKinds` excludes it, and an emptied
 * body leaves no dangling construct.
 *
 * `Severity.Info`: `fix` deletes a store whose right-hand side is provably
 * side-effect-free (a literal / identifier / operator tree, or a type-proven
 * plain field read) — a dead initializer stripped to `var x:T;`, a standalone
 * assignment removed; an impure store is left as a report-only finding.
 *
 * A file carrying a build macro (`MemberWriteScan.carriesBuildMacro`) gets NO
 * edit at all. Both shapes are legal Haxe, but such a body is consumed by a
 * macro that may model only the forms it was written for: `TplPut.hx` is built
 * by `Continuation.cpsByMeta(':async')`, which turns each declaration into a
 * continuation whose arity comes from the initializer, so stripping one made
 * `(name : String) -> Void should be () -> Unknown<0>` out of a compiling file.
 */
@:nullSafety(Strict) final class DeadStore extends RuleBase {

	public function new() {
		super('dead-store', 'an assignment to a local whose value is never read on any path (dead store)', RuleCategory.Unused);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final shape: RefShape = plugin.refShape();
		final dangling: ShieldSeams = IfExpressionChain.shieldSeamsOf(plugin);
		final metaKinds: Array<String> = plugin.metaShape().metaKinds;
		return RunScan.collectWith(files, plugin, shape.identKind, (entry, tree, id, violations) -> {
			NullFlow.forEachFunctionUnit(
				tree, shape,
				(body, paramNames) -> analyzeBody(violations, entry.file, entry.source, body, dangling, metaKinds, id, paramNames)
			);
		});
	}

	/**
	 * Delete a dead store only when removing it cannot drop a side effect: the right-hand side must
	 * be provably pure — a literal / bare identifier / operator tree (`RefactorSupport.isSideEffectFree`)
	 * or a single field read the type index proves is a plain field, never a getter. Two forms mirror
	 * `run`'s two reports: a standalone `x = e;` statement is deleted whole, but only when it is a
	 * direct child of a block (a bare unbraced branch body is left — deleting it would corrupt control
	 * flow) and not when every statement of that block would go with it (an emptied branch body is
	 * worse than the store — see the class doc); a dead `var x:T = e;` initializer is stripped to
	 * `var x:T;`, keeping the name and type verbatim. An impure right-hand side (a call, `new`, an
	 * assignment / `++` / `--`) is left as a finding. `fix` never re-derives liveness — it acts on
	 * `run`'s spans, filtered by deletion-safety.
	 */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		final shape: RefShape = plugin.refShape();
		final assignKind: Null<String> = shape.assignKind;
		final mutableDeclKinds: Array<String> = shape.mutableLocalDeclKinds ?? [];
		return (assignKind == null && mutableDeclKinds.length == 0) || MemberWriteScan.sourceCarriesBuildMacro(source, plugin)
			? []
			: RunScan.edits(plugin, source, tree -> {
				final flow: Null<ControlFlowSupport> = plugin.controlFlowSupport();
				final ctx: FixCtx = {
					file: violations[0]?.file ?? '',
					source: source,
					root: tree,
					shape: shape,
					assignKind: assignKind,
					mutableDeclKinds: mutableDeclKinds,
					declTypeChildKinds: shape.declTypeChildKinds ?? [],
					emptyFlagKinds: flow != null ? flow.emptyFlagKinds() : [],
					deletableBlockKinds: ShapeVocab.statementBlockKinds(shape),
					types: RunScan.bindingTypesOf(plugin, source),
					index: index,
					flagged: RunScan.spanKeys(violations)
				};
				final edits: Array<{ span: Span, text: String }> = [];
				walkFix(tree, ctx, edits);
				return edits;
			});
	}

	/** Whether `node`'s span is one `run` flagged. */
	private static inline function isFlagged(ctx: FixCtx, node: QueryNode): Bool {
		final span: Null<Span> = node.span;
		return span != null && ctx.flagged.contains('${span.from}:${span.to}');
	}

	/** Add `name` to the live set, deduplicated. */
	private static inline function addLive(live: Array<String>, name: String): Void {
		live.pushUnique(name);
	}

	/**
	 * Walk `node`, appending a deletion edit for each dead store `run` flagged whose right-hand side is
	 * safe to drop. A dead `var` initializer is stripped in place; a standalone assignment statement (a
	 * single-expression direct child of a block) is deleted whole — anything else is left untouched. The
	 * per-block deletions are collected first and dropped as a set when they would account for EVERY
	 * statement of a block `empty-block` would then flag: no fix of this check ever manufactures an
	 * empty branch or loop body.
	 */
	private static function walkFix(node: QueryNode, ctx: FixCtx, edits: Array<{ span: Span, text: String }>): Void {
		final kind: String = node.kind;
		if (ctx.mutableDeclKinds.contains(kind) && isFlagged(ctx, node)) {
			final init: Null<QueryNode> = NullFlow.declInit(node, ctx.declTypeChildKinds);
			final initSpan: Null<Span> = init?.span;
			if (init != null && initSpan != null && rhsSafeToDelete(init, ctx.root, ctx.shape, ctx.types, ctx.index, ctx.file)) {
				final strip: Null<Span> = initializerStripSpan(ctx.source, initSpan);
				if (strip != null) edits.push({ span: strip, text: '' });
			}
		}
		if (ctx.assignKind != null && ctx.deletableBlockKinds.contains(kind)) {
			final deletions: Array<{ span: Span, text: String }> = [];
			for (stmt in node.children) if (stmt.children.length == 1) {
				final expr: QueryNode = stmt.children[0];
				final stmtSpan: Null<Span> = stmt.span;
				if (
					expr.kind == ctx.assignKind
					&& isFlagged(ctx, expr)
					&& expr.children.length >= 2 && stmtSpan != null
					&& rhsSafeToDelete(expr.children[1], ctx.root, ctx.shape, ctx.types, ctx.index, ctx.file)
				)
					deletions.push({ span: ElementSpan.lineExtendedSpan(ctx.source, stmtSpan), text: '' });
			}
			if (deletions.length < node.children.length || !ctx.emptyFlagKinds.contains(kind)) for (edit in deletions) edits.push(edit);
		}
		for (c in node.children) walkFix(c, ctx, edits);
	}

	/**
	 * Analyze one function body backward from an empty (nothing-live) exit state.
	 * A name bound more than once in the unit (shadowing, redeclaration, or a
	 * parameter shadowed by a local) is excluded entirely: name-keyed liveness
	 * cannot tell the bindings apart, and a kill on one could silence a read of
	 * the other — the unsound direction here (the mirror of `NullFlow`, where
	 * over-killing is safe).
	 */
	private static function analyzeBody(
		out: Array<Violation>, file: String, source: String, body: QueryNode, dangling: ShieldSeams, metaKinds: Array<String>,
		identKind: String, paramNames: Array<String>
	): Void {
		final shape: RefShape = dangling.shape;
		final localDeclKinds: Array<String> = shape.localDeclKinds ?? [];
		final nestedFnKinds: Array<String> = ShapeVocab.nestedFunctionKinds(shape);
		final controlExitKinds: Array<String> = shape.controlExitKinds ?? [];
		final returnKinds: Array<String> = ShapeVocab.returnKinds(shape);
		final ownNames: Array<String> = paramNames.concat(NullFlow.collectDeclared(body, localDeclKinds, nestedFnKinds));
		final excluded: Array<String> = collectExcluded(body, shape, nestedFnKinds);
		for (i in 0...ownNames.length) {
			final n: String = ownNames[i];
			if (ownNames.indexOf(n) != i && !excluded.contains(n)) excluded.push(n);
		}
		final ctx: LiveCtx = {
			identKind: identKind,
			interpIdentKind: shape.stringInterpIdentKind,
			assignKind: shape.assignKind,
			callKind: shape.callKind,
			safeNavKind: shape.nullSafeAccessKind,
			writeKinds: shape.writeParentKinds ?? [],
			localDeclKinds: localDeclKinds,
			mutableLocalDeclKinds: shape.mutableLocalDeclKinds ?? [],
			declTypeChildKinds: shape.declTypeChildKinds ?? [],
			localDeclContinuationKinds: shape.localDeclContinuationKinds ?? [],
			exitClearKinds: returnKinds,
			exitTopKinds: [ for (k in controlExitKinds) if (!returnKinds.contains(k)) k ],
			opaqueKinds: shape.opaqueKinds ?? [],
			metaKinds: metaKinds,
			nestedFnKinds: nestedFnKinds,
			conditionalKinds: ShapeVocab.conditionalKinds(shape),
			loopKinds: ShapeVocab.loopKinds(shape),
			switchKinds: shape.switchKinds ?? [],
			tryKinds: ShapeVocab.tryKinds(shape),
			shortCircuitKinds: ShapeVocab.shortCircuitKinds(shape),
			scopeKinds: shape.scopeKinds,
			shape: shape,
			dangling: dangling,
			loopJumpNames: shape.loopJumpNames ?? [],
			ownNames: ownNames,
			excluded: excluded,
			file: file,
			source: source,
			out: out
		};
		walkBack(body, [], body, ctx);
	}

	/**
	 * Walk `node` backward: `live` holds the names live at `node`'s EXIT and is
	 * mutated in place to the names live at its ENTRY. Reports fire at write
	 * sites whose target is not live. `scope` is the nearest enclosing scope
	 * node (for the decl-initializer partition test). Leaf-ish transfers live
	 * here; compound constructs dispatch through `walkConstruct`. A `return`
	 * clears the state (nothing after a function exit reads a local); a `throw`
	 * conservatively makes everything live — its continuation is an unmodeled
	 * `catch` that may read anything.
	 */
	private static function walkBack(node: QueryNode, live: Array<String>, scope: QueryNode, ctx: LiveCtx): Void {
		final kind: String = node.kind;
		if (ctx.metaKinds.contains(kind)) return;
		if (ctx.opaqueKinds.contains(kind)) {
			setTop(live, ctx);
			return;
		}
		if (ctx.nestedFnKinds.contains(kind)) return;
		final childScope: QueryNode = ctx.scopeKinds.contains(kind) ? node : scope;
		if (kind == ctx.identKind) {
			final name: Null<String> = node.name;
			if (name != null && ctx.loopJumpNames.contains(name))
				setTop(live, ctx);
			else if (name != null)
				addLive(live, name);
			return;
		}
		if (ctx.interpIdentKind != null && kind == ctx.interpIdentKind) {
			final name: Null<String> = node.name;
			if (name != null) addLive(live, name);
			foldChildren(node, live, childScope, ctx);
			return;
		}
		if (ctx.exitClearKinds.contains(kind)) {
			live.resize(0);
			foldChildren(node, live, childScope, ctx);
			return;
		}
		if (ctx.exitTopKinds.contains(kind)) {
			setTop(live, ctx);
			foldChildren(node, live, childScope, ctx);
			return;
		}
		if (ctx.writeKinds.contains(kind) && node.children.length >= 1) {
			handleWrite(node, live, childScope, ctx);
			return;
		}
		if (ctx.localDeclKinds.contains(kind)) {
			handleDecl(node, live, childScope, ctx);
			return;
		}
		walkConstruct(node, kind, live, childScope, ctx);
	}

	/**
	 * The compound-construct half of the backward dispatch: branches, loops, branchy constructs,
	 * short-circuit operators, null-safe calls — anything else folds its children generically.
	 */
	private static function walkConstruct(node: QueryNode, kind: String, live: Array<String>, scope: QueryNode, ctx: LiveCtx): Void {
		if (ctx.conditionalKinds.contains(kind) && node.children.length >= 2)
			handleIf(node, live, scope, ctx);
		else if (ctx.loopKinds.contains(kind))
			handleLoop(node, live, scope, ctx);
		else if (ctx.switchKinds.contains(kind) || SwitchParts.opensInRegion(node, ctx.shape))
			handleSwitch(node, live, scope, ctx);
		else if (ctx.tryKinds.contains(kind))
			joinBranches(node.children, collectReads(node, ctx), live, scope, ctx);
		else if (ctx.shortCircuitKinds.contains(kind) && node.children.length == 2)
			handleShortCircuit(node, live, scope, ctx);
		else if (isSafeNavCall(node, ctx))
			handleSafeNavCall(node, live, scope, ctx);
		// Raw text may read any name it spells, and may open a loop around the children.
		else if (CondRegionScan.isOpaqueCondRegionKind(kind, ctx.shape))
			handleLoop(node, live, scope, ctx);
		else
			foldChildren(node, live, scope, ctx);
	}

	/** Fold `node`'s children right-to-left (backward flow order) into the shared `live` state. */
	private static function foldChildren(node: QueryNode, live: Array<String>, scope: QueryNode, ctx: LiveCtx): Void {
		final n: Int = node.children.length;
		for (i in 0...n) walkBack(node.children[n - 1 - i], live, scope, ctx);
	}

	/**
	 * A write whose first child is the target. A plain assignment of a non-live
	 * own name is a dead store; a compound assignment / increment reads the old
	 * value, so it both keeps the name live and is never itself reported.
	 */
	private static function handleWrite(node: QueryNode, live: Array<String>, scope: QueryNode, ctx: LiveCtx): Void {
		final target: QueryNode = node.children[0];
		final name: Null<String> = target.name;
		if (target.kind != ctx.identKind || name == null) {
			foldChildren(node, live, scope, ctx);
			return;
		}
		final targetName: String = name;
		if (!ctx.ownNames.contains(targetName) || ctx.excluded.contains(targetName)) {
			foldChildren(node, live, scope, ctx);
			return;
		}
		final rhs: Null<QueryNode> = node.children.length >= 2 ? node.children[1] : null;
		if (node.kind == ctx.assignKind) {
			final span: Null<Span> = node.span;
			if (span != null && !live.contains(targetName)) ctx.out.push({
				file: ctx.file,
				span: span,
				rule: 'dead-store',
				severity: Severity.Info,
				message: 'dead store — value assigned to \'$targetName\' is never read on any path'
			});
			live.remove(targetName);
		} else {
			addLive(live, targetName);
		}
		if (rhs != null) walkBack(rhs, live, scope, ctx);
	}

	/**
	 * A local declaration: the binding is born here, so the name's liveness ends
	 * (backward). A mutable declaration whose initializer is not live is a dead
	 * store — but only when the name IS referenced elsewhere in its enclosing
	 * scope (a zero-reference binding is `unused-local`'s finding) and the
	 * declaration binds a single name (`NullFlow.isMultiBinding` — a multi-binding
	 * decl's initializers cannot be attributed to its one projected name). Every
	 * child is folded regardless, so reads inside every initializer count.
	 */
	private static function handleDecl(node: QueryNode, live: Array<String>, scope: QueryNode, ctx: LiveCtx): Void {
		final name: Null<String> = node.name;
		if (name != null && ctx.ownNames.contains(name) && !ctx.excluded.contains(name)) {
			final span: Null<Span> = node.span;
			final init: Null<QueryNode> = NullFlow.declInit(node, ctx.declTypeChildKinds);
			if (
				init != null && span != null
				&& ctx.mutableLocalDeclKinds.contains(node.kind)
				&& !live.contains(name)
				&& !NullFlow.isMultiBinding(node, ctx.localDeclContinuationKinds, ctx.declTypeChildKinds)
				&& referencedOutsideDecl(ctx, name, scope, span)
			) ctx.out.push({
				file: ctx.file,
				span: span,
				rule: 'dead-store',
				severity: Severity.Info,
				message: 'dead store — initializer of \'$name\' is reassigned before any read'
			});
			live.remove(name);
		}
		foldChildren(node, live, scope, ctx);
	}

	/**
	 * Branch: liveness after the construct flows into each arm independently; the entry
	 * liveness is the union of the arms (plus the fall-through path when there is no else).
	 */
	private static function handleIf(node: QueryNode, live: Array<String>, scope: QueryNode, ctx: LiveCtx): Void {
		final cond: QueryNode = node.children[0];
		final thenArm: QueryNode = node.children[1];
		final elseArm: Null<QueryNode> = node.children.length > 2 ? node.children[2] : null;
		final thenLive: Array<String> = live.copy();
		walkBack(thenArm, thenLive, scope, ctx);
		if (elseArm != null) {
			final elseLive: Array<String> = live.copy();
			walkBack(elseArm, elseLive, scope, ctx);
			// Where another `if` takes the `else`, neither arm runs when the condition is false, so the exit state stays live.
			if (!IfExpressionChain.elseRebinds(node, ctx.source, ctx.dangling)) live.resize(0);
			for (n in elseLive) addLive(live, n);
		}
		for (n in thenLive) addLive(live, n);
		walkBack(cond, live, scope, ctx);
	}

	/**
	 * Loop: no fixpoint — every name read anywhere in the subtree is live throughout
	 * the body (back-edge), and the exit state survives (zero iterations).
	 */
	private static function handleLoop(node: QueryNode, live: Array<String>, scope: QueryNode, ctx: LiveCtx): Void {
		final reads: Array<String> = collectReads(node, ctx);
		final bodyLive: Array<String> = live.copy();
		for (n in reads) addLive(bodyLive, n);
		foldChildren(node, bodyLive, scope, ctx);
		for (n in bodyLive) addLive(live, n);
	}

	/**
	 * Branches of one construct, a `switch` or a `try`: each folds from the exit state plus `reads`, every name read
	 * anywhere in the construct (a read in any branch keeps stores in the others alive), and the entry liveness is the
	 * union of them all, so a branch that leaves by a `throw` or a loop jump keeps what is read there.
	 */
	private static function joinBranches(
		branches: Array<QueryNode>, reads: Array<String>, live: Array<String>, scope: QueryNode, ctx: LiveCtx
	): Void {
		for (r in reads) addLive(live, r);
		final exit: Array<String> = live.copy();
		final n: Int = branches.length;
		for (i in 0...n) {
			final branchLive: Array<String> = exit.copy();
			walkBack(branches[n - 1 - i], branchLive, scope, ctx);
			for (name in branchLive) addLive(live, name);
		}
	}

	/**
	 * Short-circuit operator: the right operand evaluates conditionally, so its
	 * liveness result is unioned with the skip path instead of replacing it.
	 */
	private static function handleShortCircuit(node: QueryNode, live: Array<String>, scope: QueryNode, ctx: LiveCtx): Void {
		final rhsLive: Array<String> = live.copy();
		walkBack(node.children[1], rhsLive, scope, ctx);
		for (n in rhsLive) addLive(live, n);
		walkBack(node.children[0], live, scope, ctx);
	}

	/**
	 * Whether `node` is a call whose callee chain goes through a null-safe access
	 * (`x?.m(...)`, `x?.a.g(...)`) — the whole chain short-circuits, so the
	 * arguments evaluate conditionally. The callee SUBTREE is scanned: a `?.`
	 * at any depth makes the call conditional (over-approximate, safe).
	 */
	private static function isSafeNavCall(node: QueryNode, ctx: LiveCtx): Bool {
		final navKind: Null<String> = ctx.safeNavKind;
		return ctx.callKind != null && node.kind == ctx.callKind && node.children.length >= 2 && navKind != null
			&& MemberKinds.subtreeContainsKind(node.children[0], navKind);
	}

	/**
	 * A null-safe call: fold the conditionally-evaluated arguments in isolation
	 * and union, then the callee (whose receiver read is unconditional).
	 */
	private static function handleSafeNavCall(node: QueryNode, live: Array<String>, scope: QueryNode, ctx: LiveCtx): Void {
		final argsLive: Array<String> = live.copy();
		final n: Int = node.children.length;
		for (i in 0...n - 1) walkBack(node.children[n - 1 - i], argsLive, scope, ctx);
		for (r in argsLive) addLive(live, r);
		walkBack(node.children[0], live, scope, ctx);
	}

	/**
	 * The decl-initializer partition test: is `name` referenced in the enclosing
	 * scope outside the declaration itself (`unused-local`'s own test, inverted)?
	 */
	private static function referencedOutsideDecl(ctx: LiveCtx, name: String, scope: QueryNode, declSpan: Span): Bool {
		final scopeSpan: Null<Span> = scope.span;
		return scopeSpan != null && OccurrenceScan.referencedInRange(ctx.source, name, scopeSpan.from, scopeSpan.to, [declSpan]);
	}

	/** Make every own name live — the conservative TOP used at loop jumps and opaque subtrees. */
	private static function setTop(live: Array<String>, ctx: LiveCtx): Void {
		for (n in ctx.ownNames) addLive(live, n);
	}

	/**
	 * Every identifier name occurring anywhere in the subtree of `node` (including nested functions and write targets), and every
	 * own name the raw text of a `#if` region there spells (`CondRegionScan`): over-counting reads only ever loses
	 * precision, never soundness.
	 */
	private static function collectReads(node: QueryNode, ctx: LiveCtx): Array<String> {
		final out: Array<String> = [];
		function walkR(n: QueryNode): Void {
			final name: Null<String> = n.name;
			if (
				name != null
				&& (n.kind == ctx.identKind || (ctx.interpIdentKind != null && n.kind == ctx.interpIdentKind))
				&& !out.contains(name)
			)
				out.push(name);
			if (CondRegionScan.isOpaqueCondRegionKind(n.kind, ctx.shape))
				for (own in ctx.ownNames)
					if (CondRegionScan.opaqueCondRegionMentioning(n, ctx.source, own, ctx.shape) != null) out.pushUnique(own);
			for (c in n.children) walkR(c);
		}
		walkR(node);
		return out;
	}

	/**
	 * The names a nested function value reads or writes, and the names whose address the unit takes
	 * (`UnseenCode.keepsAddress`) — excluded from the whole unit's analysis (the closure, or code reading
	 * through the address, may run at any later time).
	 */
	private static function collectExcluded(body: QueryNode, shape: RefShape, nestedFnKinds: Array<String>): Array<String> {
		final out: Array<String> = [];
		function collectNames(n: QueryNode): Void {
			final name: Null<String> = n.name;
			if (name != null && (n.kind == shape.identKind || n.kind == shape.stringInterpIdentKind)) out.pushUnique(name);
			for (c in n.children) collectNames(c);
		}
		function walkB(n: QueryNode): Void {
			if (nestedFnKinds.contains(n.kind)) {
				collectNames(n);
			} else {
				if (UnseenCode.keepsAddress(n, shape)) for (storage in UnseenCode.handed(n, shape)) collectNames(storage);
				for (c in n.children) walkB(c);
			}
		}
		walkB(body);
		return out;
	}

	/**
	 * The span from the initializer's `=` (with the whitespace around it) through the initializer's
	 * end — deleting it turns `var x:T = e;` into `var x:T;`, keeping the name and type verbatim.
	 * Null when the `=` cannot be located immediately before the initializer (a malformed decl).
	 */
	private static function initializerStripSpan(source: String, initSpan: Span): Null<Span> {
		var cut: Int = initSpan.from;
		while (cut > 0 && source.fastCodeAt(cut - 1).isSpaceOrTab()) cut--;
		if (cut == 0 || source.fastCodeAt(cut - 1) != '='.code) return null;
		cut--;
		while (cut > 0 && source.fastCodeAt(cut - 1).isSpaceOrTab()) cut--;
		return new Span(cut, initSpan.to);
	}

	/**
	 * Whether deleting an assignment / initializer whose right-hand side is `rhs` cannot drop a side
	 * effect: `rhs` is side-effect-free by shape (`RefactorSupport.isSideEffectFree`), or — with a type
	 * index — `TypeResolver.isDeletionPure` proves it, the predicate `unused-local` deletes by: a plain
	 * (non-getter) field read, a side-effect-free stdlib call whose every argument is itself
	 * deletion-pure (the argument walk is what refuses `Std.int(Math.random())`, whose callee is pure
	 * but whose argument is not), an array literal of such elements, or a paren / unchecked cast of
	 * one. Deleting is stricter than hoisting, so `PurityScan.isPure` is deliberately NOT used: its
	 * optimistic reading of an unresolved receiver as a plain field is safe for a caller that computes
	 * the expression once, and not for one that drops it. Without an index nothing beyond the shape is
	 * proven — not even a stdlib call, whose proof needs to know no project type shadows its receiver.
	 */
	private static function rhsSafeToDelete(
		rhs: QueryNode, root: QueryNode, shape: RefShape, types: BindingTypes, index: Null<SymbolIndex>, file: String
	): Bool {
		return MemberKinds.isSideEffectFree(rhs, shape)
			|| (index != null && TypeResolver.isDeletionPure(rhs, root, shape, types, index, file));
	}

	/**
	 * `switch`: each arm is a branch, one inside a `#if` region included (`SwitchParts`). A region that opens the `switch` once per
	 * branch opens a block around it, which may be a loop: what the block reads is live at its end, as in `handleLoop`, and the
	 * statements after the `switch` fold before its arms.
	 */
	private static function handleSwitch(node: QueryNode, live: Array<String>, scope: QueryNode, ctx: LiveCtx): Void {
		final parts: SwitchParts = new SwitchParts(node, ctx.shape);
		final reads: Array<String> = collectReads(node, ctx);
		for (r in reads) addLive(live, r);
		final n: Int = parts.rest.length;
		for (i in 0...n) walkBack(parts.rest[n - 1 - i], live, scope, ctx);
		joinBranches(parts.head.concat(parts.arms.map(arm -> arm.node)), reads, live, scope, ctx);
	}

}
