package unit.dev;

import anyparse.util.Compare;
import dev.LintHeap;
import dev.Parity;
import dev.Repo;
import devkit.Args.UsageError;
import devkit.Command;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * `dev.Parity`: what it reports between two outcomes of one invocation, the command list it reads from `apq --help`, and a
 * run of two stand-in engines, each side starting from a fresh copy of the fixture at the same path.
 */
@:nullSafety(Strict) final class ParityTest extends Test {

	public function testAStreamDifferenceNamesTheFirstPartingLine(): Void {
		Assert.isNull(Parity.streamDifference('stdout', 'a\nb\n', 'a\nb\n'));
		Assert.equals('stdout: line 2: base `b` / tip `c` (base 3 lines, tip 3)', Parity.streamDifference('stdout', 'a\nb\n', 'a\nc\n'));
		Assert.equals('stderr: line 2: base <end> / tip `x` (base 1 lines, tip 2)', Parity.streamDifference('stderr', 'a', 'a\nx'));
	}

	@:pin('control')
	@:killer('M-PARITY-EXIT-BLIND')
	public function testTheDifferencesNameTheExitTheStreamsAndTheFiles(): Void {
		final base: Outcome = outcome(0, 'same', ['a.hx' => 'one', 'gone.hx' => 'x']);
		Assert.same([], Parity.differences(base, outcome(0, 'same', ['a.hx' => 'one', 'gone.hx' => 'x'])));
		Assert.same([
			'exit: 0 → 1',
			'stdout: line 1: base `same` / tip `other` (base 1 lines, tip 1)',
			'files differ: a.hx',
			'only base wrote: gone.hx',
			'only tip wrote: new.hx'
		], Parity.differences(base, outcome(1, 'other', ['a.hx' => 'two', 'new.hx' => 'y'])));
	}

	public function testTheCommandsAreTheCommandsBlockOfTheHelp(): Void {
		final help: String = 'apq — x\n\nUsage: apq <command>\n\nCommands:\n  ast           Dump\n  move-member   Move\n'
			+ '  move-to-helper Move\n\nMore:\n  not-one  x\n';
		Assert.same(['ast', 'move-member', 'move-to-helper'], Parity.commandsOf(help));
	}

	public function testTwoEnginesRunFromFreshFixturesAndOnlyTheirDifferenceIsReported(): Void {
		final tree: Null<String> = Repo.ofScript();
		if (tree == null) {
			Assert.fail('the suite runs from a tree\'s bin/');
			return;
		}
		TempDir.with(dir -> {
			final base: String = engine(dir.file('base.js'), 'A');
			final tip: String = engine(dir.file('tip.js'), 'B');
			final files: Map<String, String> = ['log' => 'start\n'];
			final runs: Array<Comparison> = Parity.compare(tree, base, tip, [
				{
					name: 'same',
					argv: ['apq', 'echo', 'x'],
					stdin: 'in',
					files: files
				},
				{
					name: 'writes',
					argv: ['apq', 'write', '--lang-default', 'haxe'],
					stdin: null,
					files: files
				}
			], 2, false);
			Assert.same([], runs[0].differences, 'each side appends to a fresh log');
			Assert.equals('echo x in\n', runs[0].tip.out);
			Assert.equals('start\necho x in\n', runs[0].tip.files['log']);
			Assert.equals('write --lang-default haxe \n', runs[1].base.out, 'the shim passes the argv on');
			Assert.same(['files differ: out.txt'], runs[1].differences);
		});
	}

	public function testTheEngineArgvIsWhatTheShimPassesOn(): Void {
		Assert.same(['fmt', '--lang-default', 'haxe', 'A.hx'], Parity.engineArgv(['apq', 'fmt', '--lang-default', 'haxe', 'A.hx']));
		Assert.same(['get', 'a.json', 'x'], Parity.engineArgv(['apq', 'get', 'a.json', 'x']));
		Assert.same([], Parity.engineArgv(['apq']));
	}

	public function testAnEngineWithNoBatchEntryFailsEveryInvocationOfItsShare(): Void {
		final tree: Null<String> = Repo.ofScript();
		if (tree == null) {
			Assert.fail('the suite runs from a tree\'s bin/');
			return;
		}
		TempDir.with(dir -> {
			final stand: String = engine(dir.file('a.js'), 'A');
			final invocations: Array<Invocation> = [ for (name in ['one', 'two']) {
				name: name,
				argv: ['apq', 'echo', name],
				stdin: null,
				files: []
			} ];
			final outcomes: Array<Outcome> = TempDir.with(work -> Parity.side(tree, stand, invocations, work, 1, true));
			Assert.same([null, null], outcomes.map(outcome -> outcome.status));
			for (outcome in outcomes) Assert.stringContains('apq --batch gave no answer', outcome.failure);
		});
	}

	@:pin('control')
	@:killer('M-PARITY-ONE-PROCESS-UNASKED')
	public function testOneProcessIsChosenOnlyForAnEngineThatAnswersTheBatchEntry(): Void {
		final tree: Null<String> = Repo.ofScript();
		if (tree == null) {
			Assert.fail('the suite runs from a tree\'s bin/');
			return;
		}
		TempDir.with(dir -> {
			final base: String = engine(dir.file('base.js'), 'A');
			final tip: String = engine(dir.file('tip.js'), 'B');
			final real: String = Path.join([tree, 'bin', 'apq.js']);
			Assert.isFalse(Parity.oneProcessFor(tree, base, true), 'a stand-in engine has no batch entry');
			Assert.isTrue(Parity.oneProcessFor(tree, real, true), 'this tree\'s engine has it');
			Assert.isFalse(Parity.oneProcessFor(tree, real, false), 'per process when one process is not wanted');
			final invocations: Array<Invocation> = [ for (name in ['one', 'two', 'three']) {
				name: name,
				argv: ['apq', 'echo', name],
				stdin: 'in',
				files: ['log' => '']
			} ];
			final apart: Array<Comparison> = Parity.compare(tree, base, tip, invocations, 2, false);
			final wanted: Array<Comparison> = Parity.compare(tree, base, tip, invocations, 2, true);
			for (i => run in wanted) {
				Assert.equals(0, run.tip.status, 'answered, not failed: ${run.tip.failure}');
				Assert.equals(apart[i].tip.out, run.tip.out);
				Assert.same(apart[i].differences, run.differences);
			}
		});
	}

	@:pin('control')
	@:killer('M-PARITY-NODE-FLAGS-RESPELT')
	public function testTheNodeFlagsAreWhatTheApqShimAnswers(): Void {
		TempDir.with(dir -> {
			final tree: String = shimTree(dir.file('flags'), 'echo --max-old-space-size=7; echo --trace-gc');
			Assert.same(['--max-old-space-size=7', '--trace-gc'], Parity.nodeFlags(tree));
		});
	}

	@:pin('control')
	@:killer('M-PARITY-FIXTURE-NO-REPO')
	public function testCommitsMakeTheFixtureARepositoryWhoseHeadIsTheLastCommitAndTheFilesTheWorkingTree(): Void {
		TempDir.with(work -> {
			final first: Map<String, String> = ['a.hx' => 'zero', 'gone.hx' => 'g'];
			final second: Map<String, String> = ['a.hx' => 'one', 'gone.hx' => 'g', 'b.hx' => 'b'];
			final dir: String = Parity.fixture(work.file('repo'), ['a.hx' => 'two', 'new.hx' => 'n'], [first, second]);
			Assert.equals('one', Command.of(['git', '-C', dir, 'show', 'HEAD:a.hx']).text());
			Assert.equals('2', Command.of(['git', '-C', dir, 'rev-list', '--count', 'HEAD']).text().trim());
			final status: Array<String> = Command.of(['git', '-C', dir, 'status', '--porcelain']).text().rtrim().split('\n');
			status.sort(Compare.compareString);
			Assert.same([' D b.hx', ' D gone.hx', ' M a.hx', '?? new.hx'], status);
			// 2020-01-01T00:00:00Z in seconds: git versions differ in the zone of an ISO date in UTC, never here
			Assert.equals(
				'probe|probe@example.invalid|1577836800|1577836800',
				Command.of(['git', '-C', dir, 'log', '-1', '--format=%an|%ae|%at|%ct']).text().rtrim()
			);
			Assert.isFalse(FileSystem.exists(Path.join([Parity.fixture(work.file('plain'), ['a.hx' => 'x']), '.git'])));
		});
	}

	@:pin('control')
	@:killer('M-PARITY-SNAPSHOT-READS-REPO')
	public function testTheRepositoryOfAFixtureIsNotAFileTheInvocationWrote(): Void {
		final tree: Null<String> = Repo.ofScript();
		if (tree == null) {
			Assert.fail('the suite runs from a tree\'s bin/');
			return;
		}
		TempDir.with(dir -> {
			final invocation: Invocation = {
				name: 'writes',
				argv: ['apq', 'write'],
				stdin: null,
				files: ['a.hx' => 'two'],
				commits: [['a.hx' => 'one']]
			};
			final outcomes: Array<Outcome> = TempDir.with(work ->
				Parity.side(tree, engine(dir.file('e.js'), 'A'), [invocation], work, 1, false)
			);
			final names: Array<String> = [ for (name in outcomes[0].files.keys()) name ];
			names.sort(Compare.compareString);
			Assert.same(['a.hx', 'log', 'out.txt'], names);
		});
	}

	@:pin('control')
	@:killer('M-PARITY-COMMITS-DROPPED')
	public function testAnInvocationReadsItsCommitsAndWorksOnTheLastOneUnlessItNamesFiles(): Void {
		TempDir.with(dir -> {
			final suite: String = dir.file('suite.json');
			File.saveContent(suite, '{"files": {"s.hx": "shared"}, "invocations": [
			{"name": "bare", "argv": ["apq", "x"]},
			{"name": "committed", "argv": ["apq", "x"], "commits": [{"a.hx": "1"}, {"a.hx": "2"}]},
			{"name": "edited", "argv": ["apq", "x"], "commits": [{"a.hx": "1"}], "files": {"a.hx": "3"}}
		]}');
			final runs: Array<Invocation> = Parity.load(suite).invocations;
			Assert.same([], runs[0].commits ?? []);
			Assert.same(['s.hx' => 'shared'], runs[0].files);
			Assert.same([['a.hx' => '1'], ['a.hx' => '2']], runs[1].commits);
			Assert.same(['a.hx' => '2'], runs[1].files);
			Assert.same(['a.hx' => '3'], runs[2].files);
		});
	}

	/**
	 * The batch process runs node as a call through this tree's shim does: the shim's default when `APQ_NODE_FLAGS` is
	 * unset, no flags when it is empty, its words when it holds some.
	 */
	@:pin('control')
	@:killer('M-PARITY-NODE-FLAGS-RESPELT')
	public function testTheNodeFlagsFollowApqNodeFlagsUnsetEmptyOrSet(): Void {
		final tree: Null<String> = Repo.ofScript();
		if (tree == null) {
			Assert.fail('the suite runs from a tree\'s bin/');
			return;
		}
		final saved: Null<String> = Sys.getEnv(LintHeap.NODE_FLAGS_VAR);
		try {
			Sys.putEnv(LintHeap.NODE_FLAGS_VAR, null);
			Assert.isTrue(Parity.nodeFlags(tree).length > 0, 'unset: the shim default');
			Sys.putEnv(LintHeap.NODE_FLAGS_VAR, '');
			Assert.same([], Parity.nodeFlags(tree), 'empty: node runs with no flag');
			Sys.putEnv(LintHeap.NODE_FLAGS_VAR, '--stack-size=900  --trace-gc');
			Assert.same(['--stack-size=900', '--trace-gc'], Parity.nodeFlags(tree), 'set: its words');
		} catch (exception: Exception) {
			Sys.putEnv(LintHeap.NODE_FLAGS_VAR, saved);
			throw exception;
		}
		Sys.putEnv(LintHeap.NODE_FLAGS_VAR, saved);
	}

	/** A shim that cannot answer `--node-flags` fails the run instead of handing node no flags. */
	@:pin('control')
	@:killer('M-PARITY-NODE-FLAGS-UNCHECKED')
	public function testAShimThatCannotAnswerTheNodeFlagsFails(): Void {
		TempDir.with(dir -> {
			final bare: String = shimTree(dir.file('mute'), 'exit 2');
			Assert.raises(Parity.nodeFlags.bind(bare), Exception);
		});
	}

	/**
	 * A suite invocation that names the retired `hxq` preset is refused at load: parity runs the engine through `bin/apq` alone.
	 */
	@:pin('control')
	@:killer('M-PARITY-RETIRED-PRESET-RUN')
	public function testASuiteInvocationNamingHxqIsRefused(): Void {
		TempDir.with(dir -> {
			final suite: String = dir.file('suite.json');
			File.saveContent(suite, '{"files": {}, "invocations": [{"name": "old", "argv": ["hxq", "fmt", "A.hx"]}]}');
			Assert.raises(Parity.load.bind(suite), UsageError);
		});
	}

	/** What the engine remembers about the project is keyed by the run's own directory, so it is no file a row records. */
	@:pin('control')
	@:killer('M-PARITY-SNAPSHOT-READS-STATE')
	public function testTheEnginesOwnStateIsNotAFileTheInvocationWrote(): Void {
		final tree: Null<String> = Repo.ofScript();
		if (tree == null) {
			Assert.fail('the suite runs from a tree\'s bin/');
			return;
		}
		TempDir.with(dir -> {
			final invocation: Invocation = {
				name: 'remembers',
				argv: ['apq', 'state'],
				stdin: null,
				files: ['a.hx' => 'one']
			};
			final outcomes: Array<Outcome> = TempDir.with(work ->
				Parity.side(tree, engine(dir.file('e.js'), 'A'), [invocation], work, 1, false)
			);
			final names: Array<String> = [ for (name in outcomes[0].files.keys()) name ];
			names.sort(Compare.compareString);
			Assert.same(['a.hx', 'log'], names);
		});
	}

	/** A stand-in engine at `file`: echoes its arguments and standard input, logs them, and writes `mark` on `write`. */
	private static function engine(file: String, mark: String): String {
		File.saveContent(file, [
			// the shim downgrades `--lang-default` for an engine whose text never spells it
			'// takes --lang-default',
			"const fs = require('fs');",
			'const a = process.argv.slice(2);',
			"const input = a[0] === 'echo' ? fs.readFileSync(0, 'utf8') : '';",
			"const line = a.join(' ') + ' ' + input + '\\n';",
			"fs.appendFileSync('log', line);",
			'if (a[0] === "write") fs.writeFileSync("out.txt", "$mark");',
			"if (a[0] === 'state') { fs.mkdirSync('sub/.apq', { recursive: true }); fs.writeFileSync('sub/.apq/kept', process.cwd()); }",
			'process.stdout.write(line);'
		].join('\n'));
		return Path.normalize(file);
	}

	private static function outcome(status: Int, out: String, files: Map<String, String>): Outcome {
		return {
			status: status,
			out: out,
			err: '',
			failure: '',
			files: files
		};
	}

	/**
	 * A tree at `root` whose `bin/apq` holds the line `apqLine`.
	 */
	private static function shimTree(root: String, apqLine: String): String {
		FileSystem.createDirectory(Path.join([root, 'bin']));
		File.saveContent(Path.join([root, 'bin', 'apq']), '#!/usr/bin/env sh\n$apqLine\n');
		return root;
	}

}
