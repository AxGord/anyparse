package dev;

import dev.ReviewLine;
import devkit.Args;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.CommandFailed;
import devkit.Result;
import devkit.TempDir;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;

/** What the marks of a review say, each null when the review holds no such mark. */
typedef ReviewMarks = { final verdict: Null<String>; final tip: Null<String>; }

/** What `CloudResult` puts together: the files of a run and where they come from. */
typedef ResultAsk = {

	/** The queue line. */
	var id: String;

	/** The clone, whose origin gets the branch. */
	var repo: String;

	/** The slice's worktree, or null when the run made none. */
	var tree: Null<String>;

	/** The session's own account of the run, which goes below line 1. */
	var account: String;

	/** Why the session says there is nothing to land, or null when it leaves that to the files. */
	var stopped: Null<String>;

}

/**
 * `dev cloud-result <ID>` — the one answer to "how does a cloud run end, and who says so": it collects what the slice left, writes
 * line 1 of `RUN` from the gate's record and the review's marks, never from the session's own reading of its run, and pushes the
 * files as the branch `slice-pipeline` takes them from. A stop over files that prove a result to land goes out only when it is
 * asked for a second time.
 */
@:nullSafety(Strict) final class CloudResult {

	public static inline final USAGE: String =
		'usage: dev cloud-result <ID> [--wt <worktree>] [--notes <file>] [--stopped <why>] [--repo <tree>]';

	/** The account of the run: line 1 says whether there is a result to land. */
	public static final RUN: String = 'run.md';

	public static final REVIEW: String = 'review.md';

	private static inline final EXIT_REFUSED: Int = 1;

	/** The limit of the push: a server that never answers ends it. */
	private static inline final PUSH_LIMIT_MS: Int = 120000;

	private static final REPORT: String = 'report.md';

	/** The files a result takes from the slice's logs, each as what follows the worktree's path. */
	private static final LOG_FILES: Array<String> = [GateReuse.FILE, GateReuse.SWEEP, SliceGate.TABLE_FILE]
		.map(name -> '${GateReuse.LOGS_SUFFIX}/$name')
		.concat([REPORT, REVIEW, 'recon.md'].concat(LessonsFile.FILES).map(name -> '-logs/$name'));

	/** What no land goes without, beside the record itself. */
	private static final REQUIRED: Array<String> = [LandCloud.PATCH, REPORT, REVIEW, SliceGate.TABLE_FILE];

	/** The verdict a land asks for. */
	private static final MERGE: String = 'MERGE';

	/** In the slice's logs: the gated commit a stop was asked for although its files prove a result to land. */
	private static final ASKED: String = 'cloud-stop-asked.txt';

	/** The one co-author a commit of a session names: it may push no model's name. */
	private static final CO_AUTHOR: String = 'Co-Authored-By: Claude <noreply@anthropic.com>';

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		final tree: Null<String> = args.option('--wt');
		final notes: Null<String> = args.option('--notes');
		final stopped: Null<String> = args.option('--stopped');
		final repo: String = Repo.resolve(args.option('--repo'));
		final id: String = args.positionals(['<ID>'])[0];
		if (stopped != null && stopped.trim() == '') throw new UsageError('--stopped needs the reason');
		return give({
			id: id,
			repo: repo,
			tree: tree == null ? null : Path.removeTrailingSlashes(tree),
			account: notes == null ? '' : File.getContent(notes),
			stopped: stopped
		});
	}

	/** Why the files in `dir` are no result to land, or null when they are: what `cloud_result` of `slice-pipeline` asks of them. */
	public static function refusal(dir: String): Null<String> {
		final record: Null<GateRecord> = GateReuse.read(Path.join([dir, GateReuse.FILE]));
		if (record == null) return 'no gate of this slice ended, there is no ${GateReuse.FILE}';
		if (!record.passed) return 'the gate is red';
		final tip: String = record.tip ?? '';
		if (tip == '') return '${GateReuse.FILE} names no tip';
		final needed: Array<String> = (record.sweep ?? '') == '' ? REQUIRED : REQUIRED.concat([GateReuse.SWEEP]);
		final lost: Array<String> = needed.filter(name -> !FileSystem.exists(Path.join([dir, name])));
		if (lost.length > 0) return 'the gate is green, but there is no ${lost.join(', ')}';
		final marks: ReviewMarks = marksOf(File.getContent(Path.join([dir, REVIEW])));
		return if (marks.verdict != MERGE)
			'the gate is green, the review says ${marks.verdict ?? 'no verdict'}'
		else if (marks.tip != tip)
			'the gate judged $tip, the review is of ${marks.tip ?? 'no named commit'}'
		else
			null;
	}

	/** The marks of a review; of two of a kind the later one counts. */
	public static function marksOf(review: String): ReviewMarks {
		final lines: Array<ReviewLine> = ReviewFileParser.parse(review).lines;
		final verdicts: Array<String> = [
			for (line in lines)
				switch line {
					case Verdict(mark): mark.word;
					case _: continue;
				}
		];
		final tips: Array<String> = [
			for (line in lines)
				switch line {
					case ReviewedTip(mark): mark.word;
					case _: continue;
				}
		];
		return { verdict: verdicts.pop(), tip: tips.pop() };
	}

	private static function give(ask: ResultAsk): Int {
		return TempDir.with(scratch -> {
			final dir: String = scratch.file('result');
			FileSystem.createDirectory(dir);
			final tree: Null<String> = ask.tree;
			if (tree != null) collect(tree, dir);
			final open: Null<String> = refusal(dir);
			if (tree != null && ask.stopped != null && open == null && !askedBefore(tree, dir)) {
				Sys.stderr().writeString(
					'cloud-result: nothing is pushed. The files prove a READY run: the gate is green and the review of its commit says '
					+ '$MERGE. The wait for the owner\'s look is the normal end of such a run, no reason to stop: run this again without '
					+ '--stopped. If something else keeps the commit from the land, repeat the command with that reason.\n'
				);
				return EXIT_REFUSED;
			}
			final why: Null<String> = ask.stopped ?? open;
			final first: String = why == null ? 'RESULT: READY' : 'RESULT: STOPPED ${why.replace('\r', ' ').replace('\n', ' ').trim()}';
			final run: String = '$first\n${ask.account}';
			File.saveContent(Path.join([dir, RUN]), run);
			Sys.println(first);
			if (open != null && open != why) Sys.println('the files say: $open');
			push(ask, commit(ask, dir, scratch.file('index')), run);
		});
	}

	/** Copies what the slice in `tree` left into `dir`, with the patch of its commit; a git that fails there costs the patch alone. */
	private static function collect(tree: String, dir: String): Void {
		for (suffix in LOG_FILES) {
			final file: String = '$tree$suffix';
			if (FileSystem.exists(file)) File.copy(file, Path.join([dir, Path.withoutDirectory(file)]));
		}
		final slice: Null<String> = commitOf(tree, GateReuse.read(Path.join([dir, GateReuse.FILE])));
		if (slice == null) return;
		// made beside the result, so that a patch cut off halfway is never sent
		final patch: String = '$dir.patch';
		try {
			final sent: String = nameNoModel(tree, slice);
			cmd('git -C $tree format-patch -1 --binary --output=$patch $sent').check();
			Sys.print(cmd('git -C $tree log -1 --format=%B $sent').text());
			File.copy(patch, Path.join([dir, LandCloud.PATCH]));
		} catch (exception: CommandFailed) {
			Sys.println('the patch is not made: ${exception.message}');
		}
	}

	/**
	 * The commit `slice`, or one of the same tree and parent whose message names `CO_AUTHOR` in the place of every other co-author. The
	 * worktree is not touched, since an amend is refused in the middle of a merge.
	 */
	private static function nameNoModel(tree: String, slice: String): String {
		final lines: Array<CommitMessageLine> = CommitMessageParser.parse(cmd('git -C $tree log -1 --format=%B $slice').text()).lines;
		final authors: Array<String> = [
			for (line in lines)
				switch line {
					case CoAuthor(author): author.trim();
					case _: continue;
				}
		];
		if (authors.join('\n') == CO_AUTHOR) return slice;
		final rest: Array<String> = [
			for (line in lines)
				switch line {
					case Text(text): text;
					case _: continue;
				}
		];
		final message: String = cmd('git -C $tree interpret-trailers --no-divider --trailer $CO_AUTHOR').input(rest.join('')).text();
		return cmd('git -C $tree commit-tree $slice^{tree} -p $slice^').input(message).text().trim();
	}

	/** Whether a stop of the commit whose record `dir` holds was asked for before; it is from now on. */
	private static function askedBefore(tree: String, dir: String): Bool {
		final file: String = '$tree-logs/$ASKED';
		final tip: String = GateReuse.read(Path.join([dir, GateReuse.FILE]))?.tip ?? '';
		final before: Bool = FileSystem.exists(file) && File.getContent(file) == tip;
		File.saveContent(file, tip);
		return before;
	}

	/** Commits the files of `dir`, and nothing of the clone, as a commit without a parent; `index` is a file of its own for it. */
	private static function commit(ask: ResultAsk, dir: String, index: String): String {
		final store: String = cmd('git -C ${ask.repo} rev-parse --absolute-git-dir').text().trim();
		function here(command: Command): Command {
			return command.at(dir).env('GIT_DIR', store).env('GIT_WORK_TREE', dir).env('GIT_INDEX_FILE', index);
		}
		here(cmd('git add -f .')).check();
		final files: String = here(cmd('git write-tree')).text().trim();
		final message: String = 'cloud result of ${ask.id}';
		return here(cmd('git commit-tree $files -m $message')).text().trim();
	}

	/** Pushes `commit` as the result's branch, once and never by force; a push that is refused leaves the command and the account. */
	private static function push(ask: ResultAsk, commit: String, run: String): Int {
		final branch: String = 'cloud/${ask.id}-result';
		final pushing: Command = cmd('git -C ${ask.repo} push -q origin $commit:refs/heads/$branch');
		final pushed: Result = pushing.env('GIT_TERMINAL_PROMPT', '0').timeout(PUSH_LIMIT_MS).run();
		if (pushed.ok) {
			Sys.println('pushed to $branch');
			return 0;
		}
		Sys.println('$branch is not pushed: ${pushed.err.trim()} ${pushed.failure}\nThe command that pushes it: $pushing\n\n$RUN:\n$run');
		return EXIT_REFUSED;
	}

	/**
	 * The commit of the slice in `tree`, or null when it has none. Where the head stands on main, a rebase onto a moved main may have
	 * stopped before the slice's commit, or a land in this clone may have moved main itself: the last commit is not the slice's then.
	 */
	private static function commitOf(tree: String, record: Null<GateRecord>): Null<String> {
		return ['HEAD', 'REBASE_HEAD'].find(aheadOfMain.bind(tree)) ?? record?.tip;
	}

	/** Whether `rev` is a commit that neither main nor origin holds; a name that is no commit is none. */
	private static function aheadOfMain(tree: String, rev: String): Bool {
		final ahead: Result = cmd('git -C $tree rev-list --count $rev --not ${MainPush.BRANCH} --remotes').run();
		return ahead.ok && ahead.out.trim() != '0';
	}

}
