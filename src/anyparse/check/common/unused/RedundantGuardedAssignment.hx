package anyparse.check.common.unused;

import anyparse.check.common.control.BranchChain;
import anyparse.check.scan.NumericLiteral;
import anyparse.check.scan.OperatorSelection;
import anyparse.check.scan.PlainReadProof;
import anyparse.check.scan.ReceiverShadow;
import anyparse.query.ControlFlow.ControlFlowSupport;
import anyparse.query.NominalTypes;
import anyparse.query.SourceComments;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoProvider;

/** The `RefShape` vocabulary `RedundantGuardedAssignment` reads. */
private typedef Seams = {
	final shape: RefShape;
	final ifKinds: Array<String>;
	final eqKind: String;
	final assignKind: String;
	final exprStmtKind: String;
	final blockStmtKind: String;
	final opaqueKinds: Array<String>;
	final numericKinds: Array<String>;
};

/** One file's proofs: which stores run no accessor, which reads run no getter, which `==` is the built-in one. */
private typedef Ctx = {
	final source: String;
	final seams: Seams;
	final blockKinds: Array<String>;
	final comments: Array<{ from: Int, to: Int, isLine: Bool }>;
	final stores: QueryNode -> Bool;
	final reads: QueryNode -> Bool;
	final builtin: QueryNode -> Bool;
	final loose: QueryNode -> Bool;
};

/** A guarded store: the `if` or `else if` link it is, and the deletion that drops it (null = report-only). */
private typedef Match = { var span: Span; var edit: Null<FixEdit>; };

/**
 * Flags an assignment that stores the value its own guard has just compared equal: `if (x == C) x = C;`, and the
 * `else if (x == C) x = C;` link that ends a chain. The store is the whole then-branch (bare, or the one statement of a
 * block), so nothing runs between the comparison and it; `C` is the same literal value or the same plainly read name
 * on both sides (`PlainReadProof.prover`), `x` a local, parameter or own field whose store and read run no accessor
 * (`PlainReadProof.storeProver`), and the `==` is the built-in one (`OperatorSelection`) between operands none of which
 * has the grammar's raw dynamic type (`RefShape.rawDynamicTypeName`): that `==` is the target's loose equality, so
 * `"0"` can compare equal to `0` and the store would change the value. The store is then a no-op, and so is the guard:
 * it reads two plain values. The sign of zero is no criterion. `Warning`.
 *
 * A link followed by an `else` is not flagged: dropping it would send the equal case into that `else`.
 *
 * ## Autofix
 *
 * The chain's last link is deleted with its `else`, from the end of the branch before it; a head `if` is deleted whole
 * where it stands in a block (`ControlFlowSupport.blockKinds`), so no loop or `if` is left without a body. A comment
 * inside the deleted text keeps the finding report-only.
 *
 * ## Grammar-agnostic
 *
 * Kinds come from `RefShape` (`ifStatementKinds`, `eqKind`, `assignKind`, `exprStatementKind`, `blockStmtKind`, the
 * literal kinds); any unset makes the check a no-op.
 */
@:nullSafety(Strict)
final class RedundantGuardedAssignment extends RuleBase {

	private static inline final RULE_ID: String = 'redundant-guarded-assignment';
	private static final MESSAGE: String = 'this assignment stores the value its guard has just compared equal: it is a no-op';

	public function new() {
		super(
			RULE_ID, 'an if or a last else-if link whose whole branch stores the value its guard compared equal: if (x == C) x = C;',
			RuleCategory.Unused
		);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final symbols: () -> Null<SymbolIndex> = IndexScope.lazySymbolIndex(files, plugin);
		final selection: Null<OperatorSelection> = OperatorSelection.of(plugin, files);
		return RunScan.collectWith(files, plugin, readSeams(plugin), (entry, tree, seams, violations) -> {
			for (m in scan(tree, entry.source, plugin, entry.file, seams, symbols, selection)) violations.push({
				file: entry.file,
				span: m.span,
				rule: RULE_ID,
				severity: Severity.Warning,
				message: MESSAGE
			});
		});
	}

	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return RunScan.matchedEdits(plugin, source, readSeams(plugin), violations, index, (tree, seams, symbols, file) -> {
			final selection: Null<OperatorSelection> = OperatorSelection.of(plugin, [{ file: file, source: source }], index);
			return scan(tree, source, plugin, file, seams, symbols, selection);
		}, m -> {
			final edit: Null<FixEdit> = m.edit;
			return edit == null ? [] : [edit];
		});
	}

	private static function readSeams(plugin: GrammarPlugin): Null<Seams> {
		final shape: RefShape = plugin.refShape();
		final ifKinds: Array<String> = shape.ifStatementKinds ?? [];
		final eqKind: Null<String> = shape.eqKind;
		final assignKind: Null<String> = shape.assignKind;
		final exprStmtKind: Null<String> = shape.exprStatementKind;
		final blockStmtKind: Null<String> = shape.blockStmtKind;
		return ifKinds.length == 0 || eqKind == null || assignKind == null || exprStmtKind == null || blockStmtKind == null ? null : {
			shape: shape,
			ifKinds: ifKinds,
			eqKind: eqKind,
			assignKind: assignKind,
			exprStmtKind: exprStmtKind,
			blockStmtKind: blockStmtKind,
			opaqueKinds: shape.opaqueKinds ?? [],
			numericKinds: shape.numericLiteralKinds ?? []
		};
	}

	private static function scan(
		tree: QueryNode, source: String, plugin: GrammarPlugin, file: String, seams: Seams, symbols: () -> Null<SymbolIndex>,
		selection: Null<OperatorSelection>
	): Array<Match> {
		final support: Null<ControlFlowSupport> = plugin.controlFlowSupport();
		final out: Array<Match> = [];
		walk(tree, null, {
			source: source,
			seams: seams,
			blockKinds: support == null ? [] : support.blockKinds(),
			comments: SourceComments.collectCommentTokens(plugin.lexicalRegions(source)),
			stores: PlainReadProof.storeProver(tree, source, plugin),
			reads: PlainReadProof.prover(tree, source, file, plugin, symbols),
			builtin: selection == null ? _ -> true : builtinProof(selection, file, source, tree, seams.eqKind),
			loose: looseProof(tree, source, plugin, file, symbols)
		}, out);
		return out;
	}

	/** Whether the `==` at a node is the language's own: no operand type reachable there overloads it. */
	private static function builtinProof(
		selection: OperatorSelection, file: String, source: String, tree: QueryNode, eqKind: String
	): QueryNode -> Bool {
		final typing: OperandTyping = selection.typingFor(file, source, tree);
		return node -> selection.verdictFor(node, [eqKind], typing).match(Builtin);
	}

	private static function walk(node: QueryNode, parent: Null<QueryNode>, ctx: Ctx, out: Array<Match>): Void {
		if (ctx.seams.opaqueKinds.contains(node.kind)) return;
		final span: Null<Span> = node.span;
		if (span != null && redundant(node, ctx)) {
			final at: Span = span;
			out.push({ span: at, edit: deletion(node, at, parent, ctx) });
		}
		for (c in node.children) walk(c, node, ctx, out);
	}

	/** Whether `node` is an else-less `if` whose guard compares its branch's store target equal to the value stored. */
	private static function redundant(node: QueryNode, ctx: Ctx): Bool {
		final s: Seams = ctx.seams;
		if (!s.ifKinds.contains(node.kind) || !BranchChain.hasThen(node) || BranchChain.hasElse(node)) return false;
		final guard: QueryNode = BranchChain.condOf(node);
		final store: Null<QueryNode> = storeOf(BranchChain.thenOf(node), s);
		if (store == null || guard.kind != s.eqKind || guard.children.length != 2 || store.children.length != 2) return false;
		final target: QueryNode = store.children[0];
		final value: QueryNode = store.children[1];
		final left: QueryNode = guard.children[0];
		final right: QueryNode = guard.children[1];
		final paired: Bool = (MemberKinds.sameSource(target, left, ctx.source) && sameValue(value, right, ctx))
			|| (MemberKinds.sameSource(target, right, ctx.source) && sameValue(value, left, ctx));
		return paired && ctx.stores(target) && ctx.builtin(guard) && ![target, left, right].exists(ctx.loose);
	}

	/** The plain assignment `branch` consists of: the expression of a bare statement, or of a block's only statement. */
	private static function storeOf(branch: QueryNode, s: Seams): Null<QueryNode> {
		return if (branch.kind == s.blockStmtKind)
			branch.children.length == 1 ? storeOf(branch.children[0], s) : null
		else if (branch.kind == s.exprStmtKind && branch.children.length == 1 && branch.children[0].kind == s.assignKind)
			branch.children[0]
		else
			null;
	}

	/** Whether `a` and `b` are one value read twice for free: the same literal value, or the same plainly read expression. */
	private static function sameValue(a: QueryNode, b: QueryNode, ctx: Ctx): Bool {
		final shape: RefShape = ctx.seams.shape;
		if (!MemberKinds.isMovableLiteral(a, shape) || !MemberKinds.isMovableLiteral(b, shape))
			return MemberKinds.sameSource(a, b, ctx.source) && ctx.reads(a);
		if (MemberKinds.sameSource(a, b, ctx.source)) return true;
		final kinds: Array<String> = ctx.seams.numericKinds;
		final av: Null<Float> = kinds.contains(a.kind) ? NumericLiteral.valueOf(a.name ?? '') : null;
		final bv: Null<Float> = kinds.contains(b.kind) ? NumericLiteral.valueOf(b.name ?? '') : null;
		return av != null && av == bv;
	}

	/**
	 * The deletion of the guarded store `node`: a chain's last link from the end of the branch before it, its `else`
	 * included; a head `if` whole, where it is a statement of a block. Null elsewhere, or where a comment lies inside.
	 */
	private static function deletion(node: QueryNode, span: Span, parent: Null<QueryNode>, ctx: Ctx): Null<FixEdit> {
		final link: Bool = BranchChain.isElseIfLink(node, parent, ctx.seams.ifKinds);
		final before: Null<Span> = link && parent != null ? BranchChain.thenOf(parent).span : null;
		final cut: Null<Span> = if (before != null)
			new Span(before.to, span.to)
		else if (!link && parent != null && ctx.blockKinds.contains(parent.kind))
			ElementSpan.lineExtendedSpan(ctx.source, span)
		else
			null;
		return cut == null || ctx.comments.exists(c -> c.from < cut.to && cut.from < c.to) ? null : { span: cut, text: '' };
	}

	/**
	 * Whether a node's type is the grammar's raw dynamic type (`NominalTypes.expressionTypeNominal`, as `ReceiverShadow`
	 * reads a receiver). Answers false for every node where the grammar names no such type or supplies no type provider.
	 */
	private static function looseProof(
		tree: QueryNode, source: String, plugin: GrammarPlugin, file: String, symbols: () -> Null<SymbolIndex>
	): QueryNode -> Bool {
		final typed: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
		final dynamicName: Null<String> = plugin.refShape().rawDynamicTypeName;
		if (typed == null || dynamicName == null) return _ -> false;
		final typing: ReceiverTyping = ReceiverShadow.typingOf(typed, plugin, tree, source, file, symbols);
		return node ->
			NominalTypes.expressionTypeNominal(
				node, tree, typing.shape, typing.declaredTypes, symbols(), file, typing.chain
			) == dynamicName;
	}

}
