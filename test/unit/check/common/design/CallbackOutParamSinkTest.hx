package unit.check.common.design;

import anyparse.check.Check.RiskyCrossFileEdit;
import anyparse.check.common.design.CallbackOutParam;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.CanonicalEdit;
import anyparse.query.GrammarPlugin;

using Lambda;

/**
 * The `callback-out-param` check judges each callback parameter on its own: a method reference of a caller's local is a setter
 * like the lambda it abbreviates, a callback some caller binds to a real sink stays a callback while the others fold, and an
 * optional callback a caller hands on unchanged follows the function's fold.
 */
@:nullSafety(Strict) final class CallbackOutParamSinkTest extends Test {

	/** A function printing through a required callback and handing a count and a name through optional ones. */
	private static final LIB: String = 'package pkg;\n\ntypedef Job = {\n\tfinal id:Int;\n\tfinal print:String->Void;\n\t@:optional\n'
		+ '\tfinal counted:Null<Int->Void>;\n\t@:optional\n\tfinal failing:Null<String->Void>;\n}\n\n'
		+ 'class Lib {\n\tpublic static function run(job:Job):Int {\n\t\tjob.print(\'started\');\n'
		+ '\t\tif (job.counted != null) job.counted(job.id * 2);\n'
		+ '\t\tif (job.failing != null) job.failing(\'b\');\n\t\treturn job.id;\n\t}\n}\n';

	/** A caller printing to the console and storing the count. */
	private static final MAIN: String = 'package pkg;\n\nclass Main {\n\tpublic static function main():Void {\n'
		+ '\t\tvar total:Null<Int> = null;\n\t\tfinal status:Int = Lib.run({id: 1, print: Sys.println, counted: sum -> total = sum});\n'
		+ '\t\ttrace(status, total);\n\t}\n}\n';

	/** A caller collecting the printed lines through a method reference of its own local. */
	private static final COLLECTING: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n'
		+ '\t\tfinal printed:Array<String> = [];\n\t\tfinal status:Int = Lib.run({id: 2, print: printed.push});\n'
		+ '\t\ttrace(status, printed);\n\t}\n}\n';

	/**
	 * A test fake collecting the printed lines and handing its own optional callback on, returning a record of its own, and
	 * its callers: one storing what the callback is handed, one omitting it.
	 */
	private static final FAKE: String = 'package pkg;\n\ntypedef Ran = {final status:Int; final printed:Array<String>;}\n\n'
		+ 'class Fake {\n\tstatic function runFake(?failing:String->Void):Ran {\n\t\tfinal printed:Array<String> = [];\n'
		+ '\t\tfinal status:Int = Lib.run({id: 3, print: printed.push, failing: failing});\n\t\tfor (line in printed) trace(line);\n'
		+ '\t\treturn {status: status, printed: printed};\n\t}\n\n\tpublic static function red():Void {\n'
		+ '\t\tvar names:Null<String> = null;\n\t\tfinal ran:Ran = runFake(found -> names = found);\n\t\ttrace(ran.status, names);\n'
		+ '\t}\n\n\tpublic static function quiet():Int {\n\t\treturn runFake().status;\n\t}\n}\n';

	/**
	 * A factory of the options and its caller storing the count through it.
	 */
	private static final MADE: String = 'package pkg;\n\nimport pkg.Lib.Job;\n\nclass Made {\n\tpublic static function make(id:Int, '
		+ 'whole:Int->Void):Job {\n\t\treturn {id: id, print: Sys.println, counted: whole};\n\t}\n\n'
		+ '\tpublic static function go():Void {\n\t\tvar seen:Null<Int> = null;\n'
		+ '\t\tfinal status:Int = Lib.run(make(3, n -> seen = n));\n\t\ttrace(status, seen);\n\t}\n}\n';

	/** A user of the factory that only inspects the options it builds, naming neither the function nor the callback's field. */
	private static final PROBE: String = 'package pkg;\n\nclass Probe {\n\tpublic static function look():Int {\n'
		+ '\t\tfinal job = Made.make(4, _ -> {});\n\t\treturn job.id;\n\t}\n}\n';

	/**
	 * A method reference of a caller's local is the setter the lambda calling it is: the function folds, and the caller
	 * re-issues the same call on the record's field, exactly as it does for the lambda.
	 */
	@:pin('control')
	@:killer('M-COP-METHOD-REF-NONE', 'M-COP-METHOD-REF-CANDIDATE-NONE', 'M-COP-METHOD-REF-REISSUE-DROPPED',
		'M-COP-FIELD-BINDER-TYPE-UNREAD')
	public function testAMethodReferenceOfALocalIsTheSetterItsLambdaIs(): Void {
		final referenced: Array<{ file: String, source: String }> =
			[{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/User.hx', source: COLLECTING }];
		Assert.same([null], findings(referenced).map(v -> v.declineReason));
		final lambda: String = COLLECTING.replace('print: printed.push', 'print: line -> printed.push(line)');
		final written: Map<String, String> = foldedOf([{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/User.hx', source: lambda }]);
		final folded: Map<String, String> = foldedOf(referenced);
		Assert.stringContains(
			'final r = Lib.run({id: 2});\n\t\tprinted.push(r.print);\n\t\tfinal status:Int = r.result;', folded['pkg/User.hx'] ?? ''
		);
		Assert.equals(written['pkg/User.hx'], folded['pkg/User.hx']);
		Assert.equals(written['pkg/Lib.hx'], folded['pkg/Lib.hx']);
	}

	/**
	 * A callback one caller binds to a real sink — a function value that is no setter of its local, or a lambda doing more
	 * than store — stays a callback of the function, unflagged, while the callbacks every caller only stores fold.
	 */
	@:pin('control')
	@:killer('M-COP-SINK-VETOES', 'M-COP-SINK-JUDGED-FOR-USE', 'M-COP-SINK-FLAGGED')
	public function testACallbackACallerBindsToASinkStaysACallbackWhileTheOthersFold(): Void {
		final collecting: String = COLLECTING.replace('print: printed.push', 'print: line -> printed.push(line)');
		// a parameter of the caller named like the sink's last segment is not the sink handed on
		final taking: String = MAIN.replace('main()', 'main(println:String->Void)');
		for (sink in ['Sys.println', 'line -> trace(line)', 'printer']) {
			final files: Array<{ file: String, source: String }> = [
				{ file: 'pkg/Lib.hx', source: LIB },
				{ file: 'pkg/Main.hx', source: taking.replace('Sys.println', sink) },
				{ file: 'pkg/User.hx', source: collecting }
			];
			final held: Array<Violation> = findings(files);
			Assert.equals(1, held.length, sink);
			Assert.same([null], held.map(v -> v.declineReason), sink);
			Assert.isFalse(held.exists(v -> v.message.contains('\'print\'')), sink);
			final folded: Map<String, String> = foldedOf(files);
			final folding: String = folded['pkg/Lib.hx'] ?? '';
			Assert.stringContains('\tfinal print:String->Void;\n', folding, sink);
			Assert.stringContains('\t\tjob.print(\'started\');\n', folding, sink);
			Assert.stringContains(
				'final r = Lib.run({id: 1, print: $sink});\n\t\tfinal status:Int = r.result;\n\t\ttrace(status, r.counted);',
				folded['pkg/Main.hx'] ?? '', sink
			);
			Assert.stringContains(
				'final status:Int = Lib.run({id: 2, print: line -> printed.push(line)}).result;', folded['pkg/User.hx'] ?? '', sink
			);
		}
	}

	/**
	 * The shape of a run whose console caller prints and stores a count while a test fake collects the lines through a method
	 * reference and hands its own optional callback on: print stays a callback, the count and the handed-on list fold, and
	 * the fake extends its own record with the list its callers read.
	 */
	@:pin('control')
	@:killer('M-COP-SINK-VETOES', 'M-COP-SINK-FORWARD-AS-SINK')
	public function testAnOptionalCallbackACallerHandsOnFollowsTheFold(): Void {
		final files: Array<{ file: String, source: String }> = [
			{ file: 'pkg/Lib.hx', source: LIB },
			{ file: 'pkg/Main.hx', source: MAIN },
			{ file: 'pkg/Fake.hx', source: FAKE }
		];
		final held: Array<Violation> = findings(files);
		Assert.isTrue(held.length > 0);
		Assert.isTrue(
			held.foreach(v -> v.declineReason == null || v.declineReason.startsWith('folded by the fix at')),
			'${held.map(v -> v.declineReason)}'
		);
		final folded: Map<String, String> = foldedOf(files);
		final faking: String = folded['pkg/Fake.hx'] ?? '';
		Assert.stringContains('final print:String->Void;', folded['pkg/Lib.hx'] ?? '');
		Assert.stringContains(
			'static function runFake():Ran {\n\t\tfinal printed:Array<String> = [];\n\t\tfinal r = Lib.run({id: 3, print: printed.push});\n'
			+ '\t\tfinal status:Int = r.result;\n\t\tfor (line in printed) trace(line);\n'
			+ '\t\treturn {status: status, printed: printed, failing: r.failing};',
			faking
		);
		Assert.stringContains('final r = runFake();\n\t\tfinal ran:Ran = r;\n\t\ttrace(ran.status, r.failing);', faking);
		Assert.stringContains('return runFake().status;', faking);
	}

	/**
	 * A field of a caller's local passed for a parameter the function does not declare as a function of one parameter is
	 * no method reference of an accumulator — data, or a callback no one-parameter lambda abbreviates: the function still
	 * folds the callback the caller hands to a method.
	 */
	@:pin('control')
	@:killer('M-COP-METHOD-REF-DATA-FIELD', 'M-COP-METHOD-REF-ANY-ARITY', 'M-COP-METHOD-REF-DATA-OPTION-FIELD')
	public function testAFieldOfALocalPassedAsDataIsNoSetter(): Void {
		final lib: String = 'package pkg;\n\nclass Lib {\n\tpublic static function run(id:Int, label:String, pair:(Int, Int) -> Void, '
			+ 'named:Array<Int>->Void):Int {\n\t\tnamed([id]);\n\t\treturn id;\n\t}\n}\n';
		final user: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n\t\tfinal handed:Array<Array<Int>> = '
			+ '[];\n\t\tfinal info = {label: \'x\'};\n\t\tfinal tools = {pair: (a:Int, b:Int) -> {}};\n'
			+ '\t\tfinal status:Int = Lib.run(1, info.label, tools.pair, handed.push);\n\t\ttrace(status, handed);\n\t}\n}\n';
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: lib }, { file: 'pkg/User.hx', source: user }];
		Assert.same([null], findings(files).map(v -> v.declineReason));
		Assert.stringContains(
			'final r = Lib.run(1, info.label, tools.pair);\n\t\thanded.push(r.named);\n\t\tfinal status:Int = r.result;',
			foldedOf(files)['pkg/User.hx'] ?? ''
		);
		final optionsLib: String = 'package pkg;\n\ntypedef Job = {final label:String; final pair:(Int, Int) -> Void; '
			+ 'final named:Array<Int>->Void;}\n\nclass Lib {\n\tpublic static function run(job:Job):Int {\n'
			+ '\t\ttrace(job.label);\n\t\tjob.named([1]);\n\t\treturn 0;\n\t}\n}\n';
		final optionsUser: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n'
			+ '\t\tfinal handed:Array<Array<Int>> = [];\n\t\tfinal info = {label: \'x\'};\n\t\tfinal tools = {pair: (a:Int, '
			+ 'b:Int) -> {}};\n\t\tfinal status:Int = Lib.run({label: info.label, pair: tools.pair, named: handed.push});\n'
			+ '\t\ttrace(status, handed);\n\t}\n}\n';
		final options: Array<{ file: String, source: String }> = [
			{ file: 'pkg/Lib.hx', source: optionsLib },
			{ file: 'pkg/User.hx', source: optionsUser }
		];
		Assert.same([null], findings(options).map(v -> v.declineReason));
		Assert.stringContains(
			'final r = Lib.run({label: info.label, pair: tools.pair});\n\t\thanded.push(r.named);\n\t\tfinal status:Int = r.result;',
			foldedOf(options)['pkg/User.hx'] ?? ''
		);
	}

	/**
	 * Options built by a function whose every return is a structure value fold as a structure at the call does: the callback
	 * leaves the value the factory returns, its parameter and the factory's every call, and the caller reads the record. A
	 * field the factory binds itself is a sink and stays.
	 */
	@:pin('control')
	@:killer('M-COP-FACTORY-UNREAD', 'M-COP-FACTORY-UNEDITED', 'M-COP-FACTORY-UNHELD', 'M-COP-FACTORY-OWN-UNBOUND',
		'M-COP-FACTORY-IDLE-REFUSED')
	public function testOptionsAFactoryBuildsFoldAtTheFactoryAndAtItsUsers(): Void {
		final collecting: String = COLLECTING.replace('print: printed.push', 'print: line -> printed.push(line)');
		final user: Array<{ file: String, source: String }> = [{ file: 'pkg/User.hx', source: collecting }];
		for (literal in [[], user, user.concat([{ file: 'pkg/Main.hx', source: MAIN }])]) {
			final files: Array<{ file: String, source: String }> = [
				{ file: 'pkg/Lib.hx', source: LIB },
				{ file: 'pkg/Made.hx', source: MADE },
				{ file: 'pkg/Probe.hx', source: PROBE }
			].concat(literal);
			final held: Array<Violation> = findings(files);
			Assert.equals(literal.length < 2 ? 1 : 2, held.length);
			Assert.isTrue(held.exists(v -> v.file == 'pkg/Made.hx'));
			Assert.isFalse(held.exists(v -> v.message.contains('\'print\'')));
			final folded: Map<String, String> = foldedOf(files);
			final made: String = folded['pkg/Made.hx'] ?? '';
			Assert.stringContains('make(id:Int):Job {\n\t\treturn {id: id, print: Sys.println};', made);
			Assert.stringContains('final r = Lib.run(make(3));\n\t\tfinal status:Int = r.result;\n\t\ttrace(status, r.counted);', made);
			Assert.stringContains('final job = Made.make(4);', folded['pkg/Probe.hx'] ?? '');
			Assert.stringContains('final print:String->Void;', folded['pkg/Lib.hx'] ?? '');
			Assert.isFalse((folded['pkg/Lib.hx'] ?? '').contains('final counted:'));
		}
	}

	/** A factory folds at every value it returns, a caller omitting the callback reads the result, and an expression body is a return. */
	@:pin('control')
	@:killer('M-COP-FACTORY-UNEDITED', 'M-COP-FACTORY-EXPRESSION-RETURN')
	public function testAFactoryFoldsAtEveryValueItReturns(): Void {
		final branching: String = MADE.replace('whole:Int->Void', '?whole:Int->Void')
			.replace('\t\treturn {', '\t\tif (id > 9) return {id: 9, print: Sys.println, counted: whole};\n\t\treturn {')
			.replace(
				'\tpublic static function go',
				'\tpublic static function quiet():Int {\n\t\treturn Lib.run(make(1));\n\t}\n\n\tpublic static function go'
			);
		final folded: String = foldedOf([{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/Made.hx', source: branching }])['pkg/Made.hx']
			?? '';
		Assert.stringContains('make(id:Int):Job', folded);
		Assert.stringContains('if (id > 9) return {id: 9, print: Sys.println};', folded);
		Assert.stringContains('return Lib.run(make(1)).result;', folded);
		Assert.isFalse(folded.contains('whole'));
		final bare: String = MADE.replace(':Job {\n\t\treturn {', ':Job\n\t\treturn {').replace('whole};\n\t}\n', 'whole};\n');
		Assert.stringContains(
			'return {id: id, print: Sys.println};',
			foldedOf([{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/Made.hx', source: bare }])['pkg/Made.hx'] ?? ''
		);
	}

	/** Options that are no structure and no factory's value keep the function as written, the reason naming the call and what it passes. */
	@:pin('control')
	@:killer('M-COP-FACTORY-SHAPE-LOST', 'M-COP-FACTORY-USE-UNCHECKED', 'M-COP-FACTORY-TYPE-UNCHECKED', 'M-COP-FACTORY-MIXED-UNCHECKED',
		'M-COP-FACTORY-PARAM-UNTYPED')
	public function testOptionsOfUnknownOriginAreDeclinedNamingTheCall(): Void {
		final at: String = 'the caller Made.go passes the options at pkg/Made.hx:12 as ';
		final call: String = 'Lib.run(make(3, n -> seen = n))';
		final opaque: Array<{ made: String, shape: String }> = [
			{
				made: MADE.replace('go():Void', 'go(job:Job):Void').replace(call, 'Lib.run(job)'),
				shape: 'the value \'job\', whose fields are not known there'
			},
			{
				made: MADE.replace(call, 'Lib.run(seen == null ? make(3, n -> trace(n)) : make(4, n -> trace(n)))'),
				shape: 'a value that is no structure'
			},
			{
				made: MADE.replace('return {', 'final job:Job = {').replace('whole};\n', 'whole}; return job;\n'),
				shape: 'a call of \'make\', which is no project function returning only structure values'
			},
			{
				made: MADE.replace('return {', 'whole(id); return {'),
				shape: 'a call of \'Made.make\', which uses its parameter \'whole\' for more than \'counted\''
			},
			{
				made: MADE.replace('return {', 'if (id > 9) return {id: 9, print: Sys.println}; return {'),
				shape: 'a call of \'Made.make\', whose returns fill \'counted\' differently'
			},
			{
				made: MADE.replace(':Job {', ':Order {')
					.replace(
						'class Made', 'typedef Order = {final id:Int; final print:String->Void; final counted:Int->Void;} class Made'
					),
				shape: 'a call of \'Made.make\', which declares another type'
			},
			{
				made: MADE.replace('whole:Int->Void', 'whole:Sink').replace('class Made', 'typedef Sink = Int->Void; class Made'),
				shape: 'a call of \'Made.make\', whose parameter \'whole\' is not written as a function of one parameter'
			}
		];
		final unread: String = 'a call of \'make\', which is no project function returning only structure values';
		for (values in ['if (id > 9) return null; return {', 'return {#if js id: 1, #end '])
			opaque.push({ made: MADE.replace('return {', values), shape: unread });
		opaque.push({
			made: MADE.replace('return {', 'if (id > 9) return {id: 9, print: Sys.println, counted: n -> {}}; return {'),
			shape: 'a call of \'Made.make\', whose returns fill \'counted\' differently'
		});
		opaque.push({ made: MADE.replace(call, 'Lib.run(make(3, n -> trace(n)) ?? seen)'), shape: 'a value that is no structure' });
		for (sample in opaque) Assert.equals(at + sample.shape, reasonOf([{ file: 'pkg/Made.hx', source: sample.made }]));
		// two static extensions may answer the call, so no one function builds the options
		final factory: String = 'package pkg;\n\nimport pkg.Lib.Job;\n\nclass Made {\n\tpublic static function make(id:Seed, '
			+ 'whole:Int->Void):Job {\n\t\treturn {id: 1, print: Sys.println, counted: whole};\n\t}\n}\n';
		final extended: String = 'package pkg;\n\nusing pkg.Made;\nusing pkg.Twice;\n\nclass Go {\n'
			+ '\tpublic static function go(seed:Seed):Void {\n\t\tvar seen:Null<Int> = null;\n'
			+ '\t\ttrace(Lib.run(seed.make(n -> seen = n)), seen);\n\t}\n}\n';
		Assert.equals('the caller Go.go passes the options at pkg/Go.hx:9 as $unread', reasonOf([
			{ file: 'pkg/Made.hx', source: factory },
			{ file: 'pkg/Twice.hx', source: factory.replace('Made', 'Twice') },
			{ file: 'pkg/Seed.hx', source: 'package pkg;\n\nclass Seed {\n\tpublic function new() {}\n}\n' },
			{ file: 'pkg/Go.hx', source: extended }
		]));
	}

	/**
	 * A factory keeps its parameter, and the function its callback, when a caller of the factory is unknown or hands it a
	 * callback that does something for options no folded call takes; a callback handed on through a factory is no hand-on.
	 */
	@:pin('control')
	@:killer('M-COP-FACTORY-CENSUS-UNCHECKED', 'M-COP-FACTORY-USER-UNCHECKED')
	public function testAFactoryWithACallerTheFoldCannotRewriteIsDeclined(): Void {
		final made: Array<{ file: String, source: String }> = [{ file: 'pkg/Made.hx', source: MADE }];
		for (sink in ['n -> trace(n)', 'Probe.sink'])
			Assert.equals(
				'the caller Probe.look hands \'whole\' to \'Made.make\' for options no call of the function takes there',
				reasonOf(made.concat([{ file: 'pkg/Probe.hx', source: PROBE.replace('_ -> {}', sink) }])), sink
			);
		final open: String = MADE.replace('static function make', 'function make')
			.replace('go()', 'go(made:Made)')
			.replace('(make(', '(made.make(');
		Assert.equals(
			'\'Made.make\' builds the options of the caller Made.go, and ${CallbackOutParam.OPEN_MEMBER}',
			reasonOf([{ file: 'pkg/Made.hx', source: open }])
		);
		final naming: String = PROBE.replace('Made.make(4, _ -> {})', '{id: 1, by: Made.make}');
		Assert.equals(
			'\'Made.make\' builds the options of the caller Made.go, '
			+ 'and a call of it the call graph cannot resolve may hide at pkg/Probe.hx:5',
			reasonOf(made.concat([{ file: 'pkg/Probe.hx', source: naming }]))
		);
		final nested: String = MADE.replace('make(3, n', 'make(make(3, _ -> {}).id, n');
		Assert.equals(
			'the caller Made.go calls \'Made.make\' inside a call the fold rewrites', reasonOf([{ file: 'pkg/Made.hx', source: nested }])
		);
		final linted: Array<{ file: String, source: String }> = made.concat([{ file: 'pkg/Lib.hx', source: LIB }]);
		final project: GrammarPlugin = scoped(linted.concat([{ file: 'pkg/Probe.hx', source: PROBE }]));
		Assert.same(
			['the caller Probe.look of \'Made.make\' in pkg/Probe.hx is outside the lint run'],
			CheckFixture.violationsIn(new CallbackOutParam(), linted, project).map(v -> v.declineReason)
		);
		final handing: String = MADE.replace('go():Void', 'go(?counted:Int->Void):Void').replace('n -> seen = n', 'counted');
		Assert.equals('the caller Made.go forwards \'counted\'', reasonOf([{ file: 'pkg/Made.hx', source: handing }]));
		final sinking: String = FAKE.replace('runFake(found -> names = found)', 'runFake(Sys.println)');
		Assert.equals(
			'the caller Fake.red passes \'failing\' as something other than a setter of a local',
			reasonOf([{ file: 'pkg/Fake.hx', source: sinking }])
		);
	}

	/** A factory is read whatever else its body holds, wherever it takes the callback, and whoever else calls it with none. */
	@:pin('control')
	@:killer('M-COP-FACTORY-UNREAD')
	public function testAFactoryIsReadWhateverElseItHolds(): Void {
		final nested: String = MADE.replace('return {', 'final twice = function(n:Int):Int { return n * 2; }; return {');
		final leading: String = MADE.replace('id:Int, whole:Int->Void', 'counted:Int->Void, id:Box')
			.replace('{id: id, print: Sys.println, counted: whole}', '{id: id.counted, print: Sys.println, counted: counted}')
			.replace('make(3, n -> seen = n)', 'make(n -> seen = n, 3)');
		final beside: String = MADE.replace('whole:Int->Void', '?whole:Int->Void').replace('var seen', 'trace(make(5).id); var seen');
		for (made in [MADE, nested, leading, beside])
			Assert.same(
				[null], findings([{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/Made.hx', source: made }]).map(v -> v.declineReason)
			);
		// the other caller stands in its file at an offset the folded call covers in its own
		final offset: Int = MADE.indexOf('Lib.run(') + 1 - PROBE.indexOf('Made.make(');
		final shifted: String = PROBE.replace('package pkg;\n', 'package pkg;\n//${''.rpad('-', offset - 3)}\n');
		Assert.equals(MADE.indexOf('Lib.run(') + 1, shifted.indexOf('Made.make('));
		Assert.isNull(reasonOf([{ file: 'pkg/Made.hx', source: MADE }, { file: 'pkg/Probe.hx', source: shifted }]));
		final failing: String = MAIN.replace('counted: sum -> total = sum', 'failing: name -> total = name');
		final files: Array<{ file: String, source: String }> = [
			{ file: 'pkg/Lib.hx', source: LIB },
			{ file: 'pkg/Main.hx', source: failing },
			{ file: 'pkg/Made.hx', source: MADE }
		];
		Assert.same([null, 'folded by the fix at pkg/Main.hx:6'], findings(files).map(v -> v.declineReason));
	}

	/** Each of two factories in one fold loses the argument its own parameter takes, wherever the other one takes its. */
	@:pin('control')
	@:killer('M-COP-FACTORY-UNEDITED')
	public function testTwoFactoriesOfOneFoldEachLoseTheirOwnParameter(): Void {
		final built: String = MADE.replace('Made', 'Built')
			.replace('make', 'build')
			.replace('id:Int, whole:Int->Void', 'whole:Int->Void, id:Int')
			.replace('build(3, n -> seen = n)', 'build(n -> seen = n, 3)');
		final probe: String = PROBE.replace('\t\treturn', '\t\tfinal other = Built.build(_ -> {}, 5);\n\t\treturn');
		final folded: Map<String, String> = foldedOf([
			{ file: 'pkg/Lib.hx', source: LIB },
			{ file: 'pkg/Built.hx', source: built },
			{ file: 'pkg/Made.hx', source: MADE },
			{ file: 'pkg/Probe.hx', source: probe }
		]);
		Assert.stringContains('final job = Made.make(4);\n\t\tfinal other = Built.build(5);', folded['pkg/Probe.hx'] ?? '');
		Assert.stringContains('build(id:Int):Job {\n\t\treturn {id: id, print: Sys.println};', folded['pkg/Built.hx'] ?? '');
	}

	/**
	 * A factory's own value for a field, a member named like its parameter included, makes the callback a sink the rule never
	 * flags; a namesake of the options type from another package is another type, in one build too, and one declaring the
	 * field as a method is none the fold can read.
	 */
	@:pin('control')
	@:killer('M-COP-FACTORY-OWN-UNBOUND')
	public function testAFieldTheFactoryOrItsTypeSpellsOtherwiseIsNotFolded(): Void {
		final own: String = MADE.replace('counted: whole', 'counted: tools.whole');
		final bound: Array<{ file: String, source: String }> = [
			{ file: 'pkg/Lib.hx', source: LIB },
			{ file: 'pkg/Main.hx', source: MAIN },
			{ file: 'pkg/Made.hx', source: own }
		];
		Assert.isFalse(findings(bound).exists(v -> v.message.contains('Lib.run')));
		final twin: String = 'package other;\n\ntypedef Job = {final id:Int; final print:String->Void; final counted:Int->Void;}\n';
		final other: String =
			'the caller Made.go passes the options at pkg/Made.hx:12 as a call of \'Made.make\', which declares another type';
		final imported: Map<String, Null<String>> = [
			'import pkg.Lib.Job;' => null,
			'import other.Twin.Job;' => other,
			'#if js import pkg.Lib.Job; #else import other.Twin.Job; #end' => other
		];
		for (written => reason in imported) {
			final made: String = MADE.replace('import pkg.Lib.Job;', written);
			Assert.equals(reason, reasonOf([{ file: 'pkg/Made.hx', source: made }, { file: 'other/Twin.hx', source: twin }]), written);
		}
		final method: String = LIB.replace('\t@:optional\n\tfinal counted:Null<Int->Void>;\n', '\tfunction counted(n:Int):Void;\n');
		Assert.same([
			'the type of its parameter \'job\' declares no field \'counted\' the run can see'
		], findings([{ file: 'pkg/Lib.hx', source: method }, { file: 'pkg/Main.hx', source: MAIN }]).map(v -> v.declineReason));
	}

	/**
	 * A call of a factory hands its parameter the argument every way the call may bind gives it: one a skipped optional
	 * parameter may shift declines the fold, at the call building the options and at any other caller.
	 */
	@:pin('control')
	@:killer('M-COP-FACTORY-ARGUMENT-BY-POSITION', 'M-COP-FACTORY-UNPROVED-USER-FOLDED')
	public function testAFactoryCallThatMaySkipAParameterIsDeclined(): Void {
		final made: String = MADE.replace('id:Int, whole:Int->Void', 'id:Int, ?label:String, ?whole:Int->Void')
			.replace('make(3, n', 'make(3, null, n');
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/Made.hx', source: made }];
		final kept: Map<String, String> = [
			'Made.make(4)' => 'Made.make(4)',
			'Made.make(4, \'b\')' => 'Made.make(4, \'b\')',
			'Made.make(4, null, _ -> {})' => 'Made.make(4, null)'
		];
		for (call => left in kept) {
			final probe: String = PROBE.replace('Made.make(4, _ -> {})', call);
			Assert.stringContains(
				'final job = $left;', foldedOf(files.concat([{ file: 'pkg/Probe.hx', source: probe }]))['pkg/Probe.hx'] ?? probe, call
			);
		}
		final skipping: String = PROBE.replace('_ -> {}', 'n -> trace(n)');
		Assert.equals('the caller Probe.look calls \'Made.make\', and which argument fills \'whole\' there is not known', reasonOf([
			{ file: 'pkg/Made.hx', source: made },
			{ file: 'pkg/Probe.hx', source: skipping }
		]));
		Assert.equals(
			'the caller Made.go passes the options at pkg/Made.hx:12 as a call of \'Made.make\', '
			+ 'and which argument fills \'whole\' there is not known',
			reasonOf([{ file: 'pkg/Made.hx', source: made.replace('null, n', 'n') }])
		);
	}

	/** A factory called as a static extension takes its receiver first, so the fold does not tell its arguments apart there. */
	@:pin('control')
	@:killer('M-COP-FACTORY-UNPROVED-USER-FOLDED')
	public function testAFactoryCalledAsAnExtensionIsDeclined(): Void {
		final made: String = MADE.replace('id:Int', 'seed:Seed').replace('id: id', 'id: 3').replace('make(3', 'make(new Seed()');
		final seed: String = 'package pkg;\n\nclass Seed {\n\tpublic function new() {}\n}\n';
		final files: Array<{ file: String, source: String }> =
			[{ file: 'pkg/Made.hx', source: made }, { file: 'pkg/Seed.hx', source: seed }];
		final direct: String = PROBE.replace('make(4', 'make(new Seed()');
		Assert.isNull(reasonOf(files.concat([{ file: 'pkg/Probe.hx', source: direct }])));
		final extending: String = PROBE.replace('class', 'using pkg.Made;\n\nclass')
			.replace('look()', 'look(seed:Seed)')
			.replace('Made.make(4, _ -> {})', 'seed.make(n -> trace(n))');
		Assert.equals(
			'the caller Probe.look calls \'Made.make\', and which argument fills \'whole\' there is not known',
			reasonOf(files.concat([{ file: 'pkg/Probe.hx', source: extending }]))
		);
	}

	/** An argument list holding a conditional region hands no parameter a known argument: the region may hold several. */
	@:pin('control')
	@:killer('M-COP-FACTORY-REGION-COUNTED')
	public function testAFactoryCallHoldingAConditionalRegionIsDeclined(): Void {
		final made: String = MADE.replace('whole:Int->Void', '?whole:Int->Void');
		for (args in ['#if js 4 #else 5, n -> trace(n) #end', '4 #if js , n -> trace(n) #end'])
			Assert.equals('the caller Probe.look calls \'Made.make\', and which argument fills \'whole\' there is not known', reasonOf([
				{ file: 'pkg/Made.hx', source: made },
				{ file: 'pkg/Probe.hx', source: PROBE.replace('4, _ -> {}', args) }
			]), args);
	}

	/** The check's findings over `files`, every one of them the whole project. */
	private function findings(files: Array<{ file: String, source: String }>): Array<Violation> {
		return CheckFixture.violationsIn(new CallbackOutParam(), files, scoped(files));
	}

	/** The text of each file the one fold over `files` writes, by file. */
	private function foldedOf(files: Array<{ file: String, source: String }>): Map<String, String> {
		final check: CallbackOutParam = new CallbackOutParam();
		final plugin: GrammarPlugin = scoped(files);
		final own: Array<Violation> = check.riskyCrossFileFindings(CheckFixture.violationsIn(check, files, plugin));
		final sets: Array<RiskyCrossFileEdit> = check.riskyCrossFileFix(files, own, plugin);
		Assert.equals(1, sets.length);
		return sets.length == 0 ? [] : [ for (slice in sets[0].slices) slice.file => canonical(sourceOf(files, slice.file), slice.edits) ];
	}

	/** Why the fold of the function `MAIN` stores the count of is not written once `others` call it too. */
	private function reasonOf(others: Array<{ file: String, source: String }>): Null<String> {
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/Main.hx', source: MAIN }];
		return findings(files.concat(others)).find(v -> v.file == 'pkg/Main.hx')?.declineReason;
	}

	/** A plugin whose whole project is `files`. */
	private static function scoped(files: Array<{ file: String, source: String }>): GrammarPlugin {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		plugin.setResolutionScope({
			declared: true,
			sources: () -> {
				report: files,
				projectRoots: files,
				library: new LibrarySources(files),
				rootsMatched: true,
				rootsAllMatched: true
			}
		});
		return plugin;
	}

	private static function canonical(source: String, edits: Array<{ span: anyparse.runtime.Span, text: String }>): String {
		return switch CanonicalEdit.canonicalize(source, edits, false, new HaxeQueryPlugin()) {
			case Ok(text): text;
			case Err(message): 'REFUSED $message';
		};
	}

	private static function sourceOf(files: Array<{ file: String, source: String }>, file: String): String {
		return files.find(f -> f.file == file)?.source ?? '';
	}

}
