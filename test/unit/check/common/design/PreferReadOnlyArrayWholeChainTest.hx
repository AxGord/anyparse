package unit.check.common.design;

import anyparse.check.Check.FixEdit;
import anyparse.check.LintConfig;
import anyparse.check.common.design.PreferReadOnlyArray;
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.query.CanonicalEdit;
import anyparse.query.OracleProvider.OracleOutcome;
import unit.cli.CliFixture;

/**
 * The `prefer-read-only-array` check flags a chain only when it sees every sink of it: an array handed to a slot the run
 * does not declare as an array it also flags — a nullable or nested array type, a `super` call, a library call, a variable
 * assigned later, a returned value, a signature an abstract member or a property accessor shares — is not flagged, so every
 * finding's fix compiles.
 */
class PreferReadOnlyArrayWholeChainTest extends Test {

	private static final CLOSED: String = '{"rules": {"prefer-read-only-array": {"closedWorld": true}}}';

	private static final FIXTURE: String = 'package app;

class Popup {
	public function new(?buttons:Array<Int>) {
		footers(buttons);
	}

	function footers(buttons:Null<Array<Int>>):Void {
		if (buttons != null) buttons.push(1);
	}
}

class Alert extends Popup {
	public function new() {
		final list:Array<Int> = [1];
		super(list);
	}
}

abstract class Base {
	public function new() {}

	abstract function items():Array<Int>;

	public function count():Int {
		return items().length;
	}
}

class Impl extends Base {
	final own:Array<Int> = [1];

	function items():Array<Int> {
		return own;
	}
}

class Picker {
	public var data(default, set):Array<Int> = [];

	public function new() {}

	function set_data(value:Array<Int>):Array<Int> {
		data = value;
		return value;
	}
}

class Parts {
	static final few:Array<Int> = [1];

	static function parts():Array<Int> {
		return few;
	}

	static function back(xs:Array<Int>):Array<Int> {
		return xs;
	}

	public static function run():Void {
		var p:Array<Int> = [];
		p = parts();
		p.push(2);
		final q:Array<Int> = [3];
		back(q).push(4);
		final r:Array<Int> = [5];
		final all:Array<Int> = [0].concat(r);
		all.push(1);
	}
}

class Shelf {
	static final stock:Array<Int> = [1, 2];

	static function total(xs:Array<Int>):Int {
		var n:Int = 0;
		for (x in xs) n += x;
		return n;
	}

	static function make():Array<Int> {
		final made:Array<Int> = stock;
		return made;
	}

	public static function run():Int {
		final ys:Array<Int> = make();
		return total(ys);
	}
}

class Sink {
	public function new() {}

	public function footers(buttons:Null<Array<Int>>):Void {
		if (buttons != null) buttons.push(1);
	}
}

class Reader {
	static function footers(given:Array<Int>):Int {
		return given.length;
	}

	public static function run():Int {
		final listed:Array<Int> = [1];
		new Sink().footers(listed);
		return footers([2]);
	}
}

typedef Bag = {
	final kept:Array<Int>;
}

class Bags {
	public static function run():Int {
		final packed:Array<Int> = [1];
		final bag:Bag = {kept: packed};
		bag.kept.push(2);
		return bag.kept.length;
	}
}

class Grid {
	public static function run():Int {
		final row:Array<Int> = [1];
		final grid:Array<Array<Int>> = [row];
		return grid.length;
	}
}

class Rows {
	public static function run():Int {
		final cell:Array<Int> = [1];
		final rows:Array<Array<Int>> = [1, 2].map(i -> cell);
		return rows.length;
	}
}

class Index {
	public static function run():Int {
		final paths:Array<String> = ["a"];
		final byId:Map<Int, Array<String>> = [];
		byId[1] = paths;
		return paths.length;
	}
}

class Maker {
	static final stored:Array<Int> = [1];

	static function produce():Array<Int> {
		return stored;
	}

	public static function run():Int {
		final build:() -> Array<Int> = produce;
		trace(produce().length);
		return build().length;
	}
}

class Checked {
	public static function run():Int {
		final seen:Array<Int> = [1];
		return (seen : Array<Int>).length;
	}
}

class Counter {
	public static function run():Int {
		final counted:Array<Int> = [1];
		function count(ys:Array<Int>):Int {
			return ys.length;
		}
		return count(counted);
	}
}

class Viewer {
	static function show(xs:haxe.ds.ReadOnlyArray<Int>):Int {
		return xs.length;
	}

	public static function run():Int {
		final shown:Array<Int> = [1];
		return show(shown);
	}
}

class Main {
	static function main():Void {
		new Alert();
		trace(new Impl().count());
		new Picker().data = [1];
		Parts.run();
		trace(Shelf.run());
		trace(Reader.run() + Bags.run() + Grid.run() + Rows.run() + Index.run());
		trace(Maker.run() + Checked.run() + Counter.run() + Viewer.run());
	}
}
';

	private static final FUNCTION_VALUES: String = 'package app;

import haxe.ds.ReadOnlyArray;

class Watcher {
	public function new() {}

	public dynamic function onBad(items:Array<Int>):Void {}

	public dynamic function onDone(done:Array<Int>->Void):Void {}
}

class Main {
	static function main() {
		final w = new Watcher();
		w.onBad = handler;
		w.onDone = finish;
		w.onBad([1]);
		finish(a -> a.push(1));
		run(a -> a.push(1));
		final g:Array<Int>->Void = later2.bind();
		g([1]);
		final bound:Array<Int> = [1, 2];
		final h = view.bind(bound);
		h();
	}

	static function handler(items:Array<Int>):Void {
		items.push(0);
	}

	static function finish(done:Array<Int>->Void):Void {
		done([1]);
	}

	static function run(cb:Array<Int>->Void):Void {
		final f = later.bind(cb);
		f();
	}

	static function later(cb:Array<Int>->Void):Void {
		cb([1]);
	}

	static function later2(xs:Array<Int>):Void {
		trace(xs.length);
	}

	static function view(xs:ReadOnlyArray<Int>):Void {
		trace(xs.length);
	}
}
';

	@:pin('control')
	@:killer('M-PROA-OTHER-TYPE-SLOT')
	public function testANullableArrayParameterIsASinkThatStaysAnArray(): Void {
		Assert.isFalse(labels(FIXTURE).contains('buttons (parameter)'));
	}

	@:pin('control')
	@:killer('M-PROA-UNDECLARED-PASSES')
	public function testASuperArgumentIsASinkTheRunDoesNotDeclare(): Void {
		Assert.isFalse(labels(FIXTURE).contains('list (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-ABSTRACT-CONTRACT')
	public function testAnAbstractMemberAndItsImplementationShareTheirSignature(): Void {
		Assert.isFalse(labels(FIXTURE).contains('items (return type)'));
	}

	@:pin('control')
	@:killer('M-PROA-ACCESSOR-CONTRACT')
	public function testAPropertyAndItsAccessorsShareTheirType(): Void {
		Assert.isFalse(labels(FIXTURE).contains('data (field)'));
	}

	@:pin('control')
	@:killer('M-PROA-UNDECLARED-PASSES')
	public function testACallAssignedToAVariableFollowsTheVariable(): Void {
		Assert.isFalse(labels(FIXTURE).contains('parts (return type)'));
	}

	@:pin('control')
	@:killer('M-PROA-RETURN-INTO')
	public function testAReturnedValueFollowsTheReturnType(): Void {
		Assert.isFalse(labels(FIXTURE).contains('q (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-UNDECLARED-PASSES')
	public function testALibraryArgumentIsASinkTheRunDoesNotDeclare(): Void {
		Assert.isFalse(labels(FIXTURE).contains('r (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-RETURN-SLOT-DECL')
	public function testTheFixtureFlagsOnlyWhatItsFixCompiles(): Void {
		Assert.same([
			'stock (field)',
			'xs (parameter)',
			'make (return type)',
			'made (local)',
			'ys (local)',
			'given (parameter)',
			'grid (local)',
			'rows (local)',
			'counted (local)',
			'ys (parameter)',
			'shown (local)'
		], labels(FIXTURE));
		final original: OracleOutcome = typecheck(FIXTURE);
		if (!original.match(Confirmed)) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		Assert.same(Confirmed, typecheck(fixed(FIXTURE)));
	}

	@:pin('control')
	@:killer('M-PROA-OTHER-TYPE-SLOT')
	public function testASlotOfOneNameDeclaredWithAnotherTypeStaysUnproved(): Void {
		Assert.isFalse(labels(FIXTURE).contains('listed (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-OBJECT-FIELD-FLOW')
	public function testAnObjectLiteralFieldFollowsTheFieldItFills(): Void {
		Assert.isFalse(labels(FIXTURE).contains('packed (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-ELEMENT-FLOW')
	public function testAnArrayElementIsASinkNoDeclarationFills(): Void {
		Assert.isFalse(labels(FIXTURE).contains('row (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-LAMBDA-RESULT')
	public function testWhatALambdaEvaluatesToIsASinkNoDeclarationFills(): Void {
		Assert.isFalse(labels(FIXTURE).contains('cell (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-INDEXED-WRITE')
	public function testAnIndexedWriteIsASinkNoDeclarationFills(): Void {
		Assert.isFalse(labels(FIXTURE).contains('paths (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-FUNCTION-VALUE')
	public function testAFunctionHandedOnAsAValueKeepsItsSignature(): Void {
		Assert.isFalse(labels(FIXTURE).contains('produce (return type)'));
	}

	@:pin('control')
	@:killer('M-PROA-TYPE-CHECK-OPERAND')
	public function testATypeCheckedOperandKeepsTheArray(): Void {
		Assert.isFalse(labels(FIXTURE).contains('seen (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-LOCAL-FN-SLOTS')
	public function testALocalFunctionParameterIsADeclaredSlot(): Void {
		Assert.isTrue(labels(FIXTURE).contains('counted (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-READ-ONLY-SLOT')
	public function testASlotOfTheReadOnlyTypeTakesTheView(): Void {
		Assert.isTrue(labels(FIXTURE).contains('shown (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-DYNAMIC-SIGNATURE')
	public function testFunctionValuesFlagOnlyWhatTheirFixCompiles(): Void {
		Assert.same(['bound (local)'], labels(FUNCTION_VALUES));
		final original: OracleOutcome = typecheck(FUNCTION_VALUES);
		if (!original.match(Confirmed)) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		Assert.same(Confirmed, typecheck(fixed(FUNCTION_VALUES)));
	}

	@:pin('control')
	@:killer('M-PROA-DYNAMIC-SIGNATURE')
	public function testADynamicMethodAFunctionIsAssignedToKeepsItsSignature(): Void {
		Assert.isFalse(labels(FUNCTION_VALUES).contains('items (parameter)'));
	}

	@:pin('control')
	@:killer('M-PROA-HANDED-CALLBACKS')
	public function testAFunctionAssignedAFunctionKeepsItsCallbackTypes(): Void {
		Assert.isFalse(labels(FUNCTION_VALUES).contains('done (callback parameter)'));
	}

	@:pin('control')
	@:killer('M-PROA-BIND-VALUE')
	public function testAPartiallyAppliedFunctionIsHandedOnAsAValue(): Void {
		Assert.isFalse(labels(FUNCTION_VALUES).contains('xs (parameter)'));
	}

	@:pin('control')
	@:killer('M-PROA-BIND-POSITIONS')
	public function testAPartialApplicationFillsTheParametersOfItsFunction(): Void {
		Assert.isTrue(labels(FUNCTION_VALUES).contains('bound (local)'));
	}

	private function labels(source: String): Array<String> {
		final config: LintConfig = LintConfig.parse(CLOSED);
		final check: PreferReadOnlyArray = new PreferReadOnlyArray();
		check.setConfigResolver(_ -> config);
		return CheckFixture.violationsIn(check, [{ file: 'src/app/Main.hx', source: source }], null, _ -> config).map(label);
	}

	private function fixed(source: String): String {
		final config: LintConfig = LintConfig.parse(CLOSED);
		final edits: Array<FixEdit> = CheckFixture.fixRun(
			new PreferReadOnlyArray(), [{ file: 'src/app/Main.hx', source: source }], null, null, _ -> config
		)
			.edits;
		return CanonicalEdit.applyEdits(source, edits);
	}

	/** What the compiler answers on the module `source`, built alone; `Unavailable` off a target that runs processes. */
	private function typecheck(source: String): OracleOutcome {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeTree('proa-whole', [
			{ name: 'app/Main.hx', source: source },
			{ name: 'check.hxml', source: '-cp .\n-main app.Main\n--interp\n' }
		]);
		final outcome: OracleOutcome = CompilerOracle.typecheck('check.hxml', dir);
		CliFixture.removeDir(dir);
		return outcome;
		#else
		return Unavailable('non-sys target');
		#end
	}

	/** `name (what)`, as the message of `v` quotes them. */
	private static function label(v: Violation): String {
		final name: String = v.message.split("'")[1];
		final what: String = v.message.split('(')[1].split(')')[0];
		return '$name ($what)';
	}

}
