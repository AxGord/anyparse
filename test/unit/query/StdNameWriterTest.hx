package unit.query;

import anyparse.check.Check;
import anyparse.check.LintConfig;
import anyparse.check.SourceEntry;
import anyparse.check.common.control.ComparisonToBoolean;
import anyparse.check.common.design.ExtractRepeatedExpression;
import anyparse.check.common.design.PreferReadOnlyArray;
import anyparse.check.common.loops.UnusedLoopBinder;
import anyparse.check.common.nullsafety.PreferNullGuardedLoop;
import anyparse.check.common.types.ExplicitLocalType;
import anyparse.check.common.types.ExplicitType;
import anyparse.check.common.unused.DeadStore;
import anyparse.check.common.unused.UnusedLocal;
import anyparse.check.haxe.expressions.PreferCompareFunction;
import anyparse.check.haxe.expressions.SubstrNegativeStart;
import anyparse.query.CanonicalEdit;
import unit.CheckFixture;

using StringTools;
using Lambda;

/**
 * Every rule that reads a std name asks what the name means in the file that WRITES it: in a file of another package the
 * std's own, in a file importing the project's namesake that one, and off a member of another file whatever that file sees.
 */
class StdNameWriterTest extends Test {

	/** The file the rules read, in a package that sees no namesake by itself. */
	private static final USE: String = 'y/Use.hx';

	private static final MAP: String = 'class Map<K, V> {\n\n\tpublic function exists(k: K) return null;\n\n}';

	/** A class `x.Holder` typing its members by what `x` sees. */
	private static final HOLDER: String = 'package x;\n\nclass Holder {\n\n\tpublic final items: Array<Int> = [];\n\n\tpublic final '
		+ 'map: Map<String, String> = [];\n\n\tpublic final maybe: Null<Array<Int>> = null;\n\n\tpublic final name: String = "";\n\n}\n';

	public function testAMethodTheTableAnswersForIsTheStdMaps(): Void {
		final src: (String, String) -> String = (head, read) ->
			'package y;\n$head\nclass Use {\n\n\tfunction f(m: Map<String, String>, h: x.Holder): Void {\n'
				+ '\t\tvar b = $read.exists("k") != false;\n\t}\n\n}\n';
		final count: (String, Bool) -> Int = (text, shadowed) -> found(new ComparisonToBoolean(), text, shadowed ? ['Map' => MAP] : []);
		Assert.equals(1, count(src('', 'm'), true), 'a parameter');

		Assert.equals(0, count(src('import x.Map;', 'm'), true), 'the project\'s own');
		Assert.equals(1, count(src('', 'h.map'), false), 'a member of another file');
		Assert.equals(0, count(src('', 'h.map'), true), 'typed where the project\'s own is seen');
	}

	public function testAnEmptyFallbackIsOfTheStdArray(): Void {
		final src: (String, String) -> String = (head, read) ->
			'package y;\n$head\nclass Use {\n\n\tfunction f(xs: Null<Array<Int>>, h: x.Holder): Void {\n\t\tfor (x in $read ?? []) '
				+ 'trace(x);\n\t}\n\n}\n';
		final offered: (String, Bool) -> Bool = (text, shadowed) -> {
			final vs: Array<Violation> = violations(new PreferNullGuardedLoop(), text, shadowed ? ['Array' => 'class Array<T> {}'] : []);
			return vs.length == 1 && vs[0].message.contains('can be a null guard');
		};
		Assert.isTrue(offered(src('', 'xs'), true), 'a parameter');
		Assert.isFalse(offered(src('import x.Array;', 'xs'), true), 'the project\'s own');
		Assert.isTrue(offered(src('', 'h.maybe'), false), 'a member of another file');
		Assert.isFalse(offered(src('', 'h.maybe'), true), 'typed where the project\'s own is seen');
	}

	public function testAnElementReadFromTheStdContainerIsAnnotated(): Void {
		final edits: (String, String) -> Array<String> = (head, type) -> {
			final files: Array<SourceEntry> = project(
				'package y;\n$head\nclass Use {\n\n\tfunction f(xs: $type): Void {\n\t\tfinal e = xs[0];\n\t}\n\n}\n',
				['Array' => 'class Array<T> {}']
			);
			return CheckFixture.fixRun(new ExplicitLocalType(), files, USE, null, _ -> LintConfig.parse('{}')).edits.map(e -> e.text);
		};
		final wide: Int -> String = width -> '{${''.rpad('a', width - 6)}:Int}';
		final long: String = 'Map<${''.rpad('K', 50)},${''.rpad('V', 50)}>';
		Assert.same([':Int'], edits('', 'Array<Int>'), 'the std\'s own');
		Assert.same([], edits('import x.Array;', 'Array<Int>'), 'the project\'s own');
		Assert.same([], edits('', 'Map<String>'), 'an argument the type does not write');
		Assert.same([':$long'], edits('', 'Array<$long>'), 'only a structure is capped');
		Assert.same([':${wide(80)}'], edits('', 'Array<${wide(80)}>'), 'a structure at the cap');
		Assert.same([], edits('', 'Array<${wide(81)}>'), 'one over it');
	}

	public function testAMacroReturnsTheStdContextsCompanion(): Void {
		final edits: (String, String) -> Int = (head, value) ->
			fixRun(
				new ExplicitType(),
				'package y;\n$head\nclass Use {\n\n\tmacro static function t(b: Bool) {\n\t\tif (b) return $value;\n\t\treturn macro 1;\n'
				+ '\t}\n\n}\n',
				[
					'Context' => 'class Context {\n\n\tpublic static function error(a: Int): Int return a;\n\n}'
				]
			).edits.length;
		for (value in [
			'Context.error("no", null)',
			'(Context.error("no", null))',
			'b ? Context.error("no", null) : macro 2',
			'b ? macro 2 : Context.error("no", null)'
		]) {
			Assert.isTrue(edits('import haxe.macro.Context;', value) > 0, value);
			Assert.equals(0, edits('import x.Context;', value), 'the project\'s own: $value');
		}
		for (value in ['', 'cast macro 2', 'Std.string(1)'])
			Assert.equals(0, edits('import haxe.macro.Context;', value), 'no proof: $value');
	}

	public function testAStoreOfAStdCallIsDropped(): Void {
		final kept: (String, String) -> Bool = (head, value) ->
			fixedText(
				new DeadStore(),
				'package y;\n$head\nclass Use {\n\n\tfunction f(v: Float): Dynamic {\n\t\tvar x: Dynamic = null;\n\t\ttrace(x);\n\t\tx = '
				+ '$value;\n\t\tx = true;\n\t\treturn x;\n\t}\n\n}\n',
				[
					'Std' => 'class Std {\n\n\tpublic static function int(v: Float): Int return 0;\n\n}'
				]
			).contains(value);
		Assert.isFalse(kept('', 'Std.int(v)'), 'the std\'s own');
		Assert.isTrue(kept('import x.Std;', 'Std.int(v)'), 'the project\'s own');
		Assert.isTrue(kept('', 'new Own(Std.int)'), 'a construction runs a constructor');
	}

	public function testABareReflectCompareIsTheStds(): Void {
		final json: String = '{"rules":{"prefer-compare-function":{"enabled":true,"compare":{"Int":"x.Order.ints"}}}}';
		final count: String -> Int = head ->
			violations(
				new PreferCompareFunction(),
				'package y;\n$head\nclass Use {\n\n\tfunction f(xs: Array<Int>): Void {\n\t\txs.sort(Reflect.compare);\n\t}\n\n}\n',
				[
					'Reflect' => 'class Reflect {\n\n\tpublic static function compare(a: Int, b: Int): Int return 0;\n\n}',
					'Order' => 'class Order {\n\n\tpublic static function ints(a: Int, b: Int): Int return 0;\n\n}'
				],
				_ -> LintConfig.parse(json)
			).length;
		Assert.equals(1, count(''), 'the std\'s own');
		Assert.equals(0, count('import x.Reflect;'), 'the project\'s own');
	}

	/** A construction runs a constructor whatever its first argument is. */
	public function testAConstructionOverAStdFunctionVoidsTheBound(): Void {
		final count: String -> Int = call ->
			CheckFixture.violations(
				new SubstrNegativeStart(),
				'class C {\n\n\tvar n: Int;\n\n\tfunction f(s: String, k: Int): Void {\n\t\tif (this.n > k) {\n\t\t\t$call;\n\t\t\ttrace('
				+ 's.substr(this.n - k));\n\t\t}\n\t}\n\n}\n'
			)
				.length;
		Assert.equals(1, count('new Own(Std.int)'));
		Assert.equals(0, count('Std.int(1.5)'));
	}

	public function testARepeatedStdCallIsExtracted(): Void {
		final count: (String, String, Array<String>) -> Int = (head, call, names) ->
			found(
				new ExtractRepeatedExpression(),
				'package y;\n$head\nclass Use {\n\n\tfunction f(v: Float, s: String, h: x.Holder): Void {\n\t\tk($call);\n\t\tk($call);\n'
				+ '\t\tk($call);\n\t}\n\n}\n',
				[ for (name in names) name => 'class $name {}' ]
			);
		Assert.equals(1, count('', 'Std.int(v)', ['Std']), 'a static of the std\'s own');
		Assert.equals(0, count('import x.Std;', 'Std.int(v)', ['Std']), 'of the project\'s own');
		Assert.equals(1, count('', 's.charAt(0)', ['String']), 'a method of the std\'s string');
		Assert.equals(0, count('import x.String;', 's.charAt(0)', ['String']), 'of the project\'s own');
		Assert.equals(1, count('', 'h.name.charAt(0)', []), 'a string another file types');
		Assert.equals(0, count('', 'h.name.charAt(0)', ['String']), 'typed where the project\'s own is seen');
	}

	@:pin('control')
	@:killer('M-REACH-VIEW-QUALIFIER-LOST')
	public function testAReadOnlyViewIsTheStds(): Void {
		final flagged: (String, String, String) -> Bool = (head, type, returned) -> {
			final files: Array<SourceEntry> = project(
				'package y;\n\n$head\n\nclass Use {\n\n\tstatic function f(xs: $type<Int>): Array<Int> '
				+ '{\n\t\treturn $returned;\n\t}\n\n\tstatic function main(): Void {\n\t\ttrace(f([]).length);\n\t}\n\n}\n',
				['ReadOnlyArray' => 'abstract ReadOnlyArray<T>(Array<T>) from Array<T> {}']
			);
			final config: LintConfig = LintConfig.parse('{"rules": {"prefer-read-only-array": {"closedWorld": true}}}');
			return CheckFixture.violationsIn(new PreferReadOnlyArray(), files, QueryTestHelpers.projectPlugin(files), _ -> config)
				.exists(v -> v.file == USE && v.message.contains('(return type)'));
		};
		final std: String = 'import haxe.ds.ReadOnlyArray;';
		Assert.isTrue(flagged(std, 'ReadOnlyArray', 'xs.unknown()'), 'what an unlisted method answers may be shared');
		Assert.isFalse(flagged(std, 'ReadOnlyArray', 'xs.copy()'), 'a copy off the std\'s view is fresh');
		Assert.isFalse(flagged('', 'haxe.ds.ReadOnlyArray', 'xs.copy()'), 'the std\'s view, written in full');
		Assert.isTrue(flagged('', 'x.ReadOnlyArray', 'xs.copy()'), 'a copy off the project\'s own');
	}

	public function testALoopReadsTheContainerWhereItIsTyped(): Void {
		final dropped: (String, String, Bool) -> Bool = (head, body, shadowed) ->
			fixedText(
				new UnusedLoopBinder(),
				'package y;\n$head\nclass Use {\n\n\tfunction f(xs: Array<Int>, h: x.Holder): Void {\n\t\t$body\n\t}\n\n}\n',
				shadowed ? ['Array' => 'class Array<T> {}'] : []
			).contains('for (t in ');
		Assert.isTrue(dropped('', 'for (i => t in h.items) trace(t);', false), 'a member of another file');
		Assert.isFalse(dropped('', 'for (i => t in h.items) trace(t);', true), 'typed where the project\'s own is seen');

		Assert.isTrue(dropped('import haxe.ds.StringMap as SM;', 'for (i => t in xs) trace(t);', true), 'an alias of another type');
		Assert.isTrue(dropped('import Array;', 'for (i => t in xs) trace(t);', true), 'an import renaming nothing');
	}

	/** A store of what a project type's member answers stays, the member doing what it does: `x.Std` and `x.String` are not the std's. */
	@:pin('control')
	@:killer('M-STD-NAME-QUALIFIED-READ-BARE')
	@:killer('M-STD-NAME-ANNOTATION-QUALIFIER-LOST')
	public function testAStoreOfAQualifiedNamesakesCallIsKept(): Void {
		final kept: (String, String, String) -> Bool = (type, value, name) ->
			fixedText(
				new DeadStore(),
				'package y;\n\nclass Use {\n\n\tfunction f(s: $type): Dynamic {\n\t\tvar out: Dynamic = null;\n\t\ttrace(out);\n\t\tout = '
				+ '$value;\n\t\tout = true;\n\t\treturn out;\n\t}\n\n}\n',
				[name => 'class $name {}']
			).contains(value);
		Assert.isTrue(kept('Float', 'x.Std.int(s)', 'Std'), 'a static of the project\'s own');
		Assert.isTrue(kept('x.String', 's.charAt(0)', 'String'), 'a method of it');
		Assert.isFalse(kept('Float', 'Std.int(s)', 'Std'), 'the std\'s own static');
		Assert.isFalse(kept('String', 's.charAt(0)', 'String'), 'the std\'s own method');
		Assert.isTrue(kept('Null<String>', 's.charAt(0)', 'String'), 'a string that may be null');
	}

	public function testALocalOfAQualifiedNamesakesCallIsKept(): Void {
		final kept: String -> Bool = value ->
			fixedText(
				new UnusedLocal(), 'package y;\n\nclass Use {\n\n\tfunction f(): Void {\n\t\tfinal u = $value;\n\t\ttrace(1);\n\t}\n\n}\n',
				['Std' => 'class Std {}']
			).contains(value);
		Assert.isTrue(kept('x.Std.int(2)'), 'the project\'s own');
		Assert.isFalse(kept('Std.int(2)'), 'the std\'s own');
	}

	public function testAnElementOfAQualifiedNamesakeIsNotAnnotated(): Void {
		final edits: (String, String) -> Array<String> = (type, name) -> {
			final files: Array<SourceEntry> = project(
				'package y;\n\nclass Use {\n\n\tfunction f(xs: $type): Void {\n\t\tfinal e = xs[0];\n\t}\n\n}\n',
				[name => 'class $name<T> {}']
			);
			return CheckFixture.fixRun(new ExplicitLocalType(), files, USE, null, _ -> LintConfig.parse('{}')).edits.map(e -> e.text);
		};
		Assert.same([], edits('x.Array<Int>', 'Array'), 'the project\'s own');
		Assert.same([], edits('Null<x.Array<Int>>', 'Array'), 'one that may be null');
		Assert.same([':Int'], edits('Array<Int>', 'Array'), 'the std\'s own');
		Assert.same([':Null<Int>'], edits('haxe.ds.Map<Int, Int>', 'Map'), 'the std\'s own, written in full');
	}

	/** The cap counts a type as it reads without blanks, so the ones the grammar's writer places take no type past it. */
	public function testANullableStructureIsCappedWithoutItsBlanks(): Void {
		final edits: Int -> Int = width -> {
			final field: String = ''.rpad('a', width - 18);
			final files: Array<SourceEntry> = project(
				'package y;\n\nclass Use {\n\n\tfunction f(xs: Map<Int, {$field: Int, b: Int}>): Void {\n\t\tfinal e = xs[0];\n\t}\n\n}\n',
				[]
			);
			return CheckFixture.fixRun(new ExplicitLocalType(), files, USE, null, _ -> LintConfig.parse('{}')).edits.length;
		};
		Assert.equals(1, edits(80), 'at the cap with its wrapper');
		Assert.equals(0, edits(81), 'one over it');
	}

	public function testALoopOverAQualifiedNamesakeKeepsItsKeyBinder(): Void {
		final fixed: (String, String) -> String = (type, name) ->
			fixedText(
				new UnusedLoopBinder(),
				'package y;\n\nclass Use {\n\n\tfunction f(xs: $type): Void {\n\t\tfor (i => t in xs) trace(t);\n\t}\n\n}\n',
				[name => 'class $name<T> {}']
			);
		Assert.isTrue(fixed('x.Array<Int>', 'Array').contains('for (_ => t in '), 'the project\'s own');
		Assert.isTrue(fixed('Array<Int>', 'Array').contains('for (t in '), 'the std\'s own');
		Assert.isTrue(fixed('haxe.ds.List<Int>', 'List').contains('for (t in '), 'the std\'s own, written in full');
	}

	@:pin('control')
	@:killer('M-STD-NAME-TABLED-STATIC-QUALIFIER-LOST')
	public function testAMacroReturningAQualifiedNamesakesAnswerIsNoExpr(): Void {
		final edits: (String, String) -> Int = (head, value) ->
			fixRun(
				new ExplicitType(),
				'package y;\n\n$head\n\nclass Use {\n\n\tmacro static function t(b: Bool) {\n\t\tif (b) return '
				+ '$value;\n\t\treturn macro 1;\n\t}\n\n}\n',
				[
					'Context' => 'class Context {\n\n\tpublic static function error(a: String, b: Dynamic): Int return 1;\n\n}'
				]
			).edits.length;
		Assert.equals(0, edits('import haxe.macro.Context;', 'x.Context.error("no", null)'), 'the project\'s own');
		Assert.isTrue(edits('import haxe.macro.Context;', 'Context.error("no", null)') > 0, 'the std\'s own');
		Assert.isTrue(edits('', 'haxe.macro.Context.error("no", null)') > 0, 'the std\'s own, written in full');
	}

	public function testAFallbackOverAQualifiedNamesakeIsNoNullGuard(): Void {
		final offered: String -> Bool = type -> {
			final vs: Array<Violation> = violations(
				new PreferNullGuardedLoop(),
				'package y;\n\nclass Use {\n\n\tfunction f(xs: Null<$type>): Void {\n\t\tfor (t in xs ?? []) trace(t);\n\t}\n\n}\n',
				['Array' => 'class Array<T> {}']
			);
			return vs.length == 1 && vs[0].message.contains('can be a null guard');
		};
		Assert.isFalse(offered('x.Array<Int>'), 'the project\'s own');
		Assert.isTrue(offered('Array<Int>'), 'the std\'s own');
	}

	public function testARepeatedCallOnAQualifiedNamesakeIsNotExtracted(): Void {
		final count: (String, String, String) -> Int = (type, call, name) ->
			found(
				new ExtractRepeatedExpression(),
				'package y;\n\nclass Use {\n\n\tfunction f(s: $type): Void {\n\t\tk($call);\n\t\tk($call);\n\t\tk($call);\n\t}\n\n}\n',
				[name => 'class $name {}']
			);
		Assert.equals(0, count('x.String', 's.charAt(0)', 'String'), 'a method of the project\'s own');
		Assert.equals(1, count('String', 's.charAt(0)', 'String'), 'of the std\'s own');
		Assert.equals(0, count('Float', 'x.Std.int(s)', 'Std'), 'a static of the project\'s own');
		Assert.equals(1, count('Float', 'Std.int(s)', 'Std'), 'of the std\'s own');
	}

	public function testAMethodOfAQualifiedNamesakeIsNotTheTables(): Void {
		final count: String -> Int = type ->
			found(
				new ComparisonToBoolean(),
				'package y;\n\nclass Use {\n\n\tfunction f(m: $type<String, String>): Void {\n\t\tvar b = m.exists("k") != false;\n'
				+ '\t}\n\n}\n',
				['Map' => MAP]
			);
		Assert.equals(0, count('x.Map'), 'the project\'s own');
		Assert.equals(1, count('Map'), 'the std\'s own');
	}

	/** How many findings `check` has in `text`, the file `USE`, beside the namesakes `named`. */
	private static function found(check: Check, text: String, named: Map<String, String>): Int {
		return violations(check, text, named).length;
	}

	private static function violations(
		check: Check, text: String, named: Map<String, String>, ?config: (String) -> LintConfig
	): Array<Violation> {
		return CheckFixture.violationsIn(check, project(text, named), null, config).filter(v -> v.file == USE);
	}

	private static function fixRun(check: Check, text: String, named: Map<String, String>): FixRun {
		return CheckFixture.fixRun(check, project(text, named), USE);
	}

	private static function fixedText(check: Check, text: String, named: Map<String, String>): String {
		return CanonicalEdit.applyEdits(text, fixRun(check, text, named).edits);
	}

	/** `text` as `USE`, the class `x.Holder`, and each type of `named` declared in its module of `x`. */
	private static function project(text: String, named: Map<String, String>): Array<SourceEntry> {
		final files: Array<SourceEntry> = [{ file: USE, source: text }, { file: 'x/Holder.hx', source: HOLDER }];
		for (name => decl in named) files.push({ file: 'x/$name.hx', source: 'package x;\n\n$decl\n' });
		return files;
	}

}
