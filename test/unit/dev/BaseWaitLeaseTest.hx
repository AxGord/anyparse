package unit.dev;

import dev.BaseSuite;
import dev.BranchWatch;
import dev.GateReuse;
import devkit.Cmd.cmd;
import devkit.LeaseHistory;
import devkit.Summary.Outcome;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using Lambda;
using StringTools;

/** What a waiting branch left: each question it asked the pool command, the threads its rows report, and the lease history. */
private typedef Waited = { final asked: Array<String>; final threads: Array<Null<Int>>; final filed: String; }

/**
 * The lease of a slice gate's suite branch while it only waits for the base branch: a real `--rows suite` branch whose base branch
 * is announced and gets no threads, under a pool command that writes down what it is asked.
 */
@:nullSafety(Strict) final class BaseWaitLeaseTest extends Test {

	/** The id of the lease the branch runs under, as the pool hands it to a command. */
	private static inline final LEASE: String = 'lease-7';

	/** Where the pool command writes what it is asked, in the gate's logs. */
	private static inline final ASKED: String = 'asked.log';

	/** The reading the base branch is about to leave, in the gate's logs: the pool command moves it into place. */
	private static inline final READY: String = 'ready.txt';

	/** The classes the suite holds beside the two its harness names, so that every shard has work, an unleased branch's too. */
	private static final MORE: Array<String> = ['ATest', 'BTest', 'CTest', 'DTest', 'ETest'];

	/** A branch the pool leased gives back all but one thread, once its suite is done and while its base branch is pending. */
	@:pin('control')
	@:killer('M-GATE-WAIT-KEEPS-LEASE', 'M-BASE-BRANCH-WAIT-KEEPS-THREADS', 'M-GATE-ROW-THREADS-AFTER-WAIT')
	public function testAWaitingSuiteBranchHoldsOneThread(): Void {
		final left: Waited = waited([], 0, 2);
		Assert.same(['$LEASE --shrink 1 suite.log ${BaseSuite.PENDING}'], left.asked);
		Assert.same([2, 1], left.threads, 'the suite ran on the whole lease, the corpus row after the wait on what is left');
	}

	/** A branch whose base reading comes after it gave threads back passes, and its time is filed under the threads it was granted. */
	@:pin('control')
	@:killer('M-GATE-RECORD-AFTER-WAIT')
	public function testABranchThatWaitedIsFiledUnderItsGrant(): Void {
		final left: Waited = waited([], 0, 2, true);
		Assert.equals(1, left.asked.length);
		Assert.stringContains('\t2\t', left.filed);
	}

	/** A branch handed its threads by a gate that holds one lease for all its branches gives none of that lease back. */
	@:pin('control')
	@:killer('M-GATE-WAIT-SHRINKS-HELD')
	public function testABranchOfAHeldLeaseShrinksNothing(): Void {
		Assert.same([], waited(['--threads', '2'], 0, 2).asked);
	}

	/** A branch told to run one process gives threads back too: where memory is bounded, its lease holds several for that process. */
	@:pin('control')
	@:killer('M-GATE-WAIT-COUNTS-PROCESSES')
	public function testABranchOfOneProcessGivesItsThreadsBack(): Void {
		final left: Waited = waited([], 0, 1);
		Assert.same(['$LEASE --shrink 1 suite.log ${BaseSuite.PENDING}'], left.asked);
		Assert.same([1, 1], left.threads);
	}

	/** A branch the pool gave no lease has none to shrink. */
	@:pin('control')
	@:killer('M-GATE-WAIT-SHRINKS-UNLEASED')
	public function testABranchWithoutALeaseAsksNothing(): Void {
		Assert.same([], waited([], 0, null).asked);
	}

	/** A pool command that refuses to shrink changes nothing of the row. */
	@:pin('control')
	@:killer('M-LEASE-SHRINK-REFUSAL-THROWS')
	public function testARefusedShrinkChangesNoVerdict(): Void {
		final left: Waited = waited([], 1, 2);
		Assert.equals(1, left.asked.length);
		Assert.same([2, 2], left.threads);
	}

	/** A branch with no pool command waits as it is. */
	@:pin('guard')
	public function testABranchWithoutAPoolWaitsAsItIs(): Void {
		Assert.same([], waited([], null, 2).asked);
	}

	/**
	 * What a gate's `suite,corpus` branch started with `options` and told `leased` processes (no lease when null) left, its base branch
	 * announced: the pool command exits with `status`, and there is none when
	 * it is null. The base branch gets no threads to the end of the wait; with
	 * `settles` it leaves its reading as soon as the pool command is asked, and the branch runs the suite alone, as only a branch
	 * whose every row passed files its time. The suite's verdict is checked in every run.
	 */
	private static function waited(options: Array<String>, status: Null<Int>, leased: Null<Int>, settles: Bool = false): Waited {
		var asked: Array<String> = [];
		var threads: Array<Null<Int>> = [];
		var filed: String = '';
		final rows: Array<String> = ['--rows', settles ? 'suite' : 'suite,corpus'];
		final read: String -> String = file -> FileSystem.exists(file) ? File.getContent(file).trim() : '';
		TempDir.with(dir -> {
			final root: String = dir.file('plugin');
			CliFixture.withEnvironment(
				[
					'WF_PLUGIN_ROOT' => root,
					'WF_LEASE_ID' => LEASE,
					'WF_THREADS' => leased == null ? null : '$leased',
					'ANYPARSE_BLAST_CACHE' => dir.file('cache'),
					BranchWatch.IDLE_VAR => '500'
				],
				() -> SliceGateTest.suiteBranch('apq.json', rows.concat(options), (tree, logs) -> {
					moreClasses(tree);
					File.saveContent(Path.join([logs, BaseSuite.PENDING]), 'r');
					if (settles) File.saveContent(Path.join([logs, READY]), readingOfBase(tree));
					final exit: Null<Int> = status;
					if (exit != null) poolCommand(root, logs, exit);
				}, (steps, logs) -> {
					final unread: Outcome = NotRun('green, no base to compare with: the branch base got no threads for 1 s');
					Assert.same(settles ? Passed : unread, steps[0]?.outcome);
					threads = steps.map(step -> step.threads);
					asked = read(Path.join([logs, ASKED])).split('\n').filter(line -> line != '');
				})
			);
			filed = read(Path.join([dir.file('cache'), LeaseHistory.FILE]));
		});
		return { asked: asked, threads: threads, filed: filed };
	}

	/** Add `MORE` to the suite of `tree`: a file for each, and its name in the list the test runner prints. */
	private static function moreClasses(tree: String): Void {
		final folder: String = Path.join([tree, 'test/unit/more']);
		FileSystem.createDirectory(folder);
		for (name in MORE) File.saveContent(Path.join([folder, '$name.hx']), 'package unit.more;\n\nclass $name {}\n');
		final last: String = 'unit.cli.ApqDxTier5CliTest';
		final listed: String = [last].concat(MORE.map(name -> 'unit.more.$name')).join('\\n');
		File.saveContent(Path.join([tree, 'bin/test.js']), BatteryTest.GREEN_RUNNER.replace(last, listed));
	}

	/**
	 * The pool command under the plugin's `root`: it adds the lease it runs under, its arguments and which of the suite's transcript
	 * and the pending announcement stand in `logs` to `ASKED` there, settles the base branch when its reading is `READY`, and exits
	 * with `status`.
	 */
	private static function poolCommand(root: String, logs: String, status: Int): Void {
		final script: String = Path.join([root, 'scripts/wf-run']);
		FileSystem.createDirectory(Path.directory(script));
		final body: Array<String> = [
			'#!/usr/bin/env node',
			'const fs = require("fs");',
			'process.chdir("$logs");',
			'const standing = ["suite.log", "${BaseSuite.PENDING}"].filter(name => fs.existsSync(name));',
			'const words = [process.env.WF_LEASE_ID].concat(process.argv.slice(2), standing);',
			'fs.appendFileSync("$ASKED", words.join(" ") + "\\n");',
			'if (fs.existsSync("$READY")) {',
			'	fs.renameSync("$READY", "${BaseSuite.FILE}");',
			'	fs.renameSync("${BaseSuite.PENDING}", "settled");',
			'}',
			'process.exit($status);'
		];
		File.saveContent(script, body.join('\n'));
		js.node.Fs.chmodSync(script, '755');
	}

	/** The record a base branch leaves of the suite of `tree`'s base commit. */
	private static function readingOfBase(tree: String): String {
		final base: String = cmd('git rev-parse HEAD~1').at(tree).check().out;
		return BaseSuite.encode(
			BaseSuite.stampOf(base, GateReuse.forkState(), BaseSuite.runtime()), { tests: 1, assertions: 1, sweep: null }
		);
	}

}
