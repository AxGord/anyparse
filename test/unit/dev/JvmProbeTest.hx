package unit.dev;

import dev.JvmProbe;
import devkit.Args;
import devkit.Result;
import sys.FileSystem;
import sys.io.File;

/**
 * `dev jvm-portability`'s verdict over a probe run: the gate line holds only when every file was written and none threw,
 * and a run with no gate line, or one that failed outright, is no pass either. `--cpp` swaps the `--jvm` build and run
 * for the hxcpp pair and keeps the paths.
 */
@:nullSafety(Strict) final class JvmProbeTest extends Test {

	public function testTheGateLineDecides(): Void {
		Assert.isNull(JvmProbe.refusal(run(0, 'gate: files=702 wrote=702 threw=0 lintdiff=1+0-\ncensus @ x: checks=1\n')));
		Assert.notNull(JvmProbe.refusal(run(0, 'gate: files=702 wrote=702 threw=1 lintdiff=1+0-\n')), 'a throw');
		Assert.notNull(JvmProbe.refusal(run(0, 'gate: files=702 wrote=701 threw=0 lintdiff=1+0-\n')), 'a file not written');
		Assert.notNull(JvmProbe.refusal(run(0, 'census only\n')), 'no gate line');
		Assert.notNull(JvmProbe.refusal(run(1, 'gate: files=1 wrote=1 threw=0 lintdiff=1+0-\n')), 'the probe failed');
	}

	@:pin('control')
	@:killer('M-JVM-PROBE-CPP-IGNORED')
	public function testCppPicksTheHxcppPair(): Void {
		final cpp: ProbeCommands = JvmProbe.commands(new Args(['--cpp']));
		Assert.equals('hxcpp', cpp.target);
		Assert.equals('haxe tools/hxcpp-portability.hxml', cpp.build.argv.join(' '));
		Assert.equals('bin/hxcpp-portability/JvmPortability', cpp.run.argv.join(' '));
		final jvm: ProbeCommands = JvmProbe.commands(new Args([]));
		Assert.equals('haxe tools/jvm-portability.hxml', jvm.build.argv.join(' '));
		Assert.equals('java -jar bin/jvm-portability.jar', jvm.run.argv.join(' '));
	}

	@:pin('control')
	@:killer('M-JVM-PROBE-CPP-DROPS-PATHS')
	public function testCppKeepsThePaths(): Void {
		Assert.equals('bin/hxcpp-portability/JvmPortability a.hx', JvmProbe.commands(new Args(['--cpp', 'a.hx'])).run.argv.join(' '));
	}

	/** The tree's build writes no jar, so a run of the probe after it could only fail. */
	@:pin('control')
	@:killer('M-JVM-PROBE-COMPILE-ONLY-RUNS')
	public function testCompileOnlyStopsAfterTheBuild(): Void {
		TempDir.with(dir -> {
			final tree: String = dir.file('tree');
			FileSystem.createDirectory('$tree/tools');
			File.saveContent('$tree/tools/jvm-portability.hxml', '--version\n');
			Assert.equals(0, JvmProbe.main(['--compile-only', '--repo', tree]));
			Assert.equals(1, JvmProbe.main(['--repo', tree]), 'the whole probe also runs what it built');
			Assert.equals(1, JvmProbe.main(['--no-build', '--repo', tree]));
			File.saveContent('$tree/tools/jvm-portability.hxml', '-main Absent\n--no-output\n');
			Assert.equals(1, JvmProbe.main(['--compile-only', '--repo', tree]), 'a red compile');
			Assert.raises(() -> JvmProbe.main(['--compile-only', '--no-build', '--repo', tree]), UsageError);
		});
	}

	private static function run(status: Int, out: String): Result {
		return new Result('java -jar bin/jvm-portability.jar', {
			status: status,
			out: out,
			err: '',
			failure: '',
			overflowed: false
		});
	}

}
