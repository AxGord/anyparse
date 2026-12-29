package unit.dev;

import anyparse.grammar.haxe.format.HaxeFormatConfigDiagnostics;
import dev.MutationArm;
import devkit.Cmd.cmd;
import haxe.io.Path;
import sys.FileSystem;
import unit.cli.CliFixture;

/**
 * The one way a test runs `dev mutation-arm` on a scratch repo in the suite's own process: the fixture is committed, the engine
 * beside the test binary is pinned in `APQ_BIN` for the run only, and every variable the run sets is put back after it.
 */
@:nullSafety(Strict) final class ArmApply {

	/** The exit status of `--apply-only` for `arms` over the scratch repo `repo`, which is committed first. */
	public static function applyOnly(repo: String, arms: Array<String>): Int {
		return run(repo, arms.concat(['--apply-only']));
	}

	/** The exit status of `dev mutation-arm` with `args` over the scratch repo `repo`, which is committed first. */
	public static function run(repo: String, args: Array<String>): Int {
		return runOn(Path.join([Path.directory(FileSystem.fullPath(js.Node.__filename)), 'apq.js']), repo, args);
	}

	/** As `run`, with the engine `engine` pinned in `APQ_BIN` instead of the one beside the test binary. */
	public static function runOn(engine: String, repo: String, args: Array<String>): Int {
		if (!FileSystem.exists(Path.join([repo, '.git']))) {
			cmd('git -C $repo init --quiet').check();
			cmd('git -C $repo add -A').check();
			cmd('git -C $repo -c user.name=t -c user.email=t@t commit --quiet -m fixture').check();
		}
		// `mutation-arm` sets both for the engines it starts and leaves them set: its own process ends, the suite's does not
		final vars: Map<String, Null<String>> = [
			'APQ_BIN' => engine,
			HaxeFormatConfigDiagnostics.SILENCE_VAR => Sys.getEnv(HaxeFormatConfigDiagnostics.SILENCE_VAR)
		];
		var status: Int = 0;
		CliFixture.withEnvironment(vars, () -> status = MutationArm.main(args.concat(['--repo', repo])));
		return status;
	}

}
