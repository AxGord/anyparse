package dev;

import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Result;
import haxe.Exception;

using StringTools;

/**
 * The one answer to "how do files that are no part of the project travel between two machines as a branch of origin": as a commit
 * without a parent that holds these files alone. The branch, the index and the worktree of the clone are never touched. The user's
 * `core.autocrlf` and attributes file are switched off, since a patch with other line ends does not apply; an attribute of the
 * clone's own `info/attributes` or of the machine's git still converts.
 */
@:nullSafety(Strict) final class FileBranch {

	/** The limit of one call to origin: a server that never answers ends it. */
	private static inline final CALL_LIMIT_MS: Int = 120000;

	/** What `git ls-remote --exit-code` ends with when origin has no such branch. */
	private static inline final EXIT_ABSENT: Int = 2;

	/** Commits the files of `dir`, and nothing of the clone `repo`; `index` is a file of its own for it. */
	public static function commit(repo: String, dir: String, index: String, message: String): String {
		final git: Command -> Command = over(repo, dir, index);
		git(cmd('git -c core.autocrlf=false -c core.attributesFile=/dev/null add -f .')).check();
		final files: String = git(cmd('git write-tree')).text().trim();
		return git(cmd('git commit-tree $files -m $message')).text().trim();
	}

	/** Writes the files of `commit`, a commit `repo` holds, into `dir`; `index` is a file of its own for it. */
	public static function unpack(repo: String, commit: String, dir: String, index: String): Void {
		final git: Command -> Command = over(repo, dir, index);
		git(cmd('git read-tree $commit')).check();
		git(cmd('git -c core.autocrlf=false -c core.attributesFile=/dev/null checkout-index --all --force')).check();
	}

	/** Runs a git command that talks to origin: it asks nobody for a password and does not wait forever. */
	public static function reach(command: Command): Result {
		return command.env('GIT_TERMINAL_PROMPT', '0').timeout(CALL_LIMIT_MS).run();
	}

	/** Whether origin holds `branch`. An origin that does not answer says neither: it throws. */
	public static function onOrigin(repo: String, branch: String): Bool {
		final asked: Result = reach(cmd('git -C $repo ls-remote --exit-code origin refs/heads/$branch'));
		if (!asked.ok && asked.status != EXIT_ABSENT) throw new Exception('origin did not answer: ${asked.firstError()}');
		return asked.ok;
	}

	/** What makes a git command read and write `dir` through `index`, with the objects of `repo`. */
	private static function over(repo: String, dir: String, index: String): Command -> Command {
		final store: String = cmd('git -C $repo rev-parse --absolute-git-dir').text().trim();
		return command -> command.at(dir).env('GIT_DIR', store).env('GIT_WORK_TREE', dir).env('GIT_INDEX_FILE', index);
	}

}
