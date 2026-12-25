package unit.check.common.control;

import anyparse.check.common.control.SimplifyNegatedCompound;
import anyparse.query.CanonicalEdit;
import anyparse.query.GrammarPlugin;
import anyparse.query.StdResolver;

/**
 * `simplify-negated-compound` over the binder of a `for` loop, beside a type that overloads the comparison: the flip then
 * needs two proofs of the binder's type — that no overload is selected (`OperandLoops`), and, for an ordered comparison,
 * that its values are totally ordered (`NominalTypes`). Both read which part of the container's type the binder is off
 * `LoopBinders`.
 */
class SimplifyNegatedLoopBinderTest extends Test {

	/** A type overloading every comparison: with one in scope, an operand of no proven type may select it. */
	private static final OVERLOADING: String = 'abstract Ord(Int) {\n\t@:op(A < B) static function lt(a:Ord, b:Ord):Bool;\n'
		+ '\t@:op(A >= B) static function gte(a:Ord, b:Ord):Bool;\n\t@:op(A == B) static function eq(a:Ord, b:Ord):Bool;\n'
		+ '\t@:op(A != B) static function neq(a:Ord, b:Ord):Bool;\n\t@:op(A...B) static function to(a:Ord, b:Ord):Array<Ord>;\n}\n';

	@:pin('control')
	@:killer('M-LOOP-TIER-OFF', 'M-LOOP-KEY-ARGUMENT-OFF')
	public function testMapKeyInAComprehensionFilterFlips(): Void {
		assertFixed(
			'm:Map<Int, String>', '[for (line => other in m) if (!(line < from) && !(line >= to)) other]',
			'[for (line => other in m) if (line >= from && line < to) other]'
		);
	}

	@:pin('control')
	@:killer('M-LOOP-TIER-OFF', 'M-LOOP-KEY-POSITION-OFF', 'M-LOOP-INTERVAL-OFF')
	public function testEveryBinderProvenIntFlips(): Void {
		for (loop in [
			{ param: 'c:Array<Int>', head: 'x in c' },
			{ param: 'c:Map<String, Int>', head: 'k => x in c' },
			{ param: 'c:Array<String>', head: 'x => v in c' },
			{ param: 'c:Int', head: 'x in 0...c' }
		]) assertFixed(loop.param, '[for (${loop.head}) if (!(x < from)) x]', '[for (${loop.head}) if (x >= from) x]');
	}

	/** The key of a `List` iteration is the integer position, as an array's is. */
	@:pin('control')
	@:killer('M-LOOP-LIST-KEY-OFF')
	public function testIndexOfAListFlips(): Void {
		assertFixed('c:List<String>', '[for (i => v in c) if (!(i < from)) v]', '[for (i => v in c) if (i >= from) v]');
	}

	/** A run that did not read the whole project may miss a same-package `List` or `Map`, so neither proof trusts the name. */
	@:pin('control')
	@:killer('M-STD-NAME-UNREAD-PROJECT', 'M-LOOP-ANY-CONTAINER', 'M-LOOP-KEY-OF-NAMESAKE')
	public function testContainerOfAProjectReadInPartKeepsItsNegation(): Void {
		assertKept('c:List<Int>', '[for (x in c) if (!(x == from)) x]', false);
		assertKept('m:Map<Int, String>', '[for (k => v in m) if (!(k == from)) v]', false);
		assertKept('m:Map<Int, String>', '[for (k => v in m) if (!(k < from)) v]', [], false);
	}

	/** A `Map` of another package the file does not see leaves the std one its own. */
	@:pin('control')
	@:killer('M-LOOP-KEY-ARGUMENT-OFF')
	public function testKeyFlipsBesideANamesakeOfAnotherPackage(): Void {
		final far: String = 'package q;\n\nclass Map<K, V> {}\n';
		assertFixed(
			'm:Map<Int, String>', '[for (k => v in m) if (!(k < from)) v]', '[for (k => v in m) if (k >= from) v]', [OVERLOADING, far]
		);
	}

	/** The annotation of another file's field is read there: its package may declare the `Map` this file cannot see. */
	@:pin('control')
	@:killer('M-LOOP-KEY-ARGUMENT-OFF')
	public function testKeyOfANamesakeVisibleOnlyToTheAnnotationKeepsItsNegation(): Void {
		final holder: String = 'package q;\n\nclass Holder {\n\tpublic var m:Map<Int, String>;\n}\n';
		final own: String =
			'package q;\n\nclass Map<K, V> {\n\tpublic function keyValueIterator():KeyValueIterator<Float, V>\n\t\treturn null;\n}\n';
		final loop: String = '[for (k => v in h.m) if (!(k < from)) v]';
		assertFixed('h:q.Holder', loop, '[for (k => v in h.m) if (k >= from) v]', [holder]);
		assertKept('h:q.Holder', loop, [holder, own]);
	}

	/** A `NaN` key makes `!(k < f)` true and `k >= f` false: the key is never read as the element, which is an `Int` here. */
	@:pin('control')
	@:killer('M-LOOP-KEY-AS-ELEMENT')
	public function testFloatKeyKeepsItsNegation(): Void {
		assertKept('m:Map<Float, Int>', '[for (k => v in m) if (!(k < from)) v]');
	}

	@:pin('control')
	@:killer('M-LOOP-TIER-BUILTIN')
	public function testBinderOfAnOverloadingTypeKeepsItsNegation(): Void {
		assertKept('m:Map<Ord, Int>', '[for (k => v in m) if (!(k == from)) v]');
		assertKept('c:Array<Ord>', '[for (x in c) if (!(x == from)) x]');
	}

	/** The project's own `List` iterates as its `iterator()` says, here over the overloading type. */
	@:pin('control')
	@:killer('M-LOOP-ANY-CONTAINER')
	public function testElementOfANamesakeContainerKeepsItsNegation(): Void {
		final own: String = 'class List<T> {\n\tpublic function iterator():Iterator<Ord>\n\t\treturn null;\n}\n';
		assertKept('c:List<Int>', '[for (x in c) if (!(x == from)) x]', [OVERLOADING, own]);
	}

	/** With no overload in scope the order proof alone decides, and a project's own `Map` may key its iteration by a `Float`. */
	@:pin('control')
	@:killer('M-LOOP-KEY-OF-NAMESAKE')
	public function testKeyOfANamesakeContainerKeepsItsNegation(): Void {
		final own: String = 'class Map<K, V> {\n\tpublic function keyValueIterator():KeyValueIterator<Float, V>\n\t\treturn null;\n}\n';
		assertKept('m:Map<Int, String>', '[for (k => v in m) if (!(k < from)) v]', [own]);
	}

	/** An abstract may overload `...`, so an interval of its values binds what the overload yields. */
	@:pin('control')
	@:killer('M-LOOP-INTERVAL-ANY-OPERAND')
	public function testBinderOfAnOverloadedIntervalKeepsItsNegation(): Void {
		assertKept('a:Ord, b:Ord', '[for (x in a...b) if (!(x == from)) x]');
		assertKept('a:Wide, b:Wide', '[for (x in a...b) if (!(x == from)) x]');
	}

	/** The integer type's NAME proves nothing: a project type bearing it may overload `...` too. */
	@:pin('control')
	@:killer('M-LOOP-INTERVAL-ANY-OPERAND')
	public function testBinderOfAnIntervalOfANamesakeKeepsItsNegation(): Void {
		final own: String = 'package p;\n\nabstract Int(Float) {\n\t@:op(A...B) static function to(a:Int, b:Int):Array<Ord>;\n}\n';
		assertKept('a:p.Int, b:p.Int', '[for (x in a...b) if (!(x == from)) x]', [OVERLOADING, own]);
	}

	/** An element is read off any container of a listed name: the order proof of a project `List` over its own parameter flips. */
	@:pin('control')
	@:killer('M-LOOP-ELEMENT-OF-NAMESAKE-OFF')
	public function testElementOfAProjectContainerFlips(): Void {
		final own: String = 'class List<T> {\n\tpublic function iterator():Iterator<T>\n\t\treturn null;\n}\n';
		assertFixed('c:List<Int>', '[for (x in c) if (!(x < from)) x]', '[for (x in c) if (x >= from) x]', [own]);
	}

	/** Asserts the rule leaves `value` as it is (`assertFixed`). */
	private function assertKept(params: String, value: String, ?beside: Array<String>, wholeProject: Bool = true): Void {
		assertFixed(params, value, value, beside, wholeProject);
	}

	/**
	 * Asserts the rule rewrites `value`, returned from a function of `params` and the `Int`s `from` and `to`, to `expected`,
	 * in a run over the std's containers and `beside` (default: `OVERLOADING`), which knows it read the `wholeProject`.
	 */
	private function assertFixed(params: String, value: String, expected: String, ?beside: Array<String>, wholeProject: Bool = true): Void {
		if (StdResolver.stdDir() == null) {
			Assert.pass('no installed Haxe std on this machine');
			return;
		}
		final holding: (String) -> String = v -> 'class C {\n\tfunction f($params, from:Int, to:Int) {\n\t\treturn $v;\n\t}\n}\n';
		final files: Array<{ file: String, source: String }> = [
			{ file: 'C.hx', source: holding(value) },
			{
				file: QueryTestHelpers.stdPath('StdTypes.hx'),
				source: '@:coreType abstract Float {}\n\n@:coreType abstract Int to Float {}\n'
			},
			{ file: QueryTestHelpers.stdPath('Array.hx'), source: 'extern class Array<T> {}\n' },
			{ file: QueryTestHelpers.stdPath('List.hx'), source: 'typedef List<T> = haxe.ds.List<T>;\n' },
			{ file: QueryTestHelpers.stdPath('Map.hx'), source: 'typedef Map<K, V> = haxe.ds.Map<K, V>;\n' },
			// a std type that is no built-in, overloading `...`
			{
				file: QueryTestHelpers.stdPath('Wide.hx'),
				source: 'abstract Wide(Int) {\n\t@:op(A...B) static function to(a:Wide, b:Wide):Array<Wide>;\n}\n'
			}
		].concat(QueryTestHelpers.rootModules(beside ?? [OVERLOADING]));
		final run: GrammarPlugin = QueryTestHelpers.projectPlugin(files, null, wholeProject);
		switch CanonicalEdit.canonicalize(
			holding(value), CheckFixture.fixRun(new SimplifyNegatedCompound(), files, run).edits, true, new HaxeQueryPlugin()
		) {
			case Ok(text):
				Assert.equals(holding(expected), text);
			case Err(message):
				Assert.fail('$params: $value: $message');
		}
	}

}
