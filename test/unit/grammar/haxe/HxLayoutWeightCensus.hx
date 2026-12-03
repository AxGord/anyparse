package unit.grammar.haxe;

import anyparse.grammar.haxe.AstPreds;
import anyparse.grammar.haxe.AstPredsS;
import anyparse.grammar.haxe.AstPredsT;
import anyparse.grammar.haxe.HaxeModuleParser;
import anyparse.grammar.haxe.HaxeModuleSpanParser;
import anyparse.grammar.haxe.HaxeModuleTriviaParser;

/**
 * The generated layout weight of every expression, metadata and declaration of a source, in document order, read in one
 * of the plain, trivia and spans families: the three walks the macro generates from one set of grammar tags.
 */
final class HxLayoutWeightCensus {

	/** The AST families a source is parsed into: plain, trivia, spans. */
	public static inline final FAMILIES: Int = 3;

	/** One weight per expression, metadata and declaration tail of `source` parsed into `family`, in document order. */
	public static function weights(source: String, family: Int): Array<Int> {
		final out: Array<Int> = [];
		visit(parseIn(family, source), family, out);
		return out;
	}

	private static function visit(v: Null<Any>, family: Int, out: Array<Int>): Void { // noqa: avoid-any
		if (v == null) return;
		if (Reflect.isEnumValue(v)) {
			weigh(v, family, out);
			for (param in Type.enumParameters(v)) visit(param, family, out);
		} else if (Std.isOfType(v, Array)) {
			for (item in (cast v: Array<Any>)) visit(item, family, out); // noqa: avoid-any
		} else if (!Std.isOfType(v, String) && Reflect.isObject(v)) {
			weighTail(v, family, out);
			for (name in Reflect.fields(v)) visit(Reflect.field(v, name), family, out);
		}
	}

	/** An expression or a metadata. */
	private static function weigh(v: EnumValue, family: Int, out: Array<Int>): Void {
		switch kindOf(v) {
			case 'HxExpr':
				out.push(exprWeight(family, v));
			case 'HxMetadata':
				out.push(metadataWeight(family, v));
			case _:
		}
	}

	/** A member or module-level declaration. */
	private static function weighTail(v: {}, family: Int, out: Array<Int>): Void {
		final member: Null<EnumValue> = Reflect.field(v, 'member');
		final decl: Null<EnumValue> = Reflect.field(v, 'decl');
		if (member != null && Reflect.isEnumValue(member) && kindOf(member) == 'HxClassMember')
			out.push(memberTail(family, v));
		else if (decl != null && Reflect.isEnumValue(decl) && kindOf(decl) == 'HxDecl' && Reflect.hasField(v, 'modifiers'))
			out.push(topLevelTail(family, v));
	}

	private static function parseIn(family: Int, source: String): {} {
		return switch family {
			case 0: HaxeModuleParser.parse(source);
			case 1: HaxeModuleTriviaParser.parse(source);
			case _: HaxeModuleSpanParser.parse(source);
		};
	}

	/** The grammar enum a value belongs to, its family suffix (`HxExprT`, `HxExprS`) dropped. */
	private static function kindOf(v: EnumValue): String {
		final name: String = Type.getEnumName(Type.getEnum(v));
		final simple: String = name.substr(name.lastIndexOf('.') + 1);
		final suffix: String = simple.charAt(simple.length - 1);
		final paired: Bool = (name.indexOf('.trivia.') >= 0 && suffix == 'T') || (name.indexOf('.spans.') >= 0 && suffix == 'S');
		return paired ? simple.substr(0, simple.length - 1) : simple;
	}

	private static function exprWeight(family: Int, v: EnumValue): Int {
		return switch family {
			case 0: AstPreds.exprLayoutWeight(cast v);
			case 1: AstPredsT.exprLayoutWeight(cast v);
			case _: AstPredsS.exprLayoutWeight(cast v);
		};
	}

	private static function metadataWeight(family: Int, v: EnumValue): Int {
		return switch family {
			case 0: AstPreds.metadataWeight(cast v);
			case 1: AstPredsT.metadataWeight(cast v);
			case _: AstPredsS.metadataWeight(cast v);
		};
	}

	private static function memberTail(family: Int, v: {}): Int {
		return switch family {
			case 0: AstPreds.memberTailWeight(cast v);
			case 1: AstPredsT.memberTailWeight(cast v);
			case _: AstPredsS.memberTailWeight(cast v);
		};
	}

	private static function topLevelTail(family: Int, v: {}): Int {
		return switch family {
			case 0: AstPreds.topLevelTailWeight(cast v);
			case 1: AstPredsT.topLevelTailWeight(cast v);
			case _: AstPredsS.topLevelTailWeight(cast v);
		};
	}

}
