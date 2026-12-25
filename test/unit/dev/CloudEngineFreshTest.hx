package unit.dev;

import dev.Repo;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Result;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * `tools/cloud/engine-fresh.sh` against a local repository standing for the engine's public one and an `npm` stand-in
 * whose build writes one file. Which copy a running session has loaded is seen only in a cloud session.
 */
@:nullSafety(Strict) final class CloudEngineFreshTest extends Test {

	private static inline final SCRIPT: String = 'tools/cloud/engine-fresh.sh';

	/** The `timeout` of the hook entry in `tools/cloud/README.md`. */
	private static inline final HOOK_SECONDS: Int = 420;

	@:pin('guard')
	public function testOutsideTheCloudItDoesNothing(): Void {
		TempDir.with(dir -> {
			final old: String = install(dir);
			Assert.notEquals(old, publish(dir));
			for (marker in ['', 'false']) {
				final run: Result = refresh(dir, marker);
				Assert.equals(0, run.status);
				Assert.equals('', run.out + run.err);
			}
			Assert.equals(old, head(dir.file('market/workflow')));
		});
	}

	@:pin('guard')
	public function testAnEngineEqualToMasterIsOnlyNamed(): Void {
		TempDir.with(dir -> {
			final old: String = install(dir);
			final run: Result = refresh(dir, 'true');
			Assert.equals(0, run.status);
			Assert.equals('workflow engine: $old, equal to master\n', run.out);
			Assert.isFalse(FileSystem.exists(dir.file('npm.log')), 'nothing is built');
		});
	}

	@:pin('guard')
	public function testAnOlderEngineIsReplacedByABuiltMaster(): Void {
		TempDir.with(dir -> {
			final old: String = install(dir);
			final master: String = publish(dir);
			final run: Result = refresh(dir, 'true');
			Assert.equals(0, run.status);
			Assert.stringContains('$master on disk, refreshed from $old', run.out);
			Assert.equals(master, head(dir.file('market/workflow')));
			Assert.isTrue(FileSystem.exists(dir.file('market/workflow/built')), 'the new copy is built');
			Assert.same(['workflow'], FileSystem.readDirectory(dir.file('market')));
			Assert.stringContains('$master, equal to master', refresh(dir, 'true').out);
		});
	}

	/** The session starts, the message names both commits and the cause, and the installed copy is untouched. */
	@:pin('guard')
	public function testAFailedBuildLeavesTheInstalledEngine(): Void {
		TempDir.with(dir -> {
			final old: String = install(dir);
			final master: String = publish(dir);
			standIn(dir, 'npm', 'echo no registry >&2; exit 1');
			final run: Result = refresh(dir, 'true');
			Assert.equals(0, run.status);
			Assert.stringContains('STALE at $old, master is $master', run.out);
			Assert.stringContains('no registry', run.out);
			Assert.equals(old, head(dir.file('market/workflow')));
			Assert.same(['workflow'], FileSystem.readDirectory(dir.file('market')));
		});
	}

	@:pin('guard')
	public function testAnUnreachableMasterOrAMissingInstallIsReported(): Void {
		TempDir.with(dir -> {
			final missing: Result = refresh(dir, 'true');
			Assert.equals(0, missing.status);
			Assert.stringContains('not installed in', missing.out);
			final old: String = install(dir);
			FileSystem.rename(dir.file('live'), dir.file('gone'));
			final run: Result = refresh(dir, 'true');
			Assert.equals(0, run.status);
			Assert.stringContains('$old; master could not be read, freshness unknown', run.out);
		});
	}

	/** An engine cloned by another user is there, and git says why it does not read it. */
	@:pin('guard')
	public function testAnEngineGitRefusesToReadIsNotCalledMissing(): Void {
		TempDir.with(dir -> {
			final old: String = install(dir);
			final run: Result = refresh(dir, 'true', true);
			Assert.equals(0, run.status);
			Assert.stringContains('could not be read, freshness unknown', run.out);
			Assert.stringContains('safe.directory', run.out);
			Assert.isFalse(run.out.contains('not installed'), run.out);
			Assert.equals(old, head(dir.file('market/workflow')));
		});
	}

	/** The build removes its own copy, so the swap fails after the installed engine has been moved away. */
	@:pin('guard')
	public function testAFailedSwapPutsTheInstalledEngineBack(): Void {
		TempDir.with(dir -> {
			final old: String = install(dir);
			final master: String = publish(dir);
			standIn(dir, 'npm', '[ "$1" != run ] || rm -rf "$$PWD"');
			final run: Result = refresh(dir, 'true');
			Assert.equals(0, run.status);
			Assert.stringContains('STALE at $old, master is $master', run.out);
			Assert.stringContains('the new build could not replace it', run.out);
			Assert.equals(old, head(dir.file('market/workflow')));
			Assert.same(['workflow'], FileSystem.readDirectory(dir.file('market')));
		});
	}

	/** The `timeout` stand-in logs the grace, the limit and the step it was given, then runs the step. */
	@:pin('guard')
	public function testTheLimitsOfAllStepsStayUnderTheHooksTime(): Void {
		TempDir.with(dir -> {
			final old: String = install(dir);
			final master: String = publish(dir);
			final log: String = dir.file('timeout.log');
			standIn(dir, 'timeout', 'echo "$2 $3 $4 $5" >> "$log"; shift 3; exec "$@"');
			Assert.stringContains('$master on disk, refreshed from $old', refresh(dir, 'true').out);
			final steps: Array<Array<String>> = [ for (line in File.getContent(log).trim().split('\n')) line.split(' ') ];
			Assert.same(['git ls-remote', 'git clone', 'npm ci', 'npm run'], [ for (step in steps) '${step[2]} ${step[3]}' ]);
			var total: Int = 0;
			for (step in steps) for (seconds in step.slice(0, 2)) total += Std.parseInt(seconds) ?? HOOK_SECONDS;
			Assert.isTrue(total < HOOK_SECONDS, '$total s');
		});
	}

	/** The public repository at one commit and an installed clone of it; answers the commit. */
	private function install(dir: TempDir): String {
		final origin: String = LiveGitTree.make(dir);
		cmd('git branch -q -m master').at(origin).check();
		FileSystem.createDirectory(dir.file('market'));
		final installed: String = dir.file('market/workflow');
		cmd('git clone -q $origin $installed').check();
		standIn(dir, 'npm', 'echo "$@" >> "${dir.file('npm.log')}"; [ "$1" != run ] || touch built');
		return head(origin);
	}

	/** One more commit on the public master; answers it. */
	private function publish(dir: TempDir): String {
		final origin: String = dir.file('live');
		File.saveContent('$origin/b.hx', 'class B {}\n');
		LiveGitTree.commit(origin, 'next');
		return head(origin);
	}

	private function head(tree: String): String {
		return cmd('git rev-parse HEAD').at(tree).text().trim();
	}

	/**
	 * Runs the script without the machine's git config: a `safe.directory` set there lifts the refusal `foreignOwner` asks for.
	 */
	private function refresh(dir: TempDir, marker: String, foreignOwner: Bool = false): Result {
		final path: String = Sys.getEnv('PATH') ?? '';
		return Command.of(['bash', '${Repo.ofScript() ?? '.'}/$SCRIPT'])
			.env('PATH', '${dir.file('bin')}:$path')
			.env('CLAUDE_CODE_REMOTE', marker)
			.env('ENGINE_MARKET', dir.file('market'))
			.env('GIT_CONFIG_NOSYSTEM', '1')
			.env('GIT_CONFIG_GLOBAL', '/dev/null')
			.env('GIT_TEST_ASSUME_DIFFERENT_OWNER', foreignOwner ? '1' : '0')
			.run();
	}

	private function standIn(dir: TempDir, tool: String, body: String): Void {
		FileSystem.createDirectory(dir.file('bin'));
		final path: String = dir.file('bin/$tool');
		File.saveContent(path, '#!/bin/sh\n$body\n');
		cmd('chmod +x $path').check();
	}

}
