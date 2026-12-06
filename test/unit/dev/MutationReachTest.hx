package unit.dev;

import dev.MutationReach;

/**
 * The recording mode's two readings, both pure: which changed members a commit's report comes to (a switch per method,
 * a reason per member no switch stands for), and the record the composed build's placements and the recorder's rows
 * make of them. Nothing a commit changed is silently absent from either.
 */
@:nullSafety(Strict) final class MutationReachTest extends Test {

	/** Two types of one module, each with a method `f`, and a field `x`. */
	private static final TWO_TYPES: String = 'package a;\n\nclass B {\n\n\tvar x: Int = 0;\n\n\tpublic function f(): Int {\n\t\treturn 1;\n'
		+ '\t}\n}\n\nclass Helper {\n\n\tpublic function f(): Int {\n\t\treturn 2;\n\t}\n}\n';

	private static final WHOLE: String =
		'package a;\n\nclass C {\n\n\tpublic function new() {}\n\n\tpublic function a(): Int {\n\t\treturn 3;\n\t}\n}\n';
	private static final ONE: String = 'package a;\n\nclass Built {\n\n\tpublic function m(): Void {}\n}\n';

	@:pin('control')
	@:killer('M-REACH-ADDRESS-WITHOUT-TYPE', 'M-REACH-MACRO-FILE-SWITCHED')
	public function testEveryChangedMethodIsSwitchedInItsOwnTypeAndEveryOtherMemberIsUnmappedWithItsReason(): Void {
		final sources: Map<String, String> = [
			'src/a/B.hx' => TWO_TYPES,
			'src/a/C.hx' => WHOLE,
			'src/a/Built.hx' => ONE,
			'test/T.hx' => ONE
		];
		final changed: Map<String, Null<Array<String>>> = [
			'src/a/B.hx' => ['f', 'x'],
			'src/a/C.hx' => null,
			'src/a/Built.hx' => ['m'],
			'src/a/Gone.hx' => [],
			'test/T.hx' => ['m']
		];
		final plan: ReachPlan = MutationReach.plan(changed, file -> sources[file], ['src/a/Built.hx']);
		Assert.same([
			'1 a.B.f src/a/B.hx ClassDecl:B >> FnMember:f',
			'2 a.B.Helper.f src/a/B.hx ClassDecl:Helper >> FnMember:f',
			'3 a.C.new src/a/C.hx ClassDecl:C >> FnMember:new',
			'4 a.C.a src/a/C.hx ClassDecl:C >> FnMember:a'
		], plan.targets.map(t -> '${t.id} ${t.member} ${t.file} ${t.select}'));
		Assert.same([
			'a.B.x\t${MutationReach.NOT_A_METHOD}',
			'a.Built.m\t${MutationReach.MACRO_CODE}',
			'T.Built.m\t${MutationReach.OUTSIDE}'
		], plan.unmapped);
	}

	@:pin('control')
	@:killer('M-REACH-DROPPED-SILENT', 'M-REACH-UNREACHED-ABSENT')
	public function testTheRecordNamesEachSwitchedMethodsTestClassesAndListsEveryOtherOne(): Void {
		final plan: ReachPlan = {
			targets: [
				{
					id: 1,
					member: 'a.B.f',
					file: 'src/a/B.hx',
					select: 'ClassDecl:B >> FnMember:f'
				},
				{
					id: 2,
					member: 'a.B.Helper.f',
					file: 'src/a/B.hx',
					select: 'ClassDecl:Helper >> FnMember:f'
				},
				{
					id: 3,
					member: 'a.C.a',
					file: 'src/a/C.hx',
					select: 'ClassDecl:C >> FnMember:a'
				},
				{
					id: 4,
					member: 'a.C.new',
					file: 'src/a/C.hx',
					select: 'ClassDecl:C >> FnMember:new'
				},
				{
					id: 5,
					member: 'a.C.gone',
					file: 'src/a/C.hx',
					select: 'ClassDecl:C >> FnMember:gone'
				}
			],
			unmapped: ['a.B.x\twhy']
		};
		final placements: String = '1\tok\tsrc/a/B.hx\t7\t20\t22\tB\n2\tok\tsrc/a/B.hx\t14\t23\t25\tHelper\n'
			+ '3\tok\tsrc/a/C.hx\t7\t12\t14\tC\n4\tskip\tsrc/a/C.hx\ta constructor\n';
		final reach: Array<String> = [
			'1\tunit.XTest.testB',
			'1\tunit.XTest.testA',
			'1\tunit.XTest.testB',
			'1\tunit.YTest.(class)',
			'3\t(load)',
			''
		];
		Assert.same([
			'reach\ta.B.f\tunit.XTest\ttestA testB',
			'reach\ta.B.f\tunit.YTest\t(class)',
			'unreached\ta.B.Helper.f',
			'reach\ta.C.a\t(load)\t',
			'unmapped\ta.B.Helper.f\t${MutationReach.COMPILE_TIME}',
			'unmapped\ta.C.new\ta constructor',
			'unmapped\ta.C.gone\t${MutationReach.DROPPED}',
			'unmapped\ta.B.x\twhy'
		], MutationReach.record(plan, placements, [2], reach, true));
	}

	/** A commit the repository does not hold is refused before any work directory is claimed. */
	public function testAnUnknownCommitIsRefusedBeforeAnyWork(): Void {
		Assert.equals(2, MutationReach.run(Sys.getCwd(), 'refs/no-such-commit-for-reach', null, null, false));
	}

	@:pin('control')
	@:killer('M-REACH-UNFINISHED-UNREACHED')
	public function testASuiteCutBeforeItsReportReportsNoSwitchedMethodUnreached(): Void {
		final plan: ReachPlan = {
			targets: [
				{
					id: 1,
					member: 'a.B.f',
					file: 'src/a/B.hx',
					select: 'ClassDecl:B >> FnMember:f'
				},
				{
					id: 2,
					member: 'a.B.g',
					file: 'src/a/B.hx',
					select: 'ClassDecl:B >> FnMember:g'
				}
			],
			unmapped: []
		};
		final placements: String = '1\tok\tsrc/a/B.hx\t7\t20\t22\tB\n2\tok\tsrc/a/B.hx\t9\t23\t25\tB\n';
		Assert.same([
			'reach\ta.B.f\tunit.XTest\ttestA',
			'unmapped\ta.B.g\t${MutationReach.UNFINISHED}'
		], MutationReach.record(plan, placements, [], ['1\tunit.XTest.testA'], false));
	}

	@:pin('control')
	@:killer('M-REACH-UNFINISHED-READ')
	public function testOnlyATranscriptCarryingUtestsReportIsAFinishedSuite(): Void {
		final rows: String = 'unit.XTest\n  testA: FAIL\n    line: 3, expected 1\n';
		Assert.isFalse(MutationReach.suiteFinished('${rows}tests executed: 2\n'));
		Assert.isTrue(MutationReach.suiteFinished(
			'${rows}tests executed: 2\n\nassertations: 4\nsuccesses: 3\nerrors: 0\nfailures: 1\nwarnings: 0\nexecution time: 0.1\n\n'
			+ 'results: SOME TESTS FAILURES (success: false)\n'
		));
	}

	/** A map reads back per member the classes and `<class>.<method>` tests that reach it, and every reason it was left out. */
	@:pin('control')
	@:killer('M-REACH-MAP-CLASS-WIDE-TEST')
	public function testAMapReadsBackEachMembersClassesTestsAndReasons(): Void {
		final map: Map<String, MemberReach> = MutationReach.readMap(
			'# mutation reach of t against b\nreach\ta.B.f\tunit.XTest\ttestA testB\nreach\ta.B.f\tunit.YTest\t(class)\n'
			+ 'unreached\ta.B.g\nreach\ta.C.a\t(load)\t\nunmapped\ta.C.n\twhy\n'
		);
		Assert.same({ classes: ['unit.XTest', 'unit.YTest'], tests: ['unit.XTest.testA', 'unit.XTest.testB'], unmapped: [] }, map['a.B.f']);
		Assert.same({ classes: [], tests: [], unmapped: [] }, map['a.B.g'], 'unreached');
		Assert.same({ classes: ['(load)'], tests: [], unmapped: [] }, map['a.C.a'], 'reached at load only');
		Assert.same({ classes: [], tests: [], unmapped: ['why'] }, map['a.C.n']);
		Assert.equals(4, [ for (_ in map.keys()) 1 ].length, 'the header names no member');
	}

	/** A map already recorded for the same two commits is read back, not recorded again; one of other commits is not taken. */
	@:pin('control')
	@:killer('M-REACH-RECORD-NEVER-REUSED', 'M-REACH-RECORD-ANY-REUSED')
	public function testAMapOfTheSameTwoCommitsIsReadBackNotRecordedAgain(): Void {
		TempDir.with(dir -> {
			final out: String = dir.file('r.tsv');
			final record: String = '# mutation reach of t against b\nreach\ta.B.f\tunit.XTest\ttestA\n';
			sys.io.File.saveContent(out, record);
			Assert.equals(record, MutationReach.recorded(dir.file('no-repo'), 't', 'b', out));
			Assert.isNull(MutationReach.recorded(dir.file('no-repo'), 't', 'c', out), 'another base: recorded again, and that failed');
		});
	}

}
