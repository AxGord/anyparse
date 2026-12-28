package anyparse.check.common.design;

import anyparse.check.Check.NoAutofix;
import anyparse.check.Check.VolatileMessage;
import anyparse.check.scan.CheckScan;
import anyparse.check.scan.PurityScan;
import anyparse.check.scan.SpanRender;
import anyparse.query.BranchPaths;
import anyparse.query.IndexScope;
import anyparse.query.MemberKinds;
import anyparse.query.SameValueRuns;
import anyparse.query.ShapeVocab;
import anyparse.query.SymbolIndex;
import anyparse.query.TreePath;
import anyparse.query.UnchangedLocal;
import anyparse.query.WriteSites;

/** A collected candidate expression: its node, span, normalized text, and enclosing branch path. */
private typedef Candidate = {
	var node: QueryNode;
	final span: Span;
	var norm: String;
	var path: Array<BranchStep>;
}

/** A repeated-expression group: the shared RENDERED text (`SpanRender`) and its occurrences (earliest first). */
private typedef Group = { var render: String; var occ: Array<Candidate>; }

/** Per-file resolved constants threaded through the recursive walk. */
private typedef Ctx = {

	var fieldAccessKind: String;
	var callKind: String;
	var candidateKinds: Array<String>;
	var functionUnitKinds: Array<String>;
	var exclusiveConditionalKinds: Array<String>;
	var opaqueKinds: Array<String>;
	var purity: PurityCtx;
	var shape: RefShape;

	/** The file's tree — what `Refs` binds the operands against. */
	var tree: QueryNode;

	/** Every function unit of the file (`collectUnits`): a write's body, and a binding's declaring one, is the smallest holding it. */
	var units: Array<QueryNode>;

	var loopKinds: Array<String>;

	/** `ControlFlowSupport.blockKinds`: the statement lists a shared `final` can go into. */
	var blockKinds: Array<String>;

	/** The file's writes and function spans once a group has asked for them (`localsOf`). */
	var locals: Null<UnchangedLocal>;

}

/**
 * Occurrences of one group whose operands bind the same declarations: the joined paths, the paths, the group's own
 * access path when it is a chain (`WriteSites.accessPath`), the occurrences by position.
 */
private typedef BindingBucket = {
	var signature: String;
	var paths: Array<String>;
	var own: Null<String>;
	var occ: Array<Candidate>;
}

/**
 * What `ExtractRepeatedExpression.hoistRun` answers: the spans one local replaces, by position, how many equal
 * occurrences the body holds, the block holding the replaced ones and the statement of it the local goes before
 * (both null for one), and whether occurrences reading the same value were left because no point dominates them.
 */
typedef HoistRun = {
	final run: Array<Span>;
	final equal: Int;
	final block: Null<QueryNode>;
	final anchor: Null<QueryNode>;
	final guarded: Bool;
}

/**
 * Flags a NON-TRIVIAL, PURE value expression that appears three or more times,
 * literally identical up to LAYOUT — whitespace between tokens, never a literal's
 * own interior — within ONE function body: a candidate for a `final x = <expr>;`
 * extraction so the value is computed once and reused.
 * `Info`, REPORT-ONLY: whether an extraction reads better (and where the `final`
 * belongs) is an author judgement, and the safe-extraction preconditions here are
 * heuristic, so `fix` produces no edits.
 *
 * ## What is a candidate
 *
 * - **Value expressions only.** A candidate root is a field-access chain
 *   (`a.b.c`), a call (`Math.max(a, b)`) or an index access (`a.b.c[i]`) — the
 *   `fieldAccessKind` / `callKind` / `indexAccessKind` shapes. A bare identifier,
 *   a literal and an operator expression are not roots; a repeated operator
 *   expression surfaces through its own reusable value sub-parts instead.
 * - **Non-trivial.** The subtree must hold at least one call OR a field-access
 *   chain of depth two or more (`maxFieldChainDepth`). A bare identifier, a
 *   literal, and a single-hop `this.x` / `a.b` therefore never qualify — caching
 *   them buys nothing.
 * - **Pure.** Every node is a side-effect-free skeleton kind
 *   (`RefactorSupport.isSafeKind` — literals, identifiers, operators, ternary), a
 *   field / index READ, or a provably-pure stdlib call (`Math` / `Std` /
 *   `StringTools`, minus the non-deterministic `random`). A call is impure unless
 *   provably pure, so an instance / local call of unknown effect is never a
 *   candidate; a field read whose FIRST resolvable hop is a property GETTER
 *   (`MemberLookup.memberGetter`, via `TypeResolver`) is treated as impure. This
 *   keeps "compute once, reuse" behaviour-preserving: only referentially
 *   transparent expressions are suggested.
 * - **Repeated three or more times** (`MIN_OCCURRENCES`) inside the SAME function
 *   body — a nested function / lambda is a separate body (its expressions never
 *   fold into the enclosing one), and a `MacroExpr` reification subtree is skipped
 *   (its identifiers may be spliced from elsewhere). Occurrences are bucketed by
 *   `CheckScan.normalizeSpan` and every surviving bucket is then re-split by
 *   `SpanRender` (`splitByRender`): the norm is one linear scan and the cheap way
 *   to find a repeat, but it collapses a string literal's own interior, so on its
 *   own it would group `replace(s, "  ", " ")` with `replace(s, " ", " ")` — two
 *   values no single `final` can hold, and a message quoting a spelling the
 *   reported span does not carry.
 *
 * ## Exclusions
 *
 * - **Mutually-exclusive branches.** When every occurrence sits in a DIFFERENT
 *   branch of one common `if` / `switch` (only one branch runs per invocation), the
 *   repeats never co-execute and a shared local buys nothing — the group is
 *   dropped. Two occurrences co-execute unless a shared conditional ancestor puts
 *   them in different branch children (child index >= 1, since `children[0]` is the
 *   always-evaluated condition / subject of every `branchConditionKinds` /
 *   `switchKinds` node).
 * - **Callee position.** An expression in the CALLEE slot of a call (`f.g.h` in `f.g.h(x)`) is
 *   descended into but never counted. It names a METHOD, not a value: a `final` bound to it
 *   holds a bound method, which is not what "compute once, reuse" means and is not what any
 *   author does with the suggestion. The gate is positional, so the same text counted as a
 *   VALUE elsewhere (an argument, a receiver, a right-hand side) still groups normally — and
 *   the callee's own RECEIVER is still a candidate, so a genuinely repeated value inside a
 *   repeated call surfaces in its own right (`a.b.c` out of `a.b.c.d(…)`).
 * - **Write target.** The target of an assignment, compound assignment or increment (`a.b.c` in `a.b.c = v`), and
 *   storage handed to target code or to a call that takes its address (`WriteSites.targets`), is descended into but
 *   never counted either: it is the storage the write replaces, not a value a `final` could hold — and it would join
 *   the reads before its own write as one more "occurrence" of a value it is about to change. Its receiver (`a.b`)
 *   is still a read.
 * - **Subsumed sub-expressions.** A repeated sub-expression whose every occurrence
 *   nests inside an occurrence of an equally- or more-frequent larger repeated
 *   expression is dropped, so a chain reports at its maximal form (`a.b.c()` once,
 *   not also `a.b.c` and `a.b`) — unless the shorter form also recurs on its own.
 *
 * ## Same value
 *
 * Spelled alike is not enough: the occurrences of one group must read ONE value, which an operand written between
 * two of them breaks. Each group is checked against the shared binder and write facts (`Refs` through
 * `WriteSites`), positively — what cannot be placed counts as a write:
 *
 * - **Binding.** Occurrences whose operands bind DIFFERENT declarations (a comprehension binder each, a redeclared
 *   local) are separate groups; one whose operand the binder names nothing for is no group at all.
 * - **A write between two occurrences** — an assignment in any operator spelling, `++` / `--`, a parenthesised,
 *   cast, member or index target on an operand's path (`(i) += 1`, `a.b = …` under `a.b.c`, `this.x` for a bare
 *   `x`), or a target with no nameable root (`f().x = …`) — cuts the group there, at the write's EFFECT point (the
 *   end of its node: `i = Std.int(i) + 1` reads first). Each side is a run of its own and must reach the threshold
 *   alone. A sibling path (`a.x = …` under `a.y`) is no write of it, and neither is one below a group that IS the
 *   chain (`a.b.c.d = …` under `a.b.c`: the same reference).
 * - **A loop's back edge.** A write later in a loop than an occurrence it holds still reaches that occurrence on the
 *   next iteration, so the run is dropped unless the statement list a shared `final` would go into lies inside that
 *   loop, where each iteration recomputes it — never when an occurrence is the loop's condition.
 * - **A write that runs elsewhere** — inside a function nested in the body, or, for a local the body captures, in a
 *   closure other than the one declaring it (a call the body makes may run it) — kills the group whole: no position
 *   decides when it runs. A write in the declaring body cannot run while a closure reading the local does.
 *
 * Not modelled: a MEMBER written by another body, which a call between occurrences may reach — the same assumption
 * the purity rule makes when it reads a field chain as pure across calls.
 *
 * ## Grammar-agnostic
 *
 * Everything is driven off `RefShape`: a grammar without a field-access or call
 * kind makes the check a no-op. The finding is spanned at the earliest occurrence.
 */
@:nullSafety(Strict) final class ExtractRepeatedExpression extends RuleBase implements VolatileMessage implements NoAutofix {

	/** The least number of identical occurrences within one body to report. */
	private static inline final MIN_OCCURRENCES: Int = 3;

	/** The shortest field-access chain (`a.b` = 1, `a.b.c` = 2) that counts as non-trivial without a call. */
	private static inline final MIN_CHAIN_DEPTH: Int = 2;

	/** The longest normalized expression text shown in a message before truncation. */
	private static inline final MAX_MSG_EXPR: Int = 60;

	private static inline final RULE_ID: String = 'extract-repeated-expression';

	/**
	 * The tail that follows the OCCURRENCE TALLY in a message, shared by the builder and by
	 * `messageIdentity` so the mask anchor cannot drift from the wording it points at. Read
	 * BACKWARDS from, because the count precedes it — anchoring on ` is repeated ` instead
	 * would also mask a digit run inside an expression that happens to spell that phrase.
	 */
	private static final REPEAT_TAIL: String = ' times in one function body';

	public function new() {
		super(
			RULE_ID, 'a non-trivial pure expression repeated three or more times in one function body — a candidate for a final local',
			RuleCategory.Design
		);
	}

	public function messageIdentity(message: String): String {
		return MessageMask.maskBefore(message, REPEAT_TAIL);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final shape: RefShape = plugin.refShape();
		// A grammar missing the field-access or the call kind leaves `contextOf` null, so no file reports.
		final candidateKinds: Array<String> = [
			for (k in [shape.fieldAccessKind, shape.callKind, shape.indexAccessKind]) if (k != null) k
		];
		final index: SymbolIndex = IndexScope.project(files, plugin);
		return RunScan.collect(files, plugin, (entry, root, violations) -> {
			final ctx: Null<Ctx> = contextOf(plugin, entry.file, entry.source, root, index, candidateKinds);
			if (ctx == null) return;
			final resolved: Ctx = ctx;
			for (unit in resolved.units) analyzeUnit(violations, entry.file, entry.source, unit, resolved);
		});
	}

	/** No mechanical edit — extraction (and where the `final` belongs) is an author decision. */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return [];
	}

	public function noAutofixReason(): String {
		return 'where the shared `final` belongs, and whether hoisting the value reads better at all, is an author judgement the'
			+ ' heuristic safe-extraction preconditions here cannot make — once it is chosen,'
			+ ' `apq extract-var <file> --match <expr> <name>` performs the hoist';
	}

	/**
	 * The occurrences of `target`'s expression in the function body holding it that one local can replace: equal to it
	 * up to layout, read the value it reads, cut by writes and loop back edges exactly as the finding is, and reached
	 * from one point that dominates the earliest (`dominated`), `target` included. The one answer to "which equal
	 * occurrences can a hoist of this expression replace". Just `target` when it is impure, no body holds it or no point
	 * dominates; `equal` counts every equal occurrence of the body, replaced or not.
	 */
	public static function hoistRun(plugin: GrammarPlugin, file: String, source: String, root: QueryNode, target: QueryNode): HoistRun {
		final span: Null<Span> = target.span;
		if (span == null) return {
			run: [],
			equal: 0,
			block: null,
			anchor: null,
			guarded: false
		};
		final at: Span = span;
		final alone: HoistRun = {
			run: [at],
			equal: 1,
			block: null,
			anchor: null,
			guarded: false
		};
		final index: SymbolIndex = IndexScope.report([{ file: file, source: source }], plugin);
		final found: Null<Ctx> = contextOf(plugin, file, source, root, index, [target.kind]);
		if (found == null) return alone;
		final ctx: Ctx = found;
		final unit: Null<QueryNode> = innermostUnitAt(at.from, ctx.units);
		if (unit == null) return alone;
		final candidates: Array<Candidate> = [];
		collect(unit, source, ctx, [], candidates, true);
		final norm: String = normalize(source, at);
		final render: String = SpanRender.renderSpan(source, at.from, at.to, target);
		final equal: Array<Candidate> = candidates.filter(c ->
			c.norm == norm && SpanRender.renderSpan(source, c.span.from, c.span.to, c.node) == render
		);
		final single: HoistRun = {
			run: [at],
			equal: equal.length,
			block: null,
			anchor: null,
			guarded: false
		};
		if (!equal.exists(c -> c.node == target) || !PurityScan.isPure(target, ctx.purity)) return single;
		for (run in sameValueRuns(equal, unit, ctx, 1)) if (run.length > 1 && run.exists(c -> c.node == target))
			return dominated(run, at, unit, ctx, equal.length);
		return single;
	}

	/** Whether `outer` strictly contains `inner` (covers it and is not the identical span). */
	private static inline function strictlyContains(outer: Span, inner: Span): Bool {
		return outer.from <= inner.from && inner.to <= outer.to && (outer.from < inner.from || inner.to < outer.to);
	}

	/** Whether `span` holds the byte at `offset`. */
	private static inline function holds(span: Null<Span>, offset: Int): Bool {
		return span != null && span.from <= offset && offset < span.to;
	}

	/** Whether `inner` is a node other than `outer` inside `outer`'s span. */
	private static inline function strictlyWithin(inner: QueryNode, outer: QueryNode): Bool {
		return inner != outer && TreePath.covers(outer, inner.span);
	}

	/** Every function / lambda node in `node`'s subtree — each is an independent body unit. */
	private static function collectUnits(node: QueryNode, functionUnitKinds: Array<String>, out: Array<QueryNode>): Void {
		if (functionUnitKinds.contains(node.kind)) out.push(node);
		for (c in node.children) collectUnits(c, functionUnitKinds, out);
	}

	/**
	 * Collect every candidate expression in `unit`'s own body (stopping at nested
	 * units / macro subtrees), group by normalized text, keep groups of at least
	 * `MIN_OCCURRENCES` that are non-trivial, pure and co-executing, drop subsumed
	 * sub-expression groups, and emit one `Info` per surviving group at its earliest
	 * occurrence.
	 */
	private static function analyzeUnit(out: Array<Violation>, file: String, source: String, unit: QueryNode, ctx: Ctx): Void {
		final candidates: Array<Candidate> = [];
		collect(unit, source, ctx, [], candidates, true);
		if (candidates.length < MIN_OCCURRENCES) return;
		final groups: Map<String, Array<Candidate>> = [];
		for (c in candidates) {
			final bucket: Null<Array<Candidate>> = groups[c.norm];
			if (bucket == null)
				groups[c.norm] = [c];
			else
				bucket.push(c);
		}
		final kept: Array<Group> = [];
		for (occ in groups) if (occ.length >= MIN_OCCURRENCES) for (text => exact in splitByRender(source, occ)) {
			if (exact.length < MIN_OCCURRENCES) continue;
			final rep: QueryNode = exact[0].node;
			if (!isNonTrivial(rep, ctx)) continue;
			if (!PurityScan.isPure(rep, ctx.purity)) continue;
			for (run in sameValueRuns(exact, unit, ctx, MIN_OCCURRENCES)) if (run.length >= MIN_OCCURRENCES && !allPairsExclusive(run))
				kept.push({ render: text, occ: run });
		}
		for (g in dropSubsumed(kept)) {
			final first: Candidate = g.occ[0];
			out.push({
				file: file,
				span: first.span,
				rule: RULE_ID,
				severity: Severity.Info,
				message: buildMessage(g)
			});
		}
	}

	/**
	 * Walk `node`, appending each candidate-kind expression (with its whitespace-
	 * normalized text, span and branch path) to `out`. Descent stops at a nested
	 * function / lambda unit and at a macro-reification subtree. Entering a branch
	 * child (index >= 1) of an `if` / `switch` pushes that branch onto `path`, so a
	 * candidate records which mutually-exclusive branches it lives in. The CALLEE child of a call and the TARGET of a
	 * write (`uncounted`) are descended into but never recorded — see the class doc's position rules.
	 */
	private static function collect(
		node: QueryNode, source: String, ctx: Ctx, path: Array<BranchStep>, out: Array<Candidate>, isRoot: Bool, uncounted: Bool = false
	): Void {
		if (!isRoot && (ctx.functionUnitKinds.contains(node.kind) || ctx.opaqueKinds.contains(node.kind))) return;
		final span: Null<Span> = node.span;
		if (!isRoot && !uncounted && span != null && ctx.candidateKinds.contains(node.kind)) {
			final s: Span = span;
			out.push({
				node: node,
				span: s,
				norm: normalize(source, s),
				path: path.copy()
			});
		}
		final written: Array<QueryNode> = WriteSites.targets(node, ctx.shape);
		final condKey: Null<String> = span != null && ctx.exclusiveConditionalKinds.contains(node.kind) ? '${span.from}:${span.to}' : null;
		for (i in 0...node.children.length) {
			final child: QueryNode = node.children[i];
			final childUncounted: Bool = (i == 0 && node.kind == ctx.callKind) || written.contains(child);
			if (condKey != null && i >= 1) {
				final k: String = condKey;
				path.push({ key: k, idx: i });
				collect(child, source, ctx, path, out, false, childUncounted);
				path.pop();
			} else {
				collect(child, source, ctx, path, out, false, childUncounted);
			}
		}
	}

	/** At least one call, or a field-access chain of depth `MIN_CHAIN_DEPTH` — a bare read is trivial. */
	private static function isNonTrivial(node: QueryNode, ctx: Ctx): Bool {
		return MemberKinds.subtreeContainsKind(node, ctx.callKind) || maxFieldChainDepth(node, ctx.fieldAccessKind) >= MIN_CHAIN_DEPTH;
	}

	/** The deepest run of consecutive field accesses anywhere in `node`'s subtree (`a.b.c` = 2). */
	private static function maxFieldChainDepth(node: QueryNode, faKind: String): Int {
		var best: Int = 0;
		function chainLen(n: QueryNode): Int {
			return n.kind == faKind && n.children.length >= 1 ? 1 + chainLen(n.children[0]) : 0;
		}
		function walk(n: QueryNode): Void {
			if (n.kind == faKind) {
				final d: Int = chainLen(n);
				if (d > best) best = d;
			}
			for (c in n.children) walk(c);
		}
		walk(node);
		return best;
	}

	/** Whether every pair of occurrences is mutually exclusive — so at most one runs per invocation. */
	private static function allPairsExclusive(occ: Array<Candidate>): Bool {
		return BranchPaths.allPairsExclusive(occ.map(o -> o.path));
	}

	/**
	 * `occ` — one render-exact group whose purity is settled — cut into the runs that read ONE value (the class doc's
	 * "Same value"), each sorted by position: bucketed by the declarations its operands bind, a bucket dropped whole
	 * when some write of an operand runs where no position in `unit` decides when, then cut at every write of an
	 * operand between two occurrences, and a run dropped when a loop's back edge carries a write into it.
	 */
	private static function sameValueRuns(occ: Array<Candidate>, unit: QueryNode, ctx: Ctx, min: Int): Array<Array<Candidate>> {
		final out: Array<Array<Candidate>> = [];
		for (bucket in bindingBuckets(occ, ctx)) if (bucket.occ.length >= min) {
			final writes: Null<Array<WriteSite>> = ownWrites(bucket, unit, ctx);
			if (writes != null)
				for (run in SameValueRuns.splitAtWrites(bucket.occ, writes))
					if (run.length >= min && !SameValueRuns.carriedRound(run, writes, unit, ctx.blockKinds, ctx.loopKinds)) out.push(run);
		}
		return out;
	}

	/**
	 * `occ` bucketed by the paths of what each occurrence reads (`WriteSites.readPaths`) — occurrences spelled alike whose
	 * operands bind DIFFERENT declarations (three comprehensions, each with its own binder) are different values. Empty
	 * when the binder names nothing for some operand: no write can be proven not to reach it.
	 */
	private static function bindingBuckets(occ: Array<Candidate>, ctx: Ctx): Array<BindingBucket> {
		final out: Array<BindingBucket> = [];
		for (c in occ) {
			final read: Null<Array<String>> = WriteSites.readPaths(c.node, ctx.tree, ctx.shape);
			if (read == null) return [];
			final paths: Array<String> = read;
			final signature: String = paths.join(',');
			final bucket: Null<BindingBucket> = out.find(b -> b.signature == signature);
			if (bucket == null)
				out.push({
					signature: signature,
					paths: paths,
					own: WriteSites.accessPath(c.node, ctx.tree, ctx.shape),
					occ: [c]
				});
			else
				bucket.occ.push(c);
		}
		for (b in out) b.occ.sort((x, y) -> x.span.from - y.span.from);
		return out;
	}

	/**
	 * The writes that may change a value `bucket` reads (`WriteSites.mayOverlap`; the group's own chain, when it is
	 * one, read as a reference) that `unit`'s own body performs — or null when one runs at a time no position in
	 * `unit` decides: inside a function nested in `unit` (it runs whenever it is called), or, for a local `unit`
	 * captures, in a closure other than the body that declares it (a call
	 * `unit` makes may run it: `UnchangedLocal.writesCaptured`). A write of the
	 * declaring body itself cannot run while `unit` does, and a member written in another body is outside what the
	 * rule models (the class doc's "Same value"). A write no path names (`WriteSite.path` null) writes every operand.
	 */
	private static function ownWrites(bucket: BindingBucket, unit: QueryNode, ctx: Ctx): Null<Array<WriteSite>> {
		final out: Array<WriteSite> = [];
		final locals: UnchangedLocal = localsOf(ctx);
		for (w in locals.writes) {
			final written: Null<String> = w.path;
			if (written != null && !bucket.paths.exists(p -> WriteSites.mayOverlap(written, p, p == bucket.own))) continue;
			final body: Null<QueryNode> = innermostUnitAt(w.effect - 1, ctx.units);
			if (body == unit)
				out.push(w);
			else if (body != null && (strictlyWithin(body, unit) || locals.writesCaptured(w)))
				return null;
		}
		return out;
	}

	/** The smallest function unit whose span holds `offset`, or null when none does. */
	private static function innermostUnitAt(offset: Int, units: Array<QueryNode>): Null<QueryNode> {
		var best: Null<QueryNode> = null;
		var bestLength: Int = 0;
		for (u in units) {
			final s: Null<Span> = u.span;
			if (s == null || !holds(s, offset) || (best != null && s.to - s.from >= bestLength)) continue;
			best = u;
			bestLength = s.to - s.from;
		}
		return best;
	}

	/** The file's writes and function spans (`UnchangedLocal`), collected the first time a group asks. */
	private static function localsOf(ctx: Ctx): UnchangedLocal {
		final known: Null<UnchangedLocal> = ctx.locals;
		if (known != null) return known;
		final built: UnchangedLocal = new UnchangedLocal(ctx.tree, ctx.shape);
		ctx.locals = built;
		return built;
	}

	/** Drop a group whose every occurrence nests inside an equally- or more-frequent larger group's occurrence. */
	private static function dropSubsumed(groups: Array<Group>): Array<Group> {
		return [ for (g in groups) if (!isSubsumed(g, groups)) g ];
	}

	/**
	 * `occ` re-bucketed by RENDERED text — the EXACT key, which the whitespace-collapsed `norm`
	 * only approximates.
	 *
	 * `norm` collapses whitespace inside a string literal too, so `replace(s, "  ", " ")` and
	 * `replace(s, " ", " ")` land in one bucket — two expressions that are not the same value,
	 * for which no single `final` local can stand. The split is applied to a SURVIVING bucket
	 * rather than used as the bucket key: `norm` is one linear scan of the span while a render
	 * walks the subtree for its leaves, and a candidate that never repeats never needs the
	 * exact answer. Render equality implies `norm` equality, so no group is ever merged by it.
	 */
	private static function splitByRender(source: String, occ: Array<Candidate>): Map<String, Array<Candidate>> {
		final out: Map<String, Array<Candidate>> = [];
		for (c in occ) {
			final key: String = SpanRender.renderSpan(source, c.span.from, c.span.to, c.node);
			final bucket: Null<Array<Candidate>> = out[key];
			if (bucket == null)
				out[key] = [c];
			else
				bucket.push(c);
		}
		return out;
	}

	/** Whether every occurrence of `g` is strictly contained in some occurrence of a distinct group at least as frequent. */
	private static function isSubsumed(g: Group, groups: Array<Group>): Bool {
		return groups.exists(h ->
			h.render != g.render && h.occ.length >= g.occ.length
			&& g.occ.foreach(go -> h.occ.exists(ho -> strictlyContains(ho.span, go.span)))
		);
	}

	/**
	 * The finding message: occurrence count plus the truncated expression, RENDERED — whitespace
	 * between tokens collapsed, whitespace inside a token left alone.
	 *
	 * The text is quoted back to a reader expected to find it at the span the finding carries, so
	 * it has to be that span's bytes. It is well-defined only because the group is render-exact:
	 * `splitByRender` has already separated occurrences whose literals differ, so every member of
	 * `g` spells this text identically and the earliest one — the one the finding is spanned at —
	 * is not a special case.
	 */
	private static function buildMessage(g: Group): String {
		final text: String = g.render.length > MAX_MSG_EXPR ? '${g.render.substr(0, MAX_MSG_EXPR)}...' : g.render;
		return 'the expression `${text}` is repeated ${g.occ.length}$REPEAT_TAIL — extract into a `final` local (report-only)';
	}

	/**
	 * `source[span]` with every run of whitespace collapsed to a single space and the ends
	 * trimmed — `CheckScan.normalizeSpan`'s text half, shared with `duplicate-code` and
	 * `tail-merge`; this check has no use for its non-whitespace count.
	 *
	 * The cheap PREFILTER key only: it collapses whitespace inside a string literal as well, so a
	 * bucket it builds may hold expressions that are not the same value. `splitByRender` decides
	 * the ones that survive the occurrence threshold.
	 */
	private static function normalize(source: String, span: Span): String {
		return CheckScan.normalizeSpan(source, span.from, span.to).norm;
	}

	/**
	 * The per-file context of the analysis over `root`, counting `candidateKinds`; null when the grammar or the purity
	 * scan cannot read it.
	 */
	private static function contextOf(
		plugin: GrammarPlugin, file: String, source: String, root: QueryNode, index: SymbolIndex, candidateKinds: Array<String>
	): Null<Ctx> {
		final shape: RefShape = plugin.refShape();
		final faKind: Null<String> = shape.fieldAccessKind;
		final callKind: Null<String> = shape.callKind;
		if (faKind == null || callKind == null) return null;
		final purity: Null<PurityCtx> = PurityScan.contextOf(plugin, source, root, index, file);
		if (purity == null) return null;
		final functionUnitKinds: Array<String> = ShapeVocab.functionLikeKinds(shape);
		final units: Array<QueryNode> = [];
		collectUnits(root, functionUnitKinds, units);
		return {
			fieldAccessKind: faKind,
			callKind: callKind,
			candidateKinds: candidateKinds,
			functionUnitKinds: functionUnitKinds,
			exclusiveConditionalKinds: (shape.branchConditionKinds ?? []).concat(shape.switchKinds ?? []),
			opaqueKinds: shape.opaqueKinds ?? [],
			purity: purity,
			shape: shape,
			tree: root,
			units: units,
			loopKinds: ShapeVocab.loopKinds(shape),
			blockKinds: plugin.controlFlowSupport()?.blockKinds() ?? [],
			locals: null
		};
	}

	/**
	 * The widest part of `run` around the target at `at` that one local can replace from a point dominating its earliest
	 * occurrence (`SameValueRuns.hoistPoint`), the blocks holding the target tried outermost first; the target alone when
	 * none does. A local declared above a guard, a branch or a write the earliest occurrence sits behind would read the
	 * value where the code never did.
	 */
	private static function dominated(run: Array<Candidate>, at: Span, unit: QueryNode, ctx: Ctx, equal: Int): HoistRun {
		final buckets: Array<BindingBucket> = bindingBuckets(run, ctx);
		final writes: Null<Array<WriteSite>> = buckets.length == 1 ? ownWrites(buckets[0], unit, ctx) : null;
		if (writes != null) for (block in TreePath.ancestorsAt(unit, at.from)) if (ctx.blockKinds.contains(block.kind)) {
			final part: Array<Candidate> = run.filter(c -> TreePath.covers(block, c.span));
			if (part.length < 2 || SameValueRuns.carriedRound(part, writes, unit, ctx.blockKinds, ctx.loopKinds)) continue;
			final anchor: Null<QueryNode> = SameValueRuns.hoistPoint(part, block, writes, ctx.shape);
			if (anchor != null) return {
				run: part.map(c -> c.span),
				equal: equal,
				block: block,
				anchor: anchor,
				guarded: part.length < run.length
			};
		}
		return {
			run: [at],
			equal: equal,
			block: null,
			anchor: null,
			guarded: true
		};
	}

}
