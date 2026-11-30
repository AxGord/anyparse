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
 * whose callers are not all known, or a caller that forwards the callback, is reported with the reason and not folded.
 */
@:nullSafety(Strict)
final class CallbackOutParamCheckTest extends Test {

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

	@:pin('control')
	@:killer('M-COP-FORWARD-ACCEPTED')
	public function testACallerForwardingTheCallbackKeepsTheFunctionReportOnly(): Void {
		final relay: String = 'package pkg;\n\nclass Relay {\n\tpublic static function relay(?counted:Int->Void):Int {\n'
			+ '\t\treturn Lib.run({id: 3, counted: counted});\n\t}\n}\n';
		final files: Array<{ file: String, source: String }> = [
			{ file: 'pkg/Lib.hx', source: LIB },
			{ file: 'pkg/Relay.hx', source: relay },
			{ file: 'pkg/User.hx', source: USER }
		];
		final found: Array<Violation> = findings(files);
		Assert.equals(1, found.length);
		if (found.length == 0) return;
		Assert.equals('the caller Relay.relay forwards \'counted\'', found[0].declineReason);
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
	@:killer('M-COP-ONCE-UNCHECKED', 'M-COP-PURITY-SKIPPED', 'M-COP-INIT-ANY')
	public function testEachRefusalIsReportedWithItsReason(): Void {
		final guarded: String = 'if (job.counted != null) job.counted(job.id * 2);';
		final setter: String = 'final status:Int = Lib.run({id: 1, counted: sum -> total = sum});';
		final rows: Array<{ files: Array<{ file: String, source: String }>, reason: String }> = [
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
