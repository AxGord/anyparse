package dev;

import dev.QueueFile.QueueLine;
import devkit.Args;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/**
 * `dev cloud-claim <ID>` — the one answer to "does a claimed queue line go on from what a cloud session returned, or is it worked here
 * from the start". The queue line says that a result came back (`cloud_result`), and the directory `<worktree>-cloud`, which this
 * command makes for it, says so to every later step of `slice-pipeline`. The queue of a cloud session never holds that key
 * (`CloudTaskJson`): there only the files `dev cloud-round --take` put down are a claim.
 */
@:nullSafety(Strict) final class CloudClaim {

	public static inline final USAGE: String = 'usage: dev cloud-claim <ID> --wt <worktree> [--queue <file>] [--repo <tree>]';

	/** The line is worked here. */
	private static inline final EXIT_HERE: Int = 10;

	/** Where the logs hold a result that was made a slice of this machine; the key of the line outlives that. */
	private static final TAKEN: String = 'cloud';

	/** Where the logs keep the directories of runs that gave no result, by the time of the claim. */
	private static final UNUSED: String = 'cloud-unused';

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		final tree: Null<String> = args.option('--wt');
		final repo: String = Repo.resolve(args.option('--repo'));
		final named: String = args.option('--queue') ?? '';
		// a session that no dispatcher started has no `queue_file`, and the state then hands an empty value over
		final queue: String = named == '' ? ReconFacts.queueOf(repo) : named;
		final id: String = args.positionals(['<ID>'])[0];
		if (tree == null) throw new UsageError('--wt is missing');
		final line: Null<QueueLine> = QueueFile.find(File.getContent(queue), id);
		if (line == null) throw new Exception('$queue has no line $id');
		return returned(repo, line, tree) ? 0 : EXIT_HERE;
	}

	/** Whether `line` goes on from a result or the input of a fix round; afterwards its directory beside `tree` stands only if it does. */
	private static function returned(repo: String, line: QueueLine, tree: String): Bool {
		final dir: String = '$tree-cloud';
		final logs: String = '$tree-logs';
		if (!FileSystem.exists(dir)) {
			if (line.cloudResult == '' || FileSystem.exists(Path.join([logs, TAKEN]))) return false;
			FileSystem.createDirectory(dir);
		}
		if (line.cloudResult != '' || FileSystem.exists(Path.join([dir, LandCloud.PATCH]))) return true;
		if (FileBranch.onOrigin(repo, CloudResult.branchOf(line.id))) return true;
		FileSystem.createDirectory(logs);
		FileSystem.rename(dir, Path.join([logs, '$UNUSED-${Date.now().getTime()}']));
		return false;
	}

}
