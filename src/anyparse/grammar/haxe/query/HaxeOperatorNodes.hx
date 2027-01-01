package anyparse.grammar.haxe.query;

import anyparse.grammar.haxe.expr.HxExpr;
import anyparse.grammar.haxe.meta.HxMetadata;
import anyparse.grammar.haxe.trivia.Pairs.Converters;
import anyparse.grammar.haxe.trivia.Pairs.HxExprT;
import anyparse.query.Constructs.Logical;

/**
 * Typed trivia-mode Haxe operator expressions made from their operands: the one answer to "how is a Haxe null test,
 * null coalescing, logical junction, ternary, cast, annotated expression or
 * integer literal built as a typed node". Each is the plain grammar node lifted
 * by the generated `Converters.rawToPaired_HxExpr`, its operands then put in place, so the operator trivia keeps its
 * no-source default and the writer lays it out by its own policy.
 */
@:nullSafety(Strict) final class HaxeOperatorNodes {

	/** The metadata that makes an assignment to a property write the property's storage directly, past its set-accessor. */
	private static final BYPASS_META: String = '@:bypassAccessor';

	/** The literal of the absent value. */
	public static inline function nullExpr(): HxExprT {
		return Converters.rawToPaired_HxExpr(HxExpr.NullLit);
	}

	/** `value`, or `fallback` when `value` is null. */
	public static function nullCoalesceExpr(value: HxExprT, fallback: HxExprT): HxExprT {
		final fold: HxExprT = Converters.rawToPaired_HxExpr(HxExpr.NullCoal(HxExpr.BoolLit(true), HxExpr.BoolLit(true)));
		return switch fold {
			case NullCoal(_, _, chainNewline, chainLeadComment, opAfterComment, opOwnComments):
				NullCoal(value, fallback, chainNewline, chainLeadComment, opAfterComment, opOwnComments);
			case _: fold;
		};
	}

	/** `value == null` when `isNull`, else `value != null`. */
	public static function nullTestExpr(value: HxExprT, isNull: Bool): HxExprT {
		return equalityExpr(value, nullExpr(), isNull);
	}

	/** `left == right` when `equal`, else `left != right`. */
	public static function equalityExpr(left: HxExprT, right: HxExprT, equal: Bool): HxExprT {
		final test: HxExprT = Converters.rawToPaired_HxExpr(
			equal ? HxExpr.Eq(HxExpr.NullLit, HxExpr.NullLit) : HxExpr.NotEq(HxExpr.NullLit, HxExpr.NullLit)
		);
		return switch test {
			case Eq(_, _, trail): Eq(left, right, trail);
			case NotEq(_, _, trail): NotEq(left, right, trail);
			case _: test;
		};
	}

	/** `left && right` for a conjunction, `left || right` for a disjunction. */
	public static function logicalExpr(junction: Logical, left: HxExprT, right: HxExprT): HxExprT {
		final joined: HxExprT = Converters.rawToPaired_HxExpr( switch junction {
			case Conjunction: HxExpr.And(HxExpr.BoolLit(true), HxExpr.BoolLit(true));
			case Disjunction: HxExpr.Or(HxExpr.BoolLit(true), HxExpr.BoolLit(true));
		});
		return switch joined {
			case And(_, _, chainNewline, chainLeadComment, opAfterComment, opOwnComments):
				And(left, right, chainNewline, chainLeadComment, opAfterComment, opOwnComments);
			case Or(_, _, chainNewline, chainLeadComment, opAfterComment, opOwnComments):
				Or(left, right, chainNewline, chainLeadComment, opAfterComment, opOwnComments);
			case _: joined;
		};
	}

	/** `condition ? chosen : otherwise`. */
	public static function ternaryExpr(condition: HxExprT, chosen: HxExprT, otherwise: HxExprT): HxExprT {
		final choice: HxExprT = Converters.rawToPaired_HxExpr(
			HxExpr.Ternary(HxExpr.BoolLit(true), HxExpr.BoolLit(true), HxExpr.BoolLit(true))
		);
		return switch choice {
			case Ternary(_, _, _, condTrail, thenTrail, condOwn, thenOwn, thenLead, elseLead):
				Ternary(condition, chosen, otherwise, condTrail, thenTrail, condOwn, thenOwn, thenLead, elseLead);
			case _: choice;
		};
	}

	/** The decimal literal of `value`; a negative one is the negation of its magnitude, the grammar having no signed literal. */
	public static function intExpr(value: Int): HxExprT {
		return value < 0 ? Neg(IntLit('${-value}')) : IntLit('$value');
	}

	/** `cast operand`, the operand kept as built. */
	public static function castExpr(operand: HxExprT): HxExprT {
		final made: HxExprT = Converters.rawToPaired_HxExpr(HxExpr.CastExpr(HxExpr.BoolLit(true)));
		return switch made {
			case CastExpr(_): CastExpr(operand);
			case _: made;
		};
	}

	/** `value`, an assignment to a property, marked to write the property's storage directly, past its set-accessor. */
	public static function bypassingExpr(value: HxExprT): HxExprT {
		final made: HxExprT = Converters.rawToPaired_HxExpr(
			HxExpr.MetaExpr({ meta: HxMetadata.Meta(BYPASS_META), expr: HxExpr.BoolLit(true) })
		);
		switch made {
			case MetaExpr(annotated):
				annotated.expr = value;
			case _:
		}
		return made;
	}

}
