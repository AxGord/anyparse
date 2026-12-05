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
@:nullSafety(Strict)
final class CallbackOutParamSinkTest extends Test {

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
		for (sink in ['Sys.println', 'line -> trace(line)']) {
			final files: Array<{ file: String, source: String }> = [
				{ file: 'pkg/Lib.hx', source: LIB },
				{ file: 'pkg/Main.hx', source: MAIN.replace('Sys.println', sink) },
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
