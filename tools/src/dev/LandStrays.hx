package dev;

import dev.Land.LandStep;
import devkit.Cmd.cmd;
import devkit.Result;
import devkit.Summary.Outcome;

/**
 * The one answer to "does main's checkout hold a file nothing tracks when a landing starts": such a file is a stray write of an
 * agent that worked in the wrong tree, so the landing stops and names it, and moves or deletes nothing. Read under the land
 * lock only: a fast-forward of another landing has its new files on disk before the index knows them.
 */
@:nullSafety(Strict) final class LandStrays {

	/** The exit of a landing that stopped at a stray file: whoever wrote it takes it away, no fix round of the branch does. */
	public static inline final EXIT: Int = 77;

	/** The step that looks for them. */
	public static final STEP: String = 'strays';

	/** Whether `check` found one. */
	public var found(default, null): Bool = false;

	private final _repo: String;

	/** The lines printed under the table, which name every stray file. */
	private final _lines: Array<String>;

	public function new(repo: String, lines: Array<String>) {
		_repo = repo;
		_lines = lines;
	}

	/** Passes when git tracks or ignores every file of the checkout; a directory nothing in which is tracked counts as one. */
	public function check(): Outcome {
		final listed: Result = cmd(
			'git -C $_repo -c core.quotepath=off ls-files --others --exclude-standard --directory --no-empty-directory'
		).run();
		if (!listed.ok) return NotRun('git did not list the untracked files: ${listed.firstError()}');
		final strays: Array<String> = listed.lines();
		if (strays.length == 0) return Passed;
		found = true;
		for (path in strays) _lines.push('stray $path');
		return Failed('${strays.length} untracked file(s) in the main checkout $_repo, first `${strays[0]}`');
	}

	/**
	 * The step of a landing that takes the lock itself (`holds`). A caller that holds the lock looks for stray files itself, or lands
	 * with them on purpose, so its landing has none.
	 */
	public function admission(holds: Bool): Array<LandStep> {
		return holds ? [{ name: STEP, step: check }] : [];
	}

	/** The exit of a landing that failed: its own when a stray file stopped it, else 1. */
	public function exit(): Int {
		return found ? EXIT : 1;
	}

}
