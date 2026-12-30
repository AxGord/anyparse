package unit.check.scan;

import anyparse.check.Check.OracleType;
import anyparse.check.Check.TypeOracle;
import anyparse.check.scan.BranchGatedOracle;

/** An oracle that names a type for everything it is asked. */
@:nullSafety(Strict) private class AnyType implements TypeOracle {

	public function new() {}

	public function localType(file: String, decl: Span, name: String, nameEnd: Int): OracleType {
		return Typed('String');
	}

	public function returnType(file: String, fn: Span, name: String, nameEnd: Int): OracleType {
		return Typed('String');
	}

	public function paramType(file: String, fn: Span, name: String, index: Int, param: String, nameEnd: Int): OracleType {
		return Typed('String');
	}

	public function fieldType(file: String, field: Span, name: String, nameEnd: Int): OracleType {
		return Typed('String');
	}

	public function expressionType(file: String, expr: Span): OracleType {
		return Typed('String');
	}

}

/** Every question of a `TypeOracle` passes the gate: a type taken from a member declared per branch is declined. */
@:nullSafety(Strict) class BranchGatedOracleTest extends Test {

	private static final SOURCE: String = 'class U {
	#if pixijs
	static function pick():Int return 1;
	static function take(a:Int):Void {}
	#else
	static function pick():String return "";
	static function take(a:String):Void {}
	#end
	static var field = pick();
	static function result() { return pick(); }
	static function param(p) { take(p); }
	static function run() { final local = pick(); final plain = 1; }
}';

	@:pin('control')
	@:killer('M-BRANCH-GATE-OFF')
	public function testEveryQuestionIsGated(): Void {
		final oracle: BranchGatedOracle = gated();
		declined(oracle.localType('U.hx', at('final local = pick();'), 'local', 0), 'U.pick');
		declined(oracle.localType('U.hx', at('final local = pick();'), 'local', 0), 'U.pick');
		declined(oracle.fieldType('U.hx', at('var field = pick();'), 'field', 0), 'U.pick');
		declined(oracle.returnType('U.hx', at('function result() { return pick(); }'), 'result', 0), 'U.pick');
		declined(oracle.paramType('U.hx', at('function param(p) { take(p); }'), 'param', 0, 'p', 0), 'U.take');
		Assert.isTrue(oracle.paramType('U.hx', at('function param(p) { take(p); }'), 'param', 1, 'q', 0).match(Typed(_)));
		final call: Int = SOURCE.indexOf('pick(); final plain');
		declined(oracle.expressionType('U.hx', new Span(call, call + 'pick()'.length)), 'U.pick');
		Assert.isTrue(oracle.localType('U.hx', at('final plain = 1;'), 'plain', 0).match(Typed(_)));
	}

	/** A file whose text the run does not hold as the index read it: its spans say nothing about its branches. */
	@:pin('control')
	@:killer('M-BRANCH-GATE-STALE', 'M-BRANCH-GATE-NEW-CURRENT')
	public function testAFileTheIndexReadOtherwiseIsDeclined(): Void {
		declined(gated().localType('Other.hx', at('final plain = 1;'), 'plain', 0), 'another text of the file');
	}

	private function declined(answer: OracleType, reason: String): Void {
		switch answer {
			case Declined(said):
				Assert.stringContains(reason, said);
			case _:
				Assert.fail('the type is written though it depends on $reason');
		}
	}

	private function gated(): BranchGatedOracle {
		return new BranchGatedOracle(new AnyType(), new HaxeQueryPlugin(), [{ file: 'U.hx', source: SOURCE }]);
	}

	private function at(text: String): Span {
		final from: Int = SOURCE.indexOf(text);
		return new Span(from, from + text.length);
	}

}
