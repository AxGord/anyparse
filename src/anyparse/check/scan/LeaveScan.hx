package anyparse.check.scan;

import anyparse.check.common.control.BranchChain;
import anyparse.check.scan.LoopScan.LoopJumpSeams;
import anyparse.query.ControlFlow.ControlFlowSupport;
import anyparse.query.ShapeVocab;

/** The kinds `LeaveScan.leaves` reads a statement by. */
typedef LeaveSeams = {

	/** The statements that leave the function: `ShapeVocab.returnStatementKinds` and `RefShape.throwKinds`. */
	final exitKinds: Array<String>;

	final blockKinds: Array<String>;
	final ifKinds: Array<String>;

	/** The jumps that bind to a loop around the statement, which leave it with the function still running. */
	final jumps: LoopJumpSeams;

};

/**
 * The one answer to "does every path through this statement leave the function by a return or a throw". Its narrower
 * sibling `CheckScan.branchAlwaysExits` reads the last statement alone and counts a loop jump as an exit.
 *
 * An exit is read off three shapes: an exit statement itself, a block one of whose statements leaves, and an `if` whose two
 * branches both do. Any other statement answers false - a `try` among them, whose catch may take the throw - and so does
 * one holding a `break` or a `continue` of a loop around it, whichever statement follows the jump.
 */
@:nullSafety(Strict) final class LeaveScan {

	/** The seams of `plugin`; null when the grammar names no exit statement or no statement list, so nothing is proved to leave. */
	public static function seamsOf(plugin: GrammarPlugin): Null<LeaveSeams> {
		final shape: RefShape = plugin.refShape();
		final exitKinds: Array<String> = ShapeVocab.returnStatementKinds(shape).concat(shape.throwKinds ?? []);
		final support: Null<ControlFlowSupport> = plugin.controlFlowSupport();
		return support == null || exitKinds.length == 0 ? null : {
			exitKinds: exitKinds,
			blockKinds: support.blockKinds(),
			ifKinds: shape.ifStatementKinds ?? [],
			jumps: {
				loopKinds: shape.loopStatementKinds ?? [],
				doWhileKinds: shape.doWhileLoopKinds ?? [],
				opaqueKinds: shape.opaqueKinds ?? [],
				nestedScopeKinds: LoopScan.nestedScopeKinds(shape),
				hardExitKinds: [],
				loopJumpKinds: [
					for (k in [
						shape.breakStatementKind,
						shape.continueStatementKind,
						shape.breakExpressionKind,
						shape.continueExpressionKind
					]) if (k != null) k
				]
			}
		};
	}

	/** Whether every path through `statement` leaves the function. */
	public static function leaves(statement: QueryNode, seams: LeaveSeams): Bool {
		return exits(statement, seams) && !LoopScan.escapesIteration(statement, seams.jumps, false);
	}

	/** `leaves` with the loop jumps aside. */
	private static function exits(statement: QueryNode, seams: LeaveSeams): Bool {
		return seams.exitKinds.contains(statement.kind)
			|| (seams.blockKinds.contains(statement.kind) && statement.children.exists(exits.bind(_, seams)))
			|| (
				seams.ifKinds.contains(statement.kind)
				&& BranchChain.hasElse(statement)
				&& exits(BranchChain.thenOf(statement), seams)
				&& exits(BranchChain.elseBranch(statement), seams)
			);
	}

}
