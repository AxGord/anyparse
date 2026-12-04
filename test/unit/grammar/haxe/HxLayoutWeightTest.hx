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
 * `MetadataLineEndPolicy.weighShort` and `rowCarries` hold those weights, summed over each line a `Fit` run would join,
 * against a cap.
 */
class HxLayoutWeightTest extends Test {

	/**
	 * A fixture of every weight the grammar tags declare: a call body at module level, metadata of each weight, an
	 * expression body, a block body, a var, and containers with and without a call.
	 */
	private static final FIXTURE: String = '@:a function top(): Int return f(1);\nclass C {\n'
		+ '\t@:a @:b(pkg.T) @:listen(keys - 1) @:op(a()) @:d(x, f(y)) function m(): Void g([1], {a: b()}, '
		+ 'new A(), c ? d : e());\n\t@:x final function n(): Void {}\n\tvar v: Int = -(1 + [x][0]);\n}\n';

	/** No argument, a literal, a name or a dotted path weighs 1; an expression 2; a call 3; the heaviest argument counts. */
	@:pin('control')
	@:killer('M-LAYOUT-WEIGHT-META-UNFORWARDED', 'M-WEIGHT-CHILDREN-IGNORED')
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
	@:killer('M-LAYOUT-WEIGHT-MEMBER-TAIL-UNFORWARDED', 'M-LAYOUT-WEIGHT-TOP-LEVEL-TAIL-UNFORWARDED', 'M-WEIGHT-TAIL-NUMBER-IGNORED')
	public function testAnExpressionBodyCarriesItsWeight(): Void {
		Assert.equals(HxLayoutWeight.EXPRESSION_BODY, AstPreds.memberTailWeight(member('function f(): Void g();')));
		Assert.equals(HxLayoutWeight.EXPRESSION_BODY, AstPreds.memberTailWeight(member('final function f(): Void g();')));
		Assert.equals(0, AstPreds.memberTailWeight(member('function f() {}')));
		Assert.equals(0, AstPreds.memberTailWeight(member('var x: Int;')));
		Assert.equals(HxLayoutWeight.EXPRESSION_BODY, AstPreds.topLevelTailWeight(topLevel('function f(): Void g();')));
		Assert.equals(0, AstPreds.topLevelTailWeight(topLevel('function f() {}')));
		Assert.equals(0, AstPreds.topLevelTailWeight(topLevel('class C {}')));
	}

	/** A segment of short neighbours weighing over the cap is no row, one at the cap is; no cap weighs nothing. */
	@:pin('control')
	@:killer('M-META-SEGMENT-WEIGHT-IGNORED', 'M-META-WEIGHT-ZERO-CAPS')
	public function testAnOverweightSegmentIsNotShort(): Void {
		Assert.same([false, false], MetadataLineEndPolicy.weighShort([true, true], [2, 2], 3), 'the pair: 4 over 3');
		Assert.same([true, true], MetadataLineEndPolicy.weighShort([true, true], [2, 2], 4), 'the pair: 4 at 4');
		Assert.same(
			[false, false, false, true],
			MetadataLineEndPolicy.weighShort([true, true, false, true], [2, 2, 3, 2], 3), 'only the heavy segment'
		);
		Assert.same([true, true], MetadataLineEndPolicy.weighShort([true, true], [9, 9], 0), 'no cap');
	}

	/** The closing row, or a lone element, keeps the declaration's line only while it weighs no more with the tail. */
	@:pin('control')
	@:killer('M-META-ROW-CARRIES-NO-TAIL', 'M-META-WEIGHT-ZERO-CAPS-ROW')
	public function testTheLastRowCarriesTheDeclarationWithinTheCap(): Void {
		Assert.isTrue(MetadataLineEndPolicy.rowCarries([true], [3], 2, 5), 'the lone call meta of a one-liner: 5');
		Assert.isFalse(MetadataLineEndPolicy.rowCarries([true], [3], 2, 4));
		Assert.isFalse(MetadataLineEndPolicy.rowCarries([true, true], [2, 2], 2, 5), 'the pair on a one-liner: 6');
		Assert.isTrue(MetadataLineEndPolicy.rowCarries([true, true], [2, 2], 1, 5), 'the pair with a light tail: 5');
		Assert.isTrue(MetadataLineEndPolicy.rowCarries([true, false, true], [3, 3, 1], 2, 3), 'only the closing segment: 3');
		Assert.isFalse(MetadataLineEndPolicy.rowCarries([true, false, true], [3, 3, 2], 2, 3), 'the closing segment: 4');
		Assert.isTrue(MetadataLineEndPolicy.rowCarries([true], [9], 9, 0), 'no cap');
	}

	/** `wrapping.ternarySimpleBranches` asks the measure: a plain ternary operand is what weighs as an atom. */
	@:pin('guard')
	public function testATernaryPlainOperandIsAnAtom(): Void {
		for (atom in ['a.b[0]', '!ready', '(x)', '\'$$name\'']) Assert.isTrue(AstPreds.exprIsAtom(argument(atom)), atom);
		for (heavy in ['keys - 1', 'f(x)', '\'$${f(x)}\'']) Assert.isFalse(AstPreds.exprIsAtom(argument(heavy)), heavy);
	}

	/**
	 * The generated weight reads the grammar's tags: a leaf or a wrap of
	 * one weighs 1, an empty literal 1, another expression 2, a call 3.
	 */
	@:pin('control')
	@:killer('M-WEIGHT-CHILDREN-IGNORED', 'M-WEIGHT-EMPTY-IGNORED', 'M-WEIGHT-TYPE-DEFAULT-IGNORED')
	public function testTheGeneratedWeightReadsTheGrammarTags(): Void {
		for (atom in ['a', 'a.b[0]', '!ready', '(x)', '\'$$name\'', '[]', '{}', '1.5'])
			Assert.equals(HxLayoutWeight.ATOM, AstPreds.exprLayoutWeight(argument(atom)), atom);
		for (expression in ['keys - 1', '[1]', '\'$${a - 1}\'', 'a[b + 1]', 'cast x'])
			Assert.equals(HxLayoutWeight.EXPRESSION, AstPreds.exprLayoutWeight(argument(expression)), expression);
		for (call in ['f(x)', 'new A()', '(f(x))', 'a[f()]', '\'$${f(x)}\'', 'x -> f(x)', '[g()]'])
			Assert.equals(HxLayoutWeight.CALL, AstPreds.exprLayoutWeight(argument(call)), call);
	}

	/** A macro reification weighs what its inner expression weighs, at least 1: `$i{f.name}` is an atom, `$v{f(x)}` a call. */
	@:pin('control')
	@:killer('M-REIF-WEIGHT-UNTAGGED', 'M-DOLLAR-BLOCK-WEIGHT-UNTAGGED', 'M-DOLLAR-IDENT-WEIGHT-UNTAGGED')
	public function testAMacroReificationWeighsItsInnerExpression(): Void {
		for (atom in ['$$i{f.name}', '$$e{a}', '$${a}', '$${a.b}', '$$name'])
			Assert.equals(HxLayoutWeight.ATOM, AstPreds.exprLayoutWeight(argument(atom)), atom);
		for (expression in ['$$v{a - 1}', '$${a - 1}'])
			Assert.equals(HxLayoutWeight.EXPRESSION, AstPreds.exprLayoutWeight(argument(expression)), expression);
		for (call in ['$$v{f(x)}', '$${f(x)}']) Assert.equals(HxLayoutWeight.CALL, AstPreds.exprLayoutWeight(argument(call)), call);
	}

	/** A metadata weighs its heaviest argument, at least 1; a raw one 3 as a part of a line and nothing of its own inside an expression. */
	@:pin('control')
	@:killer('M-WEIGHT-AT-ROOT-IGNORED', 'M-WEIGHT-AT-ROOT-NESTED')
	public function testARawMetadataWeighsOnlyAsALinePart(): Void {
		Assert.equals(HxLayoutWeight.ATOM, generatedMetaWeight('@:a'));
		Assert.equals(HxLayoutWeight.ATOM, generatedMetaWeight('@:a(pkg.Type)'));
		Assert.equals(HxLayoutWeight.EXPRESSION, generatedMetaWeight('@:listen(keys - 1)'));
		Assert.equals(HxLayoutWeight.CALL, generatedMetaWeight('@:op(a())'));
		final raw: HxMetadata = PlainMeta('@:x(*)');
		final annotated: HxExpr = MetaExpr({ meta: raw, expr: argument('a') });
		Assert.equals(HxLayoutWeight.CALL, AstPreds.metadataLayoutWeight(raw), 'a raw metadata as a line part');
		Assert.equals(HxLayoutWeight.EXPRESSION, AstPreds.exprLayoutWeight(annotated), 'a raw metadata inside an expression');
	}

	/**
	 * The tail follows only its declared hops: a function member, a
	 * `final` one and a module-level function carry their expression body.
	 */
	@:pin('control')
	@:killer('M-WEIGHT-TAIL-NUMBER-IGNORED')
	public function testTheGeneratedTailFollowsTheDeclaredHops(): Void {
		Assert.equals(HxLayoutWeight.EXPRESSION_BODY, AstPreds.memberTailLayoutWeight(member('function f(): Void g();')));
		Assert.equals(HxLayoutWeight.EXPRESSION_BODY, AstPreds.memberTailLayoutWeight(member('final function f(): Void g();')));
		Assert.equals(0, AstPreds.memberTailLayoutWeight(member('function f() {}')));
		Assert.equals(0, AstPreds.memberTailLayoutWeight(member('var x: Int;')));
		Assert.equals(0, AstPreds.memberTailLayoutWeight(member('function #if a f #else g #end() return 1;')), 'a conditional name');
		Assert.equals(HxLayoutWeight.EXPRESSION_BODY, AstPreds.topLevelTailLayoutWeight(topLevel('function f(): Void g();')));
		Assert.equals(0, AstPreds.topLevelTailLayoutWeight(topLevel('function f() {}')));
		Assert.equals(0, AstPreds.topLevelTailLayoutWeight(topLevel('class C {}')));
	}

	/** The bounded weight answers no more than its cap. */
	@:pin('control')
	@:killer('M-WEIGHT-UPTO-UNCLAMPED')
	public function testTheBoundedWeightStopsAtItsCap(): Void {
		Assert.equals(HxLayoutWeight.EXPRESSION, AstPreds.exprLayoutWeightUpTo(argument('f(x)'), HxLayoutWeight.EXPRESSION));
		Assert.equals(HxLayoutWeight.ATOM, AstPreds.exprLayoutWeightUpTo(argument('keys - 1'), HxLayoutWeight.ATOM));
		Assert.equals(HxLayoutWeight.EXPRESSION, AstPreds.exprLayoutWeightUpTo(argument('keys - 1'), HxLayoutWeight.CALL));
	}

	/**
	 * The frozen census: every expression, metadata and declaration tail of the fixture weighs as recorded, the same in the
	 * plain, trivia and spans families, through the `AstPreds` names the writer reads.
	 */
	@:pin('guard')
	public function testEveryFamilyWeighsTheFixtureAsFrozen(): Void {
		final plain: String = HxLayoutWeightCensus.weights(FIXTURE, 0).join(' ');
		Assert.equals('2 1 3 3 1 1 0 2 1 1 1 1 2 2 1 1 3 3 1 3 1 3 1 1 3 1 2 1 3 3 1 3 9 1 1 3 1 0 1 0 2 2 2 1 2 2 1 1', plain);
		for (family in 1...HxLayoutWeightCensus.FAMILIES)
			Assert.equals(plain, HxLayoutWeightCensus.weights(FIXTURE, family).join(' '), 'family $family');
	}

	/**
	 * `wrapping.ternarySimpleHead` asks of `cond ? a : b`: an else call or `new`, an atom then branch, and an atom condition
	 * or one comparison of atoms (parens allowed).
	 */
	@:pin('control')
	@:killer('M-TERNARY-PLAIN-HEAD-ANY-CONDITION', 'M-TERNARY-PLAIN-HEAD-ANY-ELSE', 'M-TERNARY-PLAIN-HEAD-THEN-ANY')
	@:killer('M-TERNARY-PLAIN-HEAD-COMPARE-OPERANDS-ANY', 'M-TERNARY-PLAIN-HEAD-COMPARE-ANY-OPERATOR')
	public function testASimpleHeadIsAnAtomPairOverACall(): Void {
		for (head in [
			'ready ? [] : f()',
			'!ready ? a.b[0] : new A()',
			'build == null ? [] : f()',
			'(a < b) ? \'$$x\' : f()'
		]) Assert.isTrue(simpleHead(head), head);
		for (other in [
			'a + b ? x : f()',
			'a == f() ? x : g()',
			'a && b ? x : f()',
			'ready() ? x : f()',
			'ready ? f() : g()',
			'ready ? x : y',
			'ready ? x : (f())',
			'ready ? x : a ? b : c'
		]) Assert.isFalse(simpleHead(other), other);
	}

	/**
	 * A nested ternary and a non-empty block are too heavy to join a ternary's branches, as the weighed node and through
	 * its parentheses; an empty block weighs as an atom, and nested in another node each weighs as its `@:weight` says.
	 */
	@:pin('control')
	@:killer('M-WEIGHT-THROUGH-IGNORED', 'M-WEIGHT-AT-ROOT-EMPTY-IGNORED', 'M-TERNARY-AT-ROOT-UNTAGGED', 'M-BLOCK-AT-ROOT-UNTAGGED')
	public function testANestedTernaryOrBlockIsUnjoinableAsTheWeighedNode(): Void {
		for (heavy in ['a ? b : c', '(a ? b : c)', '{ a; }', '({ a; })'])
			Assert.equals(HxLayoutWeight.UNJOINABLE, AstPreds.exprLayoutWeight(argument(heavy)), heavy);
		Assert.equals(HxLayoutWeight.ATOM, AstPreds.exprLayoutWeight(BlockExpr([])), 'an empty block');
		Assert.equals(HxLayoutWeight.CALL, AstPreds.exprLayoutWeight(argument('(f(x))')));
		Assert.equals(HxLayoutWeight.CALL, AstPreds.exprLayoutWeight(argument('f(a ? b : c)')));
		Assert.equals(HxLayoutWeight.EXPRESSION, AstPreds.exprLayoutWeight(argument('-(a ? b : c)')));
	}

	/**
	 * The additive weight sums what a `@:weightSum` constructor holds: an operator 1 plus its operands, a literal 1 plus its
	 * values, an index access its operand plus an index heavier than an atom; any other part weighs as in the layout weight.
	 */
	@:pin('control')
	@:killer('M-WEIGHT-SUM-IGNORED', 'M-WEIGHT-SUM-OWN-IGNORED', 'M-WEIGHT-SUM-FLOOR-IGNORED', 'M-WEIGHT-SUM-STRUCT-SKIPPED',
		'M-WEIGHT-ADDITIVE-ROOT-IGNORED')
	public function testTheAdditiveWeightSumsWhatItsTaggedPartsHold(): Void {
		final expected: Map<String, Int> = [
			'a' => 1,
			'a.b[0]' => 1,
			'_rows[i].innerPoints[j]' => 1,
			'[]' => 1,
			'{}' => 1,
			'f(x)[0]' => 3,
			'keys - 1' => 3,
			'a - b - c' => 5,
			'x = f()' => 5,
			'f(a - b - c)' => 5,
			'[a, b]' => 3,
			'{x: a, y: f()}' => 5,
			'a[i - 1]' => 4,
			'a[f(x)]' => 4,
			'a[i - 1].b[j - 1]' => 7
		];
		for (expr => weight in expected) Assert.equals(weight, AstPreds.exprAdditiveWeight(argument(expr)), expr);
	}

	/** The layout weight every other reader takes still weighs a tagged part by its `@:weight`, the heaviest of what it holds. */
	@:pin('control')
	@:killer('M-WEIGHT-SUM-ALWAYS')
	public function testTheLayoutWeightIgnoresTheSumTags(): Void {
		final expected: Map<String, Int> = [
			'a - b - c' => HxLayoutWeight.EXPRESSION,
			'{x: a, y: f()}' => HxLayoutWeight.CALL,
			'[a, b]' => HxLayoutWeight.EXPRESSION,
			'a[i - 1].b[j - 1]' => HxLayoutWeight.EXPRESSION,
			'_rows[i].innerPoints[j]' => HxLayoutWeight.ATOM
		];
		for (expr => weight in expected) Assert.equals(weight, AstPreds.exprLayoutWeight(argument(expr)), expr);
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

	private static function generatedMetaWeight(meta: String): Int {
		return AstPreds.metadataLayoutWeight(member('$meta var x: Int;').meta[0]);
	}

	/** What `ternaryHeadIsPlain` answers for the ternary `<source>`. */
	private static function simpleHead(source: String): Bool {
		return switch argument(source) {
			case Ternary(cond, thenExpr, elseExpr): AstPreds.ternaryHeadIsPlain(cond, thenExpr, elseExpr);
			case _: throw 'no ternary';
		};
	}

}
