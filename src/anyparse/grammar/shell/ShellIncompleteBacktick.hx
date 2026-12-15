package anyparse.grammar.shell;

/** A legacy command substitution whose closing backtick is missing at EOF. */
typedef ShellIncompleteBacktick = {

	@:tryparse
	final items: Array<ShellIncompleteBacktickItem>;

	final end: ShellInputEnd;

}
