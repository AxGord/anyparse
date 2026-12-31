package dev;

import dev.ScrubGuard.Rule;
import devkit.Args;
import devkit.Cmd.cmd;
import devkit.Result;
import devkit.TempDir;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;

/**
 * `dev cloud-round <ID>` — the one answer to "how does what a land left of a cloud result go back to a cloud session as a fix
 * round": the machine that lands pushes the result's commit with the list of what is left (`--push`), the brief of the line names
 * the pushed commit (`part`), and the new session puts its files where the claim looks for them (`--take`). A clone that sent a
 * round holds it as the ref `refOf`. The branch is public, so nothing goes out before the private-names list has read it.
 */
@:nullSafety(Strict) final class CloudRound {

	public static inline final USAGE: String =
		'usage: dev cloud-round <ID> (--push <dir> [--private-names <file>] | --take <commit>) [--repo <tree>]';

	/** What is left to do. In the directory a claim reads it is also the mark of a round: no result holds a file of this name. */
	public static inline final FIXES: String = 'round-fixes.md';

	/** What the runs before the round cost, by the names `run.md` gives its counts. */
	public static inline final COUNTS: String = 'round-counts.md';

	/** Where `COUNTS` stands in the slice's logs once `slice-pipeline` made the worktree of the round. */
	public static inline final KEPT_COUNTS: String = 'cloud/$COUNTS';

	/** What the brief of a round says beside the brief of any line. */
	public static final TEMPLATE: String = 'tools/cloud/round.md';

	private static inline final EXIT_REFUSED: Int = 1;

	/** What `git ls-remote --exit-code` ends with when origin has no such branch. */
	private static inline final EXIT_ABSENT: Int = 2;

	private static final COMMIT_MARK: String = '{{COMMIT}}';

	/** Where `slice-pipeline` keeps the worktrees of its lines, beside the main checkout. */
	private static final WORKTREES: String = '.wt/anyparse';

	/** The whole input of a round, and all that is ever pushed of a directory. */
	private static final FILES: Array<String> = [
		LandCloud.PATCH,
		GateReuse.FILE,
		CloudResult.REPORT,
		CloudResult.REVIEW,
		FIXES,
		COUNTS
	];

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		final dir: Null<String> = args.option('--push');
		final commit: Null<String> = args.option('--take');
		final names: Null<String> = args.option('--private-names') ?? Sys.getEnv(ScrubGuard.LIST);
		final repo: String = Repo.resolve(args.option('--repo'));
		final id: String = args.positionals(['<ID>'])[0];
		final refused: Null<String> = if (dir != null && commit == null)
			push(repo, id, dir, names)
		else if (commit != null && dir == null)
			take(repo, id, commit)
		else
			throw new UsageError('one of --push and --take');
		if (refused == null) return 0;
		Sys.println('cloud-round: refused, $refused');
		return EXIT_REFUSED;
	}

	/** The branch of origin that holds the round of the line `id`. */
	public static function branchOf(id: String): String {
		return 'cloud/$id-round';
	}

	/** The ref by which a clone knows the round of the line `id` it sent. */
	public static function refOf(id: String): String {
		return 'refs/cloud-rounds/$id';
	}

	/** What the brief of the line `id` says of the round `repo` sent for it, or nothing when it sent none. */
	public static function part(repo: String, id: String): String {
		final sent: Result = cmd('git -C $repo rev-parse --quiet --verify ${refOf(id)}').run();
		return sent.ok ? '${File.getContent(Path.join([repo, TEMPLATE])).replace(COMMIT_MARK, sent.out.trim())}\n' : '';
	}

	/**
	 * Why the files of `dir` may not go out, or null: one is missing, there is no list of private names, or a file holds one. A path of
	 * a home directory counts in `FIXES` alone, which was written here; the other files came from a public branch.
	 */
	public static function refusal(dir: String, rules: Null<Array<Rule>>): Null<String> {
		final lost: Array<String> = FILES.filter(name -> !FileSystem.exists(Path.join([dir, name])));
		if (lost.length > 0) return '$dir holds no ${lost.join(', ')}';
		final fixes: String = File.getContent(Path.join([dir, FIXES]));
		if (fixes.trim() == '') return '$FIXES is empty, a round needs its list';
		if (rules == null) return 'there is no private-names list (--private-names, or ${ScrubGuard.LIST}), and the branch is public';
		final hits: Array<String> = FILES.flatMap(name -> ScrubGuard.scan(name, File.getContent(Path.join([dir, name])), rules))
			.concat(ScrubGuard.localPaths(FIXES, fixes));
		return hits.length == 0 ? null : 'the branch is public, and the input names what is private: ${hits.join(', ')}';
	}

	/**
	 * Pushes the files of `dir` as the round of the line `id` and takes the result's branch away in the same step, since no session is
	 * started while that one stands. An earlier round of the line gives way. Answers why nothing was pushed, or null.
	 */
	private static function push(repo: String, id: String, dir: String, names: Null<String>): Null<String> {
		final why: Null<String> = refusal(dir, LessonsFile.privateRules(names));
		if (why != null) return why;
		final result: String = 'refs/heads/${CloudResult.branchOf(id)}';
		final asked: Result = FileBranch.reach(cmd('git -C $repo ls-remote --exit-code origin $result'));
		if (!asked.ok && asked.status != EXIT_ABSENT) return 'origin did not answer: ${asked.firstError()}';
		final commit: String = TempDir.with(scratch -> {
			final input: String = scratch.file('round');
			FileSystem.createDirectory(input);
			for (name in FILES) File.copy(Path.join([dir, name]), Path.join([input, name]));
			return FileBranch.commit(repo, input, scratch.file('index'), 'cloud round of $id');
		});
		final changes: Array<String> = ['+$commit:refs/heads/${branchOf(id)}'].concat(asked.ok ? [':$result'] : []);
		final pushed: Result = FileBranch.reach(cmd('git -C $repo push -q --atomic origin $changes'));
		if (!pushed.ok) return 'the push failed: ${pushed.err.trim()} ${pushed.failure}';
		cmd('git -C $repo update-ref ${refOf(id)} $commit').check();
		Sys.println('pushed $commit to ${branchOf(id)}');
		return null;
	}

	/** Puts the files of the round `commit` where the claim of the line `id` looks for them; answers why it could not, or null. */
	private static function take(repo: String, id: String, commit: String): Null<String> {
		final fetched: Result = FileBranch.reach(cmd('git -C $repo fetch -q --no-tags origin refs/heads/${branchOf(id)}'));
		if (!fetched.ok) return '${branchOf(id)} was not fetched from origin: ${fetched.firstError()}';
		if (cmd('git -C $repo rev-parse FETCH_HEAD').text().trim() != commit)
			return '${branchOf(id)} of origin is another round than $commit, which the brief names';
		final dir: String = Path.join([Path.directory(ReconFacts.mainOf(repo)), WORKTREES, '$id-cloud']);
		FileSystem.createDirectory(dir);
		TempDir.with(scratch -> FileBranch.unpack(repo, commit, dir, scratch.file('index')));
		Sys.println(dir);
		return null;
	}

}
