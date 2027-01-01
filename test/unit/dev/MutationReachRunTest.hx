package unit.dev;

import dev.MutationAuto;
import dev.MutationLease;
import dev.MutationReach;
import dev.ShardPlan;
import dev.SliceGate;
import devkit.Cmd.cmd;
import devkit.Lease.LeaseMode;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import testkit.ReachRecorder;
import unit.cli.CliFixture;

using StringTools;

/** The recording run itself, over a scratch repository: what its suite reads, which classes it runs, what a red one leaves. */
@:nullSafety(Strict) final class MutationReachRunTest extends Test {

	/** The variable whose value `1` turns the test that reaches the changed member red, and `killed` ends its process by a signal. */
	private static final RED: String = 'APQ_REACH_FIXTURE_RED';

	/** The variable whose value `1` turns the test class no change of `p.Probe` reaches red. */
	private static final OTHER_RED: String = 'APQ_REACH_FIXTURE_OTHER_RED';

	/** The milliseconds the reached class of the fixture says it took, in place of its own few. */
	private static final MILLIS: String = 'APQ_REACH_FIXTURE_MS';

	/** A test that reads a source as text judges the commit's own, not the switches the composed build put into it. */
	@:pin('control')
	@:killer('M-REACH-SUITE-ON-COMPOSED-TREE', 'M-REACH-FIXTURES-RECORD-NO-CERTIFICATE')
	public function testTheSuiteOfAReachRunReadsThePlainSources(): Void {
		withRepo((repo, base, out) -> {
			change(repo, 'src/p/Probe.hx', module('Probe', 2));
			Assert.equals(0, MutationReach.run(repo, 'HEAD', base, out, false));
			Assert.same(Fixtures(['p.ProbeFixtureTest.testValue']), reachOf(out));
		});
	}

	/**
	 * A red recording names its red tests and keeps its log beside the map, which certifies no fixture; the next green one takes
	 * the log away.
	 */
	@:pin('control')
	@:killer('M-REACH-RED-LOG-GONE', 'M-REACH-RED-UNNAMED', 'M-REACH-STALE-LOG-KEPT', 'M-REACH-FIXTURES-RECORD-IGNORES-SUITE')
	public function testARedReachRunNamesTheRedTestsAndKeepsItsLog(): Void {
		withRepo((repo, base, out) -> {
			change(repo, 'src/p/Probe.hx', module('Probe', 2));
			Sys.putEnv(RED, '1');
			var status: Int = -1;
			final said: String = CliFixture.captureStdout(() -> status = MutationReach.run(repo, 'HEAD', base, out, false));
			Assert.equals(0, status);
			final log: String = MutationReach.logOf(out);
			Assert.stringContains('failing: p.ProbeFixtureTest.testValue; see $log', said);
			Assert.isTrue(FileSystem.exists(log) && File.getContent(log).contains('red: p.ProbeFixtureTest.testValue'));
			assertUncertified(out);
			Assert.same(['p.ProbeFixtureTest.testValue'], MutationReach.redOf(File.getContent(out)));
			Sys.putEnv(RED, null);
			Assert.equals(0, MutationReach.run(repo, 'HEAD', base, out, false));
			Assert.isFalse(FileSystem.exists(log));
			Assert.same([], MutationReach.redOf(File.getContent(out)));
		});
	}

	/** A recording whose suite a signal ended names the signal beside its log, and certifies no fixture. */
	@:pin('control')
	@:killer('M-REACH-KILL-UNNAMED')
	public function testAKilledReachRunNamesTheSignal(): Void {
		withRepo((repo, base, out) -> {
			change(repo, 'src/p/Probe.hx', module('Probe', 2));
			Sys.putEnv(RED, 'killed');
			final said: String = CliFixture.captureStdout(() -> MutationReach.run(repo, 'HEAD', base, out, false));
			Assert.stringContains('was killed by SIGKILL; see ${MutationReach.logOf(out)}', said);
			Assert.isFalse(reachOf(out).match(Fixtures(_)));
			Assert.isNull(MutationReach.redOf(File.getContent(out)), 'what the killed shard did not run has no name');
		});
	}

	/** A recording beside an engine that does not build certifies no fixture: a child process of the suite may have run nothing. */
	@:pin('control')
	@:killer('M-REACH-FIXTURES-RECORD-IGNORES-ENGINE', 'M-REACH-RED-FOR-WANT-OF-ENGINE')
	public function testARecordingBesideABrokenEngineCertifiesNoFixture(): Void {
		withRepo((repo, base, out) -> {
			write(repo, 'bin/apq-js.hxml', '-main p.NoEngine\n-js bin/apq.js\n');
			LiveGitTree.commit(repo, 'break the engine build');
			final broken: String = cmd('git rev-parse HEAD').at(repo).check().out.trim();
			change(repo, 'src/p/Probe.hx', module('Probe', 2));
			Assert.equals(0, MutationReach.run(repo, 'HEAD', broken, out, false));
			assertUncertified(out);
			Sys.putEnv(RED, '1');
			Assert.equals(0, MutationReach.run(repo, 'HEAD', broken, out, false));
			Assert.isNull(MutationReach.redOf(File.getContent(out)), 'red for want of an engine, whatever it names');
		});
	}

	/** A change no test class depends on runs no suite: its member is unreached. */
	@:pin('control')
	@:killer('M-REACH-EMPTY-SELECTION-RUN')
	public function testAChangeNoClassDependsOnRunsNoSuite(): Void {
		withRepo((repo, base, out) -> {
			change(repo, 'src/p/Lone.hx', module('Lone', 2));
			Assert.equals(0, MutationReach.run(repo, 'HEAD', base, out, false));
			Assert.stringContains('unreached\tp.Lone.value\n', File.getContent(out));
		});
	}

	/** Where the change bounds the classes it reaches, only those run: a red class outside them leaves the recording green. */
	@:pin('control')
	@:killer('M-REACH-RUN-IGNORES-SELECTION')
	public function testAClassTheChangeCannotReachIsNotRun(): Void {
		withRepo((repo, base, out) -> {
			change(repo, 'src/p/Probe.hx', module('Probe', 2));
			Sys.putEnv(OTHER_RED, '1');
			Assert.equals(0, MutationReach.run(repo, 'HEAD', base, out, false));
			Assert.same(Fixtures(['p.ProbeFixtureTest.testValue']), reachOf(out));
		});
	}

	/**
	 * A recording leaves what each class it ran took beside the map of
	 * its tree, and one that ran nothing leaves none of an earlier one.
	 */
	@:pin('control')
	@:killer('M-REACH-CLASS-TIMES-UNKEPT', 'M-REACH-STALE-LOG-KEPT')
	public function testARecordingKeepsWhatEachClassTook(): Void {
		withRepo((repo, base, _) -> {
			change(repo, 'src/p/Probe.hx', module('Probe', 2));
			Assert.equals('', MutationReach.recordedTimes(repo, 'HEAD'));
			Assert.equals(0, MutationReach.run(repo, 'HEAD', base, null, false));
			Assert.same({ ms: 12, tests: 2 }, ShardPlan.parseWeights(MutationReach.recordedTimes(repo, 'HEAD'))['p.ProbeFixtureTest']);
			Assert.equals(0, MutationReach.run(repo, 'HEAD', 'HEAD', null, false));
			Assert.equals('', MutationReach.recordedTimes(repo, 'HEAD'));
		});
	}

	/** The recording's suite is one long step before the first verdict: each test it starts moves the progress file of the row. */
	@:pin('control')
	@:killer('M-REACH-SUITE-SHOWS-NO-SIGN', 'M-RESUME-SIGN-DROPPED')
	public function testTheSuiteOfAReachRunMovesTheRowsProgress(): Void {
		withRepo((repo, base, out) -> {
			change(repo, 'src/p/Probe.hx', module('Probe', 2));
			final progress: String = '$out.progress';
			Assert.notNull(MutationAuto.reachMap({
				repo: repo,
				range: '$base..HEAD',
				base: base,
				tip: 'HEAD',
				workroot: repo,
				bins: { apq: '', test: '' },
				jobs: '1',
				keep: false,
				slotExecutable: null,
				resumeOptions: { store: null, progress: progress },
				phases: []
			}, new MutationLease(Unpooled, repo)));
			Assert.isTrue(FileSystem.exists(progress));
			Assert.equals('${SliceGate.AUTO_ROW}: p.ProbeFixtureTest', File.getContent(progress));
		});
	}

	/** Run `body` over a repository with one reached member, its base commit and a map path, the run's variables put back after. */
	private static function withRepo(body: (repo: String, base: String, out: String) -> Void): Void {
		TempDir.with(dir -> {
			final root: String = CliFixture.repoRoot();
			final repo: String = LiveGitTree.make(dir);
			for (script in ['apq', 'hxq']) {
				FileSystem.createDirectory(Path.join([repo, 'bin']));
				File.copy(Path.join([root, 'bin', script]), Path.join([repo, 'bin', script]));
			}
			final classes: Array<String> = ShardPlan.STICKY_CLASSES.concat(['p.ProbeFixtureTest', 'p.OtherTest']);
			write(
				repo, 'test-js-common.hxml',
				'-cp src\n-cp test\n-cp $root/src\n-cp $root/test\n-cp $root/tools/src\n-lib utest\n-lib hxnodejs\n-main p.Main\n'
			);
			write(repo, 'bin/apq-js.hxml', 'test-js-common.hxml\n-js bin/apq.js\n');
			for (name in ['Probe', 'Lone']) write(repo, 'src/p/$name.hx', module(name, 1));
			// the class list must name one class per test file: the pinned ones are listed and never run
			for (name in ShardPlan.STICKY_CLASSES) {
				final parts: Array<String> = name.split('.');
				write(
					repo, 'test/${parts.join('/')}.hx', 'package ${parts.slice(0, -1).join('.')};\n\nclass ${parts[parts.length - 1]} {}\n'
				);
			}
			write(repo, 'test/p/ProbeFixtureTest.hx', [
				'package p;',
				'class ProbeFixtureTest extends utest.Test {',
				'    public function testValue() {',
				'        if (Sys.getEnv("$RED") == "killed") js.Node.process.kill(js.Node.process.pid, "SIGKILL");',
				'        utest.Assert.equals(Sys.getEnv("$RED") == "1" ? 3 : 2, Probe.value());',
				'    }',
				'    public function testPlainSource() {',
				'        utest.Assert.equals(-1, sys.io.File.getContent("src/p/Probe.hx").indexOf("__mut"));',
				'    }',
				'}'
			].join('\n'));
			write(repo, 'test/p/OtherTest.hx', [
				'package p;',
				'class OtherTest extends utest.Test {',
				'    public function testOther() {',
				'        utest.Assert.isFalse(Sys.getEnv("$OTHER_RED") == "1");',
				'    }',
				'}'
			].join('\n'));
			write(repo, 'test/p/Main.hx', [
				'package p;',
				'class Main {',
				'    static function main() {',
				'        if (Sys.args().contains("--list-classes")) {',
				classes.map(name -> '            Sys.println("$name");').join('\n'),
				'            return;',
				'        }',
				'        final asked = (Sys.getEnv("APQ_TEST") ?? "").split(",");',
				'        final runner = new utest.Runner();',
				'        final progress = Sys.getEnv("APQ_TEST_PROGRESS") ?? "";',
				'        if (progress != "") sys.io.File.saveContent(progress, "p.ProbeFixtureTest");',
				'        if (asked.contains("p.ProbeFixtureTest")) runner.addCase(new ProbeFixtureTest());',
				'        if (asked.contains("p.OtherTest")) runner.addCase(new OtherTest());',
				'        final recorder = testkit.ReachRecorder.install();',
				'        if (recorder != null) recorder.follow(runner);',
				'        runner.onComplete.add(_ -> Sys.println("tests executed: " + runner.length));',
				'        final timing = Sys.getEnv("APQ_TEST_TIMING") ?? "";',
				'        if (timing != "" && asked.contains("p.ProbeFixtureTest"))',
				'            runner.onComplete.add(_ -> sys.io.File.saveContent(timing, (Sys.getEnv("$MILLIS'
				+ '") ?? "12") + "\\t2\\tp.ProbeFixtureTest\\n"));',
				'        utest.ui.Report.create(runner);',
				'        runner.run();',
				'    }',
				'}'
			].join('\n'));
			LiveGitTree.commit(repo, 'add a recording fixture');
			final base: String = cmd('git rev-parse HEAD').at(repo).check().out.trim();
			final env: Map<String, Null<String>> = [
				// a mutation track has no engine in its own tree, only the one it was given
				'APQ_BIN' => Sys.getEnv('APQ_BIN') ?? Path.join([root, 'bin/apq.js']),
				'WF_THREADS' => '1',
				'APQ_SUITE_NO_FIXTURE_CACHE' => '1',
				ReachRecorder.TEST_VAR => null,
				MILLIS => null,
				RED => null,
				OTHER_RED => null
			];
			final previous: Map<String, Null<String>> = [ for (name in env.keys()) name => Sys.getEnv(name) ];
			CliFixture.always(() -> for (name => value in previous) Sys.putEnv(name, value), () -> {
				for (name => value in env) Sys.putEnv(name, value);
				body(repo, base, dir.file('reach.tsv'));
			});
		});
	}

	/** The module `p.<name>`, its method answering `value`. */
	private static function module(name: String, value: Int): String {
		return 'package p;\n\nclass $name {\n\n\tpublic static function value(): Int {\n\t\treturn $value;\n\t}\n}\n';
	}

	/** The map `out` names the test that reaches the member, and lets no fixture stand for its class. */
	private static function assertUncertified(out: String): Void {
		Assert.same(WholeClass('the fixture recording is incomplete or unverified'), reachOf(out));
		final reach: Null<MemberReach> = MutationReach.readMap(File.getContent(out))['p.Probe.value'];
		Assert.same(Track('p.ProbeFixtureTest', 'p.ProbeFixtureTest.testValue'), MutationAuto.placeOf(reach));
	}

	private static function write(repo: String, path: String, text: String): Void {
		final file: String = Path.join([repo, path]);
		FileSystem.createDirectory(Path.directory(file));
		File.saveContent(file, text);
	}

	private static function change(repo: String, path: String, text: String): Void {
		write(repo, path, text);
		LiveGitTree.commit(repo, 'change $path');
	}

	/** Which fixtures of the reached class the map `out` names for the changed member. */
	private static function reachOf(out: String): FixtureSelection {
		return MutationReach.fixturesOf(MutationReach.readMap(File.getContent(out))['p.Probe.value'], 'p.ProbeFixtureTest', true);
	}

}
