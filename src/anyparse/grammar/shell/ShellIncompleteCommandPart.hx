package anyparse.grammar.shell;

/** The last word part of an unfinished substitution can itself be unfinished. */
enum ShellIncompleteCommandPart {
	Incomplete(word: ShellIncompleteWord);
	Complete(part: ShellCommandPart);
}
