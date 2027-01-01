package unit.dev;

import dev.CloudResult;
import dev.GateReuse;
import devkit.Command;
import devkit.Result;
import haxe.PosInfos;
import sys.FileSystem;
import sys.io.File;
import unit.dev.WorkflowStates.WorkflowState;

/** A finished slice of a cloud session: a scratch clone with a bare origin, its worktree and the logs its steps left. */
typedef CloudRun = {

	/** The clone, which is the slice's worktree too. */
	final tree: String;

	/** The commit the gate judged. */
	final tip: String;

	/** The commit the gate measured `tip` against. */
	final base: String;

	/** The text of a file of the pushed result branch, or null when origin holds none. */
	final pushed: (file: String) -> Null<String>;

	/** The names of the files the pushed branch holds. */
	final names: () -> Array<String>;

	/** Gives `check` the run of the state `cloud_result` of `slice-pipeline`, which reads the pushed branch; without an engine, a note. */
	final taken: (check: (result: Result) -> Void) -> Void;

}

/** What the steps of a slice leave behind, for the tests of a cloud result on either side of origin. */
@:nullSafety(Strict) final class CloudResultFixture {

	public static final ID: String = 'C-1';

	private static final BRANCH: String = 'refs/heads/cloud/$ID-result';
	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';

	/** Writes the record a gate of `tip` over `base` leaves into `file`. */
	public static function record(file: String, base: String, tip: Null<String>, passed: Bool, sweep: Null<String>): Void {
		GateReuse.write(file, {
			tree: tip ?? '',
			base: base,
			tip: tip,
			passed: passed,
			toolchain: '',
			node: '',
			fork: '',
			allow: [],
			rows: [],
			tests: 1,
			assertions: 1,
			impact: 1,
			sweep: sweep,
			timings: null,
			vouched: []
		});
	}

	/**
	 * Leaves the review of `tip` beside `tree` as the state `write_review` of
	 * `slice-review` files it, and answers its text: `CloudResultRouteTest`
	 * holds the two equal, so a test of the `dev` command needs no workflow engine.
	 */
	public static function review(tree: String, tip: String, verdict: String): String {
		final text: String = '${prose(verdict)}\n\n<!-- verdict $verdict -->\n<!-- reviewed-tip $tip -->\n';
		FileSystem.createDirectory('$tree-logs');
		File.saveContent('$tree-logs/${CloudResult.REVIEW}', text);
		return text;
	}

	/** Gives `body` a slice with one commit, a green gate of it, its report and no review yet. */
	public static function with(body: (run: CloudRun) -> Void, ?pos: PosInfos): Void {
		TempDir.with(scratch -> {
			final tree: String = LiveGitTree.make(scratch);
			final origin: String = scratch.file('origin.git');
			Command.of(['git', 'init', '-q', '--bare', origin]).check();
			for (words in [
				['remote', 'add', 'origin', origin],
				['config', 'user.name', 't'],
				['config', 'user.email', 't@t'],
				['checkout', '-q', '-b', 'slice']
			]) tell(tree, words);
			final base: String = git(tree, ['rev-parse', 'HEAD']);
			File.saveContent('$tree/a.hx', 'class A { var gated: Int; }\n');
			LiveGitTree.commit(tree, 'slice\n\nwhy\n\nCo-Authored-By: Claude <noreply@anthropic.com>');
			final tip: String = git(tree, ['rev-parse', 'HEAD']);
			final gate: String = GateReuse.logsOf(tree);
			FileSystem.createDirectory(gate);
			record('$gate/${GateReuse.FILE}', base, tip, true, null);
			File.saveContent('$gate/printed-table.txt', 'PASS\n');
			File.saveContent('$tree-logs/report.md', 'report\n');
			body({
				tree: tree,
				tip: tip,
				base: base,
				pushed: file -> {
					final shown: Result = Command.of(['git', 'cat-file', 'blob', '$BRANCH:$file']).at(origin).run();
					return shown.ok ? shown.out : null;
				},
				names: () -> Command.of(['git', 'ls-tree', '--name-only', BRANCH]).at(origin).lines(),
				taken: check -> WorkflowStates.with(PIPELINE, states -> {
					final reader: WorkflowState = WorkflowStates.named(states, 'cloud_result');
					final target: String = scratch.file('wt/$ID');
					FileSystem.createDirectory('$target-cloud');
					check(WorkflowStates.shell(reader).at(tree).env('SLICE', ID).env('WT', target).env('CLOUD_REVIEW', '').run());
				}, pos)
			});
		});
	}

	/** What git answers in `tree`, without the last line break. */
	public static function git(tree: String, words: Array<String>): String {
		return Command.of(['git'].concat(words)).at(tree).lines().join('\n');
	}

	/** Runs a git command in `tree` whose answer nobody needs. */
	public static function tell(tree: String, words: Array<String>): Void {
		Command.of(['git'].concat(words)).at(tree).check();
	}

	/** What a reviewer writes above the marks: its last line names a verdict, which is no mark. */
	public static function prose(verdict: String): String {
		return 'session a1\n$verdict\nNotes: none, MERGE after them';
	}

}
