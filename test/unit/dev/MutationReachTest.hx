package unit.dev;

import dev.MutationAuto;
import dev.MutationReach;
import dev.MutationSchema;
import dev.Shard.ShardJob;
import dev.ShardPlan;
import devkit.Cmd.cmd;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import testkit.ReachRecorder;
import unit.cli.CliFixture;

using StringTools;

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
			'unmapped\ta.B.x\twhy',
			'# fixture reach recording complete'
		], MutationReach.record(plan, placements, [2], reach, true, true));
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

	/**
	 * A kept map is read back for the same tree and base, an amend that
	 * changes no file included; another base or tree is recorded again.
	 */
	@:pin('control')
	@:killer('M-REACH-RECORD-NEVER-REUSED', 'M-REACH-RECORD-ANY-REUSED', 'M-REACH-KEYED-BY-COMMIT')
	public function testAMapOfTheSameTreeAndBaseIsReadBackNotRecordedAgain(): Void {
		TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			FileSystem.createDirectory(repo);
			File.saveContent(Path.join([repo, 'a.txt']), 'a\n');
			final git: Array<String> = ['-c', 'user.name=t', '-c', 'user.email=t@t'];
			cmd('git init -q').at(repo).check();
			cmd('git add -A').at(repo).check();
			cmd('git $git commit -q -m one').at(repo).check();
			final first: String = cmd('git rev-parse HEAD').at(repo).check().out.trim();
			final out: String = dir.file('r.tsv');
			final record: String =
				'# mutation reach of tree ${MutationReach.treeOf(repo, first)} against b\nreach\ta.B.f\tunit.XTest\ttestA\n';
			File.saveContent(out, record);
			cmd('git $git commit -q --amend -m two').at(repo).check();
			final amended: String = cmd('git rev-parse HEAD').at(repo).check().out.trim();
			Assert.notEquals(first, amended);
			Assert.equals(record, MutationReach.recorded(repo, amended, 'b', out), 'an amend of the message alone');
			Assert.isNull(MutationReach.recorded(repo, amended, 'c', out), 'another base: recorded again, and that was refused');
			File.saveContent(Path.join([repo, 'a.txt']), 'b\n');
			cmd('git $git commit -q -a --amend -m three').at(repo).check();
			final changed: String = cmd('git rev-parse HEAD').at(repo).check().out.trim();
			Assert.isNull(MutationReach.recorded(repo, changed, 'b', out), 'another tree: recorded again, and that was refused');
		});
	}

	/**
	 * Calls a class's `setupClass` and `teardownClass` make are credited to that class whichever classes ran before it in its
	 * process: on a fixture with no process-scoped state, a map recorded over shards equals the one-process map.
	 */
	@:pin('control')
	@:killer('M-REACH-RECORDER-CLASS-HOOK-UNCREDITED')
	public function testAMapRecordedOverShardsEqualsTheOneRecordedInOneProcess(): Void {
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
				},
				{
					id: 3,
					member: 'a.B.h',
					file: 'src/a/B.hx',
					select: 'ClassDecl:B >> FnMember:h'
				}
			],
			unmapped: []
		};
		final placements: String = '1\tok\tsrc/a/B.hx\t7\t20\t22\tB\n2\tok\tsrc/a/B.hx\t9\t23\t25\tB\n3\tok\tsrc/a/B.hx\t11\t26\t28\tB\n';
		final one: ReachRecorder = new ReachRecorder(ReachRecorder.LOAD);
		final first: ReachRecorder = new ReachRecorder(ReachRecorder.LOAD);
		final second: ReachRecorder = new ReachRecorder(ReachRecorder.LOAD);
		for (recorder in [one, first]) runClass(recorder, 'p.ATest', [], [1], [2]);
		for (recorder in [one, second]) runClass(recorder, 'p.BTest', [3], [1], []);
		for (recorder in [one, first]) runClass(recorder, 'p.CTest', [2], [], []);
		final whole: Array<String> = MutationReach.record(plan, placements, [], one.text().split('\n'), true, true);
		Assert.same(whole, MutationReach.record(plan, placements, [], (first.text() + second.text()).split('\n'), true, true));
		Assert.same([
			'reach\ta.B.f\tp.ATest\ttestOne',
			'reach\ta.B.f\tp.BTest\ttestOne',
			'reach\ta.B.g\tp.ATest\t(class)',
			'reach\ta.B.g\tp.CTest\t(class)',
			'reach\ta.B.h\tp.BTest\t(class)',
			'# fixture reach recording complete'
		], whole);
	}

	/** The reach run records in every shard with no mutant active, and replays no probe compile, whose process would record nothing. */
	@:pin('control')
	@:killer('M-REACH-JOB-REPLAYS-FIXTURES', 'M-REACH-JOB-NO-RECORDER')
	public function testTheReachRunRecordsInEveryShardAndReplaysNoCompile(): Void {
		final job: ShardJob = MutationReach.reachJob('/t', '/t/reach', 3, [], _ -> {});
		Assert.isNull(job.fixtureCache);
		Assert.same(['/t', '/t/bin/test.js'], [job.repo, job.testJs]);
		Assert.equals(3, job.shards);
		final env: Map<String, String> = job.env ?? [];
		Assert.equals('/t/reach', env[MutationSchema.REACH_VAR]);
		Assert.equals('', env[MutationSchema.ACTIVE_VAR]);
	}

	@:pin('control')
	@:killer('M-REACH-FIXTURES-NO-VERIFICATION', 'M-REACH-FIXTURES-IGNORE-LOAD', 'M-REACH-FIXTURES-IGNORE-CLASS',
		'M-REACH-FIXTURES-IGNORE-UNMAPPED')
	public function testOnlyVerifiedFixtureContextsCanNarrowAClass(): Void {
		final plan: ReachPlan = {
			targets: [
				{
					id: 1,
					member: 'a.B.f',
					file: 'src/a/B.hx',
					select: 'FnMember:f'
				},
				{
					id: 2,
					member: 'a.B.g',
					file: 'src/a/B.hx',
					select: 'FnMember:g'
				},
				{
					id: 3,
					member: 'a.B.h',
					file: 'src/a/B.hx',
					select: 'FnMember:h'
				}
			],
			unmapped: []
		};
		final placements: String = '1\tok\tsrc/a/B.hx\n2\tok\tsrc/a/B.hx\n3\tok\tsrc/a/B.hx\n';
		final rows: Array<String> = [
			'1\tunit.XTest.testA',
			'1\tunit.XTest.testA',
			'1\tunit.XTest.testB',
			'1\tunit.YTest.(class)',
			'1\tunit.YTest.testC',
			'2\t(load)',
			'2\tunit.XTest.testA',
			'3\tunit.XTest.testB'
		];
		final recording: Array<String> = MutationReach.record(plan, placements, [3], rows, true, true);
		final map: Map<String, MemberReach> = MutationReach.readMap(recording.join('\n'));
		final repeated: Array<String> =
			['reach\ta.B.f\tunit.XTest\ttestEarlier', 'reach\ta.B.f\tunit.YTest\ttestEarlier'].concat(recording);
		final repeatMap: Map<String, MemberReach> = MutationReach.readMap(repeated.join('\n'));
		Assert.same(
			Fixtures(['unit.XTest.testEarlier', 'unit.XTest.testA', 'unit.XTest.testB']),
			MutationReach.fixturesOf(repeatMap['a.B.f'], 'unit.XTest', true)
		);
		repeated.insert(repeated.length - 1, 'reach\ta.B.f\tunit.YTest\ttestLater');
		Assert.same(
			WholeClass('the class reach is not attributable to named fixtures'),
			MutationReach.fixturesOf(MutationReach.readMap(repeated.join('\n'))['a.B.f'], 'unit.YTest', true)
		);
		Assert.same(Fixtures(['unit.XTest.testA', 'unit.XTest.testB']), MutationReach.fixturesOf(map['a.B.f'], 'unit.XTest', true));
		Assert.same(
			WholeClass('fixture independence and subprocess attribution are unverified'),
			MutationReach.fixturesOf(map['a.B.f'], 'unit.XTest')
		);
		Assert.same(
			WholeClass('the class reach is not attributable to named fixtures'), MutationReach.fixturesOf(map['a.B.f'], 'unit.YTest', true)
		);
		Assert.same(
			WholeClass('the member runs outside fixture and class contexts'), MutationReach.fixturesOf(map['a.B.g'], 'unit.XTest', true)
		);
		Assert.same(WholeClass(MutationReach.COMPILE_TIME), MutationReach.fixturesOf(map['a.B.h'], 'unit.XTest', true));
		Assert.same(
			Track('unit.XTest,unit.YTest', 'unit.XTest.testA,unit.XTest.testB,unit.YTest.testC'), MutationAuto.placeOf(map['a.B.f'])
		);
	}

	@:pin('control')
	@:killer('M-REACH-FIXTURES-CERTIFY-INCOMPLETE', 'M-REACH-FIXTURES-CERTIFY-RED')
	public function testPartialRedAndLegacyRecordsKeepTheirClassSelection(): Void {
		final plan: ReachPlan = {
			targets: [{
				id: 1,
				member: 'a.B.f',
				file: 'src/a/B.hx',
				select: 'FnMember:f'
			}],
			unmapped: []
		};
		final placements: String = '1\tok\tsrc/a/B.hx\n';
		final hits: Array<String> = ['1\tunit.XTest.testA'];
		final records: Array<String> = [
			MutationReach.record(plan, placements, [], hits, false, true).join('\n'),
			MutationReach.record(plan, placements, [], hits, true).join('\n'),
			MutationReach.record(plan, placements, [], hits, true, false).join('\n'),
			'reach\ta.B.f\tunit.XTest\ttestA\n'
		];
		for (record in records) {
			final reach: Null<MemberReach> = MutationReach.readMap(record)['a.B.f'];
			Assert.same(
				WholeClass('the fixture recording is incomplete or unverified'), MutationReach.fixturesOf(reach, 'unit.XTest', true)
			);
			Assert.same(Track('unit.XTest', 'unit.XTest.testA'), MutationAuto.placeOf(reach));
		}
	}

	@:pin('control')
	@:killer('M-REACH-FIXTURES-RECORD-NO-CERTIFICATE', 'M-REACH-FIXTURES-RECORD-IGNORES-SUITE', 'M-REACH-FIXTURES-RECORD-IGNORES-ENGINE')
	public function testTheRecorderCertifiesFixtureReachOnlyWithAGreenSuiteAndEngine(): Void {
		TempDir.with(dir -> {
			final root: String = CliFixture.repoRoot();
			final repo: String = LiveGitTree.make(dir);
			final program: String = Path.join([repo, 'src/p/Probe.hx']);
			final engineBuild: String = Path.join([repo, 'bin/apq-js.hxml']);
			final classes: Array<String> = ShardPlan.STICKY_CLASSES.concat(['p.ProbeFixture']);
			final listing: String = classes.map(name -> '            Sys.println("$name");').join('\n');
			final source: String = [
				'package p;',
				'class Probe {',
				'    public static function value(): Int { return VALUE; }',
				'    static function main() {',
				'        if (Sys.args().contains("--list-classes")) {',
				listing,
				'            return;',
				'        }',
				'        final runner = new utest.Runner();',
				'        runner.addCase(new ProbeFixture());',
				'        final recorder = testkit.ReachRecorder.install();',
				'        if (recorder != null) recorder.follow(runner);',
				'        runner.onComplete.add(_ -> Sys.println("tests executed: 1"));',
				'        utest.ui.Report.create(runner);',
				'        runner.run();',
				'    }',
				'}',
				'class ProbeFixture extends utest.Test {',
				'    public function testValue() {',
				'        utest.Assert.equals(Sys.getEnv("APQ_REACH_FIXTURE_RED") == "1" ? 3 : 2, Probe.value());',
				'    }',
				'}'
			].join('\n');
			FileSystem.createDirectory(Path.directory(program));
			FileSystem.createDirectory(Path.directory(engineBuild));
			for (script in ['apq', 'hxq']) File.copy(Path.join([root, 'bin', script]), Path.join([repo, 'bin', script]));
			File.saveContent(
				Path.join([repo, 'test-js-common.hxml']),
				'-cp src\n-cp $root/src\n-cp $root/test\n-cp $root/tools/src\n-lib utest\n-lib hxnodejs\n-main p.Probe\n'
			);
			File.saveContent(engineBuild, 'test-js-common.hxml\n-js bin/apq.js\n');
			File.saveContent(program, source.replace('VALUE', '1'));
			LiveGitTree.commit(repo, 'add a recording fixture');
			final base: String = cmd('git rev-parse HEAD').at(repo).check().out.trim();
			File.saveContent(program, source.replace('VALUE', '2'));
			LiveGitTree.commit(repo, 'change the reached member');

			final env: Map<String, Null<String>> = [
				'HXQ_BIN' => Path.join([root, 'bin/apq.js']),
				'WF_THREADS' => '1',
				ReachRecorder.TEST_VAR => null,
				'APQ_REACH_FIXTURE_RED' => null
			];
			final previous: Map<String, Null<String>> = [ for (name in env.keys()) name => Sys.getEnv(name) ];
			CliFixture.always(() -> for (name => value in previous) Sys.putEnv(name, value), () -> {
				for (name => value in env) Sys.putEnv(name, value);
				final out: String = dir.file('reach.tsv');
				Assert.equals(0, MutationReach.run(repo, 'HEAD', base, out, false));
				final green: Null<MemberReach> = MutationReach.readMap(File.getContent(out))['p.Probe.value'];
				Assert.same(Fixtures(['p.ProbeFixture.testValue']), MutationReach.fixturesOf(green, 'p.ProbeFixture', true));

				Sys.putEnv('APQ_REACH_FIXTURE_RED', '1');
				Assert.equals(0, MutationReach.run(repo, 'HEAD', base, out, false));
				final red: Null<MemberReach> = MutationReach.readMap(File.getContent(out))['p.Probe.value'];
				Assert.same(
					WholeClass('the fixture recording is incomplete or unverified'), MutationReach.fixturesOf(red, 'p.ProbeFixture', true)
				);
				Assert.same(Track('p.ProbeFixture', 'p.ProbeFixture.testValue'), MutationAuto.placeOf(red));

				Sys.putEnv('APQ_REACH_FIXTURE_RED', null);
				File.saveContent(engineBuild, '-main p.NoEngine\n-js bin/apq.js\n');
				LiveGitTree.commit(repo, 'break the engine build');
				Assert.equals(0, MutationReach.run(repo, 'HEAD', base, out, false));
				final engineFailed: Null<MemberReach> = MutationReach.readMap(File.getContent(out))['p.Probe.value'];
				Assert.same(
					WholeClass('the fixture recording is incomplete or unverified'),
					MutationReach.fixturesOf(engineFailed, 'p.ProbeFixture', true)
				);
				Assert.same(Track('p.ProbeFixture', 'p.ProbeFixture.testValue'), MutationAuto.placeOf(engineFailed));
			});
		});
	}

	/**
	 * Run class `cls` through `recorder` as utest runs it: its `setupClass` calling
	 * `setup`, one test calling `test`, its `teardownClass` calling `teardown`.
	 */
	private static function runClass(
		recorder: ReachRecorder, cls: String, setup: Array<Int>, test: Array<Int>, teardown: Array<Int>
	): Void {
		recorder.inClass(cls);
		for (id in setup) recorder.hit(id);
		recorder.enter(cls, 'testOne');
		for (id in test) recorder.hit(id);
		recorder.leave();
		recorder.inClass(cls);
		for (id in teardown) recorder.hit(id);
	}

}
