package unit.check.common.loops;

import anyparse.check.Severity;
import anyparse.check.common.loops.PreferArrayLiteral;
import anyparse.runtime.Span;

/**
 * The `prefer-array-literal` check: an empty-argument `new Array()` / `new Array<T>()` is
 * flagged `Info` and rewritten to `[]`. A `new Array(x)` with an argument, a non-Array
 * construction, and a `new Map()` are left alone.
 */
class PreferArrayLiteralCheckTest extends Test {

	/** An unannotated local is NOT pinned — reported but left a finding, no edit (the gate is conservative). */
	public inline function testGateRefusesUntypedLocal(): Void {
		assertGateRefuses('class C { function f():Void { var xs = new Array(); } }');
	}

	/** An unannotated local whose only type source is the constructor `<Int>` is NOT pinned — `[]` would drop `<Int>`. */
	public inline function testGateRefusesUntypedTypeParam(): Void {
		assertGateRefuses('class C { function f():Void { var xs = new Array<Int>(); } }');
	}

	/** An assignment whose lvalue does not resolve to any known binding is NOT pinned — reported, no edit. */
	public inline function testGateRefusesUnresolvedAssignment(): Void {
		assertGateRefuses('class C { function f():Void { unknownVar = new Array(); } }');
	}

	public function testNewArrayTypedFlagged(): Void {
		final vs: Array<Violation> = violations(wrap('new Array<Int>()'));
		Assert.equals(1, vs.length);
		Assert.equals('prefer-array-literal', vs[0].rule);
		Assert.equals(Severity.Info, vs[0].severity);
		Assert.equals('this new Array() can be the array literal []', vs[0].message);
	}

	public function testNewArrayBareFlagged(): Void {
		Assert.equals(1, violations(wrap('new Array()')).length);
	}

	public function testMapNotFlagged(): Void {
		Assert.equals(0, violations(wrap('new Map()')).length);
	}

	public function testOtherTypeNotFlagged(): Void {
		Assert.equals(0, violations(wrap('new Foo()')).length);
	}

	public function testArrayWithArgsNotFlagged(): Void {
		Assert.equals(0, violations(wrap('new Array(x)')).length);
	}

	/** A typed local declaration pins the element type — the `new Array()` is rewritten to `[]`. */
	public function testFixTypedArray(): Void {
		Assert.equals('[]', fixText('class C { function f():Void { var xs:Array<Int> = new Array(); } }'));
	}

	/** A typed field default pins the element type — rewritten to `[]`. */
	public function testFixTypedField(): Void {
		Assert.equals('[]', fixText('class C { public var xs:Array<Int> = new Array(); }'));
	}

	public function testRegisteredInBuiltins(): Void {
		CheckFixture.assertRegistered('prefer-array-literal');
	}

	public function testSkipParseNoCrash(): Void {
		Assert.equals(0, violations('class Bad { function f() { ').length);
	}

	/** client repro: a plain assignment to a bare-identifier field whose declaration pins the element type — rewritten to `[]`. */
	public function testFixBareIdentFieldAssignment(): Void {
		Assert.equals('[]', fixText('class C { var _actionKeys:Array<Int>; function f():Void { _actionKeys = new Array<Int>(); } }'));
	}

	/** A plain assignment to a typed local — the local's annotation pins the element type, rewritten to `[]`. */
	public function testFixTypedLocalAssignment(): Void {
		Assert.equals('[]', fixText('class C { function f():Void { var xs:Array<Int> = []; xs = new Array(); } }'));
	}

	/** A plain assignment to a typed parameter — rewritten to `[]`. */
	public function testFixTypedParamAssignment(): Void {
		Assert.equals('[]', fixText('class C { function f(xs:Array<Int>):Void { xs = new Array(); } }'));
	}

	/** A `this.<field>` assignment resolves the field type through the report index every fix path hands the rule — rewritten to `[]`. */
	public function testFixThisFieldAssignment(): Void {
		Assert.equals('[]', fixText('class C { var xs:Array<Int>; function f():Void { this.xs = new Array(); } }'));
	}

	/** An argument takes the written type of the parameter it binds — rewritten to `[]`. */
	public function testFixArgPosition(): Void {
		Assert.equals(
			'[]',
			fixText(
				'class C { function f():Void { var xs:Array<Int> = take(new Array()); } function take(a:Array<Int>):Array<Int> {'
				+ ' return a; } }'
			)
		);
	}

	/** A returned value takes the function's written result — rewritten to `[]`. */
	public function testFixReturnPosition(): Void {
		Assert.equals('[]', fixText('class C { function f():Array<Int> { return new Array(); } }'));
	}

	private function wrap(expr: String): String {
		return 'class C {\n\tfunction f():Void {\n\t\tvar x = $expr;\n\t}\n}';
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(new PreferArrayLiteral(), src);
	}

	private function fixText(src: String): String {
		final edits: Array<{ span: Span, text: String }> = CheckFixture.edits(new PreferArrayLiteral(), src);
		return edits.length == 1 ? edits[0].text : '<${edits.length} edits>';
	}

	/** Assert `src` is reported (one finding) yet gate-refused (no fix edit). */
	private function assertGateRefuses(src: String): Void {
		Assert.equals(1, violations(src).length);
		Assert.equals('<0 edits>', fixText(src));
	}

}
