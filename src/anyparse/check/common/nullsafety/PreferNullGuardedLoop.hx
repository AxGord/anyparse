package anyparse.check.common.nullsafety;

import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.RiskyFix;
import anyparse.check.common.control.BranchChain;
import anyparse.check.scan.PlainReadProof;
import anyparse.check.scan.UsingScan;
import anyparse.query.CallReturns;
import anyparse.query.Constructs;
import anyparse.query.ElementSpan;
import anyparse.query.GrammarPlugin.EmptyAnswer;
import anyparse.query.LexicalRegions;
import anyparse.query.MemberKinds;
import anyparse.query.NominalTypes;
import anyparse.query.ParenGuard;
import anyparse.query.SymbolIndex;

/** The resolved seams `PreferNullGuardedLoop` reads in both `run` and `fix`. */
private typedef Seams = {
	final forKind: String;
	final iterationKinds: Array<String>;
	final coalesceKind: String;
	final arrayKind: String;
	final emptyTypes: Array<String>;
	final ifKinds: Array<String>;
	final ifExpressionKinds: Array<String>;
	final indexKind: Null<String>;
	final safeAccessKind: Null<String>;
	final binderKinds: Array<String>;
	final unsafeKinds: Array<String>;
	final callKind: Null<String>;
	final fieldAccessKind: Null<String>;
	final parenKind: Null<String>;
	final identKind: String;
	final answers: Map<String, Map<String, EmptyAnswer>>;
};

/**
 * A null fallback `value ?? []` a guard may replace: its host (the loop iterating it, or the call handed it), its `??`
 * node, the guarded value, the condition the loop's guard joins (null: none), the call's
 * facts (null: a loop), the call's answer over an empty receiver (null: a loop, or
 * a call whose binding is not proven yet), and why a guard cannot replace it (null: it can).
 */
private typedef Fallback = {
	final host: QueryNode;
	final coalesce: QueryNode;
	final value: QueryNode;
	final condition: Null<QueryNode>;
	final call: Null<FallbackCall>;
	final answer: Null<EmptyAnswer>;
	final refusal: Null<String>;
};

/**
 * A call of a listed method on a null fallback: the method, the node the guarded value takes the place of (the
 * parenthesized receiver, or the argument), and the module the call names (`Module.method(e ?? [], …)`; null when a
 * `using` brings the method to the receiver).
 */
private typedef FallbackCall = { final method: String; final slot: QueryNode; final module: Null<String>; };

/** Where an expression stands among the clauses of a comprehension. */
private enum ClausePlace {

	/** No clause of a comprehension: a statement, an operand. */
	Outside;

	/** An element of an array literal: a value, or the loop a comprehension opens with, which no conditional may stand ahead of. */
	First;

	/** Past the first loop. `condition` is the one of the else-less conditional the clause stands right under, if any. */
	Nested(condition: Null<QueryNode>);

}

/**
 * The one answer to "which loop or call takes a null fallback that a null guard replaces": flags
 * `for (x in e ?? []) body` and rewrites it to `if (e != null) for (x in e) body`,
 * a loop nested in a comprehension too, and flags a call whose answer over
 * an empty receiver is fixed (`ExecutionShape.emptyReceiverAnswers`: Haxe `Lambda.exists`, `foreach`, `count`), on
 * the receiver or the module's first argument, rewriting it to a null test joined to the call on `e`:
 * `e != null && e.exists(f)`, `e == null || e.foreach(f)`, `e != null ? e.count(f) : 0`. A call is flagged only where
 * its method provably binds the module (`UsingScan.extensionBinds`, `UsingScan.qualifiedCallReaches`). `Severity.Info`,
 * opt-in, with a RISKY autofix applied only under a configured `compilerOracle`: whether the compiler narrows `e` after
 * the null check is a fact of the project's null safety, so the oracle typechecks each rewrite and reverts what breaks.
 *
 * The guard builds no empty array for a null `e`. It reads `e` twice where the fallback reads it once, so a loop or a
 * call is reported and NOT rewritten, the reason in its message, when:
 *
 * - `e` holds a call, a construction or an assignment (`CheckScan.mutationKinds`): two evaluations are observable;
 * - `e` holds an index read: a second lookup, and a null check narrows no index read;
 * - `e` holds a safe-navigation read (`a?.b`): a null check narrows none either;
 * - `e` is not proven a plain read by `PlainReadProof` (a property getter would run twice): anything but the self
 *   reference, a bound local or parameter, an own physical field, and a `.field` chain of proven plain members;
 * - `e` resolves to a container outside `RefShape.emptyLiteralTypes`: the fallback there is that container's empty
 *   value, not a plain skip. An unresolved type is left to the oracle;
 * - an `else` follows the loop directly: it would bind to the new guard;
 * - a comment sits inside the iterable or the call's parenthesized receiver: the rewrite would drop or duplicate it.
 *
 * A fallback other than the empty array literal (`e ?? other`) is a different loop and is not flagged, nor is a call of
 * another method.
 *
 * In a comprehension a site is a loop past the first one, right in its body or under an `if` there;
 * the test joins the condition of an `if` right above it (`if (c && e != null) for (x in e)`). The
 * first loop of a comprehension is no site: the compiler takes no `if` as its first clause.
 *
 * ## Grammar-agnostic
 *
 * Driven by `forStmtKind`, `nullCoalesceKind`, `arrayLiteralKind` and `emptyLiteralTypes` (any unset →
 * no-op), plus the optional `iterationBindingKinds` (unset → no loop in a comprehension), `ifStatementKinds`,
 * `ifExpressionKinds`, `indexAccessKind`, `nullSafeAccessKind` and `iterationValueBinderKinds`; the call
 * arm also reads `callKind`, `fieldAccessKind`, `parenKind` and `ExecutionShape.emptyReceiverAnswers`, and the rewrite
 * is built by the grammar's `Constructs`.
 */
@:nullSafety(Strict) final class PreferNullGuardedLoop extends RuleBase implements RiskyFix implements DefaultOff {

	/** This check's stable id, spelled once. */
	private static inline final RULE_ID: String = 'prefer-null-guarded-loop';

	private static final FIXABLE: String =
		'this loop over a null fallback (e ?? []) can be a null guard around the loop: if (e != null) for (x in e)';

	private static final CALL_FIXABLE: String = 'this call on a null fallback (e ?? []) '
		+ 'can be a null test of e joined to the call on e itself, which answers the empty result where e is null';

	private static final REFUSED: String = 'this loop iterates a null fallback (e ?? []) that a null guard cannot replace as written: ';
	private static final CALL_REFUSED: String = 'this call takes a null fallback (e ?? []) that a null test cannot replace as written: ';
	private static final EVALUATED_TWICE: String = 'the guard would evaluate the call, construction or assignment in the iterable twice';
	private static final INDEX_READ: String = 'the guard would read the indexed element twice, and a null check narrows no index read';
	private static final SAFE_NAV_READ: String = 'a null check narrows no safe-navigation read (?.)';
	private static final UNPROVEN_READ: String = 'the guard reads the iterable twice, and a property getter is not ruled out for it';
	private static final OTHER_CONTAINER: String = 'the iterable is not a container the empty literal stands for';
	private static final DANGLING_ELSE: String = 'the else after the loop would bind to the guard';
	private static final COMMENTED: String = 'a comment sits inside the iterable';

	public function new() {
		super(
			RULE_ID,
			'a loop over a null fallback (for (x in e ?? [])) or a call on one ((e ?? []).exists(f)) replaceable with a null guard',
			RuleCategory.NullSafety
		);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final getIndex: () -> Null<SymbolIndex> = IndexScope.lazySymbolIndex(files, plugin);
		return RunScan.collectWith(files, plugin, seamsOf(plugin.refShape()), (entry, tree, seams, violations) -> {
			for (f in fallbacks(tree, entry.source, entry.file, plugin, getIndex, seams)) {
				final span: Null<Span> = f.coalesce.span;
				final refusal: Null<String> = f.refusal;
				if (span != null) violations.push({
					file: entry.file,
					span: span,
					rule: RULE_ID,
					severity: Severity.Info,
					message: f.call == null
						? (refusal == null ? FIXABLE : REFUSED + refusal)
						: refusal == null ? CALL_FIXABLE : CALL_REFUSED + refusal
				});
			}
		});
	}

	/**
	 * Rewrite each flagged loop a guard can replace to `if (<e> != null) for (<binder> in <e>) body` (`loopEdit`), and
	 * each flagged call to a null test of `<e>` joined to the call on `<e>` itself (`callEdit`). Of two overlapping edits
	 * one is written and the other waits for the next pass: of two nested calls the inner one waits, and a loop whose test
	 * joins the condition above it is never written in one pass with a call flagged inside that condition.
	 */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		final build: Null<Constructs> = plugin.constructs();
		return RunScan.editsWith(plugin, source, seamsOf(plugin.refShape()), (tree, seams) -> {
			final byKey: Map<String, Fallback> = [];
			// a fix is handed the findings of the one file it edits: their file is where the proof reads its types and names
			final file: String = violations.length == 0 ? '' : violations[0].file;
			for (f in fallbacks(tree, source, file, plugin, () -> IndexScope.resolutionIndexOf(plugin) ?? index, seams)) {
				final span: Null<Span> = f.coalesce.span;
				if (span != null && f.refusal == null) byKey['${span.from}:${span.to}'] = f;
			}
			final calls: Array<GuardedEdit> = [];
			final loops: Array<GuardedEdit> = [];
			RunScan.eachMatched(violations, byKey, (f, span) -> {
				final call: Null<FallbackCall> = f.call;
				final answer: Null<EmptyAnswer> = f.answer;
				final edit: Null<GuardedEdit> = if (build == null)
					null;
				else if (call == null)
					loopEdit(f, span, source, build);
				else if (answer == null)
					null;
				else
					callEdit(f, call, answer, source, build);
				if (edit != null) (call == null ? loops : calls).push(edit);
			});
			final kept: Array<GuardedEdit> = RunScan.disjoint(calls.concat(loops));
			// `ParenGuard` tries a pair around every edit of its set at once: a loop's edit takes none, and beside one no call gets its own
			return ParenGuard.guard(source, kept.filter(edit -> calls.contains(edit)), plugin)
				.concat([ for (edit in kept) if (loops.contains(edit)) { span: edit.span, text: edit.text } ]);
		});
	}

	/**
	 * The loop put under a null test of its value and iterating the value itself, `coalesce` the span of the fallback it
	 * iterates now. The test joins the condition the loop stands right under in a comprehension; under none, or under one the
	 * grammar does not join it to, it opens a conditional of its own ahead of the loop. The edit ends at the iterable, so a
	 * loop nested in the body is rewritten in the same pass.
	 */
	private static function loopEdit(f: Fallback, coalesce: Span, source: String, build: Constructs): Null<GuardedEdit> {
		final loopSpan: Null<Span> = f.host.span;
		final valueSpan: Null<Span> = f.value.span;
		if (loopSpan == null || valueSpan == null) return null;
		final value: Null<Built> = build.copied(source, valueSpan, Expression);
		final test: Null<Built> = value == null ? null : build.nullTest(value, false);
		if (value == null || test == null) return null;
		final conditionSpan: Null<Span> = f.condition?.span;
		final condition: Null<Built> = conditionSpan == null ? null : build.copied(source, conditionSpan, Expression);
		final joined: Null<Built> = condition == null ? null : build.logical(Conjunction, condition, test);
		if (conditionSpan != null && joined != null)
			return {
				span: new Span(conditionSpan.from, coalesce.to),
				text: joined.text + source.substring(conditionSpan.to, coalesce.from) + value.text,
				holes: []
			};
		final opening: Null<String> = build.conditionalOpening(test);
		return opening == null
			? null
			: {
				span: new Span(loopSpan.from, coalesce.to),
				text: opening + source.substring(loopSpan.from, coalesce.from) + value.text,
				holes: []
			};
	}

	/**
	 * The call rewritten to a null test of its value joined to the call on the value itself, by what the call answers over
	 * an empty receiver: `e != null && call` for false, `e == null || call` for true, `e != null ? call : n` for a number.
	 * `ParenGuard` treats the whole result as a hole: the host's precedence decides whether it needs parentheses.
	 */
	private static function callEdit(
		f: Fallback, call: FallbackCall, answer: EmptyAnswer, source: String, build: Constructs
	): Null<GuardedEdit> {
		final hostSpan: Null<Span> = f.host.span;
		final valueSpan: Null<Span> = f.value.span;
		final slotSpan: Null<Span> = call.slot.span;
		if (hostSpan == null || valueSpan == null || slotSpan == null) return null;
		final value: Null<Built> = build.copied(source, valueSpan, Expression);
		final direct: Null<Built> = value == null ? null : build.substituted(source, hostSpan, slotSpan, value, Expression);
		if (value == null || direct == null) return null;
		final rewritten: Null<Built> = switch answer {
			case Flag(empty):
				final test: Null<Built> = build.nullTest(value, empty);
				test == null ? null : build.logical(empty ? Disjunction : Conjunction, test, direct);
			case Number(empty):
				final test: Null<Built> = build.nullTest(value, false);
				final otherwise: Null<Built> = build.integer(empty);
				test == null || otherwise == null ? null : build.choice(test, direct, otherwise);
		};
		return rewritten == null ? null : { span: hostSpan, text: rewritten.text, holes: [] };
	}

	/**
	 * Every loop over an empty-array null fallback in `tree`, and every call of a listed method on one, each with its
	 * refusal. The binding of a call is proven for every call; the plain-read proof and the typer are asked only for a
	 * fallback no syntactic refusal took.
	 */
	private static function fallbacks(
		tree: QueryNode, source: String, file: String, plugin: GrammarPlugin, index: () -> Null<SymbolIndex>, s: Seams
	): Array<Fallback> {
		final collected: Array<Fallback> = [];
		collect(tree, Outside, ElementSpan.lazyRegions(source, plugin), s, [], collected);
		final found: Array<Fallback> = collected.exists(f -> f.call != null)
			? bound(collected, tree, source, file, plugin, index, s) : collected;
		if (!found.exists(f -> f.refusal == null)) return found;
		final plainRead: QueryNode -> Bool = PlainReadProof.prover(tree, source, file, plugin, index);
		final resolved: Null<SymbolIndex> = index();
		final nominal: Null<(QueryNode) -> Null<String>> = CheckScan.typeNominalResolver(source, plugin, tree, file, resolved, true);
		final sources: Map<Int, String> = RunScan.bindingTypesOf(plugin, source).sources;
		final headOf: (QueryNode, String) -> WrittenHead = CallReturns.annotationHead.bind(
			_, _, tree, plugin.refShape(), sources, plugin.typeSyntax, file
		);
		return found.map(f -> {
			if (f.refusal != null) return f;
			final refusal: Null<String> = if (!plainRead(f.value))
				UNPROVEN_READ;
			else if (nominal != null && otherContainer(nominal(f.value), headOf.bind(f.value), resolved, s))
				OTHER_CONTAINER;
			else
				null;
			return refusal == null ? f : {
				host: f.host,
				coalesce: f.coalesce,
				value: f.value,
				condition: f.condition,
				call: f.call,
				answer: f.answer,
				refusal: refusal
			};
		});
	}

	/**
	 * `found` with each call kept only where its method provably is a listed one of a module (`boundModule`), its answer
	 * over an empty receiver read from `RefShape.execution`; a call bound to anything else is not this rule's.
	 */
	private static function bound(
		found: Array<Fallback>, tree: QueryNode, source: String, file: String, plugin: GrammarPlugin, index: () -> Null<SymbolIndex>,
		s: Seams
	): Array<Fallback> {
		final info: Null<FileInfo> = index()?.fileInfo(file);
		final header: UsingHeader = UsingScan.headerOf(tree, source, plugin, info);
		final usings: Array<String> = UsingScan.reachingUsings(header, info);
		final kept: Array<Fallback> = [];
		for (f in found) {
			final call: Null<FallbackCall> = f.call;
			if (call == null) {
				kept.push(f);
				continue;
			}
			final module: Null<String> = boundModule(call, header, usings, plugin, index, file, s);
			final answer: Null<EmptyAnswer> = module == null ? null : s.answers[module]?.get(call.method);
			if (answer != null) kept.push({
				host: f.host,
				coalesce: f.coalesce,
				value: f.value,
				condition: null,
				call: call,
				answer: answer,
				refusal: f.refusal
			});
		}
		return kept;
	}

	/**
	 * The module whose listed method `call` provably reaches: the one it names, where no declaration displaces it, else
	 * the first whose `using` binds the method (`UsingScan.extensionBinds`); null when none does.
	 */
	private static function boundModule(
		call: FallbackCall, header: UsingHeader, usings: Array<String>, plugin: GrammarPlugin, index: () -> Null<SymbolIndex>, file: String,
		s: Seams
	): Null<String> {
		final named: Null<String> = call.module;
		if (named != null) return UsingScan.qualifiedCallReaches(header, named, call.method, index) ? named : null;
		for (module => methods in s.answers) {
			if (methods.exists(call.method) && UsingScan.extensionBinds(header, usings, module, call.method, plugin, index, file))
				return module;
		}
		return null;
	}

	/**
	 * Whether `type`, the resolved container of the iterated value, is
	 * one the empty literal does not stand for; an unresolved type is not.
	 */
	private static function otherContainer(
		type: Null<String>, headOf: (nominal: String) -> WrittenHead, index: Null<SymbolIndex>, s: Seams
	): Bool {
		if (type == null) return false;
		final head: WrittenHead = headOf(type);
		return !s.emptyTypes.contains(type) || NominalTypes.shadowedByNonStdType(index, head.path, head.writer);
	}

	/**
	 * Collects the fallback loops and calls under `node`, which stands at `place`. `elseEnds` holds the end of every enclosing
	 * then-branch that an `else` follows: a loop ending there has that `else` right after it. A matched loop's iterable is not
	 * descended into, so no two edits overlap.
	 */
	private static function collect(
		node: QueryNode, place: ClausePlace, regions: () -> Array<LexRegion>, s: Seams, elseEnds: Array<Int>, out: Array<Fallback>
	): Void {
		final found: Null<Fallback> = if (guardableLoop(node, place, s))
			fallbackOf(node, conditionAt(place), regions, s, elseEnds)
		else if (node.kind == s.callKind)
			callFallbackOf(node, regions, s)
		else
			null;
		if (found != null) out.push(found);
		var ends: Array<Int> = elseEnds;
		if ((s.ifKinds.contains(node.kind) || s.ifExpressionKinds.contains(node.kind)) && BranchChain.hasElse(node)) {
			final thenSpan: Null<Span> = BranchChain.thenOf(node).span;
			if (thenSpan != null) ends = elseEnds.concat([thenSpan.to]);
		}
		final inside: ClausePlace = placeInside(node, place, s);
		for (c in node.children) if (found == null || c != found.coalesce) collect(c, inside, regions, s, ends, out);
	}

	/** Whether `node` at `place` is a loop a guard may stand ahead of: a statement, or a loop nested in a comprehension. */
	private static function guardableLoop(node: QueryNode, place: ClausePlace, s: Seams): Bool {
		return switch place {
			case Outside: node.kind == s.forKind;
			case First: false;
			case Nested(_): s.iterationKinds.contains(node.kind);
		}
	}

	private static function conditionAt(place: ClausePlace): Null<QueryNode> {
		return switch place {
			case Nested(condition): condition;
			case Outside, First: null;
		}
	}

	/**
	 * Where the children of `node` stand, `node` itself standing at `place`;
	 * an iterable or a condition is no loop, so it may share the body's.
	 */
	private static function placeInside(node: QueryNode, place: ClausePlace, s: Seams): ClausePlace {
		if (node.kind == s.arrayKind) return First;
		return switch place {
			case First, Nested(_) if (s.iterationKinds.contains(node.kind)): Nested(null);
			case Nested(_) if (s.ifExpressionKinds.contains(node.kind)):
				Nested(BranchChain.hasElse(node) ? null : BranchChain.condOf(node));
			case _: Outside;
		}
	}

	/** The fallback `loop` iterates, `condition` the one it stands right under in a comprehension; null when it iterates none. */
	private static function fallbackOf(
		loop: QueryNode, condition: Null<QueryNode>, regions: () -> Array<LexRegion>, s: Seams, elseEnds: Array<Int>
	): Null<Fallback> {
		final iterable: Null<QueryNode> = NominalTypes.iterationIterable(loop, s.binderKinds);
		final value: Null<QueryNode> = iterable == null ? null : guardedValue(iterable, s);
		final span: Null<Span> = iterable?.span;
		final loopSpan: Null<Span> = loop.span;
		return iterable == null || value == null || span == null || loopSpan == null ? null : {
			host: loop,
			coalesce: iterable,
			value: value,
			condition: condition,
			call: null,
			answer: null,
			refusal: elseEnds.contains(loopSpan.to) ? DANGLING_ELSE : valueRefusal(value, span, regions, s)
		};
	}

	/**
	 * The fallback a call of a listed method takes, as its parenthesized receiver (`(value ?? []).method(…)`) or as the
	 * first argument of a call naming the module (`Module.method(value ?? [], …)`); that the method is the module's is
	 * proven later, by `bound`.
	 */
	private static function callFallbackOf(call: QueryNode, regions: () -> Array<LexRegion>, s: Seams): Null<Fallback> {
		final callee: Null<QueryNode> = call.children.length == 0 ? null : call.children[0];
		final method: Null<String> = callee?.name;
		if (callee == null || method == null || callee.kind != s.fieldAccessKind || callee.children.length != 1) return null;
		final owner: QueryNode = callee.children[0];
		if (owner.kind == s.parenKind && owner.children.length == 1)
			return callFallback(call, owner.children[0], method, owner, null, regions, s);
		final module: Null<String> = owner.kind == s.identKind ? owner.name : null;
		final argument: Null<QueryNode> = call.children.length < 2 ? null : call.children[1];
		return module == null || argument == null || s.answers[module]?.exists(method) != true
			? null : callFallback(call, argument, method, argument, module, regions, s);
	}

	/**
	 * The fallback `coalesce` makes of the call of `method`, handed to it as `slot`, the call naming `module` (null: a
	 * `using` brings the method); null when `coalesce` is no `value ?? []`.
	 */
	private static function callFallback(
		call: QueryNode, coalesce: QueryNode, method: String, slot: QueryNode, module: Null<String>, regions: () -> Array<LexRegion>,
		s: Seams
	): Null<Fallback> {
		final value: Null<QueryNode> = guardedValue(coalesce, s);
		final span: Null<Span> = slot.span;
		return value == null || span == null ? null : {
			host: call,
			coalesce: coalesce,
			value: value,
			condition: null,
			call: { method: method, slot: slot, module: module },
			answer: null,
			refusal: valueRefusal(value, span, regions, s)
		};
	}

	/** The value a `value ?? []` node guards, its fallback the empty array literal; null for any other node. */
	private static function guardedValue(node: QueryNode, s: Seams): Null<QueryNode> {
		if (node.kind != s.coalesceKind || node.children.length != 2) return null;
		final fallback: QueryNode = node.children[1];
		return fallback.kind != s.arrayKind || fallback.children.length != 0 ? null : node.children[0];
	}

	/**
	 * Why a guard reading `value` twice cannot stand in for its fallback, as far as the syntax shows (null: it can), the
	 * same for a loop and a call; `span` is the source the rewrite drops, where a comment would be lost.
	 */
	private static function valueRefusal(value: QueryNode, span: Span, regions: () -> Array<LexRegion>, s: Seams): Null<String> {
		final indexKind: Null<String> = s.indexKind;
		final safeAccessKind: Null<String> = s.safeAccessKind;
		return if (s.unsafeKinds.exists(k -> MemberKinds.subtreeContainsKind(value, k)))
			EVALUATED_TWICE;
		else if (indexKind != null && MemberKinds.subtreeContainsKind(value, indexKind))
			INDEX_READ;
		else if (safeAccessKind != null && MemberKinds.subtreeContainsKind(value, safeAccessKind))
			SAFE_NAV_READ;
		else if (LexicalRegions.commentIntersects(span.from, span.to, regions()))
			COMMENTED;
		else
			null;
	}

	private static function seamsOf(shape: RefShape): Null<Seams> {
		final forKind: Null<String> = shape.forStmtKind;
		final coalesceKind: Null<String> = shape.nullCoalesceKind;
		final arrayKind: Null<String> = shape.arrayLiteralKind;
		final emptyTypes: Null<Array<String>> = shape.emptyLiteralTypes;
		return forKind == null || coalesceKind == null || arrayKind == null || emptyTypes == null ? null : {
			forKind: forKind,
			iterationKinds: shape.iterationBindingKinds ?? [],
			coalesceKind: coalesceKind,
			arrayKind: arrayKind,
			emptyTypes: emptyTypes,
			ifKinds: shape.ifStatementKinds ?? [],
			ifExpressionKinds: shape.ifExpressionKinds ?? [],
			indexKind: shape.indexAccessKind,
			safeAccessKind: shape.nullSafeAccessKind,
			binderKinds: shape.iterationValueBinderKinds ?? [],
			unsafeKinds: CheckScan.mutationKinds(shape),
			callKind: shape.callKind,
			fieldAccessKind: shape.fieldAccessKind,
			parenKind: shape.parenKind,
			identKind: shape.identKind,
			answers: shape.execution?.emptyReceiverAnswers ?? []
		};
	}

}
