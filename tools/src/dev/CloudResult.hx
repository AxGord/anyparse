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
 * line 1 of `RUN` from the gate's record, the review's marks and the pipeline's record of a prose-only fix round (`ProseRound`), never
 * from the session's own reading of its run, and pushes the files as the branch `slice-pipeline` takes them from. A stop over files that
 * prove a result to land goes out only when it is asked for a second time.
 */
@:nullSafety(Strict) final class CloudResult {

	public static inline final USAGE: String =
		'usage: dev cloud-result <ID> [--wt <worktree>] [--notes <file>] [--stopped <why>] [--repo <tree>]';

	/** More bytes of probes than this stay behind: the one push of a result must not fail over them. */
	public static inline final PROBES_LIMIT: Int = 20000 * 1024;

	/** The account of the run: line 1 says whether there is a result to land. */
	public static final RUN: String = 'run.md';

	public static final REVIEW: String = 'review.md';
	public static final REPORT: String = 'report.md';

	/** The probe rows a review adds, which the land folds into their kits. */
	public static final PROBE_ROWS: String = 'probe-additions.json';

	private static inline final EXIT_REFUSED: Int = 1;

	/** The files a result takes from the slice's logs, each as what follows the worktree's path. */
	private static final LOG_FILES: Array<String> = [GateReuse.FILE, GateReuse.SWEEP, SliceGate.TABLE_FILE]
		.map(name -> '${GateReuse.LOGS_SUFFIX}/$name')
		.concat([REPORT, REVIEW, PROBE_ROWS, 'recon.md'].concat(LessonsFile.FILES).map(name -> '-logs/$name'))
		.concat(['${ProseRound.LOGS_SUFFIX}/${ProseRound.FILE}']);

	/** What no land goes without, beside the record itself. */
	private static final REQUIRED: Array<String> = [LandCloud.PATCH, REPORT, REVIEW, SliceGate.TABLE_FILE];

	/** The verdict that lets a land go on by itself. */
	private static final MERGE: String = 'MERGE';

	/** The verdict a land takes only with a fix round the pipeline let through as prose. */
	private static final FIXES: String = 'FIXES';

	/** In the slice's logs: the gated commit a stop was asked for although its files prove a result to land. */
	private static final ASKED: String = 'cloud-stop-asked.txt';

	/** The one co-author a commit of a session names: it may push no model's name. */
	private static final CO_AUTHOR: String = 'Co-Authored-By: Claude <noreply@anthropic.com>';

	/** The directory of the review's probes, which holds the files a probe row names by path. */
	private static final PROBES: String = 'review-probe';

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
		final reviewed: Null<String> = marks.tip;
		if (marks.verdict == FIXES && reviewed != null) return proseRefusal(dir, reviewed, tip);
		return if (marks.verdict != MERGE)
			'the gate is green, the review says ${marks.verdict ?? 'no verdict'}'
		else if (reviewed != tip)
			'the gate judged $tip, the review is of ${reviewed ?? 'no named commit'}'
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

	/** The branch of origin that holds the result of the line `id`. */
	public static function branchOf(id: String): String {
		return 'cloud/$id-result';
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
					'cloud-result: nothing is pushed. The files prove a READY run: the gate is green and the review lets its commit land. '
					+ 'The wait for the owner\'s look is the normal end of such a run, no reason to stop: run this again without '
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
			push(ask, FileBranch.commit(ask.repo, dir, scratch.file('index'), 'cloud result of ${ask.id}'), run);
		});
	}

	/** Copies what the slice in `tree` left into `dir`, with the patch of its commit; a git that fails there costs the patch alone. */
	private static function collect(tree: String, dir: String): Void {
		for (suffix in LOG_FILES.concat(['-logs/${CloudRound.KEPT_COUNTS}'])) {
			final file: String = '$tree$suffix';
			if (FileSystem.exists(file)) File.copy(file, Path.join([dir, Path.withoutDirectory(file)]));
		}
		collectProbes('$tree-logs', dir);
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

	/** Pushes `commit` as the result's branch, once and never by force; a push that is refused leaves the command and the account. */
	private static function push(ask: ResultAsk, commit: String, run: String): Int {
		final branch: String = branchOf(ask.id);
		final pushing: Command = cmd('git -C ${ask.repo} push -q origin $commit:refs/heads/$branch');
		final pushed: Result = FileBranch.reach(pushing);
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

	/** Why no prose-only fix round stands between the FIXES review of `reviewed` and the gated commit `tip`, or null when one does. */
	private static function proseRefusal(dir: String, reviewed: String, tip: String): Null<String> {
		final why: Null<String> = ProseRound.refusal(dir, reviewed, tip);
		return why == null ? null : 'the gate is green, the review says $FIXES: $why';
	}

	/**
	 * Copies the probes in `logs` beside the probe rows in `dir`; without rows nothing reads them. Links are left out, since one may lead
	 * out of the slice, and so is the `.git` of a repository a probe made, which git would take for a submodule.
	 */
	private static function collectProbes(logs: String, dir: String): Void {
		if (!FileSystem.exists(Path.join([dir, PROBE_ROWS])) || !FileSystem.exists(Path.join([logs, PROBES]))) return;
		final files: Array<String> = cmd('find $PROBES -name .git -prune -o -type f -print').at(logs).lines();
		final bytes: Int = files.fold((file, sum) -> sum + FileSystem.stat(Path.join([logs, file])).size, 0);
		if (bytes > PROBES_LIMIT) {
			Sys.println('$PROBES is not sent: it holds $bytes bytes, more than $PROBES_LIMIT');
			return;
		}
		for (file in files) {
			final copy: String = Path.join([dir, file]);
			FileSystem.createDirectory(Path.directory(copy));
			File.copy(Path.join([logs, file]), copy);
		}
	}

}
