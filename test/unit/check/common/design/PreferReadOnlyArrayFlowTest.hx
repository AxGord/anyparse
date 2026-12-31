package unit.check.common.design;

import anyparse.check.Check.FixEdit;
import anyparse.check.LintConfig;
import anyparse.check.common.design.PreferReadOnlyArray;
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.query.CanonicalEdit;
import anyparse.query.OracleProvider.OracleOutcome;
import unit.cli.CliFixture;

/**
 * The `prefer-read-only-array` check under `closedWorld`: an array that flows into a slot the rule leaves `Array<T>`, or a
 * return type nobody visibly calls, is not flagged (the edit would not compile), and a fix names the type by its short
 * name with an import.
 */
class PreferReadOnlyArrayFlowTest extends Test {

	private static final CLOSED: String = '{"rules": {"prefer-read-only-array": {"closedWorld": true}}}';

	private static final HOLDER: String = 'package app;\n\nclass Holder {\n'
		+ '\tpublic static function fill(out:Array<Int>):Void {\n\t\tout.push(1);\n\t}\n\n'
		+ '\tpublic static function size(a:Array<Int>):Int {\n\t\treturn a.length;\n\t}\n\n'
		+ '\tpublic var items:Array<Int> = [];\n\n\tpublic function new() {}\n}\n\n';

	private static final MAIN: String = 'class Main {\n\tfinal said:Array<String> = [];\n\n\t@:describe("x")\n'
		+ '\tpublic function produced():Array<String> {\n\t\treturn said;\n\t}\n\n\tstatic function main():Void {\n'
		+ '\t\tfinal a:Array<Int> = [];\n\t\tHolder.fill(a);\n\t\ttrace(a.length);\n\t\tfinal b:Array<Int> = [1, 2];\n'
		+ '\t\ttrace(Holder.size(b));\n\t\tfinal c:Array<Int> = [3];\n\t\tfinal h:Holder = new Holder();\n'
		+ '\t\th.items = c;\n\t\ttrace(h.items.length);\n\t}\n}\n';

	/**
	 * A typedef field handed to a callback whose function type an interface
	 * declares and a class implements, and the call passing a lambda for it.
	 */
	private static final CHAIN: String = 'package app;\n\ntypedef Resp = {\n\tfinal Items:Array<Int>;\n}\n\ninterface Backend {\n'
		+ '\tfunction list(done:(list:Array<Int>) -> Void):Void;\n}\n\nclass Impl implements Backend {\n\tpublic function new() {}\n\n'
		+ '\tpublic function list(done:(list:Array<Int>) -> Void):Void {\n\t\tfinal r:Resp = load();\n\t\tdone(r.Items);\n\t}\n\n'
		+ '\tfunction load():Resp {\n\t\treturn {Items: [1, 2]};\n\t}\n}\n\nclass Consumer {\n'
		+ '\tpublic static function use(b:Backend):Void {\n\t\tb.list(l -> if (l != null) trace(l.filter(x -> x > 0)));\n\t}\n}\n\n';

	/**
	 * A field initialised with what a function returns: storage another field keeps.
	 */
	private static final INITIALISED: String = 'class C {\n\tfinal items:Array<Int> = make();\n\n\tpublic function new() {}\n\n'
		+ '\tstatic final seed:Array<Int> = [1, 2];\n\n\tstatic function make():Array<Int> {\n\t\treturn seed;\n\t}\n}\n\n';

	private static final RUNNER: String =
		'class Main {\n\tstatic function main():Void {\n\t\tConsumer.use(new Impl());\n\t\ttrace(new C());\n\t}\n}\n';

	@:pin('control')
	@:killer('M-PROA-FLOW-BLOCKED')
	public function testTheFixtureFlagsOnlyWhatCompilesTogether(): Void {
		Assert.same(['a (parameter)', 'items (field)', 'b (local)', 'c (local)'], labels(HOLDER + MAIN));
	}

	@:pin('control')
	@:killer('M-PROA-FIELD-FLOW')
	public function testAValueAssignedToAFieldThatStaysAnArrayKeepsItsType(): Void {
		final mutated: String = HOLDER.replace('\tpublic function new() {}', '\tpublic function new() {\n\t\titems.push(0);\n\t}');
		Assert.same(['a (parameter)', 'b (local)'], labels(mutated + MAIN));
	}

	@:pin('guard')
	public function testAReturnTypeSomeCallerCallsIsFlagged(): Void {
		final called: String = MAIN.replace(
			'static function main():Void {', 'static function main():Void {\n\t\ttrace(new Main().produced().length);'
		);
		Assert.isTrue(labels(HOLDER + called).contains('produced (return type)'));
	}

	@:pin('control')
	@:killer('M-PROA-FLOW-FIXPOINT')
	public function testAValueFlowingIntoASlotThatLosesItsFindingLosesItsOwn(): Void {
		final source: String = 'package app;\n\nclass Main {\n\tstatic function main():Void {\n\t\tfinal b:Array<Int> = [1];\n'
			+ '\t\ttrace(Holder.size(b));\n\t}\n}\n\nclass Holder {\n\tpublic static function size(a:Array<Int>):Int {\n'
			+ '\t\treturn other(a);\n\t}\n\n\tpublic static function other(x:Array<Int>):Int {\n\t\tx.push(1);\n\t\treturn 0;\n\t}\n}\n';
		Assert.same([], labels(source));
	}

	@:pin('control')
	@:killer('M-PROA-CTOR-FLOW')
	public function testAConstructorArgumentFollowsTheConstructorParameter(): Void {
		final box: String = 'package app;\n\nclass Box {\n\tpublic function new(xs:Array<Int>) {\n\t\ttrace(xs.length);\n\t}\n}\n\n'
			+ 'class Main {\n\tstatic function main():Void {\n\t\tfinal b:Array<Int> = [1];\n\t\ttrace(new Box(b));\n\t}\n}\n';
		Assert.same(['xs (parameter)', 'b (local)'], labels(box));
		Assert.same([], labels(box.replace('trace(xs.length)', 'xs.push(1)')));
	}

	@:pin('control')
	@:killer('M-PROA-NO-IMPORT')
	public function testTheFixNamesTheTypeByItsShortNameAndImportsIt(): Void {
		final source: String = 'package app;\n\nfinal class Holder {\n\tvar xs:Array<Int> = [];\n}\n';
		Assert.equals(
			'package app;\n\nimport haxe.ds.ReadOnlyArray;\n\nfinal class Holder {\n\tvar xs:ReadOnlyArray<Int> = [];\n}\n', fixed(source)
		);
	}

	@:pin('guard')
	public function testAShadowedShortNameKeepsTheFullPath(): Void {
		final source: String = 'package app;\n\nclass ReadOnlyArray {}\n\nfinal class Holder {\n\tvar xs:Array<Int> = [];\n}\n';
		Assert.equals(source.replace('xs:Array<Int>', 'xs:haxe.ds.ReadOnlyArray<Int>'), fixed(source));
	}

	@:pin('control')
	@:killer('M-PROA-CALL-FLOW')
	public function testALocalPassedToAParameterTheCalleeMutatesKeepsItsType(): Void {
		Assert.isFalse(labels(HOLDER + MAIN).contains('a (local)'));
	}

	@:pin('control')
	@:killer('M-PROA-RETURN-UNSEEN')
	public function testAPublicReturnTypeNoCallOfTheRunNamesIsNotFlagged(): Void {
		Assert.isFalse(labels(HOLDER + MAIN).contains('produced (return type)'));
	}

	@:killer('M-PROA-CALLBACK-UNSEEN')
	@:pin('control')
	public function testACallbackChainIsFlaggedWholeAcrossTheInterfaceAndItsImplementation(): Void {
		Assert.same(['Items (typedef field)', 'list (callback parameter)', 'list (callback parameter)'], labels(CHAIN));
	}

	@:killer('M-PROA-CONSUMER-VETO')
	@:pin('control')
	public function testAConsumerMutatingTheCallbackArrayLeavesTheChainUnflagged(): Void {
		Assert.same([], labels(CHAIN.replace('trace(l.filter(x -> x > 0))', 'l.push(1)')));
		Assert.same([], labels(CHAIN.replace('l -> if (l != null)', 'function(l:Array<Int>) if (l != null)')));
	}

	@:killer('M-PROA-INIT-FLOW')
	@:pin('control')
	public function testAReturnValueFollowsTheFieldItInitialises(): Void {
		Assert.same(['items (field)', 'seed (field)', 'make (return type)'], labels(INITIALISED));
		Assert.same([], labels(INITIALISED.replace('\tpublic function new() {}', '\tpublic function new() {\n\t\titems.push(3);\n\t}')));
	}

	@:killer('M-PROA-INTERFACE-CALLBACKS')
	@:pin('control')
	public function testTheWholeChainCompilesOnceFixed(): Void {
		final source: String = CHAIN + INITIALISED + RUNNER;
		final original: OracleOutcome = typecheck(source);
		if (!original.match(Confirmed)) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final after: String = fixed(source);
		Assert.isTrue(after.contains('final Items:ReadOnlyArray<Int>'), after);
		Assert.isTrue(after.contains('items:ReadOnlyArray<Int>') && after.contains('make():ReadOnlyArray<Int>'), after);
		Assert.same(Confirmed, typecheck(after));
	}

	@:killer('M-PROA-CALLBACK-GROUP')
	@:pin('control')
	public function testACallbackHandedOnTakesItsWholeChainOut(): Void {
		Assert.same([], labels(CHAIN.replace('done(r.Items);', 'final saved:(list:Array<Int>) -> Void = done;\n\t\tsaved(r.Items);')));
	}

	@:pin('control')
	@:killer('M-PROA-RETURN-FLOW')
	public function testAReturnValueHandedToAParameterTheCalleeMutatesKeepsItsType(): Void {
		final source: String = 'class D {\n\tstatic final seed:Array<Int> = [1];\n\n\tstatic function fill(xs:Array<Int>):Void {\n'
			+ '\t\txs.push(1);\n\t}\n\n\tstatic function make():Array<Int> {\n\t\treturn seed;\n\t}\n\n'
			+ '\tpublic static function go():Void {\n\t\tfill(make());\n\t}\n}\n';
		Assert.same([], labels(source));
	}

	@:pin('control')
	@:killer('M-PROA-COALESCE-FLOW')
	public function testAValueUnderACoalescingOrAConditionalStillFlows(): Void {
		final mutating: String = CHAIN.replace('trace(l.filter(x -> x > 0))', 'l.push(1)');
		Assert.same([], labels(mutating.replace('done(r.Items);', 'done(r.Items ?? []);')));
		Assert.same([], labels(mutating.replace('done(r.Items);', 'done(r.Items != null ? r.Items : []);')));
	}

	@:pin('control')
	@:killer('M-PROA-ARG-VETO')
	public function testANamedFunctionPassedAsTheCallbackLeavesTheChainUnflagged(): Void {
		final handled: String = CHAIN.replace(
			'b.list(l -> if (l != null) trace(l.filter(x -> x > 0)));',
			'b.list(handle);\n\t}\n\n\tstatic function handle(l:Array<Int>):Void {\n\t\tl.push(1);'
		);
		Assert.same([], labels(handled));
	}

	/** The parentheses stand where the type's name is retyped, so the retyped head would swallow one of them. */
	@:pin('guard')
	public function testACallbackParameterTypeInParenthesesIsNotFlagged(): Void {
		Assert.isTrue(labels(CHAIN).contains('list (callback parameter)'));
		Assert.isFalse(labels(CHAIN.replace('list:Array<Int>', 'list:(Array<Int>)')).contains('list (callback parameter)'));
	}

	private function labels(source: String): Array<String> {
		return violations(source).map(label);
	}

	private function violations(source: String): Array<Violation> {
		final config: LintConfig = LintConfig.parse(CLOSED);
		final check: PreferReadOnlyArray = new PreferReadOnlyArray();
		check.setConfigResolver(_ -> config);
		return CheckFixture.violationsIn(check, [{ file: 'src/app/Main.hx', source: source }], null, _ -> config);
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
		final dir: String = CliFixture.writeTree('proa-chain', [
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
