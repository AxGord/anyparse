package unit.check.common.design;

import anyparse.check.Check.RiskyCrossFileEdit;
import anyparse.check.LintConfig;
import anyparse.check.Linter;
import anyparse.check.common.design.CallbackOutParam;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.CanonicalEdit;
import anyparse.query.GrammarPlugin;

using Lambda;

/**
 * The `callback-out-param` check: a call whose callback only stores its argument into a local the caller reads afterwards is
 * flagged, and when every caller of the function is known and passes such a setter or omits it, the function is folded to
 * return a record and every caller reads the record. A callback called in a loop is a stream and is never flagged; a function
 * whose callers are not all known is reported with the reason and not folded. A caller that only forwards its own callback to
 * the function is folded with it.
 */
@:nullSafety(Strict) final class CallbackOutParamCheckTest extends Test {

	private static inline final ID: String = 'callback-out-param';

	/** A function handing its count through an optional callback field of its options, and one streaming its elements. */
	private static final LIB: String = 'package pkg;\n\ntypedef Job = {\n\tfinal id:Int;\n\t@:optional\n\tfinal counted:Null<Int->Void>;\n'
		+ '}\n\nclass Lib {\n\tpublic static function run(job:Job):Int {\n'
		+ '\t\tif (job.counted != null) job.counted(job.id * 2);\n\t\treturn job.id;\n\t}\n\n'
		+ '\tpublic static function each(xs:Array<Int>, cb:Int->Void):Void {\n\t\tfor (x in xs) cb(x);\n\t}\n}\n';

	/** A caller storing the count into a local it reads after the call, and one omitting the callback. */
	private static final USER: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n'
		+ '\t\tvar total:Null<Int> = null;\n\t\tfinal status:Int = Lib.run({id: 1, counted: sum -> total = sum});\n'
		+ '\t\ttrace(status, total);\n\t}\n\n\tstatic function quiet():Int {\n\t\treturn Lib.run({id: 2});\n\t}\n}\n';

	/** `LIB` folded: the function returns its old result and the count, its callback gone from the options. */
	private static final FOLDED_LIB: String = 'package pkg;\n\ntypedef Job = {final id:Int;}\n\nclass Lib {\n\tpublic static function '
		+ 'run(job:Job):RunResult {\n\t\tvar counted:Null<Int> = null;\n\t\tcounted = job.id * 2;\n\t\treturn {'
		+ 'result: job.id, counted: counted};\n\t}\n\n\tpublic static function each(xs:Array<Int>, cb:Int->Void):Void '
		+ '{\n\t\tfor (x in xs) cb(x);\n\t}\n}\n\ntypedef RunResult = {result:Int, counted:Null<Int>}\n';

	/** `USER` reading the record: the setter's local gone, the caller omitting the callback reading the old result off the call. */
	private static final FOLDED_USER: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n'
		+ '\t\tfinal r = Lib.run({id: 1});\n\t\tfinal status:Int = r.result;\n\t\ttrace(status, r.counted);\n\t}\n\n'
		+ '\tstatic function quiet():Int {\n\t\treturn Lib.run({id: 2}).result;\n\t}\n}\n';

	/** A function handing a count and a name through callbacks, and a forwarder storing the name and handing the count on. */
	private static final EXTENDING_LIB: String = 'package pkg;\n\ntypedef Job = {\n\tfinal id:Int;\n\t@:optional\n\tfinal counted:Null<Int->Void>;\n'
		+ '\t@:optional\n\tfinal named:Null<String->Void>;\n}\n\ntypedef Tally = {var status:Int; var name:Null<String>;}\n\n'
		+ 'class Lib {\n\tpublic static function run(job:Job):Int {\n'
		+ '\t\tif (job.counted != null) job.counted(job.id * 2);\n\t\tif (job.named != null) job.named(\'n\');\n'
		+ '\t\treturn job.id;\n\t}\n\n\tpublic static function tally(?counted:Int->Void):Tally {\n'
		+ '\t\tvar name:Null<String> = null;\n\t\tfinal status:Int = run({id: 3, counted: counted, named: n -> name = n});\n'
		+ '\t\treturn {status: status, name: name};\n\t}\n}\n';

	/** A caller of the forwarder storing the count, and one omitting the callback. */
	private static final EXTENDING_USER: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n'
		+ '\t\tvar total:Null<Int> = null;\n\t\tfinal t:Tally = Lib.tally(sum -> total = sum);\n\t\ttrace(t.status, total);\n\t}\n\n'
		+ '\tstatic function quiet():Int {\n\t\treturn Lib.tally().status;\n\t}\n}\n';

	@:pin('control')
	@:killer('M-COP-FOLD-NONE', 'M-COP-STRIPPED-NONE', 'M-COP-READS-KEPT', 'M-COP-CUTS-NONE', 'M-COP-TYPING-NONE', 'M-COP-INIT-NONE',
		'M-COP-NAME-TAKEN', 'M-COP-RETURNS-NONE', 'M-COP-PLACE-DROPPED', 'M-COP-RETURN-NONE', 'M-COP-TOP-NONE')
	public function testAPureSetterIsFlaggedAndTheFunctionFoldedIntoARecord(): Void {
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/User.hx', source: USER }];
		Assert.equals(1, findings(files).length);
		final folded: Map<String, String> = foldedOf(files);
		Assert.equals(FOLDED_LIB, folded['pkg/Lib.hx']);
		Assert.equals(FOLDED_USER, folded['pkg/User.hx']);
	}

	@:pin('control')
	@:killer('M-COP-START-ZERO')
	public function testTwoNeighbouringCallbacksLeaveTheOptionsAndTheCallTogether(): Void {
		final lib: String = 'package pkg;\n\ntypedef Job = {\n\t@:optional\n\tfinal counted:Null<Int->Void>;\n\t@:optional\n'
			+ '\tfinal named:Null<String->Void>;\n\tfinal id:Int;\n}\n\nclass Lib {\n\tpublic static function run(job:Job):Int {\n'
			+ '\t\tif (job.counted != null) job.counted(job.id * 2);\n\t\tif (job.named != null) job.named(\'n\' + job.id);\n'
			+ '\t\treturn job.id;\n\t}\n}\n';
		final user: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n\t\tvar total:Null<Int> = null;\n'
			+ '\t\tvar label:Null<String> = null;\n\t\tLib.run({counted: sum -> total = sum, named: n -> label = n, id: 1});\n'
			+ '\t\ttrace(total, label);\n\t}\n}\n';
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: lib }, { file: 'pkg/User.hx', source: user }];
		final folded: Map<String, String> = foldedOf(files);
		final folding: String = folded['pkg/Lib.hx'] ?? '';
		final reading: String = folded['pkg/User.hx'] ?? '';
		Assert.stringContains('typedef Job = {final id:Int;}', folding);
		Assert.stringContains('typedef RunResult = {result:Int, counted:Null<Int>, named:Null<String>}', folding);
		Assert.stringContains('final r = Lib.run({id: 1});', reading);
		Assert.stringContains('trace(r.counted, r.named);', reading);
	}

	@:pin('control')
	@:killer('M-COP-STREAM-FLAGGED')
	public function testACallbackCalledInALoopIsNotFlagged(): Void {
		final user: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n\t\tvar last:Null<Int> = null;\n'
			+ '\t\tLib.each([1, 2], x -> last = x);\n\t\ttrace(last);\n\t}\n}\n';
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/User.hx', source: user }];
		Assert.equals(0, findings(files).length);
	}

	@:pin('control')
	@:killer('M-COP-OPEN-KNOWN')
	public function testAnInstanceMethodAnyoneMayCallIsReportOnly(): Void {
		final lib: String = LIB.replace('public static function run', 'public function run');
		final user: String = USER.replace('Lib.run', 'new Lib().run');
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: lib }, { file: 'pkg/User.hx', source: user }];
		final found: Array<Violation> = findings(files);
		Assert.equals(1, found.length);
		if (found.length == 0) return;
		Assert.equals(CallbackOutParam.OPEN_MEMBER, found[0].declineReason);
		Assert.stringContains('report-only', found[0].message);
		Assert.equals(0, new CallbackOutParam().riskyCrossFileFindings(found).length);
	}

	/**
	 * A caller handing its own callback on to the function is a forwarder folded with it, so a call of the forwarder the call
	 * graph cannot resolve, in a file naming only the forwarder, keeps the whole chain report-only.
	 */
	@:pin('control')
	@:killer('M-COP-FORWARD-ACCEPTED', 'M-COP-HOLDING-UNGROWN')
	public function testAForwarderWithAnUnknownCallerKeepsTheChainReportOnly(): Void {
		final relay: String = 'package pkg;\n\nclass Relay {\n\tpublic static function relay(?counted:Int->Void):Int {\n'
			+ '\t\treturn Lib.run({id: 3, counted: counted});\n\t}\n}\n';
		final spy: String =
			'package pkg;\n\nclass Spy {\n\tpublic static function grab():Void {\n\t\tfinal f = Relay.relay;\n\t\ttrace(f);\n\t}\n}\n';
		final files: Array<{ file: String, source: String }> = [
			{ file: 'pkg/Lib.hx', source: LIB },
			{ file: 'pkg/Relay.hx', source: relay },
			{ file: 'pkg/Spy.hx', source: spy },
			{ file: 'pkg/User.hx', source: USER }
		];
		final found: Array<Violation> = findings(files);
		Assert.equals(1, found.length);
		if (found.length == 0) return;
		Assert.equals(
			'the caller Relay.relay forwards \'counted\', and a call of it the call graph cannot resolve may hide at pkg/Spy.hx:5',
			found[0].declineReason
		);
	}

	/**
	 * A caller that only hands its own callback parameter on is folded with the function: it loses the parameter and returns
	 * the function's record, and its own callers read the record as the function's would.
	 */
	@:pin('control')
	@:killer('M-COP-FORWARDED-NONE', 'M-COP-FORWARDER-UNEDITED', 'M-COP-UP-PLANS-DROPPED')
	public function testAForwardingCallerIsFoldedWithTheFunction(): Void {
		final lib: String = LIB.replace(
			'\tpublic static function each',
			'\tpublic static function relay(?counted:Int->Void):Int {\n\t\treturn run({id: 3, counted: counted});\n\t}\n\n'
			+ '\tpublic static function each'
		);
		final user: String = USER.replace('Lib.run({id: 1, counted: sum -> total = sum})', 'Lib.relay(sum -> total = sum)')
			.replace('Lib.run({id: 2})', 'Lib.relay()');
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: lib }, { file: 'pkg/User.hx', source: user }];
		Assert.equals(1, findings(files).length);
		final folded: Map<String, String> = foldedOf(files);
		final folding: String = folded['pkg/Lib.hx'] ?? '';
		final reading: String = folded['pkg/User.hx'] ?? '';
		Assert.stringContains('public static function run(job:Job):RunResult {', folding);
		Assert.stringContains('public static function relay():RunResult {\n\t\treturn run({id: 3});', folding);
		Assert.stringContains('final r = Lib.relay();\n\t\tfinal status:Int = r.result;\n\t\ttrace(status, r.counted);', reading);
		Assert.stringContains('return Lib.relay().result;', reading);
	}

	/** A forwarder whose own caller is a forwarder too is folded with it, every level of the chain at once. */
	@:pin('control')
	@:killer('M-COP-FORWARDED-NONE', 'M-COP-UP-PLANS-DROPPED')
	public function testAForwardingChainOfTwoLevelsIsFoldedAtOnce(): Void {
		final lib: String = LIB.replace(
			'\tpublic static function each',
			'\tpublic static function relay(?counted:Int->Void):Int {\n\t\treturn run({id: 3, counted: counted});\n\t}\n\n'
			+ '\tpublic static function outer(?counted:Int->Void):Int {\n\t\treturn relay(counted);\n\t}\n\n\tpublic static function each'
		);
		final user: String = USER.replace('Lib.run({id: 1, counted: sum -> total = sum})', 'Lib.outer(sum -> total = sum)')
			.replace('Lib.run({id: 2})', 'Lib.outer()');
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: lib }, { file: 'pkg/User.hx', source: user }];
		Assert.equals(1, findings(files).length);
		final folded: Map<String, String> = foldedOf(files);
		final folding: String = folded['pkg/Lib.hx'] ?? '';
		final reading: String = folded['pkg/User.hx'] ?? '';
		Assert.stringContains('public static function relay():RunResult {\n\t\treturn run({id: 3});', folding);
		Assert.stringContains('public static function outer():RunResult {\n\t\treturn relay();', folding);
		Assert.stringContains('final r = Lib.outer();\n\t\tfinal status:Int = r.result;\n\t\ttrace(status, r.counted);', reading);
		Assert.stringContains('return Lib.outer().result;', reading);
	}

	/**
	 * A forwarder in another module than the one declaring the record, or one doing more than return the call's value, keeps the
	 * chain report-only with its reason.
	 */
	@:pin('control')
	@:killer('M-COP-FORWARDER-MODULE-UNCHECKED', 'M-COP-FORWARDER-SHAPE-UNCHECKED')
	public function testAForwarderTheFoldCannotRewriteKeepsTheChainReportOnly(): Void {
		final relay: String = 'package pkg;\n\nclass Relay {\n\tpublic static function relay(?counted:Int->Void):Int {\n'
			+ '\t\treturn Lib.run({id: 3, counted: counted});\n\t}\n}\n';
		final apart: Array<Violation> = findings([
			{ file: 'pkg/Lib.hx', source: LIB },
			{ file: 'pkg/Relay.hx', source: relay },
			{
				file: 'pkg/User.hx',
				source: USER.replace('Lib.run({id: 1, counted: sum -> total = sum})', 'Relay.relay(sum -> total = sum)')
			}
		]);
		Assert.same([
			'the caller Relay.relay hands callbacks on from another module than the one declaring \'RunResult\''
		], apart.map(v -> v.declineReason));
		final lib: String = LIB.replace(
			'\tpublic static function each',
			'\tpublic static function relay(?counted:Int->Void):Int {\n\t\tfinal n:Int = run({id: 3, counted: counted});\n'
			+ '\t\treturn n + 1;\n\t}\n\n\tpublic static function each'
		);
		final more: Array<Violation> = findings([
			{ file: 'pkg/Lib.hx', source: lib },
			{ file: 'pkg/User.hx', source: USER.replace('Lib.run({id: 1, counted: sum -> total = sum})', 'Lib.relay(sum -> total = sum)') }
		]);
		Assert.same([
			'the caller Lib.relay hands callbacks on and does more than return the call\'s value'
		], more.map(v -> v.declineReason));
	}

	public function testRegisteredAndOffByDefault(): Void {
		Assert.notNull(Linter.byId(ID));
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/User.hx', source: USER }];
		final off: Array<Violation> = Linter.run(files, scoped(files), null, _ -> LintConfig.parse('{}'), true);
		Assert.equals(0, off.filter(v -> v.rule == ID).length);
	}

	/**
	 * Two calls of the folded function in one caller hoist into two record locals, each read bound to its own call; the second
	 * finding names the one whose fix carries the fold.
	 */
	@:pin('control')
	@:killer('M-COP-RESERVE-DROPPED', 'M-COP-CARRIER-SILENT')
	public function testTwoCallsInOneFunctionEachReadTheirOwnRecord(): Void {
		final user: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n\t\tvar a:Null<Int> = null;\n'
			+ '\t\tvar b:Null<Int> = null;\n\t\tLib.run({id: 1, counted: x -> a = x});\n\t\tLib.run({id: 5, counted: y -> b = y});\n'
			+ '\t\ttrace(a, b);\n\t}\n}\n';
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/User.hx', source: user }];
		final found: Array<Violation> = findings(files);
		Assert.same([null, 'folded by the fix at pkg/User.hx:7'], found.map(v -> v.declineReason));
		final reading: String = foldedOf(files)['pkg/User.hx'] ?? '';
		Assert.stringContains('final r = Lib.run({id: 1});', reading);
		Assert.stringContains('final r1 = Lib.run({id: 5});', reading);
		Assert.stringContains('trace(r.counted, r1.counted);', reading);
	}

	/**
	 * Each case the fold refuses is reported with its own reason: a taken record name, a recursive function, a read outside the
	 * call's block, a call inside a larger expression, two call sites, a call that may run twice, a reference the graph cannot
	 * follow, a guarded value with effects, a local whose initial value names something.
	 */
	@:pin('control')
	@:killer('M-COP-ONCE-UNCHECKED', 'M-COP-PURITY-SKIPPED', 'M-COP-INIT-ANY', 'M-COP-HANDED-READ')
	public function testEachRefusalIsReportedWithItsReason(): Void {
		final guarded: String = 'if (job.counted != null) job.counted(job.id * 2);';
		final setter: String = 'final status:Int = Lib.run({id: 1, counted: sum -> total = sum});';
		final rows: Array<{ files: Array<{ file: String, source: String }>, reason: String }> = [
			{
				files: [{
					file: 'pkg/User.hx',
					source: USER.replace('trace(status, total);', "trace(status, total);\n\t\tjs.Syntax.code('{0} = 1', total);")
				}],
				reason: 'the caller User.main also reads or writes \'total\' away from the call'
			},
			{
				files: [{
					file: 'pkg/RunResult.hx',
					source: 'package pkg;\n\ntypedef RunResult = {};\n'
				}],
				reason: 'a type named \'RunResult\' already exists'
			},
			{
				files: [{
					file: 'pkg/Lib.hx',
					source: LIB.replace(
						'\t\treturn job.id;',
						'\t\tif (job.id > 0) {\n\t\t\tvar n:Null<Int> = null;\n'
						+ '\t\t\trun({id: 0, counted: x -> n = x});\n\t\t\ttrace(n);\n\t\t}\n\t\treturn job.id;'
					)
				}],
				reason: 'it calls itself'
			},
			{
				files: [{
					file: 'pkg/User.hx',
					source: USER.replace(setter, 'if (Math.random() > 0.5) {\n\t\t\t$setter\n\t\t}')
				}],
				reason: 'the caller User.main reads \'total\' outside the block of the call'
			},
			{
				files: [{
					file: 'pkg/User.hx',
					source: USER.replace(setter, 'trace(Lib.run({id: 1, counted: sum -> total = sum}) + 1);')
				}],
				reason: 'the call in the caller User.main is part of a larger expression'
			},
			{
				files: [{
					file: 'pkg/Lib.hx',
					source: LIB.replace(guarded, 'if (job.id > 0) job.counted(1) else job.counted(2);')
				}],
				reason: 'it calls \'counted\' at more than one site'
			},
			{
				files: [{
					file: 'pkg/Lib.hx',
					source: LIB.replace(guarded, 'job.counted(1);\n\t\tjob.counted(2);')
				}],
				reason: 'it may call \'counted\' more than once in one run'
			},
			{
				files: [{
					file: 'pkg/Other.hx',
					source: 'package pkg;\n\nclass Other {\n\tstatic function keep():Void {\n\t\tfinal f = Lib.run;\n\t}\n}\n'
				}],
				reason: 'a call of it the call graph cannot resolve may hide at pkg/Other.hx:5'
			},
			{
				files: [{
					file: 'pkg/Lib.hx',
					source: LIB.replace('job.counted(job.id * 2)', 'job.counted(noisy(job.id))').replace(
						'\tpublic static function each',
						'\tstatic function noisy(n:Int):Int {\n\t\ttrace(n);\n\t\treturn n;\n\t}\n\n\tpublic static function each'
					)
				}],
				reason: 'the value handed to \'counted\' is not provably side-effect-free'
			},
			{
				files: [{
					file: 'pkg/User.hx',
					source: USER.replace('var total:Null<Int> = null;', 'final seed:Null<Int> = 7;\n\t\tvar total:Null<Int> = seed;')
				}],
				reason: 'a caller\'s local for \'counted\' starts from a value that names something'
			}
		];
		for (row in rows) {
			final files: Array<{ file: String, source: String }> =
				[{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/User.hx', source: USER }];
			for (f in row.files) {
				files.filter(o -> o.file == f.file).iter(o -> files.remove(o));
				files.push(f);
			}
			final reasons: Array<Null<String>> = findings(files).map(v -> v.declineReason);
			Assert.isTrue(reasons.contains(row.reason), '${row.reason} not among $reasons');
		}
	}

	/**
	 * An options typedef in a file naming neither the function nor its callers is still found and loses its callback, and a
	 * namesake typedef in another package does not make the one the parameter binds ambiguous.
	 */
	@:pin('control')
	@:killer('M-COP-FIELD-NAMES-DROPPED', 'M-COP-NAMESAKE-UNASKED')
	public function testAnOptionsTypedefInItsOwnFileIsFolded(): Void {
		final job: String = 'package pkg;\n\ntypedef Job = {\n\tfinal id:Int;\n\t@:optional\n\tfinal counted:Null<Int->Void>;\n}\n';
		final lib: String = LIB.replace('typedef Job = {\n\tfinal id:Int;\n\t@:optional\n\tfinal counted:Null<Int->Void>;\n}\n\n', '');
		final files: Array<{ file: String, source: String }> = [
			{ file: 'pkg/Job.hx', source: job },
			{ file: 'pkg/Lib.hx', source: lib },
			{ file: 'pkg/User.hx', source: USER },
			{ file: 'pkg/other/Job.hx', source: 'package pkg.other;\n\ntypedef Job = {final x:Int;}\n' }
		];
		Assert.equals('package pkg;\n\ntypedef Job = {final id:Int;}\n', foldedOf(files)['pkg/Job.hx']);
	}

	/**
	 * A forwarder's caller that also passes a callback the forwarder keeps for itself keeps that setter: only the
	 * handed-on callback leaves the call and is read from the record.
	 */
	@:pin('control')
	@:killer('M-COP-UNFOLDED-SETTER-KEPT')
	public function testAForwarderCallerKeepsTheSetterOfACallbackTheForwarderDoesNotHandOn(): Void {
		final lib: String = 'package pkg;\n\nclass Lib {\n\tpublic static function run(id:Int, ?counted:Int->Void, ?later:Int->Void):Int {'
			+ '\n\t\tif (counted != null) counted(id * 2);\n\t\tif (later != null) later(id + 1);\n\t\treturn id;\n\t}\n\n'
			+ '\tpublic static function relay(?counted:Int->Void, ?later:Int->Void):Int {\n\t\tif (later != null) later(7);\n'
			+ '\t\treturn run(3, counted);\n\t}\n}\n';
		final user: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n\t\tvar total:Null<Int> = null;\n'
			+ '\t\tvar w:Null<Int> = null;\n\t\tfinal status:Int = Lib.run(1, sum -> total = sum, z -> w = z);\n'
			+ '\t\ttrace(status, total, w);\n\t\tvar a:Null<Int> = null;\n\t\tvar b:Null<Int> = null;\n'
			+ '\t\tfinal s2:Int = Lib.relay(x -> a = x, y -> b = y);\n\t\ttrace(s2, a, b);\n\t}\n}\n';
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: lib }, { file: 'pkg/User.hx', source: user }];
		final folded: Map<String, String> = foldedOf(files);
		final folding: String = folded['pkg/Lib.hx'] ?? '';
		final reading: String = folded['pkg/User.hx'] ?? '';
		Assert.stringContains(
			'public static function relay(?later:Int->Void):RunResult {\n\t\tif (later != null) later(7);\n\t\treturn run(3);', folding
		);
		Assert.stringContains('final r = Lib.relay(y -> b = y);\n\t\tfinal s2:Int = r.result;\n\t\ttrace(s2, r.counted, b);', reading);
	}

	/** A caller's setter for a callback the function keeps (it stores it) stays at the call while the other one folds. */
	@:pin('control')
	@:killer('M-COP-UNFOLDED-SETTER-KEPT')
	public function testASetterOfACallbackTheFunctionKeepsStaysAtTheCall(): Void {
		final lib: String = 'package pkg;\n\nclass Lib {\n\tstatic var stash:Null<Int->Void> = null;\n\n'
			+ '\tpublic static function run(id:Int, ?counted:Int->Void, ?later:Int->Void):Int {\n'
			+ '\t\tif (counted != null) counted(id * 2);\n\t\tstash = later;\n\t\treturn id;\n\t}\n}\n';
		final user: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n'
			+ '\t\tvar total:Null<Int> = null;\n\t\tvar w:Null<Int> = null;\n'
			+ '\t\tfinal status:Int = Lib.run(1, sum -> total = sum, z -> w = z);\n\t\ttrace(status, total, w);\n\t}\n}\n';
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: lib }, { file: 'pkg/User.hx', source: user }];
		final folded: Map<String, String> = foldedOf(files);
		final folding: String = folded['pkg/Lib.hx'] ?? '';
		final reading: String = folded['pkg/User.hx'] ?? '';
		Assert.stringContains('public static function run(id:Int, ?later:Int->Void):RunResult {', folding);
		Assert.stringContains(
			'final r = Lib.run(1, z -> w = z);\n\t\tfinal status:Int = r.result;\n\t\ttrace(status, r.counted, w);', reading
		);
	}

	/**
	 * A call that is the whole body of a lambda handed to a function returning the lambda's result as its type parameter is
	 * folded: the call around the lambda is hoisted into the record local, the setter's reads read the record.
	 */
	@:pin('control')
	@:killer('M-COP-CARRIER-NONE', 'M-COP-CARRIED-UNWRAPPED', 'M-COP-LAMBDA-HOST-SKIPPED')
	public function testACallInALambdaBodyIsFoldedThroughAGenericCallAround(): Void {
		final user: String = USER.replace(
			'Lib.run({id: 1, counted: sum -> total = sum})', 'wrap(() -> Lib.run({id: 1, counted: sum -> total = sum}))'
		)
			.replace(
				'\tstatic function quiet', '\tstatic function wrap<T>(body:() -> T):T {\n\t\treturn body();\n\t}\n\n\tstatic function quiet'
			);
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/User.hx', source: user }];
		Assert.equals(1, findings(files).length);
		final folded: Map<String, String> = foldedOf(files);
		Assert.equals(FOLDED_LIB, folded['pkg/Lib.hx']);
		final reading: String = folded['pkg/User.hx'] ?? '';
		Assert.stringContains(
			'final r = wrap(() -> Lib.run({id: 1}));\n\t\tfinal status:Int = r.result;\n\t\ttrace(status, r.counted);', reading
		);
		Assert.stringContains('static function wrap<T>(body:() -> T):T {\n\t\treturn body();', reading);
	}

	/**
	 * A call that is the whole body of a lambda stays report-only when the function around it does not return the lambda's
	 * result as a type parameter, or when the caller reads the setter's local inside the call around the lambda.
	 */
	@:pin('control')
	@:killer('M-COP-GENERIC-UNCHECKED', 'M-COP-LAMBDA-REASON-LOST', 'M-COP-READ-INSIDE-CARRIER', 'M-COP-LAMBDA-HOST-SKIPPED',
		'M-COP-BOUND-UNCHECKED', 'M-COP-OTHER-PARAM-UNCHECKED')
	public function testACallInALambdaBodyTheCallAroundDoesNotReturnIsReportOnly(): Void {
		final rows: Array<{ call: String, wrap: String, reason: String }> = [
			{
				call: 'wrap(() -> Lib.run({id: 1, counted: sum -> total = sum}))',
				wrap: 'static function wrap(body:() -> Int):Int {\n\t\treturn body();\n\t}',
				reason: 'the call in the caller User.main is the body of a lambda whose result no call around it returns'
			},
			{
				call: 'wrap(() -> Lib.run({id: 1, counted: sum -> total = sum}), total)',
				wrap: 'static function wrap<T>(body:() -> T, seed:Null<Int>):T {\n\t\treturn body();\n\t}',
				reason: 'the caller User.main reads \'total\' inside the call around the lambda'
			},
			{
				call: 'wrap(() -> Lib.run({id: 1, counted: sum -> total = sum}), 0)',
				wrap: 'static function wrap<T>(body:() -> T, fallback:T):T {\n\t\treturn body();\n\t}',
				reason: 'the call in the caller User.main is the body of a lambda whose result no call around it returns'
			},
			{
				call: 'wrap(() -> Lib.run({id: 1, counted: sum -> total = sum}))',
				wrap: 'static function wrap<T:Int>(body:() -> T):T {\n\t\treturn body();\n\t}',
				reason: 'the call in the caller User.main is the body of a lambda whose result no call around it returns'
			}
		];
		for (row in rows) {
			final user: String = USER.replace('Lib.run({id: 1, counted: sum -> total = sum})', row.call)
				.replace('\tstatic function quiet', '\t${row.wrap}\n\n\tstatic function quiet');
			final files: Array<{ file: String, source: String }> =
				[{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/User.hx', source: user }];
			final reasons: Array<Null<String>> = findings(files).map(v -> v.declineReason);
			Assert.equals(1, reasons.length);
			Assert.isTrue(reasons.contains(row.reason), '${row.reason} not among $reasons');
			Assert.equals(0, armSets(files).length);
		}
	}

	/**
	 * A setter handing its value to a method of a caller's local, whole or element by element, is folded when the function
	 * calls it on every run: the caller re-issues the same call on the record's field right after the hoisted call. A null
	 * guard the fold drops leaves the call on every run too.
	 */
	@:pin('control')
	@:killer('M-COP-ACCUMULATION-NONE', 'M-COP-ACCUMULATION-LOOP-UNREAD', 'M-COP-REISSUE-DROPPED', 'M-COP-ONCE-NEVER',
		'M-COP-HANDED-TYPING-NONE', 'M-COP-REISSUE-UNPLACED')
	public function testAnAccumulatorCalledOnEveryRunReadsTheRecordPlainly(): Void {
		final lib: String = 'package pkg;\n\nclass Lib {\n\tpublic static function run(id:Int, named:Array<Int>->Void):Int {\n'
			+ '\t\tnamed([id, id * 2]);\n\t\treturn id;\n\t}\n}\n';
		final user: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n'
			+ '\t\tfinal handed:Array<Array<Int>> = [];\n\t\tfinal status:Int = Lib.run(1, names -> handed.push(names));\n'
			+ '\t\ttrace(status, handed);\n\t}\n\n\tstatic function each():Void {\n\t\tfinal failing:Array<Int> = [];\n'
			+ '\t\tLib.run(2, names -> for (name in names) failing.push(name));\n\t\ttrace(failing);\n\t}\n}\n';
		final files: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: lib }, { file: 'pkg/User.hx', source: user }];
		Assert.equals(2, findings(files).length);
		final folded: Map<String, String> = foldedOf(files);
		final folding: String = folded['pkg/Lib.hx'] ?? '';
		final reading: String = folded['pkg/User.hx'] ?? '';
		Assert.stringContains(
			'public static function run(id:Int):RunResult {\n\t\tvar named:Array<Int>;\n\t\tnamed = [id, id * 2];\n'
			+ '\t\treturn {result: id, named: named};',
			folding
		);
		Assert.stringContains('typedef RunResult = {result:Int, named:Array<Int>}', folding);
		Assert.stringContains(
			'final handed:Array<Array<Int>> = [];\n\t\tfinal r = Lib.run(1);\n\t\thanded.push(r.named);\n'
			+ '\t\tfinal status:Int = r.result;\n\t\ttrace(status, handed);',
			reading
		);
		Assert.stringContains('final r = Lib.run(2);\n\t\tfor (name in r.named) failing.push(name);\n\t\ttrace(failing);', reading);
		final guarded: String = 'package pkg;\n\nclass Lib {\n\tpublic static function run(id:Int, ?counted:Int->Void):Int {\n'
			+ '\t\tif (counted != null) counted(id * 2);\n\t\treturn id;\n\t}\n}\n';
		final totals: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n'
			+ '\t\tfinal sums:Array<Int> = [];\n\t\tLib.run(1, sum -> sums.push(sum));\n\t\ttrace(sums);\n\t}\n}\n';
		final once: Map<String, String> = foldedOf([{ file: 'pkg/Lib.hx', source: guarded }, { file: 'pkg/User.hx', source: totals }]);
		Assert.stringContains('\t\tvar counted:Int;\n\t\tcounted = id * 2;\n', once['pkg/Lib.hx'] ?? '');
		Assert.stringContains('final r = Lib.run(1);\n\t\tsums.push(r.counted);\n\t\ttrace(sums);', once['pkg/User.hx'] ?? '');
	}

	/**
	 * An accumulating setter of a function that may skip the call — it calls it under a branch, or returns first on some
	 * run — reads a record field that may hold nothing, and re-issues the call only when it holds a value.
	 */
	@:pin('control')
	@:killer('M-COP-ONCE-ALWAYS', 'M-COP-EXIT-IGNORED', 'M-COP-SKIPPED-UNGUARDED', 'M-COP-SKIPPED-UNRECORDED', 'M-COP-ONCE-BRANCH-IGNORED')
	public function testAnAccumulatorTheFunctionMaySkipReadsTheRecordUnderAGuard(): Void {
		final user: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n\t\tfinal handed:Array<Array<Int>> = '
			+ '[];\n\t\tfinal status:Int = Lib.run(1, names -> handed.push(names));\n\t\ttrace(status, handed);\n\t}\n}\n';
		final rows: Array<{ body: String, folded: String }> = [
			{
				body: '\t\tif (id > 0) named([id, id * 2]);\n\t\treturn id;\n',
				folded: '\t\tvar named:Null<Array<Int>> = null;\n\t\tif (id > 0) named = [id, id * 2];\n'
					+ '\t\treturn {result: id, named: named};'
			},
			{
				body: '\t\tif (id < 0) return 0;\n\t\tnamed([id, id * 2]);\n\t\treturn id;\n',
				folded: '\t\tvar named:Null<Array<Int>> = null;\n\t\tif (id < 0) return {result: 0, named: named};\n'
					+ '\t\tnamed = [id, id * 2];\n\t\treturn {result: id, named: named};'
			},
			{ body: '\t\tswitch id {\n\t\t\tcase 0: named([id, id * 2]);\n\t\t\tcase _:\n\t\t}\n\t\treturn id;\n', folded: '' },
			{ body: '\t\ttry {\n\t\t\tnamed([id, id * 2]);\n\t\t} catch (e:Dynamic) {}\n\t\treturn id;\n', folded: '' }
		];
		for (row in rows) {
			final lib: String =
				'package pkg;\n\nclass Lib {\n\tpublic static function run(id:Int, named:Array<Int>->Void):Int {\n${row.body}\t}\n}\n';
			final files: Array<{ file: String, source: String }> =
				[{ file: 'pkg/Lib.hx', source: lib }, { file: 'pkg/User.hx', source: user }];
			final folded: Map<String, String> = foldedOf(files);
			final folding: String = folded['pkg/Lib.hx'] ?? '';
			Assert.stringContains('public static function run(id:Int):RunResult {\n${row.folded}', folding);
			Assert.stringContains('var named:Null<Array<Int>> = null;', folding);
			Assert.stringContains('typedef RunResult = {result:Int, named:Null<Array<Int>>}', folding);
			Assert.stringContains(
				'final r = Lib.run(1);\n\t\tif (r.named != null) handed.push(r.named);\n\t\tfinal status:Int = r.result;',
				folded['pkg/User.hx'] ?? ''
			);
		}
	}

	/**
	 * An accumulating setter is reported with the reason and left as written when the function may call it more than once in
	 * one run, when the caller could observe the local during the call (a use in the statement of the call, a closure or a
	 * value use before it), when a try around the call would keep the local after a throw that skips the re-issued call, and
	 * when another caller stores the same callback instead.
	 */
	@:pin('control')
	@:killer('M-COP-ACCUMULATION-NONE', 'M-COP-ACCUMULATOR-AROUND-UNCHECKED', 'M-COP-ESCAPE-UNCHECKED', 'M-COP-CAUGHT-UNCHECKED',
		'M-COP-MIXED-UNCHECKED')
	public function testAnAccumulatorTheFoldCannotKeepIsReportOnly(): Void {
		final lib: String = 'package pkg;\n\nclass Lib {\n\tpublic static function run(id:Int, named:Array<Int>->Void):Int {\n'
			+ '\t\tnamed([id]);\n\t\treturn id;\n\t}\n}\n';
		final user: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n\t\tfinal handed:Array<Array<Int>> = '
			+ '[];\n\t\tfinal status:Int = Lib.run(1, names -> handed.push(names));\n\t\ttrace(status, handed);\n\t}\n}\n';
		final rows: Array<{ lib: String, user: String, reason: String }> = [
			{
				lib: lib.replace('\t\tnamed([id]);\n', '\t\tnamed([id]);\n\t\tnamed([id * 2]);\n'),
				user: user,
				reason: 'it may call \'named\' more than once in one run'
			},
			{
				lib: lib,
				user: user.replace('Lib.run(1, names', 'Lib.run(handed.length, names'),
				reason: 'the caller User.main uses \'handed\' in the statement of the call, or in a closure or as a value before it'
			},
			{
				lib: lib,
				user: user.replace(
					'\t\tfinal status:Int = Lib.run', '\t\tfinal show = () -> trace(handed.length);\n\t\tfinal status:Int = Lib.run'
				),
				reason: 'the caller User.main uses \'handed\' in the statement of the call, or in a closure or as a value before it'
			},
			{
				lib: lib,
				user: user.replace('\t\tfinal status:Int = Lib.run', '\t\tstash(handed);\n\t\tfinal status:Int = Lib.run')
					.replace('\t}\n}\n', '\t}\n\n\tstatic function stash(xs:Array<Array<Int>>):Void {}\n}\n'),
				reason: 'the caller User.main uses \'handed\' in the statement of the call, or in a closure or as a value before it'
			},
			{
				lib: lib,
				user: user.replace(
					'\t\tfinal status:Int = Lib.run(1, names -> handed.push(names));\n\t\ttrace(status, handed);',
					'\t\ttry {\n\t\t\tLib.run(1, names -> handed.push(names));\n\t\t} catch (e:Dynamic) {}\n\t\ttrace(handed);'
				),
				reason: 'the caller User.main calls it inside a try, where a throw after the callback ran would drop what it handed to '
					+ '\'handed\''
			},
			{
				lib: lib,
				user: user.replace(
					'\t}\n}\n',
					'\t}\n\n\tstatic function kept():Void {\n\t\tvar got:Null<Array<Int>> = null;\n\t\tLib.run(2, names -> got = names);\n'
					+ '\t\ttrace(got);\n\t}\n}\n'
				),
				reason: 'one caller stores \'named\' and another hands it to a method'
			}
		];
		for (row in rows) {
			final files: Array<{ file: String, source: String }> = [
				{ file: 'pkg/Lib.hx', source: row.lib },
				{ file: 'pkg/User.hx', source: row.user }
			];
			final reasons: Array<Null<String>> = findings(files).map(v -> v.declineReason);
			Assert.isTrue(reasons.length > 0 && reasons.foreach(r -> r == row.reason), '${row.reason} not every one of $reasons');
			Assert.equals(0, armSets(files).length);
		}
	}

	/**
	 * A forwarder returning a record type of its own as a structure value extends it: the callback it hands on becomes a field
	 * of the type and of the value it returns, read off the fold's record hoisted into a local, beside a setter it stores from
	 * the same call; its own callers read that field off the record they get whole.
	 */
	@:pin('control')
	@:killer('M-COP-EXTENSION-FIELDS-DROPPED', 'M-COP-EXTENSION-VALUES-DROPPED', 'M-COP-EXTENSION-WHOLE-READ',
		'M-COP-EXTENDED-UP-PLANS-DROPPED', 'M-CONSTRUCTS-STRUCTURE-FIELDS-STYLE', 'M-COP-FIELD-KEY-AS-USE')
	public function testAForwarderReturningItsOwnRecordExtendsIt(): Void {
		final files: Array<{ file: String, source: String }> = [
			{ file: 'pkg/Lib.hx', source: EXTENDING_LIB },
			{ file: 'pkg/User.hx', source: EXTENDING_USER }
		];
		Assert.equals(2, findings(files).length);
		final folded: Map<String, String> = foldedOf(files);
		final folding: String = folded['pkg/Lib.hx'] ?? '';
		final reading: String = folded['pkg/User.hx'] ?? '';
		Assert.stringContains('typedef Tally = {var status:Int; var name:Null<String>; var counted:Null<Int>;}', folding);
		Assert.stringContains(
			'public static function tally():Tally {\n\t\tfinal r = run({id: 3});\n\t\tfinal status:Int = r.result;\n'
			+ '\t\treturn {status: status, name: r.named, counted: r.counted};',
			folding
		);
		Assert.stringContains('final r = Lib.tally();\n\t\tfinal t:Tally = r;\n\t\ttrace(t.status, r.counted);', reading);
		Assert.stringContains('return Lib.tally().status;', reading);
	}

	/**
	 * A forwarder whose call of the function is the whole body of a lambda carried out through a generic call around it hands
	 * its callback on from there, and extends its record with the call around the lambda hoisted into the local.
	 */
	@:pin('control')
	@:killer('M-COP-FORWARDED-LAMBDA-HOST', 'M-COP-FORWARDER-CARRIER', 'M-COP-CARRIED-HAND-ON-ONCE')
	public function testAForwarderHandingOnFromACarriedLambdaExtendsItsRecord(): Void {
		final lib: String = EXTENDING_LIB.replace(
			'final status:Int = run({id: 3, counted: counted, named: n -> name = n});',
			'final status:Int = wrap(() -> run({id: 3, counted: counted, named: n -> name = n}));'
		)
			.replace(
				'\tpublic static function tally',
				'\tstatic function wrap<T>(body:() -> T):T {\n\t\treturn body();\n\t}\n\n\tpublic static function tally'
			);
		final files: Array<{ file: String, source: String }> = [
			{ file: 'pkg/Lib.hx', source: lib },
			{ file: 'pkg/User.hx', source: EXTENDING_USER }
		];
		Assert.equals(2, findings(files).length);
		final folding: String = foldedOf(files)['pkg/Lib.hx'] ?? '';
		Assert.stringContains(
			'public static function tally():Tally {\n\t\tfinal r = wrap(() -> run({id: 3}));\n\t\tfinal status:Int = r.result;\n'
			+ '\t\treturn {status: status, name: r.named, counted: r.counted};',
			folding
		);
	}

	/**
	 * A forwarder whose record type already holds the field it would add, or that returns the record other than as a structure
	 * value, keeps the chain report-only with its reason.
	 */
	@:pin('control')
	@:killer('M-COP-EXTENSION-LITERAL-UNCHECKED', 'M-COP-EXTENSION-CLASH-UNCHECKED')
	public function testAForwarderWhoseRecordCannotBeExtendedKeepsTheChainReportOnly(): Void {
		final held: Array<Violation> = findings([
			{ file: 'pkg/Lib.hx', source: EXTENDING_LIB.replace('var name:Null<String>;}', 'var name:Null<String>; var counted:Int;}') },
			{ file: 'pkg/User.hx', source: EXTENDING_USER }
		]);
		final clash: String = 'the record \'Tally\' of the caller Lib.tally already holds a field of a callback it hands on';
		Assert.same([clash, clash], held.map(v -> v.declineReason));
		final named: Array<Violation> = findings([
			{
				file: 'pkg/Lib.hx',
				source: EXTENDING_LIB.replace(
					'return {status: status, name: name};', 'final t:Tally = {status: status, name: name};\n\t\treturn t;'
				)
			},
			{ file: 'pkg/User.hx', source: EXTENDING_USER }
		]);
		final other: String = 'the caller Lib.tally returns its record \'Tally\' other than as a structure value';
		Assert.same([other, other], named.map(v -> v.declineReason));
	}

	/**
	 * A forwarder that returns its record before the call, or from outside the call's block, keeps the chain report-only with
	 * its reason: the extended value would read the call's record before it is declared.
	 */
	@:pin('control')
	@:killer('M-COP-EXTENSION-EARLY-EXIT-UNCHECKED', 'M-COP-EXTENSION-OUTER-EXIT-UNCHECKED')
	public function testAForwarderReturningBeforeTheCallOrOutsideItsBlockKeepsTheChainReportOnly(): Void {
		final reason: String = 'the caller Lib.tally returns its record \'Tally\' before the call or outside its block';
		final early: Array<Violation> = findings([
			{
				file: 'pkg/Lib.hx',
				source: EXTENDING_LIB.replace(
					'\t\tvar name:Null<String> = null;\n',
					'\t\tif (Date.now().getTime() < 0) return {status: 0, name: null};\n\t\tvar name:Null<String> = null;\n'
				)
			},
			{ file: 'pkg/User.hx', source: EXTENDING_USER }
		]);
		Assert.same([reason, reason], early.map(v -> v.declineReason));
		final outer: Array<Violation> = findings([
			{
				file: 'pkg/Lib.hx',
				source: EXTENDING_LIB.replace(
					'\t\tvar name:Null<String> = null;\n', '\t\tvar name:Null<String> = null;\n\t\tif (Date.now().getTime() >= 0) {\n'
				)
					.replace(
						'\t\treturn {status: status, name: name};\n',
						'\t\treturn {status: status, name: name};\n\t\t}\n\t\treturn {status: 0, name: null};\n'
					)
			},
			{ file: 'pkg/User.hx', source: EXTENDING_USER }
		]);
		Assert.same([reason, reason], outer.map(v -> v.declineReason));
	}

	/** The check's findings over `files`, every one of them the whole project. */
	private function findings(files: Array<{ file: String, source: String }>): Array<Violation> {
		return CheckFixture.violationsIn(new CallbackOutParam(), files, scoped(files));
	}

	/** The fold's edit sets over `files`. */
	private function armSets(files: Array<{ file: String, source: String }>): Array<RiskyCrossFileEdit> {
		final check: CallbackOutParam = new CallbackOutParam();
		final plugin: GrammarPlugin = scoped(files);
		final own: Array<Violation> = check.riskyCrossFileFindings(CheckFixture.violationsIn(check, files, plugin));
		return check.riskyCrossFileFix(files, own, plugin);
	}

	/** The text of each file the one fold over `files` writes, by file. */
	private function foldedOf(files: Array<{ file: String, source: String }>): Map<String, String> {
		final sets: Array<RiskyCrossFileEdit> = armSets(files);
		Assert.equals(1, sets.length);
		return sets.length == 0 ? [] : [ for (slice in sets[0].slices) slice.file => canonical(sourceOf(files, slice.file), slice.edits) ];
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
