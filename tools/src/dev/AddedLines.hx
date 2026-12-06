package dev;

import devkit.Cmd.cmd;

using StringTools;

/** One line a diff adds: the file it lands in, its 1-based line there, and its text. */
typedef AddedLine = { final path: String; final line: Int; final text: String; }

/**
 * The lines a range of commits adds, each placed at its file and line on the new side. The diff is read with no path
 * prefix and non-ASCII names unquoted, so the `+++` header is the path itself; a `+` line counts as added only inside a
 * hunk, whatever its text starts with.
 */
@:nullSafety(Strict) final class AddedLines {

	/** A hunk header; its group 1 is the first line the hunk covers on the new side. */
	private static final HUNK: EReg = ~/^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@/;

	/** The lines `base..tip` adds in the repository at `root`, file by file in diff order. */
	public static function ofRange(base: String, tip: String, root: String): Array<AddedLine> {
		return parse(cmd('git -c core.quotePath=false diff --no-color --no-ext-diff --no-prefix -U0 $base $tip').at(root).text());
	}

	/**
	 * The added lines of a `--no-prefix -U0` unified `diff`. Outside a hunk the only `+` line is a file's `+++` header; a
	 * deleted file (`+++ /dev/null`) has no `+` line in its hunk.
	 */
	public static function parse(diff: String): Array<AddedLine> {
		final added: Array<AddedLine> = [];
		var path: String = '';
		var inHunk: Bool = false;
		var next: Int = 0;
		for (line in diff.split('\n')) {
			if (line.startsWith('diff ')) {
				inHunk = false;
			} else if (!inHunk && line.startsWith('+++ ')) {
				path = unquote(line.substr('+++ '.length));
			} else if (HUNK.match(line)) {
				inHunk = true;
				next = Std.parseInt(HUNK.matched(1)) ?? 0;
			} else if (line.startsWith('+')) {
				added.push({ path: path, line: next, text: line.substr(1) });
				next++;
			}
		}
		return added;
	}

	/**
	 * A header path as git spells it: a name holding a space ends in a tab, and one git still quotes (a quote, a backslash)
	 * is in double quotes, each backslash keeping the character after it.
	 */
	private static function unquote(spelled: String): String {
		final name: String = spelled.endsWith('\t') ? spelled.substr(0, spelled.length - 1) : spelled;
		if (!name.startsWith('"')) return name;
		final out: StringBuf = new StringBuf();
		var at: Int = 1;
		while (at < name.length - 1) {
			if (name.charAt(at) == '\\') at++;
			out.add(name.charAt(at));
			at++;
		}
		return out.toString();
	}

}
