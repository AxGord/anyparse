package unit.check.common.loops;

import anyparse.check.Check;
import anyparse.check.common.loops.PreferArrayLiteral;
import anyparse.check.haxe.loops.PreferMapLiteral;

/** What the fix did with the one finding of a source: the texts it writes, and why it writes none. */
private typedef FixOutcome = { final texts: String; final reason: String; }

/**
 * Where a written type of the position says what an empty `new Map()` / `new Array()` is, `[]` stands for it: a parameter of
 * a resolved callee, a structure's field, a function's result, an assigned member. Where that type is another one, or says
 * nothing of its value, `[]` would compile and be an array, so the construction stays and the finding says why.
 */
class NewLiteralExpectedTypeTest extends Test {

	/** The callees, structures and members the statements under test name, declared in another file. */
	private static final LIB: String = 'import deep.Hidden;

class Lib {
	public static var cache: Map<String, Int>;
	public var hidden: Map<String, Hidden>;
	public var held: Map<String, Int>;
	public var any: Dynamic;
	public var plain = null;
	#if js
	public var twin: Map<String, Int>;
	public var same: Map<String, Int>;
	public var differ: Map<String, Int>;
	#else
	public var same: Map<String, Int>;
	public var differ: Dynamic;
	#end
	public function new(m: Map<String, Int>) {}
	public function take(n: Int, m: Map<String, Int>): Void {}
	public static function put(m: Map<String, Int>): Void {}
	public static function erased<T>(x: T): Void {}
	public static function untyped_(x): Void {}
	public static macro function expanded(m: Map<String, Int>): Void {}
	public static overload function overloaded(m: Map<String, Int>): Void {}
	#if js
	public static function guarded(m: Map<String, Int>): Void {}
	#end
}

class Base {
	static var shared: Map<String, Int>;
	static function sharedTake(m: Map<String, Int>): Void {}
	var inherited: Map<String, Int>;
	function inheritedTake(m: Map<String, Int>): Void {}
}

class Box<T> {
	public var map: Map<String, T>;
	public function fill(m: Map<String, T>): Void {}
}

class Store {
	public function set(key: String, m: Map<String, Int>): Void {}
}

typedef Tagged = { name: String, args: Map<String, Int>, ?more: Map<String, Int>, any: Dynamic }

typedef Filled<T> = { args: Map<String, T> }

typedef Alias = Map<String, Int>

enum Content {
	Tag(t: Tagged);
	Pair(n: Int, m: Map<String, Int>);
	Twice(m: Map<String, Int>);
	Lone(m: Map<String, Int>);
	later(m: Map<String, Int>);
}

enum Rival {
	Twice(m: Dynamic);
}

class Makers {
	public static function Lone(m: Dynamic): Void {}
}

class Loose {
	public var slot: Dynamic;
	public var half: Dynamic;
	public function new(m: Dynamic) {}
	public function pass(m: Dynamic): Void {}
}

class Strict {
	public var slot: Map<String, Int>;
	public function new(m: Map<String, Int>) {}
	public function pass(m: Map<String, Int>): Void {}
}

#if js
class Twin extends Strict {
	public var half: Map<String, Int>;
	public var both: Map<String, Int>;
}
#else
class Twin extends Loose {
	public var both: Map<String, Int>;
}
#end

class Sub extends Twin {
	public var own: Map<String, Int>;
}';

	/** The argument of a bare call, a method, a static, a constructor, an inherited method and a local function. */
	@:pin('control')
	@:killer('M-BINDER-ARGUMENT-CUT')
	@:killer('M-CP-NOTHING-GIVES')
	public function testArgumentTakesTheParametersType(): Void {
		assertLiteral('own(new Map<String, Int>())');
		assertLiteral('own(new Map())');
		assertLiteral('own((new Map()))');
		assertLiteral('own(c ? new Map() : m)');
		assertLiteral('lib.take(1, new Map<String, Int>())');
		assertLiteral('Lib.put(new Map<String, Int>())');
		assertLiteral('new Lib(new Map<String, Int>())');
		assertLiteral('inheritedTake(new Map<String, Int>())');
		assertLiteral('nullable(new Map<String, Int>())');
		assertLiteral('box.fill(new Map<String, Int>())');
	}

	/** `[]` handed to a dynamic value or to a type parameter compiles and is an array. */
	@:pin('control')
	@:killer('M-CP-HEAD-UNCOMPARED')
	public function testErasedParameterKeepsTheMap(): Void {
		assertKept('gen(new Map<String, Int>())', 'the type expected here, T, is not known to be the Map');
		assertKept('dyn(new Map<String, Int>())', 'the type expected here, Dynamic, is not known to be the Map');
		assertKept('top(new Map<String, Int>())', 'the type expected here, Any, is not known to be the Map');
		assertKept('gen(new Map())', 'the type expected here, T, is not known to be the Map');
		assertKept('alias(new Map<String, Int>())', 'the type expected here, Alias, is not known to be the Map');
	}

	/** An annotation that says nothing of its value pins nothing either; one naming an alias of the map does. */
	@:pin('control')
	@:killer('M-NEW-LITERAL-ERASED-HINT')
	public function testErasedDeclarationKeepsTheMap(): Void {
		assertKept('final d: Dynamic = new Map<String, Int>()', 'the type expected here, Dynamic, is not known to be the Map');
		assertLiteral('final a: Alias = new Map<String, Int>()');
	}

	/** An untyped array is what `[]` is by itself, so only an element type the construction writes would be lost. */
	@:pin('control')
	@:killer('M-CP-ERASED-ELEMENT-LOST')
	@:killer('M-CP-BARE-ARRAY-KEPT')
	public function testErasedParameterKeepsOnlyAWrittenElement(): Void {
		final check: PreferArrayLiteral = new PreferArrayLiteral();
		assertLiteral('gen(new Array())', check);
		assertLiteral('dyn(new Array())', check);
		assertLiteral('ints(new Array<Int>())', check);
		assertLiteral('top(new Array())', check);
		assertLiteral('Lib.erased(new Array())', check);
		assertKept('gen(new Array<Int>())', 'the type expected here, T, is not known to be the Array', check);
		assertKept('dyn(new Array<Int>())', 'the type expected here, Dynamic, is not known to be the Array', check);
	}

	/** The type arguments written are the expected ones, or `[]` would be of another type. */
	@:pin('control')
	@:killer('M-CP-ARGUMENTS-UNCOMPARED')
	public function testOtherTypeArgumentsKeepTheConstruction(): Void {
		assertKept('pairs(new Map<String, Int>(), m)', 'Map<K, V>, is not known to be the Map');
		assertKept('loose(new Map<String, Int>())', 'Map<String, Dynamic>, is not known to be the Map');
		assertLiteral('pairs(new Map(), m)');
		assertKept('bare(new Map<String, Int>())', 'the type expected here, Map, is not known to be the Map');
	}

	/** 4.3.7 tries `[]` against the first parameter that may be skipped, so only that one is proven to take it. */
	@:pin('control')
	@:killer('M-BINDER-ARGUMENT-CONSTRUCTION')
	@:killer('M-BINDER-ARGUMENT-SKIPPABLE')
	public function testOnlyTheFirstSkippableParameterIsProven(): Void {
		assertLiteral('opt(new Map<String, Int>())');
		assertKept('skip(new Map<String, Int>())', 'the type expected here, Array<Int>, is not known to be the Map');
		assertKept('skip(null, new Map<String, Int>())', 'neither');
		assertKept('late(1, new Map<String, Int>())', 'neither');
	}

	/** The parameters a declaration writes bind a call only where every build calls that one declaration, by that name. */
	@:pin('control')
	@:killer('M-CALLEES-READS-ALONE')
	@:killer('M-BINDER-INHERITED-SHADOWED')
	public function testUnprovenCalleeTypesNothing(): Void {
		assertKept('Lib.expanded(new Map<String, Int>())', 'neither');
		assertKept('Lib.overloaded(new Map<String, Int>())', 'neither');
		assertKept('Lib.guarded(new Map<String, Int>())', 'neither');
		assertKept('Lib.untyped_(new Map<String, Int>())', 'neither');
		assertKept('Lib.take(1, new Map<String, Int>())', 'neither');
		assertKept('lib.put(new Map<String, Int>())', 'neither');
		assertKept('sharedTake(new Map<String, Int>())', 'neither');
		assertKept('switch any { case inheritedTake: inheritedTake(new Map<String, Int>()); }', 'neither');
	}

	/** A field of a structure, written out or named by a typedef, that a constructor of an enum takes. */
	@:pin('control')
	@:killer('M-MEMBER-SOURCE-STRUCTURE-CUT')
	@:killer('M-MEMBER-SOURCE-STRUCTURE-ARGUMENTS')
	@:killer('M-CALLEES-CONSTRUCTOR-CUT')
	@:killer('M-CALLEES-CONSTRUCTOR-STATIC')
	public function testStructureFieldTakesTheFieldsType(): Void {
		assertLiteral("Tag({ name: 'a', args: new Map<String, Int>(), any: 1 })");
		assertLiteral("Content.Tag({ name: 'a', args: new Map<String, Int>(), any: 1 })");
		assertLiteral("Tag({ name: 'a', args: m, more: new Map<String, Int>(), any: 1 })");
		assertLiteral('Pair(1, new Map<String, Int>())');
		assertLiteral('struct({ args: new Map<String, Int>() })');
		assertKept("Tag({ name: 'a', args: m, any: 1, other: new Map<String, Int>() })", 'neither');
		assertLiteral('final f: Filled<Int> = { args: new Map<String, Int>() }');
		assertKept("Tag({ name: 'a', args: m, any: new Map<String, Int>() })", 'the type expected here, Dynamic, is not known');
	}

	/** A bare constructor name two enums declare, or an imported static takes, is not proven to build either. */
	@:pin('control')
	@:killer('M-CALLEES-CONSTRUCTOR-RIVAL')
	@:killer('M-CALLEES-CONSTRUCTOR-OUTRANKED')
	@:killer('M-CALLEES-CONSTRUCTOR-UNLISTED')
	public function testUnprovenConstructorTypesNothing(): Void {
		assertKept('Twice(new Map<String, Int>())', 'neither');
		assertLiteral('Lone(new Map<String, Int>())');
		assertKept('Lone(new Map<String, Int>())', 'neither', null, 'import Lib.Makers.Lone;\n');
		assertKept('Lone(new Map<String, Int>())', 'neither', null, 'import far.Away;\n');
	}

	/** A returned value, a branch of it too, has the type the function writes, its own type parameters included. */
	@:pin('control')
	@:killer('M-CP-BARE-TAKES-NOTHING')
	public function testReturnedBranchTakesTheResultType(): Void {
		assertLiteral('return r != null ? r : new Map<A, B>()', null, 'function g<A, B>(r: Null<Map<A, B>>): Map<A, B>');
		assertLiteral('return new Map()', null, 'function g(): Map<String, Int>');
		assertKept('return new Map<String, Int>()', 'the type expected here, Dynamic', null, null, 'function g(): Dynamic');
	}

	/** An assigned member: a static off its type, a field of a value, an inherited one by its bare name. */
	@:pin('control')
	@:killer('M-MEMBER-SOURCE-TARGET-CUT')
	@:killer('M-MEMBER-SOURCE-HOST')
	@:killer('M-MEMBER-SOURCE-INHERITED-CUT')
	public function testAssignedMemberTakesItsType(): Void {
		assertLiteral('Lib.cache = new Map()');
		assertLiteral('lib.held = new Map<String, Int>()');
		// the type argument is bound where the member is declared: this file does not import `Hidden`
		assertLiteral('lib.hidden = new Map<String, deep.Hidden>()');
		assertLiteral('inherited = new Map()');
		assertLiteral('this.inherited = new Map()');
		assertLiteral('box.map = new Map<String, Int>()');
		assertKept('lib.any = new Map()', 'the type expected here, Dynamic, is not known to be the Map');

		assertKept('lib.plain = new Map()', 'the type of the assigned target is not known to be Map');
		assertLiteral('this.mine = new Map<String, T>()', null, 'var mine: Map<String, T>;\n\n\tfunction f(): Void', '<T>');
	}

	/** A member the builds declare apart has the one type all its declarations write, and none where two of them differ. */
	@:pin('control')
	@:killer('M-MEMBER-SOURCE-TYPES-DIFFER')
	public function testMemberUnderAConditionTakesTheOneTypeWritten(): Void {
		final why: String = 'the type of the assigned target is not known to be Map';
		final twins: String = '#if js\n\tvar lone: Map<String, Int>;\n\tvar same: Map<String, Int>;\n\tvar differ: Map<String, Int>;\n'
			+ '\t#else\n\tvar same: Map<String, Int>;\n\tvar differ: Map<String, Float>;\n\t#end\n\n'
			+ '\tfunction f(lib: Lib): Void';
		assertLiteral('lib.twin = new Map()');
		assertLiteral('lib.same = new Map()');
		assertKept('lib.differ = new Map()', why);
		assertLiteral('this.lone = new Map<String, Int>()', null, twins);
		assertLiteral('this.same = new Map<String, Int>()', null, twins);
		assertKept('this.differ = new Map<String, Int>()', why, null, null, twins);
	}

	/**
	 * A field a `#if` twin of a class declares itself has the type that twin writes, whichever twin the index keeps.
	 */
	@:pin('control')
	@:killer('M-MEMBER-SOURCE-OWN-BRANCH')
	@:killer('M-MEMBER-SOURCE-OWN-SELF')
	@:killer('M-MEMBER-SOURCE-OWN-ABSTRACT')
	public function testTwinClassAssignsTheFieldsItDeclares(): Void {
		final ints: String = 'this.any = new Map<String, Int>()';
		final map: String = twin('class Dup', 'var any: Map<String, Int>;', ints);
		final dynamicTwin: String = 'class Dup {\n\tvar any: Dynamic;\n}';
		assertTwins('[]', map, dynamicTwin);
		assertTwins('[]', dynamicTwin, map);
		// the builds may write their classes in another order
		assertTwins('[]', 'class Other {}\n\n$dynamicTwin', '$map\n\nclass Other {}');
		final array: String = twin('class Dup<T>', 'var any: Array<T>;', 'this.any = new Array<T>()');
		assertTwins('[]', 'class Dup<T> {\n\tvar any: Array<T>;\n}', array, new PreferArrayLiteral());
		// `this` of an abstract is its underlying value, whose `any` is another member
		final property: String = 'var any(get, set): Map<String, Int>;';
		assertTwins('', 'class Dup {\n\t$property\n}', twin('abstract Dup(Lib)', property, ints));
		assertTwins('', dynamicTwin, twin('class Dup', 'var any: Map<String, Int>;', 'unknown.any = new Map<String, Int>()'));
	}

	/** A bare name a local or a `case` capture binds is not the inherited member, and a supertype's static is no bare name. */
	@:pin('control')
	@:killer('M-BINDER-INHERITED-SHADOWED')
	public function testShadowedInheritedMemberTypesNothing(): Void {
		final why: String = 'the type of the assigned target is not known to be Map';
		assertKept('var inherited = null; inherited = new Map()', why);
		assertKept('switch m { case inherited: inherited = new Map(); }', why);
		assertKept('shared = new Map()', why);
	}

	/** `[]` in the `set` of a map of maps would compile, and `h[k] = []` would not: the construction waits for the index write. */
	@:pin('control')
	@:killer('M-CP-SET-CALL')
	@:killer('M-CP-NEW-UNTYPED')
	public function testSetOfAMapOfMapsKeepsTheConstruction(): Void {
		assertKept("maps.set('a', new Map<String, Int>())", 'this set is to be an index write');
		assertKept("maps.set('a', c ? new Map<String, Int>() : m)", 'this set is to be an index write');
		assertLiteral("store.set('a', new Map<String, Int>())");
		assertLiteral('set(new Map<String, Int>())');
		// neither another method of that map nor a comparison with its value writes one
		assertKept('maps.exists(new Map<String, Int>())', 'neither');
		assertKept("maps['a'] == new Map<String, Int>()", 'neither');
	}

	/** A project type named `Map` is not the map `[]` is; one of a package the writer does not import is no such type. */
	@:pin('control')
	@:killer('M-CP-NAMESAKE')
	public function testProjectMapKeepsTheConstruction(): Void {
		final found: FixOutcome = outcome(new PreferMapLiteral(), sourceOf('own(new Map<String, Int>())'), 'class Map<K, V> {}');
		Assert.equals('', found.texts);
		Assert.stringContains('is not known to be the Map', found.reason);
		final apart: FixOutcome = outcome(
			new PreferMapLiteral(), sourceOf('own(new Map<String, Int>())'), 'package apart;\n\nclass Map<K, V> {}', 'apart/Map.hx'
		);
		Assert.equals('[]', apart.texts, apart.reason);
	}

	/** A member one build inherits from another superclass, or declares where the other build inherits it, has no one type. */
	@:pin('control')
	@:killer('M-MEMBER-SOURCE-BRANCH-LACKS')
	@:killer('M-MEMBER-SOURCE-TWIN-ABOVE')
	public function testMemberReachedPastATwinClassTypesNothing(): Void {
		for (statement in [
			'slot = new Map<String, Int>()',
			'this.slot = new Map<String, Int>()',
			'pass(new Map<String, Int>())'
		]) {
			final loose: String = twin('class Dup extends Loose', '', statement);
			assertTwins('', 'class Dup extends Strict {}', loose);
			assertTwins('', loose, 'class Dup {\n\tvar slot: Map<String, Int>;\n\n\tfunction pass(m: Map<String, Int>): Void {}\n}');
		}
		final why: String = 'the type of the assigned target is not known to be Map';
		final header: String = 'function f(twin: Twin, sub: Sub): Void';
		for (receiver in ['twin', 'sub']) {
			assertKept('$receiver.slot = new Map<String, Int>()', why, null, null, header);
			assertKept('$receiver.half = new Map<String, Int>()', why, null, null, header);
			assertKept('$receiver.pass(new Map<String, Int>())', 'neither', null, null, header);
			assertLiteral('$receiver.both = new Map<String, Int>()', null, header);
		}
		assertKept('new Sub(new Map<String, Int>())', 'neither');
		assertLiteral('sub.own = new Map<String, Int>()', null, header);
	}

	/** A name a `case` may capture is not the enum constructor of that name. */
	@:pin('control')
	@:killer('M-CALLEES-CAPTURED-NAME')
	public function testCapturedNameIsNoConstructor(): Void {
		assertLiteral('later(new Map<String, Int>())');
		assertKept('switch any { case later: later(new Map<String, Int>()); }', 'neither');
	}

	/** A callee is read off its receiver, whose own type may be another one where a build gives the class another superclass. */
	@:pin('control')
	@:killer('M-BINDER-EVERY-BUILD-OFF')
	public function testCalleeOnAMemberReachedPastATwinClassTypesNothing(): Void {
		final twins: String = '#if js\nclass Mid extends HoldsStrict {}\n#else\nclass Mid extends HoldsLoose {}\n#end';
		for (receiver in ['dep', 'this.dep', 'sub.dep']) {
			final source: String = 'import Lib;

class HoldsStrict {
	public var dep: Strict;
}

class HoldsLoose {
	public var dep: Loose;
}

class Heir extends Mid {
	function f(sub: Heir): Void {
		$receiver.pass(new Map<String, Int>());
	}
}

';
			final kept: FixOutcome = outcome(new PreferMapLiteral(), source + twins);
			Assert.equals('', kept.texts, receiver);
			final alone: FixOutcome = outcome(new PreferMapLiteral(), '${source}class Mid extends HoldsStrict {}');
			Assert.equals('[]', alone.texts, '$receiver: ${alone.reason}');
		}
	}

	/** A type parameter of the class is one type at a callee of the reading file and at its call; the callee's own parameter is another. */
	@:pin('control')
	@:killer('M-CALLEES-READING-FILE-HOST')
	public function testClassTypeParameterIsOneTypeAtTheCall(): Void {
		final check: PreferArrayLiteral = new PreferArrayLiteral();
		final header: String = 'function take(a: Array<T>): Void {}
	function mixed<U>(a: Array<U>, b: Array<T>): Void {}
	function g<V>(vs: Array<V>, ts: Array<T>): Void';
		assertLiteral('this.take(new Array<T>())', check, header, '<T>');
		assertLiteral('this.mixed(vs, new Array<T>())', check, header, '<T>');
		final kept: FixOutcome = outcome(check, sourceOf('this.mixed(new Array<V>(), ts)', header, '<T>'));
		Assert.equals('', kept.texts);
		Assert.stringContains('the type expected here, Array<U>, is not known to be the Array', kept.reason);
	}

	private function assertLiteral(statement: String, ?check: Check, ?header: String, ?typeParams: String): Void {
		final found: FixOutcome = outcome(check ?? new PreferMapLiteral(), sourceOf(statement, header, typeParams));
		Assert.equals('[]', found.texts, '$statement: ${found.reason}');
	}

	private function assertKept(statement: String, why: String, ?check: Check, ?imports: String, ?header: String): Void {
		final found: FixOutcome = outcome(check ?? new PreferMapLiteral(), (imports ?? '') + sourceOf(statement, header));
		Assert.equals('', found.texts, statement);
		Assert.stringContains(why, found.reason, statement);
	}

	private function outcome(check: Check, source: String, ?map: String, ?mapFile: String): FixOutcome {
		final run: FixRun = CheckFixture.fixRun(check, [
			{ file: 'C.hx', source: source },
			{ file: 'Lib.hx', source: LIB },
			{ file: 'deep/Hidden.hx', source: 'package deep;\n\nclass Hidden {}' }
		].concat(map == null ? [] : [{ file: mapFile ?? 'Map.hx', source: map }]));
		Assert.equals(1, run.violations.length, source);
		return { texts: run.edits.map(e -> e.text).join('|'), reason: run.violations[0]?.declineReason ?? '<no reason>' };
	}

	private function sourceOf(statement: String, ?header: String, ?typeParams: String): String {
		final signature: String = header ?? 'function f(lib: Lib, box: Box<Int>, store: Store, m: Map<String, Int>, c: Bool): Void';
		return 'import Lib;

class C${typeParams ?? ''} extends Base {
	var maps: Map<String, Map<String, Int>>;

	function own(m: Map<String, Int>): Void {}
	function nullable(m: Null<Map<String, Int>>): Void {}
	function gen<T>(x: T): Void {}
	function dyn(x: Dynamic): Void {}
	function top(x: Any): Void {}
	function alias(x: Alias): Void {}
	function ints(x: Array<Int>): Void {}
	function pairs<K, V>(a: Map<K, V>, b: Map<K, V>): Void {}
	function loose(x: Map<String, Dynamic>): Void {}
	function bare(x: Map): Void {}
	function set(x: Map<String, Int>): Void {}
	function opt(?x: Map<String, Int>, ?n: Int): Void {}
	function skip(?a: Array<Int>, ?x: Map<String, Int>): Void {}
	function late(?n: Int, x: Map<String, Int>): Void {}
	function struct(s: { args: Map<String, Int> }): Void {}

	$signature {
		final any: Dynamic = null;
		$statement;
	}
}

// constants of the names a `case` captures: the walk then leaves the capture to the scan of the branch
class Codes {
	static inline final inheritedTake: Int = 1;
	static inline final inherited: Int = 2;
	static inline final later: Int = 3;
}';
	}

	private function assertTwins(expected: String, first: String, second: String, ?check: Check): Void {
		final source: String = 'import Lib;\n\n#if js\n$first\n#else\n$second\n#end';
		final found: FixOutcome = outcome(check ?? new PreferMapLiteral(), source);
		Assert.equals(expected, found.texts, '$source\n${found.reason}');
	}

	/** One `#if` twin: a type of the written `header` and `field`, whose function runs `statement`. */
	private static function twin(header: String, field: String, statement: String): String {
		return '$header {\n\t$field\n\n\tfunction f(): Void {\n\t\t$statement;\n\t}\n}';
	}

}
