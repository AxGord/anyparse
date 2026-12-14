package anyparse.grammar.shell;

/** The adjacent parts of a word in a command list. */
typedef ShellListWord = {

	final first: ShellCommandWordPart;

	@:tryparse
	final rest: Array<ShellCommandWordPart>;

}
