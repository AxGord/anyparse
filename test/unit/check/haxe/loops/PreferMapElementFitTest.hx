package unit.check.haxe.loops;

import anyparse.check.haxe.loops.PreferMap;

/**
 * How the type of a comprehension's body stands to the element expected where it is written: the same type, however it is
 * spelled, is rewritten; another one keeps the comprehension; a type nothing written names is flagged, and rewritten only
 * where the compiler's facts prove it (`PreferMapBodyFactsTest`).
 */
class PreferMapElementFitTest extends Test {

	@:pin('control')
	@:killer('M-PM-EXPECTED-ELEMENT-NONE')
	public function testLocalFunctionReturnIsTheElement(): Void {
		assertMapped('final ys: Array<Int> = [for (x in xs) local(x)];', 'final ys: Array<Int> = xs.map(x -> local(x));');
	}

	@:pin('control')
	@:killer('M-EF-IDENTITY-NEVER')
	public function testNullableElement(): Void {
		assertMapped('final ys: Array<Null<String>> = [for (x in xs) nullable(x)];', 'final ys: Array<Null<String>> = xs.map(nullable);');
	}

	@:pin('control')
	@:killer('M-EF-IDENTITY-NEVER')
	@:killer('M-NOMINAL-ARRAY-ELEMENT-NONE')
	public function testArrayElement(): Void {
		assertMapped('final ys: Array<Array<Int>> = [for (x in xs) many(x)];', 'final ys: Array<Array<Int>> = xs.map(many);');
	}

	@:pin('control')
	@:killer('M-EF-ABSTRACT')
	@:killer('M-EF-ABSTRACT-ARGUMENTS')
	public function testAbstractTakesTheElementOfTheArrayItIsMadeFrom(): Void {
		assertMapped('final ys: Bases = [for (x in xs) new Base(x)];', 'final ys: Bases = xs.map(x -> new Base(x));');
		assertMapped('final ys: Grid<Int> = [for (x in xs) many(x)];', 'final ys: Grid<Int> = xs.map(many);');
	}

	@:pin('control')
	@:killer('M-EF-ABSTRACT')
	public function testGenericCallInsideAGenericAbstract(): Void {
		final head: String =
			'abstract Grid<T>(Array<Array<T>>) from Array<Array<T>> {\n\tpublic function mapped<B>(f: T -> B): Grid<B> {\n\t\treturn ';
		final src: String = '$head[for (row in this) row.map(cell -> f(cell))];\n\t}\n}';
		Assert.equals(1, violations(src).length);
		Assert.equals(src, CheckFixture.fixedSource(new PreferMap(), src));
	}

	/** Each branch of a conditional is typed alone by the lambda, so the conditional fits where every branch does. */
	@:pin('control')
	@:killer('M-EF-BRANCHES')
	@:killer('M-EF-CONDITIONAL-KINDS')
	public function testConditionalFitsWhenItsBranchesDo(): Void {
		assertMapped(
			'final ys: Array<Int> = [for (x in xs) x > 0 ? local(x) : x];', 'final ys: Array<Int> = xs.map(x -> x > 0 ? local(x) : x);'
		);
		assertMapped(
			'final ys: Array<Int> = [for (x in xs) x > 0 ? (local(x)) : x];', 'final ys: Array<Int> = xs.map(x -> x > 0 ? (local(x)) : x);'
		);
		assertKept('final ys: Array<Base> = [for (x in xs) x > 0 ? new Sub(x) : new Base(x)];');
	}

	@:pin('control')
	@:killer('M-EF-NULLABLE-ARRAY')
	public function testNullableArrayPassesItsElement(): Void {
		assertMapped('final ys: Null<Array<Int>> = [for (x in xs) local(x)];', 'final ys: Null<Array<Int>> = xs.map(x -> local(x));');
	}

	@:pin('control')
	@:killer('M-EF-UNPROVEN')
	@:killer('M-EF-CALL-NOT-AN-OPERAND')
	public function testBodyOfNoWrittenTypeIsFlagged(): Void {
		assertFlagged('final ys: Array<Base> = [for (x in xs) inferred(1, x)];');
		assertFlagged('final ys: Array<Base> = ns.length == 0 ? [] : [for (x in xs) inferred(1, x)];');
	}

	/** Type arguments the value does not write, and a type parameter it returns, are the compiler's to infer. */
	@:pin('control')
	@:killer('M-EF-UNPROVEN')
	public function testInferredTypeArgumentsAreFlagged(): Void {
		assertFlagged('final ys: Array<Box<Int>> = [for (x in xs) new Box(x)];');
		assertFlagged('final ys: Array<Later<Int>> = [for (x in xs) new Later(local, x)];');
		assertFlagged('final ys: Array<Int> = [for (x in xs) same(x)];');
	}

	/** An abstract declared in two `#if` branches, or written without its defaulted type argument, does not say its array. */
	@:pin('control')
	@:killer('M-EF-UNREAD-EXPECTATION')
	public function testAbstractThatDoesNotSayItsArrayIsFlagged(): Void {
		assertFlagged('final ys: Two = [for (x in xs) local(x)];');
		assertFlagged('final ys: Cells = [for (x in xs) local(x)];');
	}

	@:pin('control')
	@:killer('M-EF-NO-ARRAY')
	public function testPositionOfNoArrayIsKept(): Void {
		assertKept('final ys: Walk = [for (x in xs) local(x)];');
		assertKept('final ys: Iterable<Int> = [for (x in xs) local(x)];');
	}

	@:pin('control')
	@:killer('M-NOMINAL-ARRAY-ELEMENT-NAMESAKE')
	public function testArrayOfTheProjectIsNotTheStandardOne(): Void {
		final src: String = module('final ys: Array<Int> = [for (x in xs) local(x)];');
		final lib: String = 'package q;\n\nclass Array<T> {}\n';
		Assert.equals(1, beside(lib, src).length);
		Assert.equals(0, beside(lib, 'import q.Lib.Array;\n\n$src').length);
	}

	/** The element an abstract writes is a name of the abstract's own module. */
	@:pin('control')
	@:killer('M-EF-ABSTRACT-HOST')
	public function testAbstractOfAnotherModuleReadsItsOwnNames(): Void {
		final lib: String =
			'package q;\n\nclass Leaf { public function new(a: Int) {} }\n\nabstract Leaves(Array<Leaf>) from Array<Leaf> {}\n';
		final head: String = 'import q.Lib.Leaves;\n\nclass Leaf {}\n\nclass C {\n\tstatic function own(a: Int): Leaf {\n\t\treturn new '
			+ 'Leaf();\n\t}\n\n\tstatic function theirs(a: Int): q.Lib.Leaf {\n\t\treturn new q.Lib.Leaf(a);\n\t}\n\n';
		Assert.equals(
			1, beside(lib, '${head}\tstatic function f(xs: Array<Int>): Leaves {\n\t\treturn [for (x in xs) theirs(x)];\n\t}\n}\n').length
		);
		Assert.equals(
			0, beside(lib, '${head}\tstatic function f(xs: Array<Int>): Leaves {\n\t\treturn [for (x in xs) own(x)];\n\t}\n}\n').length
		);
	}

	@:pin('control')
	@:killer('M-EF-LOCAL-RETURN')
	@:killer('M-EF-IDENTITY-ALWAYS')
	@:killer('M-PM-EXPECTED-ELEMENT-ANY')
	public function testBodyOfAnotherTypeIsKept(): Void {
		assertKept('final ys: Array<Float> = [for (x in xs) local(x)];');
		assertKept('final ys: Array<String> = [for (x in xs) nullable(x)];');
		assertKept('final ys: Array<Null<Int>> = [for (x in xs) local(x)];');
		assertKept('final ys: Array<Array<Float>> = [for (x in xs) many(x)];');
	}

	@:pin('control')
	@:killer('M-EF-ABSTRACT-UNREAD')
	public function testSubclassForAnAbstractIsKept(): Void {
		assertKept('final ys: Bases = [for (x in xs) new Sub(x)];');
	}

	@:pin('control')
	@:killer('M-PM-EXPECTED-ELEMENT-ANY')
	public function testBodyTypedByItsPositionIsKept(): Void {
		assertKept('final ys: Array<Array<Base>> = [for (x in xs) [new Sub(x)]];');
		assertKept('final ys: Array<Base> = [for (x in xs) x > 0 ? new Sub(x) : new Sub(1)];');
	}

	/** The iterable of a rewritten comprehension is copied as written, so one inside it waits for the next pass. */
	@:pin('control')
	@:killer('M-PM-NESTED-EDIT')
	public function testComprehensionInsideTheIterableWaits(): Void {
		assertMapped(
			'final ys: Array<Array<Int>> = [for (x in all([for (n in ns) local(n)])) many(x)];',
			'final ys: Array<Array<Int>> = all([for (n in ns) local(n)]).map(many);'
		);
		assertMapped('final ys: Array<Int> = all([for (n in ns) local(n)]);', 'final ys: Array<Int> = all(ns.map(n -> local(n)));');
	}

	/** A structure written in a lambda has the fields it writes, so it is not the expected one of an optional field more. */
	@:pin('control')
	@:killer('M-CALLEES-CONSTRUCTOR-CUT')
	@:killer('M-MEMBER-SOURCE-STRUCTURE-CUT')
	public function testStructureExpectedThroughAConstructorOrAFieldIsKept(): Void {
		final head: String = 'typedef Item = { name: String, ?size: Int }\ntypedef Held = { items: Array<Item> }\nenum Wrap { All(items: '
			+ 'Array<Item>); }\n\nclass C {\n\tstatic function f(xs: Array<String>): Void {\n\t\t';
		final tail: String = '\n\t}\n}';
		Assert.equals(0, violations('${head}final w: Wrap = All([for (x in xs) { name: x }]);$tail').length);
		Assert.equals(0, violations('${head}final h: Held = { items: [for (x in xs) { name: x }] };$tail').length);
		Assert.equals(1, violations('${head}final free = [for (x in xs) { name: x }];$tail').length);
	}

	private function assertMapped(statement: String, rewritten: String): Void {
		final src: String = module(statement);
		Assert.equals(1, violations(src).length, statement);
		Assert.equals(module(rewritten), CheckFixture.fixedSource(new PreferMap(), src));
	}

	private function assertKept(statement: String): Void {
		Assert.equals(0, violations(module(statement)).length, statement);
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(new PreferMap(), src);
	}

	private function beside(lib: String, src: String): Array<Violation> {
		return CheckFixture.violationsIn(new PreferMap(), [{ file: 'q/Lib.hx', source: lib }, { file: 'C.hx', source: src }]);
	}

	/** Asserts that the comprehension of `statement` is reported and, in a run without compiler facts, not rewritten. */
	private function assertFlagged(statement: String): Void {
		final src: String = module(statement);
		Assert.equals(1, violations(src).length, statement);
		Assert.equals(src, CheckFixture.fixedSource(new PreferMap(), src));
	}

	private static function module(statement: String): String {
		return 'class Base { public function new(a: Int) {} }\nclass Sub extends Base {}\nabstract Bases(Array<Base>) '
			+ 'from Array<Base> {}\nabstract Grid<T>(Array<Array<T>>) from Array<Array<T>> {}\nabstract Cells<T = Int>(Array<T>) '
			+ 'from Array<T> {}\n#if js\nabstract Two(Array<Float>) from Array<Float> {}\n#else\nabstract Two(Array<Int>) '
			+ 'from Array<Int> {}\n#end\ntypedef Walk = { function iterator(): Iterator<Int>; }\nclass Box<T> { public function new(a: '
			+ 'T) {} }\nclass Later<T> { public function new(f: Int -> T, a: Int) {} }\n\nclass C {\n\tstatic function same<T>(a: T): T {'
			+ '\n\t\treturn a;\n\t}\n\n\tstatic function all(a: Array<Int>): Array<Int> {\n\t\treturn a;\n\t}\n\n\tstatic function '
			+ 'nullable(a: Int): Null<String> {\n\t\treturn null;\n\t}\n\n\tstatic function many(a: Int): Array<Int> {\n\t\treturn [a];\n'
			+ '\t}\n\n\tstatic function inferred(a: Int, b: Int) {\n\t\treturn new Base(a);\n\t}\n\n\tstatic function f(xs: Array<Int>, '
			+ 'ns: Array<Int>): Void {\n\t\tinline function local(n: Int): Int {\n\t\t\treturn n;\n\t\t}\n\t\t$statement\n\t}\n}';
	}

}
