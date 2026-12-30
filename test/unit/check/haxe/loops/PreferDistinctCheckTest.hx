package unit.check.haxe.loops;

import anyparse.check.LintConfig;
import anyparse.check.Severity;
import anyparse.check.haxe.loops.PreferDistinct;
import anyparse.query.CanonicalEdit;

using Lambda;

/** `prefer-distinct`: a fresh array filled by a loop that pushes only what it lacks becomes a call of the distinct helper. */
class PreferDistinctCheckTest extends Test {

	private static final ENABLED: String = '{"rules":{"prefer-distinct":{"enabled":true}}}';
	private static final NAMED: String = '{"rules":{"prefer-distinct":{"enabled":true,"distinct":"lib.Uniq.of"}}}';
	private static final BROKEN: String = '{"rules":{"prefer-distinct":{"enabled":true,"distinct":"lib.Gone.of"}}}';

	private static final ARRAYS: String = 'package anyparse.util;\nclass Arrays {\n'
		+ '\tpublic static function distinct<T>(xs:Iterable<T>):Array<T> return [];\n'
		+ '\tpublic static function distinctBy<T, K>(xs:Iterable<T>, key:T->K):Array<T> return [];\n}';

	private static final UNIQ: String = 'package lib;\nclass Uniq {\n\tpublic static function of<T>(xs:Iterable<T>):Array<T> return [];\n}';
	private static final IMPORT: String = 'import anyparse.util.Arrays;\n\n';

	@:pin('control')
	@:killer('M-DISTINCT-LOOP-KEPT')
	public function testTheElementLoopBecomesDistinct(): Void {
		assertFixed(
			'final out:Array<Item> = Arrays.distinct(xs);\n\t\treturn out;',
			'final out:Array<Item> = [];\n\t\tfor (x in xs) if (!out.contains(x)) out.push(x);\n\t\treturn out;'
		);
	}

	@:pin('control')
	@:killer('M-DISTINCT-MAP-FORM')
	public function testAPushedExpressionIsMappedFirst(): Void {
		assertFixed(
			'final out:Array<Int> = Arrays.distinct(xs.map(x -> x.a));\n\t\treturn out;',
			'final out:Array<Int> = [];\n\t\tfor (x in xs) {\n\t\t\tif (!out.contains(x.a)) out.push(x.a);\n\t\t}\n\t\treturn out;'
		);
	}

	@:pin('control')
	@:killer('M-DISTINCT-BY-KEY-FORM')
	public function testAKeyedExistsGuardBecomesDistinctBy(): Void {
		assertFixed(
			'final out:Array<Item> = Arrays.distinctBy(xs, x -> x.a);\n\t\treturn out;',
			'final out:Array<Item> = [];\n\t\tfor (x in xs) if (!out.exists(k -> k.a == x.a)) out.push(x);\n\t\treturn out;'
		);
	}

	@:pin('control')
	@:killer('M-DISTINCT-BY-KEY-SAME')
	public function testAnExistsGuardOnTwoKeysIsNotFlagged(): Void {
		assertUnflagged('final out:Array<Item> = [];\n\t\tfor (x in xs) if (!out.exists(k -> k.a == x.b)) out.push(x);\n\t\treturn out;');
	}

	@:pin('control')
	@:killer('M-DISTINCT-OUT-READ-IN-LOOP')
	public function testTheArrayReadInsideTheLoopIsNotFlagged(): Void {
		assertUnflagged(
			'final out:Array<Int> = [];\n\t\tfor (x in xs) if (!out.contains(x.a + out.length)) out.push(x.a + out.length);\n'
			+ '\t\treturn out;'
		);
	}

	@:pin('control')
	@:killer('M-DISTINCT-GUARD-SAME')
	public function testAGuardOnAnotherExpressionIsNotFlagged(): Void {
		assertUnflagged('final out:Array<Int> = [];\n\t\tfor (x in xs) if (!out.contains(x.a)) out.push(x.b);\n\t\treturn out;');
	}

	@:pin('control')
	@:killer('M-DISTINCT-FRESH')
	public function testAnArrayNotFreshIsNotFlagged(): Void {
		assertUnflagged('final out:Array<Item> = [xs[0]];\n\t\tfor (x in xs) if (!out.contains(x)) out.push(x);\n\t\treturn out;');
	}

	@:pin('control')
	@:killer('M-DISTINCT-NO-HELPER')
	public function testWithoutTheHelperTheFindingHasNoFix(): Void {
		final src: String = source('final out:Array<Item> = [];\n\t\tfor (x in xs) if (!out.contains(x)) out.push(x);\n\t\treturn out;');
		final run: FixRun = CheckFixture.fixRun(
			new PreferDistinct(), [{ file: 'C.hx', source: src }], 'C.hx', null, _ -> LintConfig.parse(ENABLED)
		);
		Assert.equals(1, run.violations.length);
		Assert.isTrue(run.violations[0].message.indexOf('no fix') >= 0, run.violations[0].message);
		Assert.equals(0, run.edits.length);
	}

	@:pin('control')
	@:killer('M-DISTINCT-ARRAY-PROOF')
	public function testAnIterableOfAnotherTypeHasNoFix(): Void {
		final run: FixRun = runOn(
			'final out:Array<Int> = [];\n\t\tfor (v in m) if (!out.contains(v)) out.push(v);\n\t\treturn out;', ENABLED
		);
		Assert.equals(1, run.violations.length);
		Assert.equals(0, run.edits.length);
	}

	@:pin('control')
	@:killer('M-DISTINCT-COMMENT')
	public function testACommentInsideTheLoopKeepsIt(): Void {
		final run: FixRun = runOn(
			'final out:Array<Item> = [];\n\t\tfor (x in xs) {\n\t\t\t// first one wins\n\t\t\tif (!out.contains(x)) out.push(x);\n\t\t}\n'
			+ '\t\treturn out;',
			ENABLED
		);
		Assert.equals(1, run.violations.length);
		Assert.equals(0, run.edits.length);
	}

	@:pin('control')
	@:killer('M-DISTINCT-OPTION')
	public function testTheOptionNamesTheProjectsHelper(): Void {
		final src: String = source('final out:Array<Item> = [];\n\t\tfor (x in xs) if (!out.contains(x)) out.push(x);\n\t\treturn out;');
		final run: FixRun = runOn(
			'final out:Array<Item> = [];\n\t\tfor (x in xs) if (!out.contains(x)) out.push(x);\n\t\treturn out;', NAMED
		);
		Assert.equals(
			'import lib.Uniq;\n\n' + source('final out:Array<Item> = Uniq.of(xs);\n\t\treturn out;'),
			CanonicalEdit.applyEdits(src, run.edits)
		);
	}

	@:pin('control')
	@:killer('M-DISTINCT-CONFIG-ERROR')
	public function testAPathTheIndexLacksIsAConfigurationError(): Void {
		final run: FixRun = runOn(
			'final out:Array<Item> = [];\n\t\tfor (x in xs) if (!out.contains(x)) out.push(x);\n\t\treturn out;', BROKEN
		);
		Assert.equals(0, run.edits.length);
		Assert.isTrue(run.violations.exists(v -> v.severity == Severity.Error && v.message.indexOf('lib.Gone.of') >= 0));
	}

	/** The guard's `==` runs the key type's overload; the helper's map and `contains` would not, so the finding gets no fix. */
	@:pin('control')
	@:killer('M-DISTINCT-OVERLOADED-EQ')
	public function testAKeyWhoseEqualityIsOverloadedHasNoFix(): Void {
		final ci: String = 'abstract Ci(String) from String {\n\t@:op(A == B) static function eq(a:Ci, b:Ci):Bool return true;\n}\n\n'
			+ 'class C {\n\n\tfunction f(xs:Array<{n:Ci}>):Array<{n:Ci}> {\n\t\tfinal out:Array<{n:Ci}> = [];\n'
			+ '\t\tfor (x in xs) if (!out.exists(k -> k.n == x.n)) out.push(x);\n\t\treturn out;\n\t}\n}';
		final run: FixRun = CheckFixture.fixRun(new PreferDistinct(), [
			{ file: 'C.hx', source: ci },
			{ file: 'anyparse/util/Arrays.hx', source: ARRAYS }
		], 'C.hx', null, _ -> LintConfig.parse(ENABLED));
		Assert.equals(1, run.violations.length);
		Assert.notNull(run.violations[0]?.declineReason);
		Assert.equals(0, run.edits.length);
	}

	private function assertFixed(expected: String, statements: String): Void {
		final src: String = source(statements);
		Assert.equals(IMPORT + source(expected), CanonicalEdit.applyEdits(src, runOn(statements, ENABLED).edits));
	}

	private function assertUnflagged(statements: String): Void {
		Assert.equals(0, runOn(statements, ENABLED).violations.length);
	}

	private function runOn(statements: String, config: String): FixRun {
		return CheckFixture.fixRun(new PreferDistinct(), [
			{ file: 'C.hx', source: source(statements) },
			{ file: 'anyparse/util/Arrays.hx', source: ARRAYS },
			{ file: 'lib/Uniq.hx', source: UNIQ },
			{ file: 'String.hx', source: 'extern class String { function toString():String; }' }
		], 'C.hx', null, _ -> LintConfig.parse(config));
	}

	private function source(statements: String): String {
		return 'class Item {\n\tpublic var a:Int;\n\tpublic var b:Int;\n}\n\nclass C {\n\n'
			+ '\tfunction f(xs:Array<Item>, m:Map<String, Int>):Array<Dynamic> {\n\t\t$statements\n\t}\n}';
	}

}
