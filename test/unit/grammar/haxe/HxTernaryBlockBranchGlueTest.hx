package unit.grammar.haxe;

import anyparse.format.wrap.TernaryBlockBranches;
import anyparse.grammar.haxe.HaxeFormat;
import utest.Assert;
import utest.Test;

/**
 * `sameLine.ternaryBlockBranches`: a ternary whose two branches are both multi-line blocks or object literals
 * (`HxTernaryBranchBlocks.isBlockBranch`, read through the Ternary ctor's `@:fmt(blockBranchGlue)`) joins them as
 * `} : {` under `close`, and under `full` also keeps `cond ? {` on the condition's line while it fits, falling back to
 * `close` when it does not (`BinaryChainEmit.blockSeamShape`). `none`, the default, keeps the cascade's shape.
 */
@:nullSafety(Strict)
final class HxTernaryBlockBranchGlueTest extends Test {

	/** The key at its default value. */
	private static final NONE: String = config('none');

	/** Form A: the seam rides the closing line of the then branch. */
	private static final CLOSE: String = config('close');

	/** Form B: the head rides the line of the condition too. */
	private static final FULL: String = config('full');

	/** `full` with array literals committed to one item per line, so an array branch carries a forced break. */
	private static final FULL_ARRAYS: String = config('full', '"arrayWrap": {"defaultWrap": "onePerLine", "rules": []}, ');

	/** The shape the knob was asked for: a `return` of two four-field object literals. */
	private static final SRC_GATE: String = 'class T {\n\tfunction f() {\n'
		+ '\t\treturn receiver.kind == identKind || receiver.kind == fieldAccessKind ? {name: name, receiver: receiver.name, qualified: '
		+ 'receiver.kind == fieldAccessKind, bare: false} : {name: name, receiver: null, qualified: false, bare: false};\n\t}\n}';

	/** The gate shape under `none`: `?` and `:` each open a line. */
	private static final GATE_NONE: String = 'class T {\n\tfunction f() {\n'
		+ '\t\treturn receiver.kind == identKind || receiver.kind == fieldAccessKind\n\t\t\t? {\n'
		+ '\t\t\t\tname: name,\n\t\t\t\treceiver: receiver.name,\n\t\t\t\tqualified: receiver.kind == '
		+ 'fieldAccessKind,\n\t\t\t\tbare: false\n\t\t\t}\n\t\t\t: {\n\t\t\t\tname: name,\n'
		+ '\t\t\t\treceiver: null,\n\t\t\t\tqualified: false,\n\t\t\t\tbare: false\n\t\t\t};\n\t}\n}';

	/** The gate shape under `close`. */
	private static final GATE_CLOSE: String = 'class T {\n\tfunction f() {\n'
		+ '\t\treturn receiver.kind == identKind || receiver.kind == fieldAccessKind\n\t\t\t? {\n'
		+ '\t\t\t\tname: name,\n\t\t\t\treceiver: receiver.name,\n\t\t\t\tqualified: receiver.kind == '
		+ 'fieldAccessKind,\n\t\t\t\tbare: false\n\t\t\t} : {\n\t\t\t\tname: name,\n'
		+ '\t\t\t\treceiver: null,\n\t\t\t\tqualified: false,\n\t\t\t\tbare: false\n\t\t\t};\n\t}\n}';

	/** The gate shape under `full`: the bodies one level under the statement. */
	private static final GATE_FULL: String = 'class T {\n\tfunction f() {\n\t\treturn receiver.kind == identKind || receiver.kind == '
		+ 'fieldAccessKind ? {\n\t\t\tname: name,\n\t\t\treceiver: receiver.name,\n'
		+ '\t\t\tqualified: receiver.kind == fieldAccessKind,\n\t\t\tbare: false\n\t\t} : {\n\t\t\tname: '
		+ 'name,\n\t\t\treceiver: null,\n\t\t\tqualified: false,\n\t\t\tbare: false\n\t\t};\n\t}\n}';

	/** Two statement-block branches. */
	private static final SRC_BLOCKS: String = 'class T {\n\tfunction f() {\n\t\tfinal x = cond ? {trace(1); a;} : {trace(2); b;};\n\t}\n}';

	/** The block branches under `full`. */
	private static final BLOCKS_FULL: String = 'class T {\n\tfunction f() {\n\t\tfinal x = cond ? {\n\t\t\ttrace(1);\n\t\t\ta;\n\t\t} : {\n'
		+ '\t\t\ttrace(2);\n\t\t\tb;\n\t\t};\n\t}\n}';

	/** A condition too wide for `cond ? {` on its line. */
	private static final SRC_LONG: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal cfg = someLongConditionName.withAField.andAnother(argumentOne, argumentTwo) '
		+ '&& anotherLongConditionNameHereXXXXXXXXXXXXXXXXXX ? {trace(1); a;} : {trace(2); b;};\n\t}\n}';

	/** The long condition under `close`, and under `full` by its fallback. */
	private static final LONG_CLOSE: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal cfg = someLongConditionName.withAField.andAnother(argumentOne, argumentTwo) '
		+ '&& anotherLongConditionNameHereXXXXXXXXXXXXXXXXXX\n\t\t\t? {\n\t\t\t\ttrace(1);\n\t\t\t\ta;\n'
		+ '\t\t\t} : {\n\t\t\t\ttrace(2);\n\t\t\t\tb;\n\t\t\t};\n\t}\n}';

	/** A `return` whose `return cond ? {` overflows while `cond ? {` one level deeper ends exactly at the line limit. */
	private static final SRC_LIMIT: String = 'class T {\n\tfunction f() {\n'
		+ '\t\treturn someLongConditionName.withAField.andAnother(argumentOne, argumentTwo) '
		+ '&& anotherLongConditionNameHereXXXXXXXXXXXXXXXXXXXXXXX ? {trace(1); a;} : {trace(2); b;};\n\t}\n}\n';

	/** The `return` moves its value down, where `cond ? {` ends at the limit and so fits, as the host's glue probe counted it. */
	private static final LIMIT_FULL: String = 'class T {\n\tfunction f() {\n\t\treturn\n'
		+ '\t\t\tsomeLongConditionName.withAField.andAnother(argumentOne, argumentTwo) '
		+ '&& anotherLongConditionNameHereXXXXXXXXXXXXXXXXXXXXXXX ? {\n\t\t\t\ttrace(1);\n\t\t\t\ta;\n'
		+ '\t\t\t} : {\n\t\t\t\ttrace(2);\n\t\t\t\tb;\n\t\t\t};\n\t}\n}';

	/** A plain value then branch beside an object literal. */
	private static final SRC_VALUE: String = 'class T {\n\tfunction f() {\n\t\tfinal cfg = cond ? fallbackValue : {'
		+ 'name: name, receiver: receiver.name, qualified: receiver.kind == fieldAccessKind, bare: false};\n\t}\n}';

	/** The value branch under every value of the key: the collection hug it had. */
	private static final VALUE_ANY: String = 'class T {\n\tfunction f() {\n\t\tfinal cfg = cond ? fallbackValue : {\n\t\t\tname: name,\n'
		+ '\t\t\treceiver: receiver.name,\n\t\t\tqualified: receiver.kind == fieldAccessKind,\n'
		+ '\t\t\tbare: false\n\t\t};\n\t}\n}';

	/** A block then branch beside an array literal. */
	private static final SRC_ARRAY: String = 'class T {\n\tfunction f() {\n\t\tfinal cfg = cond ? {trace(1); a;} : [alpha, beta];\n\t}\n}';

	/** The array branch under `full`: the shape of the cascade. */
	private static final ARRAY_ANY: String = 'class T {\n\tfunction f() {\n\t\tfinal cfg = cond\n\t\t\t? {\n\t\t\t\ttrace(1);\n\t\t\t\ta;\n'
		+ '\t\t\t}\n\t\t\t: [\n\t\t\t\talpha,\n\t\t\t\tbeta\n\t\t\t];\n\t}\n}';

	/** An else branch that is a ternary of two blocks. */
	private static final SRC_NESTED: String =
		'class T {\n\tfunction f() {\n\t\tfinal v = a ? {trace(1); x;} : b ? {trace(2); y;} : {trace(3); z;};\n\t}\n}';

	/** The nested ternary under `full`: the outer keeps its shape, the inner joins its own blocks. */
	private static final NESTED_FULL: String = 'class T {\n\tfunction f() {\n\t\tfinal v = a\n\t\t\t? {\n\t\t\t\ttrace(1);\n\t\t\t\tx;\n\t\t\t}\n'
		+ '\t\t\t: b ? {\n\t\t\t\ttrace(2);\n\t\t\t\ty;\n\t\t\t} : {\n\t\t\t\ttrace(3);\n\t\t\t\tz;\n\t\t\t};\n\t}\n}';

	/** `wrapping.ternaryExpression` breaking with the operators trailing their lines (`afterLast`). */
	private static final AFTER_LAST: String =
		'"ternaryExpression": {"defaultWrap": "onePerLineAfterFirst", "defaultLocation": "afterLast", "rules": []}, ';

	/** The `afterLast` cascade's own shape of `SRC_BLOCKS`: `cond ?` / `{` … `} :` / `{`, with no seam. */
	private static final BLOCKS_AFTER_LAST: String = 'class T {\n\tfunction f() {\n\t\tfinal x = cond ?\n\t\t\t{\n\t\t\t\ttrace(1);\n\t\t\t\ta;\n\t\t\t} :\n'
		+ '\t\t\t{\n\t\t\t\ttrace(2);\n\t\t\t\tb;\n\t\t\t};\n\t}\n}';

	/** `wrapping.ternaryCuddledBraces: true`, the older knob that writes the `} : {` seam on its own. */
	private static final CUDDLED: String = '"ternaryCuddledBraces": true, ';

	/** The cuddle's own output of `SRC_BLOCKS`: the cascade's `cond` / `? {` with `} : {` glued. */
	private static final BLOCKS_CUDDLED: String = 'class T {\n\tfunction f() {\n\t\tfinal x = cond\n\t\t\t? {\n\t\t\t\ttrace(1);\n\t\t\t\ta;\n'
		+ '\t\t\t} : {\n\t\t\t\ttrace(2);\n\t\t\t\tb;\n\t\t\t};\n\t}\n}';

	public function new(): Void {
		super();
	}

	/** `none` is the default: an absent key writes what `none` writes, the pre-knob layout. */
	@:pin('control')
	@:killer('M-TERNARY-SEAM-IGNORES-OFF')
	public function testNoneKeepsTheCascadeShape(): Void {
		Assert.equals(TernaryBlockBranches.Off, HaxeFormat.instance.defaultWriteOptions.ternaryBlockBranches);
		Assert.equals(GATE_NONE, triviaWrite(SRC_GATE, NONE));
		Assert.equals(GATE_NONE, triviaWrite(SRC_GATE, config(null)));
	}

	/** `close`: `} : {` on one line, the `?` line and the bodies where the cascade put them. */
	@:pin('control')
	@:killer('M-TERNARY-SEAM-UNCUDDLED')
	public function testCloseJoinsTheBranchSeam(): Void {
		Assert.equals(GATE_CLOSE, triviaWrite(SRC_GATE, CLOSE));
	}

	/** `full`: `cond ? {` on the condition's line, `} : {`, the bodies one level under the statement — objects and blocks. */
	@:pin('control')
	@:killer('M-TERNARY-SEAM-NO-HUG')
	@:killer('M-TERNARY-BLOCK-BRANCHES-FULL-AS-CLOSE')
	public function testFullKeepsTheHeadOnTheConditionLine(): Void {
		Assert.equals(GATE_FULL, triviaWrite(SRC_GATE, FULL));
		Assert.equals(BLOCKS_FULL, triviaWrite(SRC_BLOCKS, FULL));
	}

	/** `full` falls back to `close` when `cond ? {` does not fit the line. */
	@:pin('control')
	@:killer('M-TERNARY-SEAM-HUG-UNPROBED')
	@:killer('M-TERNARY-SEAM-UNCUDDLED')
	public function testFullFallsBackToCloseForALongCondition(): Void {
		Assert.equals(LONG_CLOSE, triviaWrite(SRC_LONG, CLOSE));
		Assert.equals(LONG_CLOSE, triviaWrite(SRC_LONG, FULL));
	}

	/**
	 * A `cond ? {` line ending exactly at the limit fits, as a host's glue probe counts it: a `return` that moves its value
	 * down to make that line fit finds it fitting there, rather than writing the `close` shape one level deeper.
	 */
	@:pin('control')
	@:killer('M-TERNARY-SEAM-HUG-LIMIT-EXCLUSIVE')
	public function testFullHugsAHeadEndingAtTheLimit(): Void {
		Assert.equals(LIMIT_FULL, triviaWrite(SRC_LIMIT, FULL));
	}

	/** A plain value branch keeps today's layout under every value of the key. */
	@:pin('guard')
	public function testAValueBranchIsUnchanged(): Void {
		for (value in [NONE, CLOSE, FULL]) Assert.equals(VALUE_ANY, triviaWrite(SRC_VALUE, value));
	}

	/** A multi-line array branch is neither a block nor an object literal: the AST predicate declines it. */
	@:pin('control')
	@:killer('M-TERNARY-BLOCK-BRANCH-ANY')
	public function testAnArrayBranchIsUnchanged(): Void {
		Assert.equals(ARRAY_ANY, triviaWrite(SRC_ARRAY, FULL_ARRAYS));
	}

	/** An else branch that is itself a ternary keeps the outer ternary's shape; the inner one joins its own two blocks. */
	@:pin('guard')
	public function testANestedTernaryBranchKeepsTheOuterShape(): Void {
		Assert.equals(NESTED_FULL, triviaWrite(SRC_NESTED, FULL));
	}

	/** Both joined layouts are fixed points: fmt twice writes what fmt once wrote. */
	@:pin('guard')
	public function testJoinedLayoutsAreIdempotent(): Void {
		Assert.equals(GATE_CLOSE, triviaWrite(GATE_CLOSE, CLOSE));
		Assert.equals(GATE_FULL, triviaWrite(GATE_FULL, FULL));
		Assert.equals(BLOCKS_FULL, triviaWrite(BLOCKS_FULL, FULL));
		Assert.equals(LONG_CLOSE, triviaWrite(LONG_CLOSE, FULL));
	}

	/** The seam is a `beforeLast` shape: under an `afterLast` cascade `close` keeps the cascade's layout, as `none` does. */
	@:pin('control')
	@:killer('M-TERNARY-SEAM-FORCES-BEFORE-LAST')
	public function testCloseKeepsAnAfterLastCascadeShape(): Void {
		Assert.equals(BLOCKS_AFTER_LAST, triviaWrite(SRC_BLOCKS, config('close', AFTER_LAST)));
		Assert.equals(BLOCKS_AFTER_LAST, triviaWrite(SRC_BLOCKS, config('none', AFTER_LAST)));
	}

	/** On a ternary of two block branches the key decides before `ternaryCuddledBraces`; `none` leaves the cuddle its own output. */
	@:pin('control')
	@:killer('M-TERNARY-SEAM-YIELDS-TO-CUDDLE')
	public function testTheKeyTakesPrecedenceOverCuddledBraces(): Void {
		Assert.equals(BLOCKS_FULL, triviaWrite(SRC_BLOCKS, config('full', CUDDLED)));
		Assert.equals(BLOCKS_CUDDLED, triviaWrite(SRC_BLOCKS, config('none', CUDDLED)));
	}

	private inline function triviaWrite(src: String, config: String): String {
		return HxWriteFixture.triviaWrite(src, config);
	}

	/** The test config with `sameLine.ternaryBlockBranches` set to `value` (absent for null) and `extraWrapping` spliced in. */
	private static function config(value: Null<String>, extraWrapping: String = ''): String {
		final sameLine: String = value == null ? '' : '"sameLine": {"ternaryBlockBranches": "$value"}, ';
		return '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {$extraWrapping"maxLineLength": 140}, $sameLine'
			+ '"whitespace": {"bracesConfig": {"objectLiteralBraces": {"openingPolicy": "after", "closingPolicy": "before"}}}}';
	}

}
