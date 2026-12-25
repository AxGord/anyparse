package unit.dev;

import dev.PostLand;
import devkit.Cmd.cmd;
import devkit.Lease.LeaseMode;
import devkit.LeaseHistory;
import devkit.Summary.Outcome;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/**
 * The phases of a post-land run over stand-in programs: what the whole suite leaves behind, and what a phase that was cut or
 * failed does to the rest of the run and to the commit's record.
 */
@:nullSafety(Strict) final class PostLandPhaseRunTest extends Test {

	private static inline final SHA: String = 'abc1234';

	/** The exit status of a program a SIGTERM ended, as a shell names it. */
	private static inline final TERMINATED: Int = 143;

	/** Prints the totals `dev shard` ends its tally with. */
	private static final TOTALS: String =
		'console.log("--- suite-shard: 2 classes / 3 tests / 4 assertions / 0 failures / 0 errors in 1.000s across 2 shards ---");';

	@:pin('control')
	@:killer('M-POSTLAND-GREEN-SUITE-IS-RED')
	public function testAGreenSuiteUnderALeaseLeavesItsCountsItsGrantAndItsTime(): Void {
		TempDir.with(dir -> {
			final granted: Array<Int> = [];
			final printed: String = CliFixture.captureStdout(() ->
				Assert.isTrue(suiteOf(dir, TOTALS, leaseOf(dir), granted).match(Passed))
			);
			Assert.stringContains('--- suite-shard: 2 classes', printed, 'the transcript is the log of the run');
			Assert.equals('3 4\n', File.getContent(dir.file('$SHA-suite.txt')));
			Assert.same([2], granted);
			Assert.isTrue(FileSystem.exists(dir.file(LeaseHistory.FILE)), 'a green run is a time the next lease is sized by');
		});
	}

	@:pin('control')
	@:killer('M-POSTLAND-SUITE-GRANT-UNPOOLED')
	public function testOnlyAGreenSuiteUnderALeaseIsATimeOfItsThreads(): Void {
		TempDir.with(dir -> {
			final granted: Array<Int> = [];
			Assert.isTrue(suiteOf(dir, '$TOTALS process.exit(1);', leaseOf(dir), granted).match(Failed(_)));
			Assert.same([2], granted, 'a red suite held its threads too');
			Assert.isTrue(suiteOf(dir, TOTALS, Unpooled, granted).match(Passed));
			Assert.same([2], granted, 'a suite under no lease held none of the pool');
			Assert.isFalse(FileSystem.exists(dir.file(LeaseHistory.FILE)));
		});
	}

	/** A suite that ended before its totals is explained by its error, not by the last line it happened to print. */
	@:pin('control')
	@:killer('M-POSTLAND-GREEN-SUITE-IS-RED')
	public function testASuiteThatNeverReachedItsTotalsIsExplainedByItsError(): Void {
		TempDir.with(dir -> {
			final script: String = 'console.log("2 shards planned"); console.error("Error: no build"); process.exit(1);';
			Assert.isTrue(suiteOf(dir, script, Unpooled, []).match(Failed('Error: no build')));
			Assert.isFalse(FileSystem.exists(dir.file('$SHA-suite.txt')), 'no totals, no counts');
			Assert.isTrue(suiteOf(dir, TOTALS, Unpooled, []).match(Passed));
		});
	}

	@:pin('control')
	@:killer('M-PHASE-CUT-IS-JUDGED')
	@:killer('M-POSTLAND-HXCPP-CUT-IS-RED')
	public function testAHxcppBuildIsRedOnlyWhenItFailed(): Void {
		TempDir.with(dir -> withHaxe(dir, () -> {
			final verdictOf: Int -> Outcome = status -> {
				haxeEnds(dir, status);
				return PostLand.hxcppBuild(dir.path, dir.path, Unpooled, _ -> {});
			};
			Assert.isTrue(verdictOf(0).match(Passed));
			Assert.isTrue(verdictOf(1).match(Failed(_)));
			Assert.isTrue(verdictOf(TERMINATED).match(NotRun(_)));
		}));
	}

	/** A run whose whole suite was cut goes no further, and one whose suite is red is red: neither pays for the lint. */
	@:pin('control')
	@:killer('M-POSTLAND-CUT-SUITE-GOES-ON')
	public function testARunEndsAtASuiteThatIsNotGreen(): Void {
		for (status in [1, TERMINATED]) TempDir.with(dir -> {
			final cache: String = dir.file('cache');
			final linted: String = dir.file('linted');
			final sha: String = landed(dir, '$TOTALS process.exit($status);', 'touch "$linted"; echo "[]"');
			Assert.equals(1, wholeRun(dir, sha, cache));
			Assert.isFalse(FileSystem.exists(linted), 'exited $status: the lint ran');
			Assert.same(status == 1 ? [sha] : [], PostLand.red(cache));
			Assert.same(status == 1 ? [] : [sha], PostLand.lost(cache));
		});
	}

	@:pin('control')
	@:killer('M-POSTLAND-PROBE-CUT-IS-GREEN')
	public function testTheHxcppProbeOfABuildThatWasCutSaysSoAndIsNotGreen(): Void {
		TempDir.with(dir -> withHaxe(dir, () -> {
			haxeEnds(dir, TERMINATED);
			final sha: String = commit(dir, ['src/A.hx' => 'class A {}']);
			var status: Int = 0;
			final printed: String = CliFixture.captureStdout(
				() -> status = unpooled(() -> PostLand.main(['hxcpp', sha, '--repo', dir.file('repo'), '--cache', dir.file('cache')]))
			);
			Assert.equals(1, status);
			Assert.stringContains('$sha NOT RUN', printed);
		}));
	}

	/** A green suite is followed by the lint; one cut twice leaves the commit without a verdict, named with why, and refuses no land. */
	@:pin('control')
	@:killer('M-POSTLAND-PHASE-NOT-RETRIED')
	@:killer('M-PHASE-CUT-IS-JUDGED')
	public function testARunWhoseLintIsCutTwiceLeavesNoRedRecord(): Void {
		TempDir.with(dir -> {
			final cache: String = dir.file('cache');
			final linted: String = dir.file('linted');
			final sha: String = landed(dir, TOTALS, 'case "$$*" in *--format*) echo x >> "$linted"; exit $TERMINATED;; esac');
			Assert.equals(1, wholeRun(dir, sha, cache));
			Assert.equals('x\nx\n', FileSystem.exists(linted) ? File.getContent(linted) : '', 'the lint runs twice');
			Assert.same([sha], PostLand.lost(cache));
			Assert.isNull(PostLand.refusal(cache));
			Assert.stringContains('exited $TERMINATED', PostLand.statusLines(cache).join('\n'));
		});
	}

	/** Makes the `haxe` of `withHaxe` a program that exits with `status`. */
	private static inline function haxeEnds(dir: TempDir, status: Int): Void {
		program(dir, 'haxe', 'exit $status');
	}

	/** The verdict of the whole suite of a tree whose `bin/dev.js` is `script`; the threads it reports join `granted`. */
	private static function suiteOf(dir: TempDir, script: String, mode: LeaseMode, granted: Array<Int>): Outcome {
		if (!FileSystem.exists(dir.file('bin'))) FileSystem.createDirectory(dir.file('bin'));
		File.saveContent(dir.file('bin/dev.js'), script);
		return PostLand.shardRun('/nonexistent', SHA, dir.path, dir.path, mode, threads -> granted.push(threads));
	}

	/** A pool whose `wf-run` grants at once. */
	private static function leaseOf(dir: TempDir): LeaseMode {
		return Own(program(dir, 'wf-run', 'while [ "$$1" != "--" ]; do shift; done; shift; exec "$$@"'), 4);
	}

	/** Runs `body` with the directory of `haxeEnds` first on the path. */
	private static function withHaxe(dir: TempDir, body: () -> Void): Void {
		final path: String = Sys.getEnv('PATH') ?? '';
		CliFixture.always(() -> Sys.putEnv('PATH', path), () -> {
			Sys.putEnv('PATH', '${dir.path}:$path');
			body();
		});
	}

	/** The path of an executable `name` that runs the shell text `script`. */
	private static function program(dir: TempDir, name: String, script: String): String {
		final path: String = dir.file(name);
		File.saveContent(path, '#!/bin/sh\n$script\n');
		js.node.Fs.chmodSync(path, '755');
		return path;
	}

	/** What `body` answers while the environment names no pool. */
	private static function unpooled(body: () -> Int): Int {
		final root: Null<String> = Sys.getEnv('WF_PLUGIN_ROOT');
		var status: Int = -1;
		CliFixture.always(() -> Sys.putEnv('WF_PLUGIN_ROOT', root ?? ''), () -> {
			Sys.putEnv('WF_PLUGIN_ROOT', '');
			status = body();
		});
		return status;
	}

	/** The second commit of the repository `repo` in `dir`, which adds `files`. */
	private static function commit(dir: TempDir, files: Map<String, String>): String {
		final repo: String = dir.file('repo');
		FileSystem.createDirectory(repo);
		cmd('git -C $repo init -q').run().check();
		cmd('git -C $repo -c user.email=a@b.c -c user.name=n commit -q --allow-empty -m one').run().check();
		for (name => text in files) {
			FileSystem.createDirectory(Path.directory('$repo/$name'));
			File.saveContent('$repo/$name', '$text\n');
		}
		cmd('git -C $repo add -A').run().check();
		cmd('git -C $repo -c user.email=a@b.c -c user.name=n commit -q -m two').run().check();
		return cmd('git -C $repo rev-parse HEAD').run().check().out.trim();
	}

	/** A commit whose builds do nothing, whose suite is the script `suite` and whose `bin/apq` runs the shell text `lint`. */
	private static function landed(dir: TempDir, suite: String, lint: String): String {
		return commit(dir, [
			'bin/apq-js.hxml' => '--version',
			'test-js.hxml' => '--version',
			'tools/dev.hxml' => '--version',
			'tools/bench-hxcpp.hxml' => '--version',
			'bin/dev.js' => suite,
			'bin/apq' => lint
		]);
	}

	/** The exit status of the whole post-land run of `sha`, no phase of it under a lease. */
	private static function wholeRun(dir: TempDir, sha: String, cache: String): Int {
		return unpooled(() -> PostLand.main(['run', sha, '--repo', dir.file('repo'), '--cache', cache]));
	}

}
