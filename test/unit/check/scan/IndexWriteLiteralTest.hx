package unit.check.scan;

import anyparse.check.Check;
import anyparse.check.common.loops.PreferArrayLiteral;
import anyparse.check.common.loops.PreferIndexAccess;
import anyparse.check.haxe.loops.PreferMapLiteral;

/**
 * A collection literal at the right of an index write: an `Array` hands it the type of its element, a `Map`, whose index
 * write is an abstract's operator, hands it none, so the literal there is what it is by itself and an empty one is an `Array`.
 */
class IndexWriteLiteralTest extends Test {

	/** `h['a'] = []` on a map of maps does not compile, where `h.set('a', [])` does. */
	@:pin('control')
	@:killer('M-PIA-COLLECTION-SET-FLAGGED')
	@:killer('M-IWL-UNKNOWN-VALUE-KEEPS')
	public function testLiteralIntoMapOfMapsKeepsSet(): Void {
		assertSetKept('Map<String, Map<String, Int>>', '[]');
		assertSetKept('Null<Map<String, Map<String, Int>>>', '[]');
		assertSetKept('Map<String, Map<String, Int>>', '([])');
		assertSetKept('Map<String, Map<String, Float>>', "['b' => 1]");
	}

	/** A branch of a conditional is typed by itself too. */
	@:pin('control')
	@:killer('M-EF-BRANCHES')
	public function testLiteralInBranchKeepsSet(): Void {
		assertSetKept('Map<String, Map<String, Int>>', 'c ? [] : other');
		assertSetKept('Map<String, Map<String, Int>>', 'if (c) [] else other');
	}

	/** A value type that is not written as an `Array` proves nothing. */
	@:pin('control')
	@:killer('M-IWL-UNKNOWN-VALUE-KEEPS')
	public function testUnknownValueTypeKeepsSet(): Void {
		assertSetKept('Map<String, Dynamic>', '[]');
		assertSetKept('Map<String, Items>', '[]');
	}

	/** Elements that are not of the array's own element type by themselves: `h['a'] = [1]` on arrays of `Float` does not compile. */
	@:pin('control')
	@:killer('M-IWL-ELEMENTS-UNREAD')
	public function testElementsOfAnotherTypeKeepSet(): Void {
		assertSetKept('Map<String, Array<Float>>', '[1, 2]');
		assertSetKept('Map<String, Array<Map<String, Int>>>', '[[]]');
		assertSetKept('Map<String, Array<Float>>', '[for (i in 0...2) i]');
	}

	@:pin('control')
	@:killer('M-IWL-ELEMENTS-NEVER-FIT')
	@:killer('M-IWL-NO-ELEMENTS-PEELED')
	public function testArrayLiteralIntoMapOfArraysIsIndexed(): Void {
		assertSetIndexed('Map<String, Array<Int>>', '[]');
		assertSetIndexed('Map<String, Null<Array<Int>>>', '[]');
		assertSetIndexed('Map<String, Array<Int>>', '[n]');
		assertSetIndexed('Map<String, Array<Int>>', '[1, 2]');
		assertSetIndexed('Map<String, Array<String>>', "['a', 'b']");
		assertSetIndexed('Map<String, Array<Int>>', 'c ? [] : [n]');
	}

	/** An `Array` types what is written to its index, a map of arrays takes `[]` for what it is. */
	@:pin('control')
	@:killer('M-IWL-ARRAY-TYPES-NOTHING')
	@:killer('M-NEW-LITERAL-INDEX-TARGET-UNREAD')
	@:killer('M-IWL-NESTED-CONTAINER')
	public function testConstructionAtIndexBecomesLiteral(): Void {
		assertConstruction(new PreferMapLiteral(), 'Array<Map<String, Int>>', 'h[0] = new Map<String, Int>()', null);
		assertConstruction(new PreferMapLiteral(), 'Map<String, Array<Map<String, Int>>>', "h['a'][0] = new Map()", null);
		assertConstruction(new PreferMapLiteral(), 'Int', 'this.own[0] = new Map()', null);
		assertConstruction(new PreferMapLiteral(), 'Int', 'o.z[0] = new Map()', null);
		assertConstruction(new PreferArrayLiteral(), 'Array<Array<Int>>', 'h[0] = new Array<Int>()', null);
		assertConstruction(new PreferArrayLiteral(), 'Map<String, Array<Int>>', "h['a'] = new Array<Int>()", null);
	}

	/** The construction stays, and the finding says that a map's index write gives `[]` no type. */
	@:pin('control')
	@:killer('M-IWL-MAP-TYPES-VALUE')
	@:killer('M-NEW-LITERAL-INDEX-TARGET-UNREAD')
	@:killer('M-IWL-NESTED-CONTAINER')
	public function testMapIntoMapKeepsConstruction(): Void {
		final why: String = 'an index write of this container gives [] no expected type';
		assertConstruction(new PreferMapLiteral(), 'Map<String, Map<String, Int>>', "h['a'] = new Map<String, Int>()", why);
		assertConstruction(
			new PreferMapLiteral(), 'Map<String, Map<String, Map<String, Int>>>', "h['a']['b'] = new Map<String, Int>()", why
		);
	}

	/** `[]` into a dynamic value is an `Array`, whatever was constructed there. */
	@:pin('control')
	@:killer('M-IWL-HELD-TYPE-UNCOMPARED')
	public function testUnprovenElementKeepsConstruction(): Void {
		final why: String = 'is not known to be';
		assertConstruction(new PreferMapLiteral(), 'Map<String, Dynamic>', "h['a'] = new Map<String, Int>()", why);
		assertConstruction(new PreferMapLiteral(), 'Array<Dynamic>', 'h[0] = new Map<String, Int>()', why);
		assertConstruction(new PreferMapLiteral(), 'Items', 'h[0] = new Map<String, Int>()', why);
		assertConstruction(new PreferMapLiteral(), 'haxe.ds.Vector<Map<String, Int>>', 'h[0] = new Map<String, Int>()', why);
		assertConstruction(new PreferMapLiteral(), 'Array<Map<String, Int>>', 'unknown[0] = new Map<String, Int>()', why);
	}

	/** Every other finding the fix leaves alone says why. */
	@:pin('control')
	@:killer('M-NEW-LITERAL-NO-REASON')
	public function testKeptConstructionSaysWhy(): Void {
		assertConstruction(new PreferMapLiteral(), 'Int', 'final m = new Map<String, Int>()', 'writes no type');
		assertConstruction(new PreferArrayLiteral(), 'Int', 'final m = new Array<Int>()', 'writes no type');
		assertConstruction(new PreferMapLiteral(), 'Dynamic', 'h = new Map<String, Int>()', 'is not known to be');
		assertConstruction(new PreferArrayLiteral(), 'Int', 'take(new Array<Int>())', 'neither');
	}

	/** A project type named `Array` is not the array a bare literal is. */
	@:pin('control')
	@:killer('M-NOMINAL-ARRAY-ELEMENT-NAMESAKE')
	@:killer('M-IWL-NO-SYMBOLS')
	public function testProjectArrayKeepsSet(): Void {
		final source: String = body('Map<String, Array<Int>>', "h.set('a', [])");
		Assert.equals(1, CheckFixture.violations(new PreferIndexAccess(), source).length);
		Assert.equals(
			0,
			CheckFixture.violationsIn(new PreferIndexAccess(), [
				{ file: 'C.hx', source: source },
				{ file: 'Array.hx', source: 'class Array<T> {}' }
			])
				.length
		);
	}

	private function assertSetKept(type: String, value: String): Void {
		final source: String = body(type, 'h.set(\'a\', $value)');
		Assert.equals(source, CheckFixture.fixedSource(new PreferIndexAccess(), source));
		Assert.equals(0, CheckFixture.violations(new PreferIndexAccess(), source).length, '$value into $type');
	}

	private function assertSetIndexed(type: String, value: String): Void {
		Assert.equals(
			body(type, 'h[\'a\'] = $value'), CheckFixture.fixedSource(new PreferIndexAccess(), body(type, 'h.set(\'a\', $value)'))
		);
	}

	/** `statement`, reported by `check`, is rewritten to `[]` where `why` is null, else kept with a reason holding `why`. */
	private function assertConstruction(check: Check, type: String, statement: String, why: Null<String>): Void {
		final source: String = body(type, statement);
		final found: Array<Violation> = CheckFixture.violations(check, source);
		Assert.equals(1, found.length);
		final edits: Array<FixEdit> = CheckFixture.fixOf(check, source, found);
		final reason: Null<String> = found[0].declineReason;
		if (why == null) {
			Assert.equals('[]', edits.map(e -> e.text).join('|'), '$statement on $type: $reason');
			Assert.isNull(reason);
		} else {
			Assert.equals(0, edits.length, '$statement on $type');
			Assert.stringContains(why, reason ?? '<no reason>');
		}
	}

	private function body(type: String, statement: String): String {
		return 'class Holder {\n\tpublic var z: Array<Map<String, Int>>;\n}\n\nclass C {\n\tvar own: Array<Map<String, Int>>;\n\n'
			+ '\tfunction f(h: $type, o: Holder, other: Map<String, Int>, c: Bool, n: Int): Void {\n\t\t$statement;\n\t}\n}';
	}

}
