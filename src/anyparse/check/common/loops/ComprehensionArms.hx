package anyparse.check.common.loops;

import anyparse.check.common.control.BranchChain;
import anyparse.check.common.loops.ComprehensionFills.ArmBody;
import anyparse.check.common.loops.ComprehensionFills.ArmEdit;
import anyparse.check.common.loops.ComprehensionFills.ArmSeams;
import anyparse.check.common.loops.PreferComprehension.ComprehensionAcc;
import anyparse.check.common.loops.PreferComprehension.ComprehensionCtx;
import anyparse.check.common.loops.PreferComprehension.ComprehensionSeams;
import anyparse.check.scan.AssignmentTreeHoist;
import anyparse.query.Constructs;
import anyparse.query.LexicalRegions;

/**
 * The one answer to "when is a `switch` or an `if` that fills an empty array itself that array": when every arm is one loop
 * `prefer-comprehension` folds, or nothing, or another such `if`, or (as a branch of an `if`) another such `switch`, and at
 * least one arm fills. A `switch` directly in an arm of a `switch` refuses: its value would read there as a statement. Each
 * loop becomes its comprehension and each arm that does nothing the empty array.
 *
 * A `switch` is copied with only those places replaced, so its patterns, guards and the comments between its arms stay; it
 * needs a catch-all arm, since as a value it must be exhaustive. An `if` becomes the grammar's conditional value. A comment
 * with no place left beside a value refuses.
 */
@:nullSafety(Strict) final class ComprehensionArms {

	private final _name: String;
	private final _annotation: Null<String>;
	private final _arms: ArmSeams;
	private final _ctx: ComprehensionCtx;
	private final _acc: ComprehensionAcc;

	/** How many arms fill the array. */
	private var _fills: Int = 0;

	private function new(name: String, annotation: Null<String>, arms: ArmSeams, ctx: ComprehensionCtx, acc: ComprehensionAcc) {
		_name = name;
		_annotation = annotation;
		_arms = arms;
		_ctx = ctx;
		_acc = acc;
	}

	private function branchingValue(node: QueryNode): Null<Built> {
		return _ctx.seams.ifKinds.contains(node.kind) ? ifValue(node) : switchValue(node);
	}

	/** The value of an arm holding `stmts`: the empty array for none, null for more than one or for one that does not only fill. */
	private function armValue(stmts: Array<QueryNode>): Null<Built> {
		if (stmts.length == 0) return _arms.build.arrayOf([]);
		if (stmts.length > 1) return null;
		final stmt: QueryNode = stmts[0];
		return isBranching(stmt, _ctx.seams) ? branchingValue(stmt) : loopValue(stmt);
	}

	/** The comprehension of the loop `loop`, or null when the rule folds no such loop into an array. */
	private function loopValue(loop: QueryNode): Null<Built> {
		if (!PreferComprehension.isLoop(loop, _ctx.seams)) return null;
		final hoisted: Int = _acc.hoisted.length;
		final text: Null<String> = PreferComprehension.loopValue(loop, _name, _annotation, _ctx, _acc);
		// Lifted above the declaration, a comment would leave the arm it explains.
		if (text == null || _acc.keyed != null || _acc.hoisted.length > hoisted) return null;
		_fills++;
		return _arms.build.copied(text, new Span(0, text.length), Expression);
	}

	private function ifValue(node: QueryNode): Null<Built> {
		final span: Null<Span> = node.span;
		final cond: QueryNode = BranchChain.condOf(node);
		final condSpan: Null<Span> = cond.span;
		if (span == null || condSpan == null || LexicalRegions.commentIntersects(span.from, span.to, _ctx.regions)) return null;
		_acc.checks.push(cond);
		final condition: Null<Built> = _arms.build.copied(_ctx.source, condSpan, Expression);
		final chosen: Null<Built> = armValue(statementsOf(BranchChain.thenOf(node)));
		final otherwise: Null<Built> = armValue(BranchChain.hasElse(node) ? statementsOf(BranchChain.elseBranch(node)) : []);
		return condition == null || chosen == null || otherwise == null ? null : _arms.build.choice(condition, chosen, otherwise);
	}

	private function switchValue(node: QueryNode): Null<Built> {
		final span: Null<Span> = node.span;
		final branches: Array<QueryNode> = node.children.slice(1);
		if (span == null || !branches.exists(b -> AssignmentTreeHoist.isDefaultArm(b, _arms.tree))) return null;
		_acc.checks.push(node.children[0]);
		final edits: Array<ArmEdit> = [ for (branch in branches) armEdit(branch) ?? return null ];
		return ComprehensionFills.rewritten(span, edits, Expression, _arms, _ctx);
	}

	/** The edit making the arm `branch` of a `switch` a value, or null when the arm does anything but fill. */
	private function armEdit(branch: QueryNode): Null<ArmEdit> {
		final body: ArmBody = ComprehensionFills.armBody(branch, _name, _arms, _ctx) ?? return null;
		final at: Null<Span> = body.stmts.length == 0 ? body.at : body.stmts[0].span;
		final value: Null<Built> = armValue(body.stmts);
		final by: Null<Built> = value == null ? null : _arms.build.evaluating(value);
		return at == null || by == null ? null : { span: at, by: by };
	}

	private function statementsOf(branch: QueryNode): Array<QueryNode> {
		return branch.kind == _ctx.seams.blockStmtKind ? branch.children : [branch];
	}

	/** Whether `node` is a `switch` or an `if`, the statements `valueText` reads. */
	public static function isBranching(node: QueryNode, seams: ComprehensionSeams): Bool {
		return seams.ifKinds.contains(node.kind) || seams.arms?.switchKinds.contains(node.kind) == true;
	}

	/**
	 * The array `name`, declared with `annotation`, that the branching statement `node` fills, as one value, or null when it is
	 * none. What the value evaluates joins `acc.checks` for the caller's self-reference gate.
	 */
	public static function valueText(
		node: QueryNode, name: String, annotation: Null<String>, ctx: ComprehensionCtx, acc: ComprehensionAcc
	): Null<String> {
		final arms: Null<ArmSeams> = ctx.seams.arms;
		if (arms == null) return null;
		final reader: ComprehensionArms = new ComprehensionArms(name, annotation, arms, ctx, acc);
		final value: Null<Built> = reader.branchingValue(node);
		// The first push types an unannotated array and converts the later values to that type; the arms of a value unify unaided.
		final admitted: Bool = reader._fills > 0 && (reader._fills == 1 || acc.elementType != null);
		return admitted ? value?.text : null;
	}

}
