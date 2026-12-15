package anyparse.grammar.shell;

/** A command substitution whose closing parenthesis is missing at EOF. */
typedef ShellIncompleteCommand = {

	@:tryparse
	final items: Array<ShellIncompleteCommandPart>;

	final end: ShellInputEnd;

}
