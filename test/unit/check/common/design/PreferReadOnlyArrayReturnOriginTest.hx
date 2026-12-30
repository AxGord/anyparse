package unit.check.common.design;

import anyparse.check.Check.GroupedEdit;
import anyparse.check.LintConfig;
import anyparse.check.common.design.PreferReadOnlyArray;
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.CanonicalEdit;
import anyparse.query.OracleProvider.OracleOutcome;
import unit.cli.CliFixture;

/** What `judged` hands over: a fix is asked of the same check and plugin that made the findings. */
private typedef Judged = { final check: PreferReadOnlyArray; final plugin: CachingGrammarPlugin; final found: Array<Violation>; }

/**
 * The `prefer-read-only-array` check asks of a RETURN type where the array comes from: a function handing over an array
 * nothing else holds keeps, or gets back, `Array<T>`; one handing out storage somebody else holds is judged as before.
 */
class PreferReadOnlyArrayReturnOriginTest extends Test {

	private static final CLOSED: String = '{"rules": {"prefer-read-only-array": {"closedWorld": true}}}';

	private static final STORE: String = 'package app;

import haxe.ds.ReadOnlyArray;

class Store {
	final byId:Map<Int, Array<String>> = [];
	var last:Array<String> = [];

	public function new() {}

	public function itemsOf(id:Int):ReadOnlyArray<String> {
		return byId[id] ?? [];
	}

	public function pair(a:String, b:String):Array<String> {
		return [a, b];
	}

	public function collect(xs:Array<String>):Array<String> {
		final out:Array<String> = [];
		for (x in xs) if (x != "") out.push(x);
		return out;
	}

	public function upper(xs:ReadOnlyArray<String>):Array<String> {
		return xs.map(x -> x.toUpperCase());
	}

	public function parsed(text:String):Array<Int> {
		return haxe.Json.parse(text);
	}

	public function remember():ReadOnlyArray<String> {
		final out:Array<String> = ["a"];
		last = out;
		return out;
	}
}

class Main {
	static function main():Void {
		final s:Store = new Store();
		trace(s.itemsOf(1).length + s.pair("a", "b").length + s.collect(["a"]).length + s.upper(["a"]).length);
		trace(s.parsed("[1]").length + s.remember().length);
	}
}
';

	@:pin('control')
	@:killer('M-PROA-RETURN-CALLER-HISTORY')
	public function testAFunctionHandingOverAFreshArrayKeepsItsArrayReturnType(): Void {
		Assert.same([], returnsFlagged(STORE));
	}

	@:pin('control')
	@:killer('M-PROA-NO-WIDENING')
	public function testAReadOnlyReturnTypeOfAFreshArrayGoesBackToTheArray(): Void {
		final narrowed: String = narrowed();
		Assert.same(['pair', 'collect', 'upper', 'parsed'], returnsFlagged(narrowed));
		final after: String = fixed(narrowed);
		for (kept in [
			'pair(a:String, b:String):Array<String>',
			'collect(xs:ReadOnlyArray<String>):Array<String>',
			'upper(xs:ReadOnlyArray<String>):Array<String>',
			'parsed(text:String):Array<Int>',
			'itemsOf(id:Int):ReadOnlyArray<String>',
			'remember():ReadOnlyArray<String>'
		]) Assert.isTrue(after.contains(kept), '$kept in $after');
	}

	@:pin('control')
	@:killer('M-PROA-WIDENED-LOCAL')
	public function testTheRevertCompilesWithTheReturnedLocalItRetypes(): Void {
		final source: String = narrowed()
			.replace('final out:Array<String> = [];', 'final out:ReadOnlyArray<String> = [for (x in xs) x];')
			.replace('for (x in xs) if (x != "") out.push(x);\n\t\t', '');
		final after: String = fixed(source);
		Assert.isTrue(after.contains('final out:Array<String> = [for (x in xs) x];'), after);
		if (!typecheck(source).match(Confirmed)) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		Assert.same(Confirmed, typecheck(after));
	}

	@:pin('control')
	@:killer('M-PROA-WIDENED-GROUP')
	public function testTheHeadsOfOneRevertStandOrFallTogether(): Void {
		final source: String = body('ReadOnlyArray<Int>', 'final out:ReadOnlyArray<Int> = [1];\n\t\treturn out;');
		final groups: Array<Null<Int>> = [
			for (e in grouped(source)) if (source.substring(e.span.from, e.span.to) == 'ReadOnlyArray') e.group
		];
		Assert.equals(2, groups.length);
		Assert.isTrue(groups[0] != null && groups[0] == groups[1], groups.join(' '));
	}

	@:pin('control')
	@:killer('M-PROA-WIDENED-SLOT')
	public function testAnArrayReturnedByARevertedFunctionStaysAnArray(): Void {
		Assert.same(['kept', 'f'], flagged(body('ReadOnlyArray<Int>', 'final out:Array<Int> = [1];\n\t\treturn out;')));
	}

	@:pin('control')
	@:killer('M-PROA-WIDENED-INFERRED')
	public function testACallWhoseArrayLandsInAnInferredElementTypeKeepsTheView(): Void {
		final source: String = body('ReadOnlyArray<Int>', 'return [1];');
		Assert.same(['f'], returnsFlagged(source));
		Assert.same([], returnsFlagged(source.replace('f([]).length', '[1].map(_ -> f([])).length')));
	}

	@:pin('control')
	@:killer('M-PROA-WIDENED-SHADOW')
	public function testAProjectTypeOfTheViewsNameIsNotTheView(): Void {
		final source: String = body('ReadOnlyArray<Int>', 'return [1];');
		Assert.same(
			[],
			returnsFlagged(
				source.replace('import haxe.ds.ReadOnlyArray;', '@:forward abstract ReadOnlyArray<T>(Array<T>) from Array<T> {}')
			)
		);
	}

	@:pin('control')
	@:killer('M-PROA-NULL-IS-NO-ARRAY')
	public function testAFunctionReturningNullAloneIsJudgedByItsCallers(): Void {
		Assert.same(['f'], returnsFlagged(body('Array<Int>', 'return null;')));
		Assert.same(['f'], returnsFlagged(body('Array<Int>', 'final out:Array<Int> = (null);\n\t\treturn out;')));
		Assert.same([], returnsFlagged(body('Array<Int>', 'if (xs.length == 0) return null;\n\t\treturn [1];')));
	}

	@:pin('control')
	@:killer('M-REACH-FRESH-VIEW')
	public function testACopyMadeOffTheReadOnlyViewIsFresh(): Void {
		for (method in ['map(x -> x)', 'filter(x -> x > 0)', 'concat([1])', 'copy()', 'slice(1)'])
			Assert.same([], returnsFlagged(body('Array<Int>', 'return xs.$method;')), method);
		Assert.same(['f'], returnsFlagged(body('Array<Int>', 'return xs.unknown();')));
	}

	@:pin('control')
	@:killer('M-REACH-FRESH-STATIC')
	public function testAListedLibraryFunctionReturnsAFreshArray(): Void {
		final source: String = body('Array<Int>', 'return Json.parse("[1]");');
		Assert.same([], returnsFlagged(source.replace('import haxe.ds', 'import haxe.Json;\nimport haxe.ds')));
		Assert.same(['f'], returnsFlagged(source), 'a name the file does not bind to the library type');
		Assert.same(['f'], returnsFlagged(body('Array<Int>', 'return haxe.Json.other("[1]");')));
	}

	@:pin('control')
	@:killer('M-REACH-FRESH-STATIC-BOUND')
	public function testAPathWhoseHeadIsALocalIsNoLibraryFunction(): Void {
		Assert.same(
			['f'],
			returnsFlagged(body('Array<Int>', 'final haxe:{Json:{parse:String -> Array<Int>}} = null;\n\t\treturn haxe.Json.parse("");'))
		);
	}

	@:pin('control')
	@:killer('M-REACH-RETURN-LEAVES')
	public function testAnEarlyReturnOfTheLocalIsNoLeak(): Void {
		Assert.same(
			[],
			returnsFlagged(
				body('Array<Int>', 'final out:Array<Int> = [];\n\t\tif (xs.length == 0) return out;\n\t\tout.push(1);\n\t\treturn out;')
			)
		);
	}

	@:pin('control')
	@:killer('M-REACH-LOCAL-CAPTURE')
	public function testALocalAClosureCapturesIsStorageItMayKeep(): Void {
		Assert.same(['f'], returnsFlagged(body('Array<Int>', 'final out:Array<Int> = [];\n\t\tkeep(() -> out.length);\n\t\treturn out;')));
	}

	@:pin('control')
	@:killer('M-REACH-BOUND-METHOD')
	public function testAMethodOfTheLocalReadAsAValueIsStorageItMayKeep(): Void {
		for (held in [
			'on(out.unshift)',
			'pusher = out.unshift',
			'on(out.remove.bind(_))',
			'probe(out.contains)',
			'on(out.grow)',
			'on(x -> out.unshift(x))'
		]) for (type => expected in ['Array<Int>' => ['f'], 'ReadOnlyArray<Int>' => []]) {
			// `grow` is a static extension: a closure over the array like its own methods
			final source: String = body(type, 'final out:Array<Int> = [1];\n\t\t$held;\n\t\treturn out;')
				.replace(
					'class Main',
					'using app.Main.Ext;\n\nclass Ext {\n\tpublic static function grow(a:Array<Int>, x:Int):Void a.push(x);\n}\n\n'
					+ 'class Main'
				)
				.replace(
					'\tstatic function keep',
					'\tstatic var pusher:Int -> Void = _ -> {};\n\n\tstatic function on(g:Int -> Void):Void pusher = g;\n\n'
					+ '\tstatic function probe(g:Int -> Bool):Void {}\n\n\tstatic function keep'
				);
			Assert.same(expected, returnsFlagged(source), '$held returned as $type');
		}
		Assert.same(
			[], returnsFlagged(body('Array<Int>', 'final out:Array<Int> = [1];\n\t\ttrace(out.length);\n\t\treturn out;')), 'a field'
		);
	}

	@:pin('control')
	@:killer('M-REACH-FRESH-OPERANDS')
	public function testEveryOperandAReturnPicksFromMustBeFresh(): Void {
		Assert.same([], returnsFlagged(body('Array<Int>', 'return xs.length > 0 ? [1] : [];')));
		Assert.same([], returnsFlagged(body('Array<Int>', 'return (xs.length > 0 ? [1] : []);')));
		Assert.same([], returnsFlagged(body('Array<Int>', 'return haxe.Json.parse("[1]") ?? [];')));
		Assert.same(['f'], returnsFlagged(body('Array<Int>', 'return xs.length > 0 ? kept : [];')));
		Assert.same(['f'], returnsFlagged(body('Array<Int>', 'return kept ?? [];')));
		Assert.same(['f'], returnsFlagged(body('Array<Int>', 'if (xs.length > 0) return kept;\n\t\treturn [];')), 'one shared return');
	}

	@:pin('control')
	@:killer('M-PROA-RETURN-CALLER-HISTORY')
	public function testALocalFunctionIsJudgedByOwnershipToo(): Void {
		final source: String = body(
			'ReadOnlyArray<Int>', 'function inner():Array<Int> return [1];\n\t\ttrace(inner().length);\n\t\treturn kept;'
		);
		Assert.same([], returnsFlagged(source));
		Assert.same(['inner'], returnsFlagged(source.replace('inner():Array<Int>', 'inner():ReadOnlyArray<Int>')));
	}

	public function testALocalReturnedTwiceIsRetypedOnce(): Void {
		final source: String = body(
			'ReadOnlyArray<Int>', 'final out:ReadOnlyArray<Int> = [1];\n\t\tif (xs.length > 0) return out;\n\t\treturn out;'
		);
		final widened: Array<GroupedEdit> = grouped(source).filter(e -> source.substring(e.span.from, e.span.to) == 'ReadOnlyArray');
		Assert.equals(2, widened.length, 'the return type and the local, each once');
	}

	public function testAReturnTypeWrittenByItsFullPathGoesBackAndImportsNothing(): Void {
		final source: String = body('ReadOnlyArray<Int>', 'return [1];')
			.replace('import haxe.ds.ReadOnlyArray;\n\n', '')
			.replace('kept:Array', 'kept:ReadOnlyArray')
			.replace('ReadOnlyArray', 'haxe.ds.ReadOnlyArray');
		Assert.equals(source.replace('):haxe.ds.ReadOnlyArray<Int>', '):Array<Int>'), fixed(source));
	}

	public function testAFindingOfAFileRewrittenSinceMakesNoEdit(): Void {
		for (type in ['ReadOnlyArray<Int>', 'Array<Int>']) {
			final source: String = body(type, type == 'Array<Int>' ? 'return kept;' : 'return [1];');
			final run: Judged = judged(source);
			final found: Array<Violation> = run.found.filter(v -> v.message.contains('(return type)'));
			Assert.equals(1, found.length);
			final edits: Array<GroupedEdit> = run.check.fixGrouped(source, found, run.plugin);
			Assert.isTrue(edits.length > 0);
			final after: String = CanonicalEdit.applyEdits(source, edits.map(e -> { span: e.span, text: e.text }));
			Assert.equals(0, run.check.fixGrouped(after, found, run.plugin).length, after);
		}
	}

	public function testADeclarationRetypedSinceItsFindingLeavesNoImportBehind(): Void {
		final source: String = 'package app;\n\nfinal class Holder {\n\tvar xs:Array<Int> = [];\n}\n';
		final run: Judged = judged(source);
		Assert.equals(2, run.check.fixGrouped(source, run.found, run.plugin).length, 'the type and its import');
		Assert.equals(0, run.check.fixGrouped(source.replace('Array', 'Stack'), run.found, run.plugin).length);
	}

	public function testACallOfAProjectFunctionHandingOutStorageIsNotFresh(): Void {
		final source: String = body('Array<Int>', 'return shared();')
			.replace('\tstatic function keep', '\tstatic function shared():Array<Int> return kept;\n\n\tstatic function keep');
		Assert.same(['f', 'shared'], returnsFlagged(source));
	}

	public function testAClosureReturningTheLocalMayKeepIt(): Void {
		Assert.same(
			['f'],
			returnsFlagged(body(
				'Array<Int>',
				'final out:Array<Int> = [1];\n\t\tkeep(() -> { final g = function() { return out; }; g().length; });\n\t\treturn out;'
			))
		);
	}

	public function testALocalFunctionReturningALocalOfTheFunctionAroundItIsNotFresh(): Void {
		Assert.same(
			['f', 'inner'],
			returnsFlagged(body(
				'Array<Int>',
				'final out:Array<Int> = [1];\n\t\tfunction inner():Array<Int> {\n\t\t\treturn out;\n\t\t}\n\t\t'
				+ 'trace(inner().length);\n\t\treturn kept;'
			))
		);
	}

	public function testOnlyTheReturnedLocalItselfIsFollowed(): Void {
		Assert.same(
			[], returnsFlagged(body('Array<Int>', 'trace(xs);\n\t\tfinal xs:Array<Int> = [1];\n\t\treturn xs;')),
			'the parameter the local shadows is another array'
		);
		Assert.same(
			[],
			returnsFlagged(body('Array<Int>', 'final o = {out: 1};\n\t\tfinal out:Array<Int> = [1];\n\t\ttrace(o.out);\n\t\treturn out;')),
			'a field of the name is no read of the local'
		);
	}

	public function testAMethodOfAProjectTypeNamedAsTheViewBuildsNoArray(): Void {
		final source: String = body('Array<Int>', 'return xs.map(x -> x);')
			.replace(
				'import haxe.ds.ReadOnlyArray;',
				'abstract ReadOnlyArray<T>(Array<T>) from Array<T> {\n\tpublic function map(g:T -> T):Array<T> return this;\n}'
			);
		Assert.isTrue(returnsFlagged(source).contains('f'), source);
	}

	/** `STORE` with the return type of each function handing over a fresh array written as the view. */
	private function narrowed(): String {
		return STORE.replace('b:String):Array<String>', 'b:String):ReadOnlyArray<String>')
			.replace('>):Array<String>', '>):ReadOnlyArray<String>')
			.replace('text:String):Array<Int>', 'text:String):ReadOnlyArray<Int>');
	}

	/** The functions of `source` whose return type the check reports. */
	private function returnsFlagged(source: String): Array<String> {
		return [ for (v in violations(source)) if (v.message.contains('(return type)')) v.message.split("'")[1] ];
	}

	/** The names of every declaration of `source` the check reports. */
	private function flagged(source: String): Array<String> {
		return violations(source).map(v -> v.message.split("'")[1]);
	}

	private function violations(source: String): Array<Violation> {
		return judged(source).found;
	}

	private function fixed(source: String): String {
		return CanonicalEdit.applyEdits(source, grouped(source).map(e -> { span: e.span, text: e.text }));
	}

	private function grouped(source: String): Array<GroupedEdit> {
		final run: Judged = judged(source);
		return run.check.fixGrouped(source, run.found, run.plugin);
	}

	/** What the compiler answers on the module `source`, built alone; `Unavailable` off a target that runs processes. */
	private function typecheck(source: String): OracleOutcome {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeTree('proa-origin', [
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

	/** One run of the check over `source`, a closed world: the check and the plugin that hold what it read, and its findings. */
	private function judged(source: String): Judged {
		final check: PreferReadOnlyArray = new PreferReadOnlyArray();
		final config: LintConfig = LintConfig.parse(CLOSED);
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		return {
			check: check,
			plugin: plugin,
			found: CheckFixture.violationsIn(check, [{ file: 'src/app/Main.hx', source: source }], plugin, _ -> config)
		};
	}

	/** A module whose one called function `f(xs:ReadOnlyArray<Int>)`, beside the array field `kept`, returns `type` by `body`. */
	private static function body(type: String, body: String): String {
		return 'package app;\n\nimport haxe.ds.ReadOnlyArray;\n\nclass Main {\n\tstatic final kept:Array<Int> = [2];\n\n'
			+ '\tstatic function f(xs:ReadOnlyArray<Int>):$type {\n\t\t$body\n\t}\n\n\tstatic function keep(g:() -> Int):Void {}\n\n'
			+ '\tstatic function main():Void {\n\t\ttrace(f([]).length);\n\t}\n}\n';
	}

}
