package unit.grammar.haxe;

import utest.Assert;
import utest.Test;

using StringTools;

/**
 * The item-weight wrap conditions `anyItemWeight >= n` / `<= n` and `totalItemWeight >= n` / `<= n`: each item of a call,
 * `new`, array or object literal list weighs what the grammar's generated layout weight says (1 a name or literal, 2 an
 * expression over them, 3 a call, an object field its value), and the condition takes the extreme or the sum. Each config
 * puts one rule on `callParameter`, `objectLiteral`, `arrayWrap` and `anonType` alike; an anonymous type and a case
 * pattern are not weighed, so no weight rule fires on them, `<=` ones included.
 */
@:nullSafety(Strict)
final class HxItemWeightWrapTest extends Test {

	private static final SRC: String = 'class K {\n\tfunction f() {\n\t\tfoo(a, g(b));\n\t\tfoo(a, b + 1);\n\t\tfoo(g(a), b + 1);\n'
		+ '\t\tnew Foo(a, g(b));\n\t\tvar o = {a: f(), b: 1};\n\t\tvar p = {a: 1, b: x + 1};\n\t\tvar q = {a: f(), b: x + 1};\n'
		+ '\t\tvar r = [a, g(b)];\n\t\tswitch x {\n\t\t\tcase [Some(a), Some(b)]:\n\t\t}\n\t}\n\n\tfunction h(o:{a:Int, b:Int}) {}\n}';

	/** `foo(g(a), b + 1)` and `{a: f(), b: x + 1}`: no atom among the items, weights summing to five. */
	private static final HEAVY_CALL: String = '\t\tfoo(\n\t\t\tg(a),\n\t\t\tb + 1\n\t\t);\n';

	private static final HEAVY_OBJECT: String = '\t\tvar q = {\n\t\t\ta: f(),\n\t\t\tb: x + 1\n\t\t};\n';
	private static final BROKEN_PATTERN: String = '\t\tswitch x {\n\t\t\tcase [\n\t\t\t\tSome(\n\t\t\t\t\ta\n\t\t\t\t),\n'
		+ '\t\t\t\tSome(\n\t\t\t\t\tb\n\t\t\t\t)\n\t\t\t]:\n\t\t}\n\t}\n\n\tfunction h(o:{\n\t\ta:Int,\n\t\tb:Int\n\t}) {}\n}';
	private static final FLAT_PATTERN: String =
		'\t\tswitch x {\n\t\t\tcase [Some(a), Some(b)]:\n\t\t}\n\t}\n\n\tfunction h(o:{a:Int, b:Int}) {}\n}';

	/** The lists with a call among their items break; `foo(a, b + 1)` and `{a: 1, b: x + 1}` stay on one line. */
	private static final ANY_AT_LEAST_OUT: String = 'class K {\n\tfunction f() {\n\t\tfoo(\n\t\t\ta,\n\t\t\tg(b)\n\t\t);\n'
		+ '\t\tfoo(a, b + 1);\n$HEAVY_CALL\t\tnew Foo(\n\t\t\ta,\n\t\t\tg(b)\n\t\t);\n\t\tvar o = {\n\t\t\ta: f(),\n\t\t\tb: 1\n\t\t};\n'
		+ '\t\tvar p = {a: 1, b: x + 1};\n$HEAVY_OBJECT\t\tvar r = [\n\t\t\ta,\n\t\t\tg(b)\n\t\t];\n$FLAT_PATTERN';

	/** Only the lists with no atom among their items break. */
	private static final ANY_AT_MOST_OUT: String = 'class K {\n\tfunction f() {\n\t\tfoo(a, g(b));\n\t\tfoo(a, b + 1);\n$HEAVY_CALL'
		+ '\t\tnew Foo(a, g(b));\n\t\tvar o = {a: f(), b: 1};\n\t\tvar p = {a: 1, b: x + 1};\n$HEAVY_OBJECT\t\tvar r = [a, g(b)];\n'
		+ BROKEN_PATTERN;

	/** Only the lists whose weights sum to five break. */
	private static final TOTAL_AT_LEAST_OUT: String = 'class K {\n\tfunction f() {\n\t\tfoo(a, g(b));\n\t\tfoo(a, b + 1);\n$HEAVY_CALL'
		+ '\t\tnew Foo(a, g(b));\n\t\tvar o = {a: f(), b: 1};\n\t\tvar p = {a: 1, b: x + 1};\n$HEAVY_OBJECT\t\tvar r = [a, g(b)];\n'
		+ FLAT_PATTERN;

	/** Only the lists whose weights sum to three stay on one line. */
	private static final TOTAL_AT_MOST_OUT: String = 'class K {\n\tfunction f() {\n\t\tfoo(\n\t\t\ta,\n\t\t\tg(b)\n\t\t);\n'
		+ '\t\tfoo(a, b + 1);\n$HEAVY_CALL\t\tnew Foo(\n\t\t\ta,\n\t\t\tg(b)\n\t\t);\n\t\tvar o = {\n\t\t\ta: f(),\n\t\t\tb: 1\n\t\t};\n'
		+ '\t\tvar p = {a: 1, b: x + 1};\n$HEAVY_OBJECT\t\tvar r = [\n\t\t\ta,\n\t\t\tg(b)\n\t\t];\n$BROKEN_PATTERN';

	/** An object literal whose second field is a `#if` group. */
	private static final GROUP_SRC: String = 'class K {\n\tfunction f() {\n\t\tvar q = {a: 1, #if x b: 2 #end};\n\t}\n}';

	public function new(): Void {
		super();
	}

	/** `anyItemWeight >= 3`: a list with a call among its items breaks, in calls, `new`, arrays and object literals. */
	@:pin('control')
	@:killer('M-ITEM-WEIGHT-ANY-AT-LEAST-OFF')
	public function testAnyItemWeightAtLeast(): Void {
		Assert.equals(ANY_AT_LEAST_OUT, write(SRC, config('noWrap', 'anyItemWeight >= n', 3, 'onePerLine')));
	}

	/** `anyItemWeight <= 1`: a list keeps one line while some item is an atom. */
	@:pin('control')
	@:killer('M-ITEM-WEIGHT-ANY-AT-MOST-OFF')
	public function testAnyItemWeightAtMost(): Void {
		Assert.equals(ANY_AT_MOST_OUT, write(SRC, config('onePerLine', 'anyItemWeight <= n', 1, 'noWrap')));
	}

	/** `totalItemWeight >= 5`: the items' weights are summed, so a call beside an expression breaks and beside a name does not. */
	@:pin('control')
	@:killer('M-ITEM-WEIGHT-TOTAL-AT-LEAST-OFF')
	public function testTotalItemWeightAtLeast(): Void {
		Assert.equals(TOTAL_AT_LEAST_OUT, write(SRC, config('noWrap', 'totalItemWeight >= n', 5, 'onePerLine')));
	}

	/** `totalItemWeight <= 3`: a list keeps one line while its items' weights sum to no more than three. */
	@:pin('control')
	@:killer('M-ITEM-WEIGHT-TOTAL-AT-MOST-OFF')
	public function testTotalItemWeightAtMost(): Void {
		Assert.equals(TOTAL_AT_MOST_OUT, write(SRC, config('onePerLine', 'totalItemWeight <= n', 3, 'noWrap')));
	}

	/** A list the grammar does not weigh (an anonymous type, a case pattern) fails a `<=` rule rather than summing to zero. */
	@:pin('control')
	@:killer('M-ITEM-WEIGHT-UNWEIGHED-FIRES')
	public function testUnweighedListFailsAtMostRule(): Void {
		Assert.isTrue(write(SRC, config('onePerLine', 'totalItemWeight <= n', 3, 'noWrap')).endsWith(BROKEN_PATTERN));
	}

	/** A case pattern is not weighed: its enum-constructor items would read as calls, and no `>=` rule fires on it. */
	@:pin('control')
	@:killer('M-ITEM-WEIGHT-PATTERN-WEIGHED')
	public function testCasePatternIsNotWeighed(): Void {
		Assert.isTrue(write(SRC, config('noWrap', 'anyItemWeight >= n', 3, 'onePerLine')).endsWith(FLAT_PATTERN));
	}

	/** A `#if` field group weighs as unjoinable: an `anyItemWeight >= 9` rule breaks the literal, one at 10 does not. */
	@:pin('control')
	@:killer('M-ITEM-WEIGHT-GROUP-LIGHT')
	public function testConditionalFieldGroupWeighsUnjoinable(): Void {
		Assert.equals(
			'class K {\n\tfunction f() {\n\t\tvar q = {\n\t\t\ta: 1,\n\t\t\t#if x b: 2 #end\n\t\t};\n\t}\n}',
			write(GROUP_SRC, config('noWrap', 'anyItemWeight >= n', 9, 'onePerLine'))
		);
		Assert.equals(GROUP_SRC, write(GROUP_SRC, config('noWrap', 'anyItemWeight >= n', 10, 'onePerLine')));
	}

	/** An enum-constructor case pattern parses as a call but is not weighed, so its arguments never read as calls. */
	@:pin('control')
	@:killer('M-ITEM-WEIGHT-CALL-PATTERN-WEIGHED')
	public function testCallPatternIsNotWeighed(): Void {
		final src: String = 'class K {\n\tfunction f() {\n\t\tswitch x {\n\t\t\tcase Foo(a, Bar(b)):\n\t\t}\n\t}\n}';
		Assert.equals(src, write(src, config('noWrap', 'anyItemWeight >= n', 3, 'onePerLine')));
	}

	/**
	 * The arguments of a call that is a segment of a method chain are not weighed (the chain writes them, with no item
	 * facts): the documented exclusion, so the segment keeps its line where the same call alone breaks.
	 */
	@:pin('guard')
	public function testChainSegmentArgsAreNotWeighed(): Void {
		Assert.equals(
			'class K {\n\tfunction f() {\n\t\tobj.call(a, g(b)).next(c, d);\n\t\tobj.call(\n\t\t\ta,\n\t\t\tg(b)\n\t\t);\n\t}\n}',
			write(
				'class K {\n\tfunction f() {\n\t\tobj.call(a, g(b)).next(c, d);\n\t\tobj.call(a, g(b));\n\t}\n}',
				config('noWrap', 'anyItemWeight >= n', 3, 'onePerLine')
			)
		);
	}

	private inline function write(src: String, config: String): String {
		return HxWriteFixture.triviaWrite(src, config);
	}

	/** One rule `cond n -> mode` over a `fallback` default, the same on every list kind the test reads. */
	private static function config(fallback: String, cond: String, n: Int, mode: String): String {
		final wrap: String = '{"defaultWrap":"$fallback","rules":[{"conditions":[{"cond":"$cond","value":$n}],"type":"$mode"}]}';
		return '{"indentation":{"character":"tab","tabWidth":4},"wrapping":{"maxLineLength":140,"callParameter":$wrap,'
			+ '"objectLiteral":$wrap,"arrayWrap":$wrap,"anonType":$wrap}}';
	}

}
