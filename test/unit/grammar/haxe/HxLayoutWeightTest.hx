package unit.grammar.haxe;

import anyparse.format.MetadataLineEndPolicy;
import anyparse.grammar.haxe.AstPreds;
import anyparse.grammar.haxe.HaxeModuleParser;
import anyparse.grammar.haxe.decl.HxDecl;
import anyparse.grammar.haxe.decl.HxMemberDecl;
import anyparse.grammar.haxe.decl.HxTopLevelDecl;
import anyparse.grammar.haxe.expr.HxExpr;
import anyparse.grammar.haxe.glue.HxLayoutWeight;
import anyparse.grammar.haxe.meta.HxMetadata;
import utest.Assert;
import utest.Test;

/**
 * `HxLayoutWeight` weighs the parts of a line: a metadata by its heaviest argument, a function by its expression body.
 * `MetadataLineEndPolicy.overweight` sums those weights over each line a `Fit` run would join.
 */
class HxLayoutWeightTest extends Test {

	/** No argument, a literal, a name or a dotted path weighs 1; an expression 2; a call 3; the heaviest argument counts. */
	@:pin('control')
	@:killer('M-LAYOUT-WEIGHT-ARGS-IGNORED', 'M-LAYOUT-WEIGHT-CALL-AS-EXPRESSION')
	public function testAMetadataWeighsByItsHeaviestArgument(): Void {
		Assert.equals(HxLayoutWeight.ATOM, metaWeight('@:a'));
		Assert.equals(HxLayoutWeight.ATOM, metaWeight('@:a(pkg.Type)'));
		Assert.equals(HxLayoutWeight.ATOM, metaWeight('@:a(\'text\')'));
		Assert.equals(HxLayoutWeight.EXPRESSION, metaWeight('@:listen(keys - 1)'));
		Assert.equals(HxLayoutWeight.CALL, metaWeight('@:op(a())'));
		Assert.equals(HxLayoutWeight.CALL, metaWeight('@:a(x, f(y))'));
	}

	/**
	 * A function whose body is one expression after its signature carries
	 * 2, a member or module-level; a block body or a var carries nothing.
	 */
	@:pin('control')
	@:killer('M-LAYOUT-WEIGHT-BODY-IGNORED')
	public function testAnExpressionBodyCarriesItsWeight(): Void {
		Assert.equals(HxLayoutWeight.EXPRESSION_BODY, AstPreds.memberTailWeight(member('function f(): Void g();')));
		Assert.equals(HxLayoutWeight.EXPRESSION_BODY, AstPreds.memberTailWeight(member('final function f(): Void g();')));
		Assert.equals(0, AstPreds.memberTailWeight(member('function f() {}')));
		Assert.equals(0, AstPreds.memberTailWeight(member('var x: Int;')));
		Assert.equals(HxLayoutWeight.EXPRESSION_BODY, AstPreds.topLevelTailWeight(topLevel('function f(): Void g();')));
		Assert.equals(0, AstPreds.topLevelTailWeight(topLevel('function f() {}')));
		Assert.equals(0, AstPreds.topLevelTailWeight(topLevel('class C {}')));
	}

	/**
	 * A lone element weighs with the declaration's tail; in a run each segment of short neighbours is one line, the last
	 * with the tail when it keeps the declaration's line; a run that joins nothing is never overweight.
	 */
	@:pin('control')
	@:killer('M-META-OVERWEIGHT-LONE-TAIL', 'M-META-OVERWEIGHT-RUN-TAIL')
	public function testARunIsOverweightOnItsHeaviestJoinedLine(): Void {
		Assert.isFalse(MetadataLineEndPolicy.overweight(1, [], false, [3], 2, 5), 'the lone call meta of a one-liner: 5');
		Assert.isTrue(MetadataLineEndPolicy.overweight(1, [], false, [3], 2, 4));
		Assert.isTrue(MetadataLineEndPolicy.overweight(2, [true, true], true, [2, 2], 2, 5), 'the pair on a one-liner: 6');
		Assert.isFalse(MetadataLineEndPolicy.overweight(2, [true, true], false, [2, 2], 2, 5), 'the pair on its own line: 4');
		Assert.isFalse(MetadataLineEndPolicy.overweight(2, [true, false, true], true, [3, 3, 1], 2, 3), 'no segment over 3');
		Assert.isTrue(MetadataLineEndPolicy.overweight(2, [true, false, true], true, [3, 3, 2], 2, 3), 'the glued last: 4');
		Assert.isFalse(MetadataLineEndPolicy.overweight(0, [], false, [9], 9, 1));
	}

	/** `wrapping.ternarySimpleBranches` asks the measure: a plain ternary operand is what weighs as an atom. */
	@:pin('guard')
	public function testATernaryPlainOperandIsAnAtom(): Void {
		for (atom in ['a.b[0]', '!ready', '(x)', '\'$$name\'']) Assert.isTrue(AstPreds.ternaryBranchIsPlain(argument(atom)), atom);
		for (heavy in ['keys - 1', 'f(x)', '\'$${f(x)}\'']) Assert.isFalse(AstPreds.ternaryBranchIsPlain(argument(heavy)), heavy);
	}

	private static function metaWeight(meta: String): Int {
		final decl: HxMemberDecl = member('$meta var x: Int;');
		final first: HxMetadata = decl.meta[0];
		return AstPreds.metadataWeight(first);
	}

	/** The one member of `class C { <source> }`. */
	private static function member(source: String): HxMemberDecl {
		return switch HaxeModuleParser.parse('class C { $source }').decls[0].decl {
			case ClassDecl(c): c.members[0];
			case _: throw 'no class';
		};
	}

	/** The one declaration of a module whose source is `<source>`. */
	private static function topLevel(source: String): HxTopLevelDecl {
		return HaxeModuleParser.parse(source).decls[0];
	}

	/** The one argument of `@:a(<expr>)`. */
	private static function argument(expr: String): HxExpr {
		return switch member('@:a($expr) var x: Int;').meta[0] {
			case MetaCall(c): c.args[0];
			case _: throw 'no argument';
		};
	}

}
