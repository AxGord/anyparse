package unit.grammar.haxe;

import anyparse.grammar.haxe.HaxeFormat;
import utest.Assert;
import utest.Test;

using StringTools;

/**
 * `sameLine.ternaryTailBlockMaxThenLength` — a ternary whose else branch ends in the block or collection that is its
 * only multi-line part keeps `cond ? then : f(a -> {` on one line when the then branch is no wider than the key, so
 * the block breaks and the ternary does not. Anything else keeps the `?` / `:` ladder: a wider then branch, an unset
 * key, a block in the then branch, an else prefix that breaks before the block, a head line past the limit. An else
 * literal that breaks by width alone hugs only where it fits flat neither after the joined head nor on its own `: `
 * line.
 */
@:nullSafety(Strict)
final class HxTernaryTailBlockHugTest extends Test {

	/** A sole call argument ending in an object-bodied lambda, and a call ending in a function body. */
	private static final HUG_SRC: String = 'class T {\n\tfunction f() {\n\t\tcallback(ready ? [] : updates.map(u -> {id: u.id, name: '
		+ 'u.name}));\n\t\tfinal y = ready ? null : run(function() {\n\t\t\ttrace(1);\n\t\t});\n\t}\n}';

	/** Both hug their tail block; the sole-argument call closes `}))` on one line. */
	private static final HUG: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tcallback(ready ? [] : updates.map(u -> {\n\t\t\tid: u.id,\n\t\t\tname: u.name\n\t\t}));\n'
		+ '\t\tfinal y = ready ? null : run(function() {\n\t\t\ttrace(1);\n\t\t});\n\t}\n}';

	/** The same ternaries on the ladder. */
	private static final HUG_LADDER: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tcallback(ready\n\t\t\t? []\n\t\t\t: updates.map(u -> {\n\t\t\t\tid: u.id,\n\t\t\t\tname: u.name\n\t\t\t}));\n'
		+ '\t\tfinal y = ready\n\t\t\t? null\n\t\t\t: run(function() {\n\t\t\t\ttrace(1);\n\t\t\t});\n\t}\n}';

	/** A then branch wider than the key. */
	private static final LONG_SRC: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal z = ready ? someMuchLongerThenBranchValue : updates.map(u -> {id: u.id, name: u.name});\n\t}\n}';

	private static final LONG_LADDER: String = 'class T {\n\tfunction f() {\n\t\tfinal z = ready\n\t\t\t? someMuchLongerThenBranchValue\n'
		+ '\t\t\t: updates.map(u -> {\n\t\t\t\tid: u.id,\n\t\t\t\tname: u.name\n\t\t\t});\n\t}\n}';

	/** The mirrored case: the THEN branch ends in the block. */
	private static final MIRROR_SRC: String =
		'class T {\n\tfunction f() {\n\t\tfinal m = ready ? updates.map(u -> {id: u.id, name: u.name}) : x;\n\t}\n}';

	private static final MIRROR_LADDER: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal m = ready\n\t\t\t? updates.map(u -> {\n\t\t\t\tid: u.id,\n\t\t\t\tname: u.name\n\t\t\t})\n\t\t\t: x;\n\t}\n}';

	/** An else prefix whose call puts its arguments one per line (`ARGS_ON`). */
	private static final PREFIX_SRC: String =
		'class T {\n\tfunction f() {\n\t\tfinal q = ready ? [] : someFunc(one, two, three, u -> {id: u.id, name: u.name});\n\t}\n}';

	private static final PREFIX_LADDER: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal q = ready\n\t\t\t? []\n\t\t\t: someFunc(\n\t\t\t\tone,\n\t\t\t\ttwo,\n\t\t\t\tthree,\n'
		+ '\t\t\t\tu -> {\n\t\t\t\t\tid: u.id,\n\t\t\t\t\tname: u.name\n\t\t\t\t}\n\t\t\t);\n\t}\n}';

	/** A block in an argument ahead of the tail. */
	private static final BLOCK_AHEAD_SRC: String =
		'class T {\n\tfunction f() {\n\t\tfinal b = ready ? [] : both(function() {trace(1);}, u -> {id: u.id, name: u.name});\n\t}\n}';

	private static final BLOCK_AHEAD_LADDER: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal b = ready\n\t\t\t? []\n\t\t\t: both(function() {\n\t\t\t\ttrace(1);\n'
		+ '\t\t\t}, u -> {\n\t\t\t\tid: u.id,\n\t\t\t\tname: u.name\n\t\t\t});\n\t}\n}';

	/** A flat collection ahead of the tail does not stop the hug. */
	private static final FLAT_AHEAD_SRC: String =
		'class T {\n\tfunction f() {\n\t\tfinal s = ready ? [] : someFunc([one], u -> {id: u.id, name: u.name});\n\t}\n}';

	private static final FLAT_AHEAD_HUG: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal s = ready ? [] : someFunc([one], u -> {\n\t\t\tid: u.id,\n\t\t\tname: u.name\n\t\t});\n\t}\n}';

	/** The key set. */
	private static final ON: String = config('', '"ternaryTailBlockMaxThenLength": 20');

	/** The key unset. */
	private static final OFF: String = config('', '');

	/** The key set, with a call of four or more arguments laid one per line. */
	private static final ARGS_ON: String = config(
		'"callParameter": {"rules": [{"conditions": [{"cond": "itemCount >= n", "value": 4}], "type": "onePerLine"}]}, ',
		'"ternaryTailBlockMaxThenLength": 20'
	);

	/** Array literals ending a call: the sole argument of a method call and of a `new`. */
	private static final ARRAY_SRC: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal a = ready ? [] : xs.concat([one, two]);\n\t\tfinal c = ready ? [] : new Foo([one, two]);\n\t}\n}';

	private static final ARRAY_HUG: String = 'class T {\n\tfunction f() {\n\t\tfinal a = ready ? [] : xs.concat([\n\t\t\tone,\n\t\t\ttwo\n'
		+ '\t\t]);\n\t\tfinal c = ready ? [] : new Foo([\n\t\t\tone,\n\t\t\ttwo\n\t\t]);\n\t}\n}';

	/** A function-body else branch under a then branch wider than the key. */
	private static final INLINE_SRC: String =
		'class T {\n\tfunction f() {\n\t\tfinal z = ready ? someMuchLongerThenBranchValue : run(function() {trace(1);});\n\t}\n}';

	/** `ternaryMultilineBranch: inline` keeps it glued whatever the then width. */
	private static final INLINE_HUG: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal z = ready ? someMuchLongerThenBranchValue : run(function() {\n\t\t\ttrace(1);\n\t\t});\n\t}\n}';

	/** The key set, with every array literal laid one item per line. */
	private static final ARRAYS_ON: String = config(
		'"arrayWrap": {"rules": [{"conditions": [], "type": "onePerLine"}]}, ', '"ternaryTailBlockMaxThenLength": 20'
	);

	/** The key set beside `wrapping.ternaryMultilineBranch: inline`. */
	private static final INLINE_ON: String = config('"ternaryMultilineBranch": "inline", ', '"ternaryTailBlockMaxThenLength": 20');

	/** An else literal too wide to sit flat after the joined head or on its own `: ` line. */
	private static final WIDE_SRC: String = 'class T {\n\tfunction f() {\n\t\treturn p == null ? null : {fileName: p.fileName, '
		+ 'customParams: p.customParams, methodName: p.methodName, className: p.className, lineNumber: p.lineNumber};\n\t}\n}';

	/** It hugs: the head stays on one line and the literal breaks one field per line. */
	private static final WIDE_HUG: String = 'class T {\n\tfunction f() {\n\t\treturn p == null ? null : {\n\t\t\tfileName: p.fileName,\n'
		+ '\t\t\tcustomParams: p.customParams,\n\t\t\tmethodName: p.methodName,\n\t\t\tclassName: p.className,\n'
		+ '\t\t\tlineNumber: p.lineNumber\n\t\t};\n\t}\n}';

	/** The same ternary on the ladder. */
	private static final WIDE_LADDER: String = 'class T {\n\tfunction f() {\n\t\treturn p == null\n\t\t\t? null\n\t\t\t: {\n'
		+ '\t\t\t\tfileName: p.fileName,\n\t\t\t\tcustomParams: p.customParams,\n\t\t\t\tmethodName: p.methodName,\n'
		+ '\t\t\t\tclassName: p.className,\n\t\t\t\tlineNumber: p.lineNumber\n\t\t\t};\n\t}\n}';

	/** An else literal too wide for the joined head that fits flat on its own `: ` line. */
	private static final LADDER_FIT_SRC: String = 'class T {\n\tfunction f() {\n\t\treturn p == null ? null : {fileName: p.fileName, '
		+ 'customParams: p.customParams, methodName: p.methodName, className: p.className, line: 1};\n\t}\n}';

	/** It keeps the ladder, the literal flat on the `: ` line. */
	private static final LADDER_FIT: String = 'class T {\n\tfunction f() {\n\t\treturn p == null\n\t\t\t? null\n\t\t\t: {'
		+ 'fileName: p.fileName, customParams: p.customParams, methodName: p.methodName, className: p.className, line: 1};\n\t}\n}';

	/** The wide else literal after a then branch wider than the key. */
	private static final WIDE_LONG_SRC: String = 'class T {\n\tfunction f() {\n\t\treturn p == null ? someMuchLongerThenBranchValue : '
		+ '{fileName: p.fileName, customParams: p.customParams, methodName: p.methodName, className: p.className, '
		+ 'lineNumber: p.lineNumber};\n\t}\n}';

	private static final WIDE_LONG_LADDER: String = 'class T {\n\tfunction f() {\n\t\treturn p == null\n'
		+ '\t\t\t? someMuchLongerThenBranchValue\n\t\t\t: {\n\t\t\t\tfileName: p.fileName,\n\t\t\t\tcustomParams: p.customParams,\n'
		+ '\t\t\t\tmethodName: p.methodName,\n\t\t\t\tclassName: p.className,\n\t\t\t\tlineNumber: p.lineNumber\n\t\t\t};\n\t}\n}';

	/** The key set, with object literals re-laid by width alone. */
	private static final WIDTH_ON: String = widthConfig('"ternaryTailBlockMaxThenLength": 20');

	/** The key unset, with object literals re-laid by width alone. */
	private static final WIDTH_OFF: String = widthConfig('');

	/**
	 * A then-branch literal too wide for either line before an else that ends in a lambda's object body, so the key
	 * reaches the ternary, and a key wide enough to admit the literal as a then branch.
	 */
	private static final THEN_WIDE_SRC: String = 'class T {\n\tfunction f() {\n'
		+ '\t\treturn c ? {fileName: p.fileName, customParams: p.customParams, methodName: p.methodName, '
		+ 'className: p.className, lineNumber: p.lineNumber} : f(u -> {k: 1});\n\t}\n}';

	/** It keeps the ladder: only an else branch hugs the head, as `c ? {` would hide the `: f(…)` below the literal. */
	private static final THEN_WIDE_LADDER: String = 'class T {\n\tfunction f() {\n\t\treturn c\n\t\t\t? {\n\t\t\t\tfileName: p.fileName,\n'
		+ '\t\t\t\tcustomParams: p.customParams,\n\t\t\t\tmethodName: p.methodName,\n\t\t\t\tclassName: p.className,\n'
		+ '\t\t\t\tlineNumber: p.lineNumber\n\t\t\t}\n\t\t\t: f(u -> {k: 1});\n\t}\n}';

	/** The key wide enough for any then branch, with object literals re-laid by width alone. */
	private static final WIDTH_WIDE_KEY: String = widthConfig('"ternaryTailBlockMaxThenLength": 200');

	public function new(): Void {
		super();
	}

	public function testTheDefaultIsOff(): Void {
		Assert.equals(0, HaxeFormat.instance.defaultWriteOptions.ternaryTailBlockMaxThenLength, 'hxq keeps the ladder it always wrote');
	}

	@:pin('control')
	@:killer('M-TERNARY-TAIL-HUG-NONE')
	public function testAShortThenHugsTheTailBlock(): Void {
		Assert.equals(HUG, HxWriteFixture.triviaWrite(HUG_SRC, ON));
		Assert.equals(HUG, HxWriteFixture.triviaWrite(HUG_LADDER, ON), 'the source layout is not read');
		Assert.equals(HUG, HxWriteFixture.plainWrite(HUG_SRC, ON), 'the plain writer hugs too');
	}

	@:pin('control')
	@:killer('M-TERNARY-TAIL-HUG-NO-THEN-CAP')
	public function testALongThenKeepsTheLadder(): Void {
		Assert.equals(LONG_LADDER, HxWriteFixture.triviaWrite(LONG_SRC, ON));
	}

	@:pin('control')
	@:killer('M-TERNARY-TAIL-HUG-OPTION-IGNORED')
	public function testAnUnsetKeyKeepsTheLadder(): Void {
		Assert.equals(HUG_LADDER, HxWriteFixture.triviaWrite(HUG_SRC, OFF));
		Assert.equals(HUG_LADDER, HxWriteFixture.triviaWrite(HUG, OFF));
	}

	@:pin('guard')
	public function testTheMirroredCaseIsUntouched(): Void {
		Assert.equals(MIRROR_LADDER, HxWriteFixture.triviaWrite(MIRROR_SRC, ON));
		Assert.equals(MIRROR_LADDER, HxWriteFixture.triviaWrite(MIRROR_SRC, OFF));
	}

	@:pin('control')
	@:killer('M-TERNARY-TAIL-HUG-ANY-TAIL-CLOSE')
	public function testAMultiLinePrefixKeepsTheLadder(): Void {
		Assert.equals(PREFIX_LADDER, HxWriteFixture.triviaWrite(PREFIX_SRC, ARGS_ON));
	}

	@:pin('control')
	@:killer('M-TERNARY-TAIL-HUG-BLOCK-AHEAD')
	public function testABlockAheadOfTheTailKeepsTheLadder(): Void {
		Assert.equals(BLOCK_AHEAD_LADDER, HxWriteFixture.triviaWrite(BLOCK_AHEAD_SRC, ARGS_ON));
		Assert.equals(FLAT_AHEAD_HUG, HxWriteFixture.triviaWrite(FLAT_AHEAD_SRC, ARGS_ON));
	}

	@:pin('control')
	@:killer('M-TERNARY-TAIL-HUG-NO-WIDTH-GUARD')
	public function testAHeadPastTheLimitKeepsTheLadder(): Void {
		final fits: String = ''.lpad('c', 100);
		Assert.equals(
			'class T {\n\tfunction f() {\n\t\tfinal w = $fits ? [] : xs.map(u -> {\n\t\t\tid: u.id\n\t\t});\n\t}\n}',
			HxWriteFixture.triviaWrite(widthSource(fits), ON)
		);
		final over: String = ''.lpad('c', 110);
		Assert.equals(
			'class T {\n\tfunction f() {\n\t\tfinal w = $over\n\t\t\t? []\n\t\t\t: xs.map(u -> {\n\t\t\t\tid: u.id\n\t\t\t});\n\t}\n}',
			HxWriteFixture.triviaWrite(widthSource(over), ON)
		);
	}

	@:pin('control')
	@:killer('M-TERNARY-TAIL-HUG-ARRAY-CLOSE')
	public function testAnArrayTailHugs(): Void {
		Assert.equals(ARRAY_HUG, HxWriteFixture.triviaWrite(ARRAY_SRC, ARRAYS_ON));
	}

	@:pin('control')
	@:killer('M-TERNARY-MLB-INLINE-NONE')
	public function testTheInlineLayoutWinsOverTheKey(): Void {
		Assert.equals(INLINE_HUG, HxWriteFixture.triviaWrite(INLINE_SRC, INLINE_ON));
	}

	@:pin('control')
	@:killer('M-TERNARY-WIDTH-TAIL-NONE')
	public function testAWidthBrokenLiteralHugsWhereItFitsNeitherLayout(): Void {
		Assert.equals(WIDE_HUG, HxWriteFixture.triviaWrite(WIDE_SRC, WIDTH_ON));
		Assert.equals(WIDE_HUG, HxWriteFixture.triviaWrite(WIDE_HUG, WIDTH_ON), 'a second pass changes nothing');
		Assert.equals(WIDE_HUG, HxWriteFixture.triviaWrite(WIDE_LADDER, WIDTH_ON), 'the source layout is not read');
		Assert.equals(WIDE_HUG, HxWriteFixture.plainWrite(WIDE_SRC, WIDTH_ON), 'the plain writer hugs too');
	}

	@:pin('control')
	@:killer('M-TERNARY-WIDTH-TAIL-NO-LADDER-PROBE')
	public function testAWidthLiteralThatFitsItsLadderLineKeepsTheLadder(): Void {
		Assert.equals(LADDER_FIT, HxWriteFixture.triviaWrite(LADDER_FIT_SRC, WIDTH_ON));
		Assert.equals(LADDER_FIT, HxWriteFixture.triviaWrite(LADDER_FIT, WIDTH_ON), 'a second pass changes nothing');
	}

	@:pin('control')
	@:killer('M-TERNARY-WIDTH-TAIL-NO-THEN-CAP')
	public function testAWidthLiteralAfterALongThenKeepsTheLadder(): Void {
		Assert.equals(WIDE_LONG_LADDER, HxWriteFixture.triviaWrite(WIDE_LONG_SRC, WIDTH_ON));
	}

	@:pin('control')
	@:killer('M-TERNARY-WIDTH-TAIL-OPTION-IGNORED')
	public function testAWidthLiteralWithTheKeyUnsetKeepsTheLadder(): Void {
		Assert.equals(WIDE_LADDER, HxWriteFixture.triviaWrite(WIDE_SRC, WIDTH_OFF));
		Assert.equals(WIDE_LADDER, HxWriteFixture.triviaWrite(WIDE_HUG, WIDTH_OFF));
	}

	@:pin('control')
	@:killer('M-TERNARY-WIDTH-TAIL-THEN-BRANCH')
	public function testAWidthThenLiteralKeepsTheLadder(): Void {
		Assert.equals(THEN_WIDE_LADDER, HxWriteFixture.triviaWrite(THEN_WIDE_SRC, WIDTH_WIDE_KEY));
	}

	/** A `final w = <cond> ? [] : xs.map(u -> {…})` ternary; its head line is `cond.length + 39` columns at a four-column tab. */
	private static function widthSource(cond: String): String {
		return 'class T {\n\tfunction f() {\n\t\tfinal w = $cond ? [] : xs.map(u -> {id: u.id});\n\t}\n}';
	}

	/** The shared config: `extraWrapping` (a comma-terminated JSON fragment) spliced into `wrapping`, `sameLine` as its body. */
	private static function config(extraWrapping: String, sameLine: String): String {
		return '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {$extraWrapping"maxLineLength": 140, '
			+ '"objectLiteral": {"rules": [{"conditions": [], "type": "onePerLine"}]}}, "sameLine": {$sameLine}}';
	}

	/** A config whose object literals drop their source line breaks and break one field per line only past the line limit. */
	private static function widthConfig(sameLine: String): String {
		return '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {"maxLineLength": 140, "objectLiteral": '
			+ '{"defaultWrap": "ignore", "rules": [{"conditions": [{"cond": "exceedsMaxLineLength", "value": 1}], '
			+ '"type": "onePerLine"}]}}, "sameLine": {$sameLine}}';
	}

}
