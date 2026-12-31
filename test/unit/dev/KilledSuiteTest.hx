package unit.dev;

import dev.BaseSuite;
import dev.GateTree;
import devkit.StepRecord;
import devkit.Summary.Outcome;
import haxe.io.Path;
import sys.io.File;
import unit.cli.CliFixture;
import unit.devkit.DeclaredMemory;

/** A suite the machine killed in the middle of a slice gate: what the rows of the suite and of its base say of it. */
@:nullSafety(Strict) @:access(unit.dev.BaseSuiteTest) @:access(unit.dev.BatteryTest) final class KilledSuiteTest extends Test {

	/** The machine of a cloud session, in MiB. */
	private static inline final CLOUD_MIB: Int = 15 * 1024;

	/** A `bin/test.js` that lists its classes and is killed as soon as it is to run one. */
	private static final KILLED_RUNNER: String = endedBy('SIGKILL');

	/** The same runner, which crashes there. */
	private static final CRASHED_RUNNER: String = endedBy('SIGABRT');

	/** A base suite a signal ended names the signal, and the memory where the machine kills for it. */
	@:pin('control')
	@:killer('M-BASESUITE-KILL-UNNAMED')
	public function testAKilledBaseSuiteNamesItsSignal(): Void {
		final bounded: String = DeclaredMemory.with(CLOUD_MIB, () -> baseWhy(KILLED_RUNNER));
		Assert.stringContains('SIGKILL', bounded);
		Assert.stringContains('probably out of memory', bounded);
		final free: String = DeclaredMemory.with(0, () -> baseWhy(KILLED_RUNNER));
		Assert.stringContains('SIGKILL', free);
		Assert.equals(-1, free.indexOf('out of memory'), free);
	}

	/** The gate's own suite ended by a signal is no failure of the slice: its row did not run, and says why. */
	@:pin('control')
	@:killer('M-GATE-SUITE-KILL-READ-RED')
	public function testAKilledSuiteIsNoAnswerAboutTheSlice(): Void {
		SliceGateTest.suiteBranch(
			'apq.json', ['--rows', 'suite', '--threads', '1'],
			(tree, _) -> File.saveContent(Path.join([tree, 'bin/test.js']), KILLED_RUNNER), (steps, _) -> {
				Assert.equals(1, steps.length);
				for (step in steps) switch step.outcome {
					case NotRun(why): Assert.stringContains('SIGKILL', why);
					case other: Assert.fail('a killed suite ended as $other');
				}
			}
		);
	}

	/** The suite row of a battery, whole or limited to classes, does not run when a signal ended its suite. */
	@:pin('control')
	@:killer('M-BATTERY-SUITE-KILL-READ-RED', 'M-BATTERY-IMPACT-KILL-READ-RED')
	public function testAKilledBatterySuiteIsNoAnswerAboutTheTree(): Void {
		for (only in [null, ['unit.cli.ApqDxTier5CliTest']]) TempDir.with(dir -> {
			final steps: Array<StepRecord> = BatteryTest.impactRun(dir, only, null, null, KILLED_RUNNER).steps;
			final suite: StepRecord = steps[0];
			Assert.equals('not run', suite.outcome);
			Assert.stringContains('suite did not finish: shard 0 was killed by SIGKILL', suite.why);
			Assert.equals('not run', steps[1].outcome, 'a suite cut short left no sweep the corpus row may judge');
		});
	}

	/** A base suite that crashed names the signal too, not that it counted no tests. */
	@:pin('control')
	@:killer('M-BASESUITE-CRASH-UNNAMED')
	public function testACrashedBaseSuiteNamesItsSignal(): Void {
		Assert.stringContains('shard 0 was killed by SIGABRT', baseWhy(CRASHED_RUNNER));
	}

	/** A suite that crashed by itself is the slice's own red: its row failed, and names the signal. */
	@:pin('control')
	@:killer('M-GATE-SUITE-CRASH-UNNAMED', 'M-SHARD-CRASH-READ-AS-KILL')
	public function testACrashedSuiteIsARedOfTheSlice(): Void {
		SliceGateTest.suiteBranch(
			'apq.json', ['--rows', 'suite', '--threads', '1'],
			(tree, _) -> File.saveContent(Path.join([tree, 'bin/test.js']), CRASHED_RUNNER), (steps, _) -> {
				Assert.equals(1, steps.length);
				for (step in steps) switch step.outcome {
					case Failed(why): Assert.stringContains('shard 0 was killed by SIGABRT', why);
					case other: Assert.fail('a crashed suite ended as $other');
				}
			}
		);
	}

	/** The suite row of a battery, whole or limited to classes, failed when its suite crashed, and names the signal. */
	@:pin('control')
	@:killer('M-BATTERY-CRASH-UNNAMED', 'M-BATTERY-IMPACT-CRASH-UNNAMED')
	public function testACrashedBatterySuiteIsARedOfTheTree(): Void {
		for (only in [null, ['unit.cli.ApqDxTier5CliTest']]) TempDir.with(dir -> {
			final suite: StepRecord = BatteryTest.impactRun(dir, only, null, null, CRASHED_RUNNER).steps[0];
			Assert.equals('failed', suite.outcome);
			Assert.stringContains('shard 0 was killed by SIGABRT', suite.why);
		});
	}

	/** A `bin/test.js` that lists its classes and ends by `signal` as soon as it is to run one. */
	private static function endedBy(signal: String): String {
		return 'if(!process.argv.includes("--list-classes"))process.kill(process.pid,"$signal");else{${BatteryTest.GREEN_RUNNER}}';
	}

	/** Why a gate whose base suite runs `runner`, which a signal ends, has no reading of it. */
	private static function baseWhy(runner: String): String {
		var said: String = '';
		TempDir.with(dir -> BaseSuiteTest.withCache(dir.file('cache'), () -> {
			CliFixture.withEnvironment([GateTree.FORK_VAR => null], () -> {
				final gate: GateTree = BaseSuiteTest.gateOf(dir, '', true, [
					'bin/apq-js.hxml' => '--version',
					'test-js.hxml' => '--version',
					'bin/apq.js' => '',
					'bin/test.js' => runner
				]);
				said = switch BaseSuite.read(gate, Unpooled) {
					case Read(reading): 'read ${reading.tests}';
					case Unread(why): why;
				};
			});
		}));
		return said;
	}

}
