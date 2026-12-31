package anyparse.check.common.loops;

import anyparse.check.common.control.BranchChain;
import anyparse.check.common.control.CollapsibleIf;
import anyparse.check.common.loops.PreferComprehension.ComprehensionAcc;
import anyparse.check.common.loops.PreferComprehension.ComprehensionCtx;
import anyparse.check.common.loops.PreferComprehension.ComprehensionSeams;
import anyparse.check.common.loops.PreferComprehension.MapTypes;
import anyparse.check.scan.AssignmentTreeHoist;
import anyparse.check.scan.NegationScan;
import anyparse.query.CasePatterns;
import anyparse.query.Constructs;
import anyparse.query.CtorFieldFold;
import anyparse.query.LexicalRegions;
import anyparse.query.NodeShape;
import anyparse.query.OccurrenceScan;
import anyparse.query.SourceText;
import anyparse.query.TypeSyntax.TypeSyntaxReader;

private typedef KeptStep = { var text: String; var terminated: Bool; }

private typedef KeyedWrite = { var key: QueryNode; var value: QueryNode; }

/** A piece of a copied `switch` and what stands in its place; `isElement` when that is a pushed value. */
typedef ArmEdit = { final span: Span; final by: Built; final ?isElement: Bool; }

/** What an arm of a `switch` holds: its statements, and where the body stands, an empty span at its end when there is none. */
typedef ArmBody = { final at: Span; final stmts: Array<QueryNode>; }

/** What reading and rewriting the arms of a `switch` body needs of a grammar. */
typedef ArmSeams = { final tree: TreeSeams; final switchKinds: Array<String>; final build: Constructs; }

/**
 * The loop shapes `prefer-comprehension` folds beyond a push-only loop, kept beside the rule so
 * its own type stays within budget. Each builds the same collection a push loop does and reuses the
 * rule's transcription, comment hoisting and self-reference gate.
 *
 * A SEQUENTIAL INDEX FILL `for (j in 0...n) a[j] = v;` into the still-EMPTY `a` appends at every step:
 * the write at step `k` lands at `a.length == k`. A NESTED BUILD body `final inner = []; <fill>;
 * a.push(inner);` builds one inner array per outer step and pushes it, which `[for (…) [<fill>]]` does
 * in the same order.
 *
 * A MAP FILL `for (x in xs) m[k] = v;` into a still-empty `m` declared `Map<K, V>` is `[for (x in xs) k => v]`:
 * the loop and the comprehension both evaluate the key, then the value, and the later pair for a repeated
 * key wins in both, so no repeated-key case needs declining. Only the plain `for` and else-less `if`
 * layers reach the write, and a pair operand the typing cannot show to have the declared key or value
 * type is ascribed with it.
 */
@:nullSafety(Strict) @:access(anyparse.check.common.loops.PreferComprehension) final class ComprehensionFills {

	/** A nested build body is exactly [inner declaration, fill loop, outer push]. */
	private static inline final NESTED_BODY_LENGTH: Int = 3;

	private static inline final MAP_ARITY: Int = 2;
	private static final ARROW: String = ' => ';

	/** The type name whose index write appends — the one container an index fill is admitted for. */
	private static final ARRAY_HEAD: String = 'Array';

	/** The type name whose keyed write `m[k] = v` a comprehension reproduces as `k => v`, and its key and value arity. */
	private static final MAP_HEAD: String = 'Map';

	/**
	 * The comprehension text of the whole loop `loop` building `name`, declared with `annotation`: an index
	 * fill when the binding indexes like an ARRAY (`indexesLikeArray`), else the push-loop transcription —
	 * whose terminal is the keyed write `m[k] = v` instead of a push when the binding is a `Map`.
	 */
	public static function loopText(
		loop: QueryNode, name: String, annotation: Null<String>, ctx: ComprehensionCtx, acc: ComprehensionAcc
	): Null<String> {
		acc.keyed = mapTypesOf(annotation, ctx.seams.typeSyntax);
		final fill: Null<String> = indexesLikeArray(annotation, ctx.seams.typeSyntax) ? indexFill(loop, name, ctx, acc) : null;
		return fill ?? PreferComprehension.buildInner(loop, name, ctx, acc);
	}

	/**
	 * The comprehension text of a SEQUENTIAL INDEX FILL — `for (j in 0...n) arr[j] = v;`, the body bare or
	 * a one-statement block — or null when `node` is not exactly that. The header transfers verbatim,
	 * binder included: `unused-loop-binder` blanks an unread `j` on the next pass, which is the fixed
	 * point, rather than this rule second-guessing it.
	 *
	 * Only as the WHOLE loop of a match (`loopText` is asked for nothing else): under an outer loop or an
	 * `if` guard the same writes would overwrite or skip slots rather than append. The start must be the
	 * literal `0`, the target exactly `name[binder]`, and a key-value loop refuses. The value and the bound
	 * go through the self-reference gate like any element — `arr[j] = arr.length` reads the array being
	 * filled. The binder needs no write gate: Haxe rejects a write to a loop variable.
	 */
	public static function indexFill(node: QueryNode, name: String, ctx: ComprehensionCtx, acc: ComprehensionAcc): Null<String> {
		final s: ComprehensionSeams = ctx.seams;
		final binder: Null<String> = node.name;
		final intervalKind: Null<String> = s.intervalKind;
		if (node.kind != s.forStmtKind || !LoopScan.hasForShape(node.children) || binder == null) return null;
		if (intervalKind == null) return null;
		final range: QueryNode = LoopScan.forHead(node.children);
		final body: QueryNode = LoopScan.forBody(node.children);
		if (range.kind != intervalKind || !NodeShape.hasBinaryShape(range) || !isZeroLiteral(range.children[0], ctx)) return null;
		final braced: Bool = body.kind == s.blockStmtKind;
		if (braced && body.children.length != 1) return null;
		final stmt: QueryNode = braced ? body.children[0] : body;
		final value: Null<QueryNode> = indexWriteValue(stmt, name, binder, s);
		final nodeSpan: Null<Span> = node.span;
		final bodySpan: Null<Span> = body.span;
		final stmtSpan: Null<Span> = stmt.span;
		final valueSpan: Null<Span> = value?.span;
		if (value == null || nodeSpan == null || bodySpan == null || stmtSpan == null || valueSpan == null) return null;
		final header: Null<String> = PreferComprehension.transcribeHeader(nodeSpan.from, bodySpan.from, ctx);
		if (header == null) return null;
		if (braced) PreferComprehension.hoistGapComments([stmt], bodySpan, ctx, acc);
		PreferComprehension.hoistCommentsIn(new Span(stmtSpan.from, valueSpan.from), ctx, acc);
		PreferComprehension.hoistCommentsIn(new Span(valueSpan.to, stmtSpan.to), ctx, acc);
		acc.checks.push(range);
		acc.checks.push(value);
		return '$header ${ctx.source.substring(valueSpan.from, valueSpan.to)}';
	}

	/**
	 * The produced element of a NESTED BUILD body — `final inner = []; <fill loop>; name.push(inner);` —
	 * as `[<inner comprehension>]`, or null when `kids` is not exactly that. The fill loop is judged by
	 * the rule's own recogniser (`loopText`), with `inner` as the accumulated name; its self-reference
	 * gate runs on `inner` here, and its checks then join the outer one, so neither array may be read in
	 * the other's element, bound or guard. `inner` appears nowhere else by construction: the three
	 * statements are the whole body, the fill loop admits it only as a push receiver or a write target,
	 * and the push argument is exactly its name.
	 */
	public static function nestedBuild(kids: Array<QueryNode>, name: String, ctx: ComprehensionCtx, acc: ComprehensionAcc): Null<String> {
		final s: ComprehensionSeams = ctx.seams;
		if (kids.length != NESTED_BODY_LENGTH || !PreferComprehension.isEmptyArrayLocal(kids[0], ctx)) return null;
		final decl: QueryNode = kids[0];
		final fill: QueryNode = kids[1];
		final innerName: Null<String> = decl.name;
		final declSpan: Null<Span> = decl.span;
		final initSpan: Null<Span> = decl.children[0].span;
		final pushed: Null<QueryNode> = PreferComprehension.pushCallArgument(kids[2], name, s);
		if (innerName == null || declSpan == null || initSpan == null) return null;
		if (LexicalRegions.commentIntersects(declSpan.from, declSpan.to, ctx.regions)) return null;
		if (pushed == null || pushed.kind != s.identKind || pushed.name != innerName) return null;
		if (!PreferComprehension.isLoop(fill, s)) return null;
		final annotation: Null<String> = CtorFieldFold.declaredTypeAnnotation(ctx.source, decl);
		final innerAcc: ComprehensionAcc = {
			checks: [],
			hoisted: [],
			keyed: null,
			pairHoles: [],
			pairLength: 0,
			elementType: annotation == null ? null : NominalTypes.elementTypeSourceOf(annotation, s.elementTypeParams, [], s.typeSyntax)
		};
		final text: Null<String> = loopText(fill, innerName, annotation, ctx, innerAcc);
		if (innerAcc.keyed != null) return null;
		if (text == null || innerAcc.checks.exists(cn -> PreferComprehension.referencesName(cn, innerName, s))) return null;
		if (PreferComprehension.pushArgument(kids[2], name, ctx, acc) == null) return null;
		for (c in innerAcc.checks) acc.checks.push(c);
		for (h in innerAcc.hoisted) acc.hoisted.push(h);
		return innerElement(text, annotation, acc.elementType);
	}

	/**
	 * The produced element of a KEPT-STATEMENT body — locals and `if (c) continue;` guards ahead of a final
	 * `name.push(e)`, `if (c) name.push(e);` or `switch` (`switchText`) — as a block `{ final y = f(x); if (y != null) y; }`,
	 * or null when `kids` is anything else. The one answer to "which loop bodies may keep their own statements inside a
	 * comprehension": the chain form inlines single-use locals first, so this arm sees what the chain refuses (a local read
	 * twice, a guard, a conditional push, a `switch`).
	 *
	 * Statements keep their order and their evaluation, so the body is admitted only when every statement ahead of the
	 * ending is a single-assignment local with one initializer (a `var`, a list, a missing initializer refuse) or a bare
	 * else-less `if` whose branch is exactly `continue` — nothing else can run between the locals and the
	 * element. A guard becomes the negated `if` around the rest, braced when a local follows it. The locals'
	 * initializers and the conditions join the self-reference gate like any element, and a local named
	 * after the array, or a comment inside a kept statement, refuses.
	 */
	public static function keptBlock(
		kids: Array<QueryNode>, name: String, ctx: ComprehensionCtx, acc: ComprehensionAcc, lead: Span
	): Null<String> {
		final s: ComprehensionSeams = ctx.seams;
		final last: Int = kids.length - 1;
		final checks: Array<QueryNode> = [];
		final texts: Array<String> = [];
		for (i in 0...last) {
			final text: Null<String> = keptStatementText(kids[i], name, ctx, checks);
			if (text == null) return null;
			texts.push(text);
		}
		final ending: String = keptEndingText(kids[last], name, ctx, acc) ?? return null;
		for (c in checks) acc.checks.push(c);
		var steps: Array<KeptStep> = [{ text: ending, terminated: false }];
		var i: Int = last;
		while (i-- > 0) steps = isGuard(kids[i], s) ? [guardStep(texts[i], steps)] : [{ text: texts[i], terminated: true }].concat(steps);
		if (steps.length == 1) {
			PreferComprehension.hoistCommentsIn(lead, ctx, acc);
			return steps[0].text;
		}
		final led: Array<String> = PreferComprehension.commentsIn(lead, ctx).map(tok -> ctx.source.substring(tok.from, tok.to));
		return led.length == 0 ? '{ ${renderSteps(steps)} }' : '{\n${led.join('\n')}\n${renderSteps(steps)} }';
	}

	/**
	 * The MAP FILL element `k => v` of a terminal statement `name[k] = v`, or null when `stmt` is anything
	 * else (a compound write, another receiver). The pair gets the push terminal's treatment: comments outside the key
	 * and value are hoisted and both join the self-reference gate. Each operand is ascribed with the declared key or
	 * value type unless the typing proves it already has that type exactly: a map comprehension takes its pair type
	 * from the pair and is invariant against the declared `Map<K, V>`, so an `Int` value for a `Float` map or a
	 * null-narrowed key for a `String` key would stop compiling where `m[k] = v` did not. The operands are holes for
	 * `ParenGuard`, since `c ? a : b => v` and `cast x => v` do not parse.
	 */
	public static function keyedPair(stmt: QueryNode, name: String, ctx: ComprehensionCtx, acc: ComprehensionAcc): Null<String> {
		final write: Null<KeyedWrite> = keyedWrite(stmt, name, ctx.seams);
		final stmtSpan: Null<Span> = stmt.span;
		final keySpan: Null<Span> = write?.key.span;
		final valueSpan: Null<Span> = write?.value.span;
		final types: Null<MapTypes> = acc.keyed;
		if (write == null || stmtSpan == null || keySpan == null || valueSpan == null || types == null) return null;
		if (!isExactly(write.key, types.key, ctx) || !isExactly(write.value, types.value, ctx)) return null;
		PreferComprehension.hoistCommentsIn(new Span(stmtSpan.from, keySpan.from), ctx, acc);
		PreferComprehension.hoistCommentsIn(new Span(keySpan.to, valueSpan.from), ctx, acc);
		PreferComprehension.hoistCommentsIn(new Span(valueSpan.to, stmtSpan.to), ctx, acc);
		acc.checks.push(write.key);
		acc.checks.push(write.value);
		final key: String = ctx.source.substring(keySpan.from, keySpan.to);
		final value: String = ctx.source.substring(valueSpan.from, valueSpan.to);
		final pair: String = '$key => $value';
		acc.pairHoles = [new Span(0, key.length), new Span(key.length + ARROW.length, pair.length)];
		acc.pairLength = pair.length;
		return pair;
	}

	/**
	 * The character ranges of the pair operands inside the replacement `text` of a keyed match, which
	 * `ParenGuard` may wrap: the pair is the last thing `text` holds ahead of the closing `]`.
	 */
	public static function keyHoles(text: String, acc: ComprehensionAcc): Array<Span> {
		final from: Int = text.length - 1 - acc.pairLength;
		return acc.pairHoles.map(h -> new Span(from + h.from, from + h.to));
	}

	/** The seams `switchText` needs, or null when the grammar names no `switch`, no arm kinds, or builds no code. */
	public static function readArmSeams(plugin: GrammarPlugin): Null<ArmSeams> {
		final tree: Null<TreeSeams> = AssignmentTreeHoist.readTreeSeams(plugin.refShape());
		final switchKinds: Null<Array<String>> = tree?.switchKinds;
		final build: Null<Constructs> = plugin.constructs();
		return tree == null || switchKinds == null || build == null ? null : { tree: tree, switchKinds: switchKinds, build: build };
	}

	/**
	 * The produced element of a body that is the `switch` `node`: the switch itself, copied, with each arm's `name.push(e);` left
	 * as its value `e;`, each `if (c) name.push(e);` ending given an `else continue`, and each arm that does nothing made a
	 * `continue`; null when an arm holds anything else. The one answer to "when is a switch over the loop's element an array
	 * element".
	 *
	 * An arm may keep the statements `keptBlock` keeps ahead of its ending, and may end in another `switch` read the same way. Each
	 * switch needs a catch-all arm: as a value it must be exhaustive, which the statement it replaces need not be. An arm header
	 * mentioning `name` refuses, whether it reads the array or binds a name that hides it. More than one pushing arm needs the
	 * array's element type declared.
	 */
	public static function switchText(
		node: QueryNode, name: String, arms: ArmSeams, ctx: ComprehensionCtx, acc: ComprehensionAcc
	): Null<String> {
		final span: Null<Span> = node.span;
		final edits: Array<ArmEdit> = switchEdits(node, name, arms, ctx, acc) ?? return null;
		if (span == null || !edits.exists(e -> e.isElement == true)) return null;
		// The first push types an unannotated array and converts the later values to that type; the arms of a value unify unaided.
		if (acc.elementType == null && edits.count(e -> e.isElement == true) > 1) return null;
		return rewritten(span, edits, Statement, arms, ctx)?.text;
	}

	/** The `switch` at `span` as a construct of `kind`, each of `edits`, given in source order, standing where its span was. */
	public static function rewritten(
		span: Span, edits: Array<ArmEdit>, kind: ConstructKind, arms: ArmSeams, ctx: ComprehensionCtx
	): Null<Built> {
		var built: Null<Built> = arms.build.copied(ctx.source, span, kind);
		// Arms are read in source order, so from the last edit to the first each offset still holds when it is replaced.
		edits.reverse();
		for (e in edits) {
			final part: Span = new Span(e.span.from - span.from, e.span.to - span.from);
			built = built == null ? null : arms.build.substituted(built.text, new Span(0, built.text.length), part, e.by, kind);
		}
		return built;
	}

	/**
	 * The body of one arm of a `switch`, read through its braces, or null when `branch` is no plain arm (a conditional region),
	 * its header mentions `name`, or it does nothing and a comment inside its braces says why.
	 */
	public static function armBody(branch: QueryNode, name: String, arms: ArmSeams, ctx: ComprehensionCtx): Null<ArmBody> {
		final span: Null<Span> = branch.span;
		if (span == null || (branch.kind != arms.tree.caseBranchKind && branch.kind != arms.tree.defaultBranchKind)) return null;
		final body: Array<QueryNode> = branch.children.slice(CasePatterns.bodyStart(branch, ctx.shape));
		final bodySpan: Null<Span> = body.length == 0 ? new Span(span.to, span.to) : body[0].span;
		if (bodySpan == null || OccurrenceScan.referencedInRange(ctx.source, name, span.from, bodySpan.from, [])) return null;
		final stmts: Array<QueryNode> = body.length == 1 && body[0].kind == ctx.seams.blockStmtKind ? body[0].children : body;
		final at: Span = bodySpan;
		return stmts.length == 0 && LexicalRegions.commentIntersects(at.from, at.to, ctx.regions) ? null : { at: at, stmts: stmts };
	}

	/**
	 * Whether `name[j] = v` on a binding declared with `annotation` is a plain ARRAY write: no annotation
	 * (the `[]` initializer types the binding as an array) or one whose head is `Array`. A `Map` annotation
	 * turns the fold into a compile error, and an abstract `@:from` an array with an `@:arrayAccess` setter
	 * runs code on every write that a comprehension would never call — both are refused rather than judged.
	 */
	private static function indexesLikeArray(annotation: Null<String>, typeSyntax: TypeSyntaxReader): Bool {
		if (annotation == null) return true;
		return switch typeSyntax(annotation)?.shape {
			case Nominal(ARRAY_HEAD, args): args.length > 0;
			case _: false;
		};
	}

	/**
	 * `[text]`, ascribed with the inner declaration's `annotation` unless the outer array's element type
	 * `outer` textually restates it — the rule the chain links follow, for the same reason: the annotation
	 * can be what types the elements.
	 */
	private static function innerElement(text: String, annotation: Null<String>, outer: Null<String>): String {
		final restated: Bool = annotation == null
			|| (outer != null && SourceText.withoutSpace(outer) == SourceText.withoutSpace(annotation));
		return restated ? '[$text]' : '([$text] : $annotation)';
	}

	/** Whether `node` is the integer literal `0`, read off its source text. */
	private static function isZeroLiteral(node: QueryNode, ctx: ComprehensionCtx): Bool {
		final span: Null<Span> = node.span;
		return span != null && ctx.source.substring(span.from, span.to).trim() == '0';
	}

	/** The value `v` of an expression statement `name[binder] = v`, or null when `stmt` is not exactly that. */
	private static function indexWriteValue(stmt: QueryNode, name: String, binder: String, s: ComprehensionSeams): Null<QueryNode> {
		final write: Null<KeyedWrite> = keyedWrite(stmt, name, s);
		final index: Null<QueryNode> = write?.key;
		return write != null && index != null && index.kind == s.identKind && index.name == binder ? write.value : null;
	}

	/** The source text of one kept statement — a local verbatim, a guard as its NEGATED condition — or null when it is neither. */
	private static function keptStatementText(
		stmt: QueryNode, name: String, ctx: ComprehensionCtx, checks: Array<QueryNode>
	): Null<String> {
		final s: ComprehensionSeams = ctx.seams;
		final stmtSpan: Null<Span> = stmt.span;
		if (stmtSpan == null || LexicalRegions.commentIntersects(stmtSpan.from, stmtSpan.to, ctx.regions)) return null;
		if (isGuard(stmt, s)) {
			final cond: QueryNode = BranchChain.condOf(stmt);
			checks.push(cond);
			return NegationScan.negateConditionText(cond, ctx.source, s.negation, s.support, null, null, ctx.regions);
		}
		if (!s.localDeclKinds.contains(stmt.kind) || s.mutableDeclKinds.contains(stmt.kind)) return null;
		if (s.continuationKinds.contains(stmt.kind) || stmt.children.length != 1 || stmt.name == name) return null;
		checks.push(stmt.children[0]);
		return ctx.source.substring(stmtSpan.from, stmtSpan.to);
	}

	/** Whether `stmt` is a bare else-less `if (c) continue;` — what a comprehension expresses by skipping the element. */
	private static function isGuard(stmt: QueryNode, s: ComprehensionSeams): Bool {
		final continueKind: Null<String> = s.continueKind;
		return continueKind != null && LoopScan.isIfContinue(stmt, s.ifKinds, s.blockStmtKind, continueKind);
	}

	/** The guard `if (negated) <rest>` over the statements that follow it: braced when more than one, bare when exactly one. */
	private static function guardStep(negated: String, rest: Array<KeptStep>): KeptStep {
		return rest.length == 1
			? { text: 'if ($negated) ${rest[0].text}', terminated: rest[0].terminated }
			: { text: 'if ($negated) { ${renderSteps(rest)} }', terminated: true };
	}

	private static function renderSteps(steps: Array<KeptStep>): String {
		return steps.map(st -> st.terminated ? st.text : '${st.text};').join(' ');
	}

	/** The key and value of an expression statement `name[k] = v` (plain `=` only), or null when `stmt` is not exactly that. */
	private static function keyedWrite(stmt: QueryNode, name: String, s: ComprehensionSeams): Null<KeyedWrite> {
		final assign: Null<QueryNode> = NodeShape.assignmentOf(stmt, s.exprStmtKind, s.assignKind);
		if (assign == null) return null;
		final target: QueryNode = assign.children[0];
		if (target.kind != s.indexAccessKind || !NodeShape.hasBinaryShape(target)) return null;
		final receiver: QueryNode = target.children[0];
		return receiver.kind == s.identKind && receiver.name == name ? { key: target.children[1], value: assign.children[1] } : null;
	}

	/** The key and value types of a two-argument `Map` `annotation`: the one declared type a keyed write `m[k] = v` folds into `k => v`. */
	private static function mapTypesOf(annotation: Null<String>, typeSyntax: TypeSyntaxReader): Null<MapTypes> {
		if (annotation == null) return null;
		final written: Null<Array<String>> = switch typeSyntax(annotation)?.shape {
			case Nominal(MAP_HEAD, args) if (args.length == MAP_ARITY): NominalTypes.typeArgumentSourcesOf(annotation, typeSyntax);
			case _: null;
		};
		return written == null || written.length != MAP_ARITY ? null : { key: written[0], value: written[1] };
	}

	/**
	 * A map comprehension is invariant against `Map<K, V>`: an operand folds only when the typing proves it exactly that type.
	 */
	private static function isExactly(node: QueryNode, expected: String, ctx: ComprehensionCtx): Bool {
		final known: Null<String> = ctx.typeOf(node);
		return known != null && SourceText.withoutSpace(known) == SourceText.withoutSpace(expected);
	}

	/**
	 * The text a kept-statement body ends in: the element `e` of a final `name.push(e)`, or `if (c) e` of an else-less
	 * `if (c) name.push(e);`, a `switch` as `switchText` makes it a value, or null when `stmt` is none of them. The condition
	 * stays where it ran, so no local ahead of it
	 * crosses the guard; like any kept statement, an `if` with a comment inside refuses.
	 */
	private static function keptEndingText(stmt: QueryNode, name: String, ctx: ComprehensionCtx, acc: ComprehensionAcc): Null<String> {
		final s: ComprehensionSeams = ctx.seams;
		if (s.arms?.switchKinds.contains(stmt.kind) == true) return PreferComprehension.buildInner(stmt, name, ctx, acc);
		final conditional: Bool = s.ifKinds.contains(stmt.kind);
		final span: Null<Span> = stmt.span;
		if (span == null || (conditional && LexicalRegions.commentIntersects(span.from, span.to, ctx.regions))) return null;
		final push: QueryNode = conditional ? CollapsibleIf.unwrapBlock(BranchChain.thenOf(stmt), s.blockStmtKind) : stmt;
		return PreferComprehension.pushCallArgument(push, name, s) == null ? null : PreferComprehension.buildInner(stmt, name, ctx, acc);
	}

	/** The edits making the statement `switch` `node` a value, in source order, or null when `switchText` refuses it. */
	private static function switchEdits(
		node: QueryNode, name: String, arms: ArmSeams, ctx: ComprehensionCtx, acc: ComprehensionAcc
	): Null<Array<ArmEdit>> {
		final branches: Array<QueryNode> = node.children.slice(1);
		if (!branches.exists(b -> AssignmentTreeHoist.isDefaultArm(b, arms.tree))) return null;
		acc.checks.push(node.children[0]);
		return [ for (branch in branches) for (e in armEdits(branch, name, arms, ctx, acc) ?? return null) e ];
	}

	/** The edits making one arm of a `switch` a value, or null when it is no arm of the shape `switchText` states. */
	private static function armEdits(
		branch: QueryNode, name: String, arms: ArmSeams, ctx: ComprehensionCtx, acc: ComprehensionAcc
	): Null<Array<ArmEdit>> {
		final body: ArmBody = armBody(branch, name, arms, ctx) ?? return null;
		final stmts: Array<QueryNode> = body.stmts;
		if (stmts.length == 0) {
			final next: Null<Built> = arms.build.continuing();
			return next == null ? null : soleEdit(body.at, next, false);
		}
		final last: Int = stmts.length - 1;
		return stmts.slice(0, last).foreach(stmt -> keptStatementText(stmt, name, ctx, acc.checks) != null)
			? armEndingEdits(stmts[last], name, arms, ctx, acc) : null;
	}

	/** The edits making the last statement of an arm its value: a push, an else-less `if` around exactly one, or a `switch`. */
	private static function armEndingEdits(
		stmt: QueryNode, name: String, arms: ArmSeams, ctx: ComprehensionCtx, acc: ComprehensionAcc
	): Null<Array<ArmEdit>> {
		final s: ComprehensionSeams = ctx.seams;
		if (arms.switchKinds.contains(stmt.kind)) return switchEdits(stmt, name, arms, ctx, acc);
		final conditional: Bool = s.ifKinds.contains(stmt.kind);
		if (conditional && BranchChain.hasElse(stmt)) return null;
		final push: QueryNode = conditional ? CollapsibleIf.unwrapBlock(BranchChain.thenOf(stmt), s.blockStmtKind) : stmt;
		final pushed: Null<QueryNode> = PreferComprehension.pushCallArgument(push, name, s);
		final span: Null<Span> = stmt.span;
		final callSpan: Null<Span> = pushed == null ? null : push.children[0].span;
		final valueSpan: Null<Span> = pushed?.span;
		if (pushed == null || span == null || callSpan == null || valueSpan == null) return null;
		// The value keeps the comments inside it; one beside it has no place left to stand.
		if (LexicalRegions.commentIntersects(span.from, valueSpan.from, ctx.regions)) return null;
		if (LexicalRegions.commentIntersects(valueSpan.to, span.to, ctx.regions)) return null;
		acc.checks.push(pushed);
		final value: Null<Built> = arms.build.copied(ctx.source, valueSpan, Expression);
		final yielded: Null<Built> = value == null ? null : arms.build.evaluating(value);
		// Null for a value that reads as something else where a statement stands, as an empty structure reads as an empty block.
		if (value == null || yielded == null) return null;
		if (!conditional) return soleEdit(callSpan, value, true);
		final by: Null<Built> = orContinue(BranchChain.condOf(stmt), yielded, arms, ctx, acc);
		return by == null ? null : soleEdit(span, by, true);
	}

	/** The statement running `yielded`, a value's statement, where `cond` holds and going on to the next element where it does not. */
	private static function orContinue(
		cond: QueryNode, yielded: Built, arms: ArmSeams, ctx: ComprehensionCtx, acc: ComprehensionAcc
	): Null<Built> {
		acc.checks.push(cond);
		final condSpan: Null<Span> = cond.span;
		final condition: Null<Built> = condSpan == null ? null : arms.build.copied(ctx.source, condSpan, Expression);
		final next: Null<Built> = arms.build.continuing();
		return condition == null || next == null ? null : arms.build.alternative(condition, yielded, next);
	}

	private static function soleEdit(span: Span, by: Built, isElement: Bool): Array<ArmEdit> {
		return [{ span: span, by: by, isElement: isElement }];
	}

}
