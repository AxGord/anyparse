package dev;

import devkit.Cmd.cmd;
import devkit.Result;
import devkit.Summary.Outcome;
import sys.FileSystem;

using StringTools;

/**
 * The one answer to "where is a landing made and judged before main moves" and to "which commit does a landing stand on": a
 * detached worktree of that commit (`stand`), in which `dev land` picks, builds, commits and runs the battery. Main's checkout
 * moves only in `advance`, a fast-forward to the candidate commit, so a landing that stops anywhere before it leaves main's
 * branch, index and files as they were, never mid-pick.
 */
@:nullSafety(Strict) final class LandCandidate {

	/** The commit `stand` read, empty before its first call: the candidate's parent, and the only commit main may move from. */
	public var before(default, null): String = '';

	/** The candidate commit, or null before `made`. */
	public var commit(default, null): Null<String> = null;

	/** Whether main was fast-forwarded to the candidate. */
	public var advanced(default, null): Bool = false;

	/** The commit the battery judged, when main moved on by commits no test reads and the candidate was picked onto it; else null. */
	public var rebasedFrom(default, null): Null<String> = null;

	/** The directory of the candidate tree. */
	public final tree: String;

	/** The main checkout. */
	private final _repo: String;

	/** The revision the landing stands on, as it was given. */
	private final _onto: String;

	/** A landing of `repo` made in `tree` and standing on the revision `onto`, main's HEAD when none is given. */
	public function new(repo: String, tree: String, onto: String = 'HEAD') {
		_repo = repo;
		_onto = onto;
		this.tree = tree;
	}

	/**
	 * The commit the landing stands on, which its branch check, its base, its rows and its brief all read here. The first call
	 * reads it, so it must come after the landing holds its lock; every later one answers the same commit wherever main is.
	 */
	public function stand(): String {
		if (before == '') before = main(['rev-parse', _onto]).out.trim();
		return before;
	}

	/** A detached tree of the commit the landing stands on at `tree`, whatever an earlier run left there dropped first. */
	public function open(): Outcome {
		final onto: String = stand();
		final left: Null<String> = drop();
		if (left != null) return Failed('the tree ${tree} an earlier landing left cannot be removed: $left');
		final added: Result = main(['worktree', 'add', '--force', '--detach', tree, onto]);
		return added.ok ? Passed : Failed('no candidate tree of ${short(onto)}: ${added.firstError()}');
	}

	/** `git` in the candidate tree. */
	public function git(words: Array<String>): Result {
		return cmd('git -C $tree $words').run();
	}

	/** The candidate tree's HEAD taken as the candidate commit; answers its short name. */
	public function made(): String {
		final head: String = git(['rev-parse', 'HEAD']).out.trim();
		commit = head;
		return short(head);
	}

	/**
	 * Main's checkout fast-forwarded to the candidate commit. Refused while main is not at the commit the candidate grew from
	 * (a fast-forward from an older commit would bring back what was taken off main), unless main only moved on by commits
	 * touching `TolerantPaths` alone: the candidate is then picked onto main and `rebasedFrom` names the commit judged. Also
	 * refused by git when the move would overwrite a file changed in main's checkout; a refusal leaves main as it is.
	 */
	public function advance(note: String -> Void): Outcome {
		final candidate: Null<String> = commit;
		if (candidate == null) return Failed('no candidate commit to move main to');
		final head: String = main(['rev-parse', 'HEAD']).out.trim();
		if (head != before) {
			final stopped: Null<String> = follow(head, candidate);
			if (stopped != null) return Failed(stopped);
		}
		final landed: String = commit ?? candidate;
		final moved: Result = main(['merge', '--ff-only', '--quiet', landed]);
		if (!moved.ok) return Failed('`git merge --ff-only` refused: ${moved.firstError()} — main is as it was');
		advanced = true;
		if (rebasedFrom != null)
			note('main moved on by commits that touch only paths no test reads — the candidate was picked onto it, not judged again');
		return Passed;
	}

	/** The candidate tree removed; answers why it is left in place, or null. */
	public function drop(): Null<String> {
		if (!FileSystem.exists(tree)) return null;
		final removed: Result = main(['worktree', 'remove', '--force', tree]);
		return removed.ok ? null : removed.firstError();
	}

	/** Where main stands after the run, and the candidate a landing that did not advance made: the verdict's middle. */
	public function standing(): String {
		final candidate: Null<String> = commit;
		if (advanced && candidate != null) return 'main at ${short(candidate)}';
		final at: String = before == '' ? '' : ' at ${short(before)}';
		return candidate == null ? 'main untouched$at' : 'main untouched$at, candidate ${short(candidate)}';
	}

	/** The files under `bin/` git ignores in the candidate tree: what its build made, since a fresh tree holds none. */
	public function built(): Array<String> {
		return git(['ls-files', '--others', '--ignored', '--exclude-standard', '--', 'bin']).lines();
	}

	private function main(words: Array<String>): Result {
		return cmd('git -C $_repo $words').run();
	}

	private function short(sha: String): String {
		return main(['rev-parse', '--short', sha]).out.trim();
	}

	/**
	 * The candidate picked onto `head`, main as it moved on by commits that touch only `TolerantPaths`; answers why it is not,
	 * or null. The tree is left at the candidate it was when the pick does not apply.
	 */
	private function follow(head: String, candidate: String): Null<String> {
		final stopped: String = 'main moved since the landing began (${short(before)} is now ${short(head)}) — not advanced';
		if (!TolerantPaths.ancestor(_repo, before, head) || !TolerantPaths.onlyBetween(_repo, before, head)) return stopped;
		final onto: Result = detach(head);
		if (!onto.ok) return '$stopped: ${onto.firstError()}';
		final picked: Result = git(['cherry-pick', candidate]);
		if (!picked.ok) {
			final restored: Bool = git(['cherry-pick', '--abort']).ok && detach(candidate).ok;
			return
				'$stopped: the candidate does not apply onto it: ${picked.firstError()}${restored ? '' : ' (its tree is left mid-pick)'}';
		}
		rebasedFrom = candidate;
		commit = git(['rev-parse', 'HEAD']).out.trim();
		return null;
	}

	/** The candidate tree's HEAD moved to `rev`, quietly. */
	private function detach(rev: String): Result {
		return git(['checkout', '--quiet', '--detach', rev]);
	}

}
