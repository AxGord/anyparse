package unit.dev;

import anyparse.proc.PendingRuns;
import dev.MutationAuto;
import dev.MutationCheck.TrackRow;
import dev.MutationCheck.TrackVerdict;
import dev.MutationResume;
import devkit.Command;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

/** A later automatic run reads completed verdicts for the same tested tree. */
@:access(unit.dev.MutationAutoTest) @:nullSafety(Strict) final class MutationAutoResumeTest extends Test {

	@:pin('control')
	@:killer('M-AUTO-RESUME-IGNORE-RECORD', 'M-AUTO-RESUME-IGNORE-TREE', 'M-AUTO-RESUME-DROP-PUBLISH')
	@:killer('M-AUTO-RESUME-DROP-HUNG', 'M-AUTO-RESUME-IGNORE-TIMEOUTS')
	public function testASecondRunReusesTheCompletedVerdict(): Void {
		// each limit a hung track meets below is real time: it is whole seconds, and the change of it is one of the subjects
		TempDir.with(dir -> {
			final source: String = CliFixture.repoRoot();
			final repo: String = LiveGitTree.make(dir);
			final executable: String = MutationAutoTest.slotExecutable(dir, source);
			final wrapper: String = dir.file('count-slot.js');
			final calls: String = dir.file('calls');
			final engine: String = dir.file('apq.js');
			final store: String = dir.file('verdicts');
			final progress: String = dir.file('progress');
			final result: String = dir.file('resume.json');
			final options: ResumeOptions = { store: store, progress: progress, result: result };
			File.copy(Sys.getEnv('APQ_BIN') ?? Path.join([source, 'bin/apq.js']), engine);
			File.saveContent(dir.file('test.js'), MutationAutoTest.HAND_ARM_LISTING);
			File.saveContent(dir.file('slot-executable'), executable);
			File.saveContent(wrapper, [
				'const fs = require("fs");',
				'const argv = process.argv.slice(2);',
				'const path = require("path");',
				'const order = path.join(argv[3], "order");',
				'const calls = path.join(__dirname, "calls");',
				'const executable = fs.readFileSync(path.join(__dirname, "slot-executable"), "utf8");',
				'const interrupted = !fs.existsSync(calls);',
				'const tracks = fs.readFileSync(order, "utf8").trim().split("\\n");',
				'const selected = (interrupted ? tracks.slice(0, 1) : tracks).join("\\n") + "\\n";',
				'fs.writeFileSync(order, selected);',
				'fs.appendFileSync(calls, selected);',
				'const child = require("child_process").spawnSync(process.execPath,',
				'  [executable, ...argv], {stdio: "inherit"});',
				'if (interrupted) {',
				'  const store = path.join(__dirname, "verdicts");',
				'  const saved = fs.readdirSync(store, {recursive: true}).some(file => file.endsWith(".json"));',
				'  fs.writeFileSync(path.join(__dirname, "before-report"), saved ? "yes" : "no");',
				'}',
				'process.exitCode = interrupted ? 9 : (child.status ?? 1);'
			].join('\n'));
			MutationAutoTest.overScratchProject(dir, [
				'APQ_BIN' => engine,
				'APQ_MUTATION_SUITE_TIMEOUT' => '1',
				MutationResume.STORE_VAR => null
			], () -> {
				final base: String = MutationAutoTest.setupFixture(repo, source);
				final score: String = Path.join([repo, 'src/autoexample/Score.hx']);
				final fixture: String = Path.join([repo, 'test/autoexample/ScoreTest.hx']);
				File.saveContent(score, [
					'package autoexample;',
					'abstract Score(Int) {',
					'  public static function value(): Int { return 2; }',
					'  public static function bonus(): Int { return 2; }',
					'}',
					''
				].join('\n'));
				final fixtureText: Int -> String = minimum -> [
					'package autoexample;',
					'class ScoreTest extends utest.Test {',
					'  public function testScore() {',
					'    if (Score.value() < 2) js.Syntax.code("Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 8000)");',
					'    utest.Assert.isTrue(Score.value() >= 2);',
					'    utest.Assert.isTrue(Score.bonus() >= $minimum);',
					'  }',
					'}',
					''
				].join('\n');
				File.saveContent(fixture, fixtureText(0));
				devkit.Cmd.cmd('sh bin/apq fmt --write $score').at(repo).check();
				LiveGitTree.commit(repo, 'add a second track');
				final range: String = twoTracks(repo, base);
				final first: String = CliFixture.captureStdout(() ->
					Assert.equals(1, MutationAuto.run(repo, range, '1', false, wrapper, options))
				);
				Assert.stringContains('no verdict written', first);
				Assert.stringContains('1 killed (1 hung)', first);
				Assert.equals('yes', File.getContent(dir.file('before-report')));
				Assert.stringContains('mutation-auto: auto.', File.getContent(progress));
				final completed: Array<String> = File.getContent(calls).split('\n').slice(0, -1);
				Assert.equals(1, completed.length);

				final second: String = CliFixture.captureStdout(() ->
					Assert.equals(1, MutationAuto.run(repo, range, '1', false, wrapper, options))
				);
				Assert.stringContains('resumed: 1 verdict(s)', second);
				final told: Null<ResumeResult> = MutationResume.readResult(result);
				Assert.equals(1, told?.resumed, 'the summary of the ended run keeps the count');
				for (line in [told?.summary?.total, told?.summary?.wall, told?.summary?.equivalent])
					Assert.stringContains(line ?? 'no such line', second);
				Assert.isNull(told?.summary?.unproved);
				for (phase in ['plan ', 'render ', 'build ', 'runs '])
					Assert.stringContains(phase, told?.summary?.wall ?? '', 'the wall names every phase');
				Assert.stringContains('1 killed (1 hung)', second);
				Assert.stringContains('1 survived', second);
				final both: Array<String> = File.getContent(calls).split('\n').slice(0, -1);
				Assert.equals(2, both.length);
				Assert.isFalse(both[0] == both[1]);

				devkit.Cmd.cmd('git -c user.name=t -c user.email=t@t commit -q --allow-empty -m "same tree"').at(repo).check();
				final sameTree: String = twoTracks(repo, base);
				final third: Result = devkit.Cmd.cmd('node $executable mutation-arm --repo $repo --auto $sameTree --jobs 1')
					.at(repo)
					.env(MutationResume.STORE_VAR, store)
					.env(MutationResume.RESULT_VAR, result)
					.run();
				Assert.equals(1, third.status, third.err);
				Assert.stringContains('resumed: 2 verdict(s)', third.out);
				Assert.equals(2, MutationResume.readResult(result)?.resumed);
				Assert.stringContains('1 survived', third.out);
				Assert.equals(-1, third.out.indexOf('workroot:'));
				Assert.same(both, File.getContent(calls).split('\n').slice(0, -1));

				Sys.putEnv('APQ_MUTATION_SUITE_TIMEOUT', '2');
				final timeoutChanged: String = CliFixture.captureStdout(() ->
					Assert.equals(1, MutationAuto.run(repo, sameTree, '1', false, wrapper, options))
				);
				Assert.stringContains('resumed: 0 verdict(s)', timeoutChanged);
				Assert.stringContains('1 killed (1 hung)', timeoutChanged);
				Assert.equals(0, MutationResume.readResult(result)?.resumed);
				Assert.equals(4, File.getContent(calls).split('\n').slice(0, -1).length);

				File.saveContent(fixture, fixtureText(2));
				devkit.Cmd.cmd('git add -- $fixture').at(repo).check();
				devkit.Cmd.cmd('git -c user.name=t -c user.email=t@t commit -q -m "tighten the second fixture"').at(repo).check();
				final changed: String = twoTracks(repo, base);
				final fresh: String = CliFixture.captureStdout(() ->
					Assert.equals(0, MutationAuto.run(repo, changed, '1', false, wrapper, options))
				);
				Assert.stringContains('resumed: 0 verdict(s)', fresh);
				Assert.stringContains('2 killed', fresh);
				Assert.equals(0, MutationResume.readResult(result)?.resumed);
				Assert.equals(6, File.getContent(calls).split('\n').slice(0, -1).length);
			});
		});
	}

	@:access(dev.SliceGate)
	@:access(devkit.Command)
	@:pin('control')
	@:killer('M-GATE-AUTO-WALL-CAP', 'M-GATE-AUTO-NO-IDLE')
	@:killer('M-GATE-ORDINARY-WALL-CAP', 'M-AUTO-COUNT-STREAM-ACTIVITY', 'M-GATE-AUTO-UNTETHERED')
	public function testMutationAutoBranchUsesVerdictIdleWindow(): Void {
		TempDir.with(dir -> {
			// silence is the subject, so its window is real time: the runs overlap, each on a progress file of its own
			final progress: String = dir.file('progress');
			final still: String -> String = mode -> {
				final file: String = dir.file(mode);
				File.saveContent(file, 'verdict 0');
				file;
			};
			final worker: String = dir.file('worker.js');
			File.saveContent(worker, [
				'const fs = require("fs");',
				'const [file, mode, life] = process.argv.slice(2);',
				'if (mode === "moving") fs.writeFileSync(file, "verdict 0");',
				'let completed = 0;',
				'const timer = setInterval(() => {',
				'  if (mode === "moving") fs.writeFileSync(file, "verdict " + ++completed);',
				'  if (mode === "noisy") { console.log("stdout pulse"); console.error("stderr pulse"); }',
				'}, 40);',
				'setTimeout(() => { clearInterval(timer); console.log("finished"); }, Number(life));'
			].join('\n'));
			final name: String = dev.BranchWatch.IDLE_VAR;
			final previous: Null<String> = Sys.getEnv(name);
			CliFixture.always(() -> Sys.putEnv(name, previous), () -> {
				Sys.putEnv(name, '1000');
				final rows: Array<String> = [dev.SliceGate.AUTO_ROW];
				final stuckAt: String = still('stuck');
				final stuck: Command = devkit.Command.of(['node', worker, stuckAt, 'stuck', '3500']);
				final stalled: Command = dev.BranchWatch.watchBranch(stuck, rows, stuckAt, 250);
				final stalledRun: PendingRuns = stalled.background();
				final noisyAt: String = still('noisy');
				final noisy: Command = devkit.Command.of(['node', worker, noisyAt, 'noisy', '3500']);
				final chatty: Command = dev.BranchWatch.watchBranch(noisy, rows, noisyAt, 250).leasedUnder(['env']);
				final chattyRun: PendingRuns = chatty.background();
				final ordinaryAt: String = still('ordinary');
				final spoken: Command = devkit.Command.of(['node', worker, ordinaryAt, 'noisy', '1400'])
					.timeout(5000)
					.watched(1000, ordinaryAt);
				final spokenRun: PendingRuns = spoken.background();
				final moving: Command = devkit.Command.of(['node', worker, progress, 'moving', '1400']);
				final watched: Command = dev.BranchWatch.watchBranch(moving, rows, progress, 250).leasedUnder(['env']);
				Assert.isTrue(watched._tethered, 'an automatic branch must end when its driver dies');
				final finished: Result = watched.run();
				Assert.isTrue(finished.ok, finished.failure);
				Assert.stringContains('finished', finished.out);
				Assert.stringContains('verdict ', File.getContent(progress));
				final bounded: Command = dev.BranchWatch.watchBranch(moving, ['suite'], progress, 250);
				Assert.isFalse(bounded._tethered, 'ordinary rows keep their existing process ownership');
				final ordinary: Result = bounded.run();
				Assert.stringContains('timed out after 250 ms', ordinary.failure);
				final unbounded: Int = anyparse.proc.ProcessSpawn.IDLE_ONLY;
				Assert.equals(0, anyparse.proc.ProcessSpawn.driverBound([{
					args: [],
					timeout: unbounded,
					idle: 1000,
					leased: true
				}], 1));
				final stopped: Result = stalled.answer(stalledRun);
				Assert.isFalse(stopped.ok);
				Assert.stringContains('made no progress for 1 s', stopped.failure);
				final quietVerdicts: Result = chatty.answer(chattyRun);
				Assert.stringContains('stdout pulse', quietVerdicts.out);
				Assert.stringContains('stderr pulse', quietVerdicts.err);
				Assert.stringContains('made no progress for 1 s', quietVerdicts.failure);
				final ordinaryNoise: Result = spoken.answer(spokenRun);
				Assert.isTrue(ordinaryNoise.ok, ordinaryNoise.failure);
			});
		});
	}

	@:pin('control')
	@:killer('M-AUTO-VERDICT-NO-PROGRESS')
	@:killer('M-AUTO-KEEP-NESTED-PROGRESS', 'M-AUTO-KEEP-NESTED-STORE')
	public function testOnlyCompletedTracksMoveTheAutoProgressFile(): Void {
		TempDir.with(dir -> {
			final progress: String = dir.file('progress');
			final variable: String = dev.MutationSlot.VERDICT_PROGRESS_VAR;
			final arms: String = dev.MutationSlot.PROGRESS_VAR;
			final previous: Null<String> = Sys.getEnv(variable);
			final priorArms: Null<String> = Sys.getEnv(arms);
			final priorStore: Null<String> = Sys.getEnv(MutationResume.STORE_VAR);
			File.saveContent(progress, 'mutation-auto');
			CliFixture.always(() -> {
				Sys.putEnv(variable, previous);
				Sys.putEnv(arms, priorArms);
				Sys.putEnv(MutationResume.STORE_VAR, priorStore);
			}, () -> {
				Sys.putEnv(arms, '');
				Sys.putEnv(variable, progress);
				final store: String = dir.file('store');
				Sys.putEnv(MutationResume.STORE_VAR, store);
				final taken: ResumeOptions = MutationResume.takeOptions();
				Assert.equals(store, taken.store);
				Assert.equals(progress, taken.progress);
				Assert.isNull(MutationResume.signOf({ store: null, progress: null }), 'a run no gate watches shows nothing');
				Assert.isNull(Sys.getEnv(variable));
				Assert.isNull(Sys.getEnv(MutationResume.STORE_VAR));
				final other: String = dir.file('unrelated-check');
				FileSystem.createDirectory(other);
				dev.MutationSlot.writeVerdict(other, 'P', MutationAuto.KILLED, 'fixture failed');
				dev.MutationSlot.signOfLife('auto.1', 'running filtered');
				Assert.equals('mutation-auto', File.getContent(progress));
				File.saveContent(dir.file(dev.MutationSlot.VERDICT_PROGRESS), progress);
				dev.MutationSlot.writeVerdict(dir.file('.'), 'auto.1', MutationAuto.KILLED, 'fixture failed');
				Assert.equals('mutation-auto: auto.1 KILLED', File.getContent(progress));
			});
		});
	}

	@:access(dev.MutationResume)
	@:pin('control')
	@:killer('M-AUTO-RESUME-DROP-FIXTURE-EVIDENCE', 'M-AUTO-RESUME-IGNORE-FILTER', 'M-AUTO-RESUME-KEEP-HUNG-EVIDENCE')
	@:access(dev.MutationSlot)
	public function testVerdictRecordKeepsTheExactFixtureWithoutUsingTheTrackNumber(): Void {
		TempDir.with(dir -> {
			final work: String = dir.file('.');
			final resume: MutationResume = new MutationResume(work);
			final mutant: dev.MutantOperators.Mutant = {
				address: { type: 'sample.Score', member: 'value', site: 'IntLit:0' },
				mutator: 'return-default',
				line: 2,
				find: 'return 2',
				replace: 'return 0'
			};
			final patch: String = dir.file('score.patch');
			File.saveContent(patch, 'score cut');
			final track: (String, String) -> TrackRow = (name, filter) -> {
				name: name,
				patch: patch,
				filter: filter,
				expected: '',
				killers: ''
			};
			final fixture: String = 'sample.ScoreTest.testValue';
			final proof: TrackRow = track('auto.1.proof.0', 'test-exact:$fixture');
			final destination: String = resume.pathFor(mutant, proof);
			File.saveContent(dev.MutationResume.bindingOf(work, proof.name), destination);
			final log: String = dir.file('proof.log');
			dev.MutationFixtureFile.save(dev.MutationFixtureFile.destination(log), {
				runs: [{
					executed: 1,
					assertions: 1,
					successes: 0,
					failures: 1,
					errors: 0,
					warnings: 0,
					ok: false,
					noTests: false,
					fixtures: [{ name: fixture, diagnostics: [] }]
				}]
			});
			dev.MutationSlot.settle(work, proof.name, log, { verdict: MutationAuto.KILLED, detail: 'one fixture failed', full: null });

			final renamed: String = resume.pathFor(mutant, track('auto.9.proof.2', proof.filter));
			final cached: Null<TrackVerdict> = dev.MutationResume.read(renamed);
			Assert.equals(MutationAuto.KILLED, cached?.verdict);
			Assert.same([fixture], cached?.failedFixtures);
			dev.MutationSlot.settle(
				work, proof.name, log, { verdict: dev.MutationSlot.HUNG, detail: 'isolated suite timed out', full: null }
			);
			final timeout: Null<TrackVerdict> = MutationResume.read(renamed);
			Assert.equals(dev.MutationSlot.HUNG, timeout?.verdict);
			Assert.same([], timeout?.failedFixtures);
			final outcome: AutoOutcome = MutationAuto.tracked(mutant, timeout, fixture);
			Assert.equals(1, MutationAuto.unprovedPins([outcome.member => [fixture]], [outcome]).length);
			Assert.isNull(dev.MutationResume.read(resume.pathFor(mutant, track('auto.1', 'sample.ScoreTest'))));
		});
	}

	/** The store keeps a directory per tested tree: a track with no verdict for this one starts with the killer the newest other names. */
	@:pin('control')
	@:killer('M-CHECK-PRIOR-KILLER-DROPPED', 'M-RESUME-PRIOR-KILLER-OLDEST', 'M-RESUME-PRIOR-KILLER-OF-SURVIVOR')
	public function testTheCheckHandsItsSlotTheFixtureThatKilledTheMutantBefore(): Void {
		TempDir.with(dir -> {
			final store: String = dir.file('store');
			for (tree in ['now', 'older', 'newer']) FileSystem.createDirectory('$store/$tree');
			final record: (String, String, String, Float) -> Void = (tree, verdict, fixture, at) -> {
				final path: String = '$store/$tree/key.json';
				final log: String = dir.file('$tree.log');
				dev.MutationFixtureFile.save(dev.MutationFixtureFile.destination(log), {
					runs: [{
						executed: 1,
						assertions: 1,
						successes: 0,
						failures: 1,
						errors: 0,
						warnings: 0,
						ok: false,
						noTests: false,
						fixtures: [{ name: fixture, diagnostics: [] }]
					}]
				});
				File.saveContent(MutationResume.bindingOf(dir.path, tree), path);
				MutationResume.publish(dir.path, tree, log, { verdict: verdict, detail: '' });
				js.node.Fs.utimesSync(path, Date.fromTime(at), Date.fromTime(at));
			};
			record('older', MutationAuto.KILLED, 'p.OldTest.testA', 1000000);
			record('newer', MutationAuto.KILLED, 'p.NewTest.testA', 2000000);
			final path: String = '$store/now/key.json';
			Assert.equals('p.NewTest.testA', MutationResume.priorKiller(path));
			final slot: String = dir.file('slot.js');
			File.saveContent(slot, [
				'const fs = require("fs"), root = process.argv[process.argv.length - 1];',
				'fs.copyFileSync(root + "/track.first", __dirname + "/first");',
				'fs.writeFileSync(root + "/track.verdict", "KILLED\\nrecorded\\n");'
			].join('\n'));
			File.saveContent(dir.file('track.patch'), '');
			File.saveContent(dir.file('manifest'), 'track | track.patch | ALL | reach:p.NewTest.testA\n');
			final previous: Null<String> = Sys.getEnv('APQ_MUTATION_NO_FIXTURE_CACHE');
			CliFixture.always(() -> Sys.putEnv('APQ_MUTATION_NO_FIXTURE_CACHE', previous), () -> {
				Sys.putEnv('APQ_MUTATION_NO_FIXTURE_CACHE', '1');
				Assert.equals(
					0,
					dev.MutationCheck.check({
						repo: LiveGitTree.make(dir),
						manifest: dir.file('manifest'),
						jobs: '1',
						keep: false,
						buildOnly: false,
						killerFirst: true,
						schema: null,
						verdictPath: _ -> path,
						base: 'HEAD'
					}, slot)
						.status
				);
			});
			Assert.equals('p.NewTest.testA', File.getContent(dir.file('first')));
			record('newer', MutationAuto.SURVIVED, 'p.NewTest.testA', 2000000);
			Assert.isNull(MutationResume.priorKiller(path), 'a mutant the last run left standing has no killer');
		});
	}

	private static function twoTracks(repo: String, base: String): String {
		final range: String = MutationAutoTest.fixtureRange(repo, base);
		final tip: String = range.split('..')[1];
		final tree: String = dev.MutationReach.treeOf(repo, tip) ?? throw new haxe.Exception('missing fixture tree');
		final map: String = dev.MutationReach.defaultOut(repo, tree);
		File.saveContent(map, '${File.getContent(map)}reach\tautoexample.Score.bonus\tautoexample.ScoreTest\ttestScore\n');
		return range;
	}

}
