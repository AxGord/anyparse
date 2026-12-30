package unit.check.common.design;

import anyparse.check.common.design.CallbackOutParam;
import anyparse.query.CachingGrammarPlugin;

/**
 * The reason `callback-out-param` reports for a caller outside the lint run names that caller's file by the same text
 * whatever directory the project was read from, so a scratch or worktree root never moves a finding.
 */
@:nullSafety(Strict) final class CallbackOutParamPathTest extends Test {

	private static final LIB: String = 'package pkg;\n\ntypedef Job = {\n\tfinal id:Int;\n\t@:optional\n\tfinal counted:Null<Int->Void>;\n'
		+ '}\n\nclass Lib {\n\tpublic static function run(job:Job):Int {\n'
		+ '\t\tif (job.counted != null) job.counted(job.id * 2);\n\t\treturn job.id;\n\t}\n}\n';

	private static final USER: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n'
		+ '\t\tvar total:Null<Int> = null;\n\t\tfinal status:Int = Lib.run({id: 1, counted: sum -> total = sum});\n'
		+ '\t\ttrace(status, total);\n\t}\n}\n';

	private static final OTHER: String =
		'package pkg;\n\nclass Other {\n\tpublic static function go():Int {\n\t\treturn Lib.run({id: 2});\n\t}\n}\n';

	private static final HIDDEN: String =
		'package pkg;\n\nclass Other {\n\tstatic function keep():Void {\n\t\tfinal f = Lib.run;\n\t}\n}\n';

	private static final FIELD: String = 'package pkg;\n\nclass Other {\n\tstatic final x:Int = Lib.run({id: 2});\n}\n';

	private static final TWICE: String = 'package pkg;\n\nclass User {\n\tpublic static function main():Void {\n'
		+ '\t\tvar a:Null<Int> = null;\n\t\tvar b:Null<Int> = null;\n\t\tLib.run({id: 1, counted: x -> a = '
		+ 'x});\n\t\tLib.run({id: 5, counted: y -> b = y});\n\t\ttrace(a, b);\n\t}\n}\n';

	@:pin('control')
	@:killer('M-COP-PATH-ROOTED')
	public function testTheOutsideCallerIsNamedProjectRelativeUnderAnyRoot(): Void {
		final reasons: Array<String> = [
			for (root in ['/scratch/first/tree/src', '/scratch/second/candidate/src']) reasonUnder(root, OTHER)
		];
		Assert.equals(reasons[0], reasons[1]);
		Assert.equals('the caller Other.go in pkg/Other.hx is outside the lint run', reasons[0]);
	}

	@:pin('control')
	@:killer('M-COP-PLACE-ROOTED')
	public function testAnUnresolvedCallPlaceIsNamedProjectRelativeUnderAnyRoot(): Void {
		final reasons: Array<String> = [
			for (root in ['/scratch/first/tree/src', '/scratch/second/candidate/src']) reasonUnder(root, HIDDEN)
		];
		Assert.equals(reasons[0], reasons[1]);
		Assert.equals('a call of it the call graph cannot resolve may hide at pkg/Other.hx:5', reasons[0]);
	}

	@:pin('control')
	@:killer('M-COP-CALLER-FILE-ROOTED')
	public function testACallerWithoutAFunctionIsNamedByItsClassPathUnderAnyRoot(): Void {
		final reasons: Array<String> = [
			for (root in ['/scratch/first/tree/src', '/scratch/second/candidate/src']) reasonUnder(root, FIELD)
		];
		Assert.equals(reasons[0], reasons[1]);
		Assert.equals('the caller pkg/Other.hx in pkg/Other.hx is outside the lint run', reasons[0]);
	}

	@:pin('control')
	@:killer('M-COP-CARRIER-ROOTED')
	public function testTheFindingNamingTheFoldingFixQuotesItsFileUnderAnyRoot(): Void {
		final reasons: Array<Array<Null<String>>> = [
			for (root in ['/scratch/first/tree/src', '/scratch/second/candidate/src']) carrierUnder(root)
		];
		Assert.same(reasons[0], reasons[1]);
		Assert.same([null, 'folded by the fix at pkg/User.hx:7'], reasons[0]);
	}

	/** The reason of the one finding, the run being `Lib` and `User` and `Other` a project file read from under `root`. */
	private function reasonUnder(root: String, other: String): String {
		final run: Array<{ file: String, source: String }> = [{ file: 'pkg/Lib.hx', source: LIB }, { file: 'pkg/User.hx', source: USER }];
		final outside: Array<{ file: String, source: String }> = [{ file: '$root/pkg/Other.hx', source: other }];
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		plugin.setResolutionScope({
			declared: true,
			sources: () -> {
				report: run,
				projectRoots: outside,
				library: new LibrarySources(run.concat(outside)),
				rootsMatched: true,
				rootsAllMatched: true
			}
		});
		final found: Array<Violation> = CheckFixture.violationsIn(new CallbackOutParam(), run, plugin);
		Assert.equals(1, found.length);
		return found.length == 0 ? '' : found[0].declineReason ?? '';
	}

	/** The reasons of the findings when the whole project, `Lib` and a caller with two calls, is a run read from under `root`. */
	private function carrierUnder(root: String): Array<Null<String>> {
		final run: Array<{ file: String, source: String }> = [
			{ file: '$root/pkg/Lib.hx', source: LIB },
			{ file: '$root/pkg/User.hx', source: TWICE }
		];
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		plugin.setResolutionScope({
			declared: true,
			sources: () -> {
				report: run,
				projectRoots: run,
				library: new LibrarySources(run),
				rootsMatched: true,
				rootsAllMatched: true
			}
		});
		return CheckFixture.violationsIn(new CallbackOutParam(), run, plugin).map(v -> v.declineReason);
	}

}
