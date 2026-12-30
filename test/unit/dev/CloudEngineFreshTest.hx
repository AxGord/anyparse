package unit.dev;

import anyparse.util.Compare;
import dev.Repo;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Result;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** One step the script ran, with the limit it was given. */
private typedef Step = { final seconds: Int; final name: String; }

/**
 * `tools/cloud/engine-fresh.sh`, the command of the plugin server in a cloud session, against a local repository standing for the
 * engine's public one and an `npm` stand-in whose build writes a one-line
 * server. That Claude Code starts it so is seen only in a cloud session.
 */
@:nullSafety(Strict) final class CloudEngineFreshTest extends Test {

	private static inline final SCRIPT: String = 'tools/cloud/engine-fresh.sh';
	private static inline final STATE: String = 'market/engine-state';

	/** What the server's client has written before the server runs. */
	private static inline final MESSAGE: String = 'first message';

	/** What a build of the `npm` stand-in leaves: a server that names the commit it was built from and repeats its stdin. */
	private static inline final SERVER: String = 'console.log(\'server of $$(git rev-parse HEAD)\'); process.stdin.pipe(process.stdout);';

	/** The `npm` stand-in reads its stdin, as a tool that asks something would. */
	private static inline final NPM: String =
		'cat > /dev/null; case "$$1" in ci) mkdir -p node_modules;; run) mkdir -p build; echo "$SERVER" > build/index.js;; esac';

	@:pin('guard')
	public function testOutsideTheCloudItOnlyStartsTheServer(): Void {
		TempDir.with(dir -> {
			install(dir);
			final old: String = installed(dir);
			publish(dir);
			Assert.notEquals(old, published(dir));
			for (marker in ['', 'false']) {
				final run: Result = start(dir, marker).run();
				Assert.equals(served(old), run.out);
				Assert.equals('', run.err);
			}
			Assert.equals(old, installed(dir));
			Assert.same(['workflow'], FileSystem.readDirectory(dir.file('market')));
		});
	}

	@:pin('guard')
	public function testAnEngineEqualToMasterIsOnlyNamed(): Void {
		TempDir.with(dir -> {
			install(dir);
			final old: String = installed(dir);
			final log: String = logSteps(dir);
			Assert.equals(served(old), start(dir).run().out);
			Assert.equals('fresh: $old, equal to master\n', state(dir));
			Assert.same(['git ls-remote'], [ for (step in steps(log)) step.name ]);
		});
	}

	/** The plugin's server command, as a session starts it: the first thing it runs is the code of master. */
	@:pin('guard')
	public function testTheServerOfAnOldEngineRunsTheCodeOfMaster(): Void {
		TempDir.with(dir -> {
			install(dir);
			final old: String = installed(dir);
			publish(dir);
			final master: String = published(dir);
			Assert.notEquals(old, master);
			Assert.equals(served(master), start(dir).run().out);
			Assert.stringContains('fresh: $master, refreshed from $old', state(dir));
			Assert.equals(master, installed(dir));
			Assert.same(['engine-state', 'workflow'], entries(dir));
			start(dir).run();
			Assert.equals('fresh: $master, equal to master\n', state(dir));
		});
	}

	/** The file that names this script is changed by the setup in the installed copy alone, and master has its own. */
	@:pin('guard')
	public function testTheRefreshedEngineIsStillStartedThroughTheScript(): Void {
		TempDir.with(dir -> {
			install(dir);
			publish(dir);
			start(dir).run();
			Assert.equals('ours', File.getContent(dir.file('market/workflow/.mcp.json')));
		});
	}

	/** The state names both commits and the cause, and the installed copy is untouched and serves the session. */
	@:pin('guard')
	public function testAFailedBuildStartsTheInstalledEngine(): Void {
		TempDir.with(dir -> {
			install(dir);
			final old: String = installed(dir);
			publish(dir);
			final master: String = published(dir);
			standIn(dir, 'npm', 'echo no compiler >&2; exit 1');
			staleAt(dir, old, master, 'no compiler');
		});
	}

	/** The new copy does not get into its place after the installed engine has been moved away. */
	@:pin('guard')
	public function testAFailedSwapPutsTheInstalledEngineBack(): Void {
		TempDir.with(dir -> {
			install(dir);
			final old: String = installed(dir);
			publish(dir);
			final master: String = published(dir);
			standIn(dir, 'mv', 'case "$1" in */new) echo no room >&2; exit 1;; esac; exec /bin/mv "$@"');
			staleAt(dir, old, master, 'the new build could not replace it: no room');
		});
	}

	@:pin('guard')
	public function testAnUnreachableMasterIsReported(): Void {
		TempDir.with(dir -> {
			install(dir);
			final old: String = installed(dir);
			FileSystem.rename(dir.file('live'), dir.file('gone'));
			Assert.equals(served(old), start(dir).run().out);
			Assert.stringContains('unknown: installed $old, master could not be read: ', state(dir));
		});
	}

	/** An engine cloned by another user is there, and git says why it does not read it. */
	@:pin('guard')
	public function testAnEngineGitRefusesToReadIsReportedWithTheCause(): Void {
		TempDir.with(dir -> {
			install(dir);
			final old: String = installed(dir);
			Assert.equals(served(old), start(dir).env('GIT_TEST_ASSUME_DIFFERENT_OWNER', '1').run().out);
			Assert.stringContains('unknown: the commit installed in', state(dir));
			Assert.stringContains('safe.directory', state(dir));
		});
	}

	/** Every step gets what is left of one limit, which stays under the time Claude Code gives a server to start. */
	@:pin('guard')
	public function testAllStepsShareOneLimitUnderTheStartTimeOfAServer(): Void {
		for (time in [{ given: '', most: 20 }, { given: '50000', most: 40 }]) TempDir.with(dir -> {
			install(dir);
			publish(dir);
			final log: String = logSteps(dir);
			start(dir).env('MCP_TIMEOUT', time.given).run();
			final taken: Array<Step> = steps(log);
			Assert.same(['git ls-remote', 'git clone', 'cp -a', 'npm run'], [ for (step in taken) step.name ]);
			var left: Int = time.most;
			for (step in taken) {
				Assert.isTrue(step.seconds > 0 && step.seconds <= left, '${step.name}: ${step.seconds} s of $left s');
				left = step.seconds;
			}
		});
	}

	/** `timeout 0` would be no limit at all. */
	@:pin('guard')
	public function testWithNoTimeLeftNoStepIsStarted(): Void {
		TempDir.with(dir -> {
			install(dir);
			final old: String = installed(dir);
			publish(dir);
			final log: String = logSteps(dir);
			Assert.equals(served(old), start(dir).env('MCP_TIMEOUT', '10000').run().out);
			Assert.stringContains('unknown: installed $old, master could not be read: no answer in time', state(dir));
			Assert.isFalse(FileSystem.exists(log), 'no step ran');
		});
	}

	@:pin('guard')
	public function testAChangedLockFileInstallsThePackagesAnew(): Void {
		TempDir.with(dir -> {
			install(dir);
			File.saveContent(dir.file('live/package-lock.json'), '{"next": true}\n');
			publish(dir);
			final log: String = logSteps(dir);
			start(dir).run();
			Assert.same(['git ls-remote', 'git clone', 'npm ci', 'npm run'], [ for (step in steps(log)) step.name ]);
		});
	}

	/** A setting the script cannot read costs the refresh, never the server, and an older state does not stay. */
	@:pin('guard')
	public function testABrokenRefreshLeavesNoStateAndStartsTheServer(): Void {
		TempDir.with(dir -> {
			install(dir);
			final old: String = installed(dir);
			File.saveContent(dir.file(STATE), 'fresh: of an earlier start\n');
			Assert.equals(served(old), start(dir).env('MCP_TIMEOUT', 'soon').run().out);
			Assert.isFalse(FileSystem.exists(dir.file(STATE)));
		});
	}

	/** The engine takes its parent for the session it serves, so no shell may stay between them. */
	@:pin('guard')
	public function testTheServerKeepsTheProcessTheSessionStarted(): Void {
		TempDir.with(dir -> {
			install(dir);
			File.saveContent(dir.file('market/workflow/build/index.js'), 'console.log(process.pid);\n');
			final pids: Array<String> = start(dir).under(['bash', '-c', 'echo $$$$; exec "$$@"', 'bash']).lines();
			Assert.equals(2, pids.length);
			Assert.equals(pids[0], pids[1]);
		});
	}

	/** The public repository at one commit and a built clone of it, as the setup leaves it. */
	private function install(dir: TempDir): Void {
		final origin: String = LiveGitTree.make(dir);
		cmd('git branch -q -m master').at(origin).check();
		File.saveContent('$origin/package-lock.json', '{}\n');
		File.saveContent('$origin/.mcp.json', 'of the engine');
		File.saveContent('$origin/.gitignore', 'node_modules\nbuild\n');
		LiveGitTree.commit(origin, 'files of the engine');
		FileSystem.createDirectory(dir.file('market'));
		final copy: String = dir.file('market/workflow');
		cmd('git clone -q $origin $copy').check();
		File.saveContent('$copy/.mcp.json', 'ours');
		standIn(dir, 'npm', NPM);
		for (step in ['ci', 'run']) Command.of([dir.file('bin/npm'), step]).at(copy).input('').check();
	}

	/** One more commit on the public master. */
	private function publish(dir: TempDir): Void {
		final origin: String = dir.file('live');
		File.saveContent('$origin/b.hx', 'class B {}\n');
		LiveGitTree.commit(origin, 'next');
	}

	private function installed(dir: TempDir): String {
		return head(dir.file('market/workflow'));
	}

	private function published(dir: TempDir): String {
		return head(dir.file('live'));
	}

	private function head(tree: String): String {
		return cmd('git rev-parse HEAD').at(tree).text().trim();
	}

	/** The session has the installed engine and is told so. */
	private function staleAt(dir: TempDir, old: String, master: String, cause: String): Void {
		Assert.equals(served(old), start(dir).run().out);
		Assert.stringContains('STALE: installed $old, master $master; ', state(dir));
		Assert.stringContains(cause, state(dir));
		Assert.equals(old, installed(dir));
		Assert.same(['engine-state', 'workflow'], entries(dir));
	}

	/** The whole stdout of a session's server: nothing of the refresh is in it, and the first message has arrived. */
	private function served(commit: String): String {
		return 'server of $commit\n$MESSAGE\n';
	}

	private function state(dir: TempDir): String {
		return File.getContent(dir.file(STATE));
	}

	private function entries(dir: TempDir): Array<String> {
		final names: Array<String> = FileSystem.readDirectory(dir.file('market'));
		names.sort(Compare.compareString);
		return names;
	}

	/**
	 * The script without the machine's git config: a `safe.directory` set there lifts the refusal one test asks for.
	 */
	private function start(dir: TempDir, marker: String = 'true'): Command {
		final path: String = Sys.getEnv('PATH') ?? '';
		return Command.of(['bash', '${Repo.ofScript() ?? '.'}/$SCRIPT'])
			.env('PATH', '${dir.file('bin')}:$path')
			.env('CLAUDE_CODE_REMOTE', marker)
			.env('MCP_TIMEOUT', '')
			.env('ENGINE_MARKET', dir.file('market'))
			.env('GIT_CONFIG_NOSYSTEM', '1')
			.env('GIT_CONFIG_GLOBAL', '/dev/null')
			.input('$MESSAGE\n');
	}

	/** Puts a `timeout` in place that logs the limit and the step it was given, then runs the step; answers the log. */
	private function logSteps(dir: TempDir): String {
		final log: String = dir.file('timeout.log');
		standIn(dir, 'timeout', 'echo "$$3 $$4 $$5" >> "$log"; shift 3; exec "$$@"');
		return log;
	}

	private function steps(log: String): Array<Step> {
		return [ for (line in File.getContent(log).trim().split('\n')) {
			final words: Array<String> = line.split(' ');
			{ seconds: Std.parseInt(words[0]) ?? 0, name: '${words[1]} ${words[2]}' };
		} ];
	}

	private function standIn(dir: TempDir, tool: String, body: String): Void {
		FileSystem.createDirectory(dir.file('bin'));
		final path: String = dir.file('bin/$tool');
		File.saveContent(path, '#!/bin/sh\n$body\n');
		cmd('chmod +x $path').check();
	}

}
