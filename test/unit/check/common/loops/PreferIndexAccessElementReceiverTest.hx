package unit.check.common.loops;

import anyparse.check.Check;
import anyparse.check.common.loops.PreferIndexAccess;
import anyparse.check.haxe.loops.PreferMapLiteral;

/** `prefer-index-access` on a receiver that is an element of a container: `h[a]` or `h.get(a)` of a declared map of maps. */
class PreferIndexAccessElementReceiverTest extends Test {

	private static final NESTED: String = 'Map<String, Map<String, Map<String, String>>>';

	/** The index write of a map gives `[]` no type, so the construction is the end form with `prefer-map-literal` on too. */
	@:pin('control')
	@:killer('M-PIA-INDEX-RECEIVER-UNREAD')
	public function testIndexReceiver(): Void {
		assertFixed(NESTED, 'h[a[0]].set(a[1], new Map<String, String>())', 'h[a[0]][a[1]] = new Map<String, String>()');
		assertFixed('Array<Map<String, String>>', 'h[0].set(a[1], v)', 'h[0][a[1]] = v');
		assertFixed('Map<String, Null<Map<String, String>>>', 'h[v].set(a[1], v)', 'h[v][a[1]] = v');
	}

	/** Every call of a chain is reported at once, not one per fixed link. */
	@:pin('control')
	@:killer('M-PIA-GET-RECEIVER-UNREAD')
	public function testGetReceiver(): Void {
		assertReported(2, NESTED, 'h[a[0]].get(a[1]).set(a[2], v)');
		assertReported(3, NESTED, 'h.get(a[0]).get(a[1]).set(a[2], v)');
		assertFixed(NESTED, 'h[a[0]].get(a[1]).set(a[2], v)', 'h[a[0]][a[1]][a[2]] = v');
		assertFixed(NESTED, 'h.get(a[0]).get(a[1]).set(a[2], v)', 'h[a[0]][a[1]][a[2]] = v');
	}

	/** What the container holds is not the `Map` abstract, or is not known. */
	@:pin('control')
	@:killer('M-PIA-RECEIVER-TYPE-UNGATED')
	public function testElementOfAnotherTypeIsSilent(): Void {
		assertSilent('Map<String, haxe.ds.StringMap<String>>', 'h[v].set(a[1], v)');
		assertSilent('Map<String, Store>', 'h[v].get(a[1])');
		assertSilent('Array<Store>', 'h[0].get(a[1])');
		assertSilent('Store', 'h[v].get(a[1])');
	}

	/** `get` of an array is an extension's or a namesake's, so it says nothing about the element. */
	@:pin('control')
	@:killer('M-PIA-GET-OF-ANY-CONTAINER')
	public function testGetOfNonMapIsSilent(): Void {
		assertSilent('Array<Map<String, String>>', 'h.get(0).get(v)');
		assertSilent('Store', 'h.get(v).get(v)');
	}

	private inline function assertSilent(type: String, statement: String): Void {
		assertReported(0, type, statement);
	}

	private function assertReported(count: Int, type: String, statement: String): Void {
		Assert.equals(count, CheckFixture.violations(new PreferIndexAccess(), body(type, statement)).length, '$statement on $type');
	}

	/** `statement` on `h: type` ends as `expected` once neither this rule nor `prefer-map-literal` has anything left to write. */
	private function assertFixed(type: String, statement: String, expected: String): Void {
		var source: String = body(type, statement);
		var previous: Null<String> = null;
		while (source != previous) {
			previous = source;
			for (check in ([new PreferIndexAccess(), new PreferMapLiteral()]: Array<Check>))
				source = CheckFixture.fixedSource(check, source);
		}
		Assert.equals(body(type, expected), source);
	}

	private function body(type: String, statement: String): String {
		return 'class C {\n\tfunction f(h: $type, a: Array<String>, v: String): Void {\n\t\t$statement;\n\t}\n}';
	}

}
