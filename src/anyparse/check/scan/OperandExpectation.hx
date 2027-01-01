package anyparse.check.scan;

import anyparse.check.scan.OperandBinder.Located;
import anyparse.query.ExpectedTypes;
import anyparse.query.TypeNameBinding.Tier;

/**
 * What the position of an operator's operand expects of it, for the operand binder: the one answer to "what type is this
 * operand expected to have through the operators around it", which decides the type of a conditional operand beside its
 * branches (`OperatorSelection`).
 */
@:nullSafety(Strict) @:access(anyparse.check.scan.OperandBinder) final class OperandExpectation {

	/**
	 * What the position of `operand`, written under operators of the kinds `operators`, expects of it, as a binding: the type the
	 * whole operator chain is expected to have (`ExpectedTypes.levelAroundOperators`), bound where it is written. `Free` for the
	 * initializer of a local written with no type, which expects nothing; `Unknown` where the engine reads no expectation.
	 */
	public static function tierUnder(binder: OperandBinder, operand: QueryNode, operators: Array<String>): Tier {
		final found: Null<Lineage> = ExpectedTypes.lineageOf(binder._entry.tree, operand);
		if (found == null) return Unknown;
		final level: Int = binder._expectation.levelAroundOperators(found, operators);
		final expected: Null<Located> = binder.settledElse(b ->
			binder._expectation.expectedAt(found.nodes, found.indices, level, OperandBinder.EXPECTATION, b)
		);
		return if (expected != null)
			binder.locatedTier(expected)
		// a local written with a type has answered above
		else if ((binder._shape.localDeclKinds ?? []).contains(found.nodes[level].kind))
			Free
		else
			Unknown;
	}

}
