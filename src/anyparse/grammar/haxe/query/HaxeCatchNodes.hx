package anyparse.grammar.haxe.query;

import anyparse.grammar.haxe.stmt.HxStatement;
import anyparse.grammar.haxe.trivia.Pairs.Converters;
import anyparse.grammar.haxe.trivia.Pairs.HxStatementT;
import anyparse.grammar.haxe.trivia.Pairs.HxTypeT;
import anyparse.grammar.haxe.types.HxType;

/**
 * A typed trivia-mode Haxe catch clause made from its parts: the one answer to "how is the header of a catch of a type built
 * as a typed node". The clause is the plain grammar node lifted by the generated `Converters.rawToPaired_HxStatement`, its
 * type then put in place, so the writer lays the header out by its own policy.
 */
@:nullSafety(Strict) final class HaxeCatchNodes {

	/**
	 * `try {} catch (name:type) {}`: the statement whose one catch clause binds `name` to what `type` catches. Null when the
	 * grammar reads no empty block.
	 */
	public static function catchStmt(name: String, type: HxTypeT): Null<HxStatementT> {
		final empty: Null<HxStatementT> = HaxeNodes.runOf('');
		if (empty == null) return null;
		final made: HxStatementT = Converters.rawToPaired_HxStatement(HxStatement.TryCatchStmt({
			body: HxStatement.EmptyStmt,
			catches: [{
				param: { name: name, type: HxType.DollarType('_') },
				body: HxStatement.EmptyStmt
			}]
		}));
		switch made {
			case TryCatchStmt(stmt):
				stmt.body = empty;
				stmt.catches[0].node.param.type = type;
				stmt.catches[0].node.body = empty;
			case _:
		}
		return made;
	}

}
