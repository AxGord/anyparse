package unit.grammar.haxe;

import anyparse.grammar.haxe.HaxeFormat;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import utest.Assert;
import utest.Test;

using StringTools;

/**
 * `wrapping.ternaryLightThenMaxWeight` above zero: under `ternarySimpleBranches: "oneLine"` a then branch weighing no more
 * than it joins an else branch of any weight as `? a : b` on one continuation line, when both render flat and the line
 * fits. A nested ternary in the else branch keeps the `?` / `:` ladder, and a light else branch frees nothing.
 */
@:nullSafety(Strict) final class HxTernaryLightThenTest extends Test {

	/** A head long enough that `head ? a : b` never fits one line. */
	private static final HEAD: String = 'return longCondition && somethingElseLongEnoughToBreak && yetAnotherConditionToBreakTheLine '
		+ '&& oneMoreConditionHere && moreAndMore';

	/** An else branch with a comparison pair under `&&` in a lambda, which weighs what a nested ternary does. */
	private static final FILTER: String = 'comments.filter(tok -> tok.from >= taken.span.from && tok.to <= taken.span.to)';

	/** An else object literal past any useful branch weight cap. */
	private static final OBJECT: String = '{prefix: prefix, annotatesOperand: shape.prefixKinds?.contains(host.kind) ?? false}';

	/** The light-then key at 1 beside a sum cap of 5. */
	private static final LIGHT_1: HxModuleWriteOptions = options(true, 5, 1);

	/** The sum cap of 5 alone. */
	private static final CAP_5: HxModuleWriteOptions = options(true, 5, null);

	/** The document that sets the key. */
	private static final DOCUMENT: String = '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {'
		+ '"ternarySimpleBranches": "oneLine", "ternarySimpleBranchesMaxWeight": 5, "ternaryLightThenMaxWeight": 1, "maxLineLength": 140}}';

	public function new(): Void {
		super();
	}

	/** A then branch weighing 1 frees a lambda call, an object literal and a comprehension; under the sum alone they are ladders. */
	@:pin('control')
	@:killer('M-TERNARY-LIGHT-THEN-IGNORED', 'M-TERNARY-LIGHT-THEN-EXCLUSIVE')
	public function testALightThenFreesTheElse(): Void {
		for (pair in [
			{ then: '[]', otherwise: FILTER },
			{ then: 'null', otherwise: OBJECT },
			{ then: 'all', otherwise: 'all.filter(v -> v.severity != Severity.Info)' },
			{ then: 'null', otherwise: '[for (j => other in found) if (other != candidate && blames(errors, other.file)) j]' }
		]) {
			assertJoins(pair.then, pair.otherwise, LIGHT_1);
			assertLadder(pair.then, pair.otherwise, CAP_5);
		}
	}

	/** Only the then branch frees the other: a heavy then over `null`, and a call over a call, stay under the sum. */
	@:pin('control')
	@:killer('M-TERNARY-LIGHT-ELSE-FREES')
	public function testALightElseFreesNothing(): Void {
		assertLadder('heavyCall(x -> a && b)', 'null', LIGHT_1);
		assertLadder('first(lone)', 'none()', LIGHT_1);
	}

	/** A pair the sum accepts joins whatever the then branch weighs. */
	@:pin('control')
	@:killer('M-TERNARY-BRANCH-WEIGHT-PLAIN')
	public function testTheSumStillDecidesTheRest(): Void {
		assertJoins('first(lone)', 'null', LIGHT_1);
	}

	/** A nested ternary else branch keeps the ladder, bare or in any number of parens. */
	@:pin('control')
	@:killer('M-TERNARY-LIGHT-THEN-NESTED-JOINS', 'M-NESTED-TERNARY-PARENS-UNREAD')
	public function testANestedTernaryElseKeepsTheLadder(): Void {
		assertLadder('null', 'a ? b : c', LIGHT_1);
		assertLadder('null', '(a ? b : c)', LIGHT_1);
		assertLadder('null', '((a ? b : c))', LIGHT_1);
	}

	/** A ternary deeper in the else branch, in an argument or a field, is not the branch's own shape. */
	@:pin('control')
	@:killer('M-TERNARY-LIGHT-THEN-IGNORED')
	public function testADeeperTernaryJoins(): Void {
		assertJoins('null', 'pick(x -> y && z, a ? b : c)', LIGHT_1);
		assertJoins('null', '{first: a ? b : c, second: x && y, third: z}', LIGHT_1);
	}

	/** The joined line must fit, its `;` included: one column past the limit keeps the ladder. */
	@:pin('control')
	@:killer('M-TERNARY-SIMPLE-BRANCHES-UNPROBED', 'M-TERNARY-SIMPLE-BRANCHES-LIMIT-EXCLUSIVE')
	public function testTheJoinedLineMustFit(): Void {
		final frame: Int = '\t\t\t? null : pick(x -> y && z, );'.length + 3 * 3;
		final widest: String = ''.rpad('a', 140 - frame);
		assertJoins('null', 'pick(x -> y && z, $widest)', LIGHT_1);
		assertLadder('null', 'pick(x -> y && z, ${widest}a)', LIGHT_1);
	}

	/** `0`, the default, is off: the option is zero, and an absent key writes what `0` writes. */
	@:pin('control')
	@:killer('M-TERNARY-LIGHT-THEN-DEFAULT-ON')
	public function testZeroIsTheDefault(): Void {
		Assert.equals(0, HaxeFormat.instance.defaultWriteOptions.ternaryLightThenMaxWeight);
		assertLadder('[]', FILTER, CAP_5);
		assertLadder('[]', FILTER, options(true, 5, 0));
	}

	/** `wrapping.ternaryLightThenMaxWeight` of a hxformat.json document reaches the option. */
	@:pin('control')
	@:killer('M-TERNARY-LIGHT-THEN-UNREAD')
	public function testTheConfigKeyIsRead(): Void {
		assertJoins('[]', FILTER, HxWriteOptionsKit.strictJson(DOCUMENT));
	}

	/** The key refines `ternarySimpleBranches: "oneLine"` and acts under no other value of it. */
	@:pin('control')
	@:killer('M-TERNARY-BRANCH-WEIGHT-UNGATED')
	public function testItActsOnlyUnderTheOneLineKey(): Void {
		assertLadder('[]', FILTER, options(false, 5, 1));
	}

	/** With the sum cap off, the light then branch stands beside the plain-operand test. */
	@:pin('control')
	@:killer('M-TERNARY-LIGHT-THEN-IGNORED')
	public function testItNeedsNoSumCap(): Void {
		final uncapped: HxModuleWriteOptions = options(true, 0, 1);
		assertJoins('[]', FILTER, uncapped);
		assertLadder('first(lone)', 'null', uncapped);
	}

	/** An else call that is multi-line on its own keeps the head layout of `ternarySimpleHead`, and a block keeps the ladder. */
	@:pin('control')
	@:killer('M-TERNARY-SIMPLE-SHAPE-ONE-LINE-WINS')
	public function testAMultiLineElseNeverJoins(): Void {
		final headed: String = body(
			'return build == null ? [] : RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {\n'
			+ '\t\t\ttrace(tree);\n\t\t\treturn seams;\n\t\t});'
		);
		Assert.equals(headed, HxWriteFixture.triviaWrite(headed, LIGHT_1));
		Assert.equals(
			body('$HEAD\n\t\t\t? null\n\t\t\t: {\n\t\t\t\ttrace(1);\n\t\t\t\ttrace(2);\n\t\t\t};'),
			HxWriteFixture.triviaWrite(body('$HEAD ? null : {trace(1); trace(2);};'), LIGHT_1)
		);
	}

	private static function assertJoins(then: String, otherwise: String, opts: HxModuleWriteOptions): Void {
		assertWrites('$HEAD\n\t\t\t? $then : $otherwise;', then, otherwise, opts);
	}

	private static function assertLadder(then: String, otherwise: String, opts: HxModuleWriteOptions): Void {
		assertWrites('$HEAD\n\t\t\t? $then\n\t\t\t: $otherwise;', then, otherwise, opts);
	}

	/** `expected` is what the one-line source writes, and is its own fixpoint. */
	private static function assertWrites(expected: String, then: String, otherwise: String, opts: HxModuleWriteOptions): Void {
		final laid: String = body(expected);
		Assert.equals(laid, HxWriteFixture.triviaWrite(body('$HEAD ? $then : $otherwise;'), opts));
		Assert.equals(laid, HxWriteFixture.triviaWrite(laid, opts));
	}

	/**
	 * The three ternary knobs (`light` left at its default for null) over a 140-column line, a comprehension that fits kept flat.
	 */
	private static function options(oneLine: Bool, cap: Int, light: Null<Int>): HxModuleWriteOptions {
		return HxWriteOptionsKit.forkWith(edited -> {
			edited.lineWidth = 140;
			edited.comprehensionFit = true;
			edited.ternarySimpleBranchesOneLine = oneLine;
			edited.ternarySimpleHeadOneLine = true;
			edited.ternarySimpleBranchesMaxWeight = cap;
			if (light != null) edited.ternaryLightThenMaxWeight = light;
		});
	}

	/** A class whose one function holds `stmt`. */
	private static function body(stmt: String): String {
		return 'class T {\n\tfunction f() {\n\t\t$stmt\n\t}\n}';
	}

}
