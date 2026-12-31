package unit.dev;

import dev.MutationAuto;
import dev.MutationLease;
import dev.MutationReach;
import dev.SliceGate;
import devkit.MachineMemory;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/** The threads the `mutation-auto` row of a slice gate runs on, over the pool of a machine smaller than its branches ask for together. */
@:nullSafety(Strict) @:access(unit.dev.SliceGateTest) @:access(unit.dev.MutationReachRunTest) @:access(unit.dev.MutationAutoTest)
final class MutationAutoLeaseTest extends Test {

	/** The machine of a cloud session, in MiB. */
	private static inline final CLOUD_MIB: Int = 15 * 1024;

	/** The suite processes whose memory that machine holds at once. */
	private static inline final CLOUD_SUITES: Int = 2;

	/** A `wf-run` over a free pool of four threads: it logs each lease beside itself and grants the most it asks for. */
	private static inline final GRANTING_WF_RUN: String = '#!/bin/sh\nif [ "$$1" = "--status" ]; then\n'
		+ 'echo "pool /p: budget 4, held 0, load 0.0 (external 0.0, threshold 2)"; exit 0\nfi\n'
		+ 'echo "$$*" >> "$$(dirname "$$0")/leases.log"\n'
		+ 'while [ "$$1" != "--" ]; do [ "$$1" = "--threads" ] && WF_THREADS="$${2#*-}"; shift; done\nshift\n'
		+ 'export WF_THREADS\nexec "$$@"\n';

	/** What `TIMED_SLOT` says each track held its slot, in seconds: longer than any run of the test. */
	private static inline final TRACK_SECONDS: Int = 100000;

	/** `SliceGateTest.FAKE_SELF`, each branch leaving the `WF_THREADS` it runs with in the logs, in a file named by its first row. */
	private static final TELLING_SELF: String =
		'${SliceGateTest.FAKE_SELF}fs.writeFileSync(logs+\'/threads.\'+rows[0],process.env.WF_THREADS??\'\');';

	/** A slot that runs no track and leaves a time for each. */
	private static final TIMED_SLOT: String = 'for(let '
		+ 'i=1;i<9;i++)require("fs").writeFileSync(process.argv[process.argv.length-1]+"/auto."+i+".timing",'
		+ '\'{"kind":"schema","reset":0,"build":0,"run":${TRACK_SECONDS}000}\');';

	/**
	 * On a cloud machine whose pool is free the row deals its reach over enough shards for the memory of the whole pool, each on a lease
	 * of its own: a share sized once, by a kill slot's memory, leaves it one process to its end while the other threads idle.
	 */
	@:pin('control')
	@:killer('M-MUTLEASE-ROW-ONE-SHARE', 'M-MUTLEASE-REACH-SHARD-UNLEASED')
	public function testTheReachOfACloudGateRunsOnEveryFreeThread(): Void {
		TempDir.with(dir -> withCloudPool(dir, log -> {
			final threads: String = rowThreads(dir);
			FileSystem.deleteFile(log);
			MutationReachRunTest.withRepo((repo, base, out) -> {
				MutationReachRunTest.change(repo, 'src/p/Probe.hx', MutationReachRunTest.module('Probe', 2));
				CliFixture.withEnvironment(
					['WF_THREADS' => threads], () -> Assert.equals(0, MutationReach.run(repo, 'HEAD', base, out, false))
				);
				Assert.stringContains('over ${2 * CLOUD_SUITES} shard(s)', File.getContent(out));
				// one class of the fixture is reached, so one shard runs; the composed build and the engine lease their compiles
				Assert.same(['2 build', '2 build', '2 reach'], leases(log));
			});
		}));
	}

	/**
	 * A run whose caller holds no lease leases its composed build and
	 * each kill slot by what it holds, on as many slots as the pool holds.
	 */
	@:pin('control')
	@:killer('M-MUTLEASE-AUTO-SLOTS-UNLEASED', 'M-MUTLEASE-AUTO-BUILD-UNLEASED', 'M-AUTO-RUNS-HELD-EVERY-SLOT')
	public function testTheKillSlotsOfARunTakeLeasesOfTheirOwn(): Void {
		TempDir.with(dir -> withCloudPool(
			dir, log -> MutationAutoTest.withEngineTree(dir, (repo, base, _) -> {
				final score: String = Path.join([repo, 'src/autoexample/Score.hx']);
				File.saveContent(score, File.getContent(score).replace('return 2;', 'return 2 > 1 ? 2 : 3;'));
				LiveGitTree.commit(repo, 'give the member a second mutant');
				final slot: String = dir.file('slot.js');
				File.saveContent(slot, TIMED_SLOT);
				final range: String = MutationAutoTest.fixtureRange(repo, base);
				final out: String = CliFixture.captureStdout(() -> MutationAuto.run(repo, range, null, false, slot));
				Assert.isFalse(out.contains('total: 1 mutant(s)'), out);
				Assert.same(['2 build', '2 runs', '2 runs'], leases(log), out);
				final held: EReg = ~/thread-seconds ([0-9]+)/;
				Assert.isTrue(held.match(out) && (Std.parseInt(held.matched(1)) ?? 0) >= TRACK_SECONDS, out);
			})
		));
	}

	/** A recording the pool gives one shard at a time counts that shard's time, not that of every shard the pool could hold. */
	@:pin('control')
	@:killer('M-AUTO-REACH-HELD-WHOLE-POOL', 'M-REACH-SHARD-TIME-UNSAID')
	public function testTheReachCountsWhatItsShardsRan(): Void {
		TempDir.with(dir -> withCloudPool(
			dir, _ -> MutationReachRunTest.withRepo((repo, base, _) -> {
				final phases: Array<AutoPhase> = [];
				function assertRecorded(millis: Null<String>): Void {
					CliFixture.withEnvironment(['WF_THREADS' => null, MutationReachRunTest.MILLIS => millis], () -> {
						final lease: MutationLease = MutationLease.ofEnvironment(repo);
						Assert.equals(CLOUD_SUITES, lease.reaching());
						Assert.notNull(MutationAuto.reachMap({
							repo: repo,
							range: '$base..HEAD',
							base: base,
							tip: 'HEAD',
							workroot: repo,
							bins: { apq: '', test: '' },
							jobs: null,
							keep: false,
							slotExecutable: null,
							resumeOptions: null,
							phases: phases
						}, lease));
					});
				}
				MutationReachRunTest.change(repo, 'src/p/Probe.hx', MutationReachRunTest.module('Probe', 2));
				// one class is reached, so one of the shards the pool could hold runs
				assertRecorded(null);
				Assert.isTrue(phases[0].held > 0 && phases[0].held <= phases[0].seconds, '$phases');
				// a map kept from the run before holds no thread
				assertRecorded(null);
				Assert.equals(0.0, phases[1].held);
				MutationReachRunTest.change(repo, 'notes.txt', 'another tree');
				assertRecorded('${TRACK_SECONDS}000');
				Assert.isTrue(phases[2].held >= TRACK_SECONDS, '$phases');
			})
		));
	}

	/** The `WF_THREADS` a gate over a scratch tree in `dir` starts its `mutation-auto` branch with. */
	private static function rowThreads(dir: TempDir): String {
		final tree: String = SliceGateTest.scratchTree(dir, SliceGateTest.BASE_REGISTRY, SliceGateTest.GRAPH_HXQ);
		final self: String = dir.file('self.js');
		File.saveContent(self, TELLING_SELF);
		CliFixture.withEnvironment([
			'PATH' => '${SliceGateTest.standIns()}:${Sys.getEnv('PATH')}',
			SliceGate.SELF_VAR => self,
			SliceGateTest.FORK_VAR => null
		], () -> SliceGate.main([tree, '--logs', '$tree-logs']));
		return File.getContent('$tree-logs/threads.${SliceGate.AUTO_ROW}');
	}

	/**
	 * `body` run as a workflow exec that holds no lease on a cloud machine whose pool is free, handed the file each lease asked is
	 * logged in.
	 */
	private static function withCloudPool(dir: TempDir, body: String -> Void): Void {
		final root: String = dir.file('plugin');
		final wfRun: String = Path.join([root, 'scripts/wf-run']);
		FileSystem.createDirectory(Path.directory(wfRun));
		File.saveContent(wfRun, GRANTING_WF_RUN);
		js.node.Fs.chmodSync(wfRun, '755');
		CliFixture.withEnvironment([
			'WF_PLUGIN_ROOT' => root,
			'WF_THREADS' => null,
			MachineMemory.VAR => '$CLOUD_MIB',
			SliceGateTest.CACHE_VAR => dir.file('cache')
		], () -> body(Path.join([root, 'scripts/leases.log'])));
	}

	/** The threads and the phase of each lease of `log`, in the order they were asked. */
	private static function leases(log: String): Array<String> {
		final asked: EReg = ~/--threads ([0-9-]+) .*--label mutation-auto [^ ]+ ([a-z]+) --/;
		return [ for (line in File.getContent(log).split('\n')) if (asked.match(line)) '${asked.matched(1)} ${asked.matched(2)}' ];
	}

}
