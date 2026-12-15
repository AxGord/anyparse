package anyparse.grammar.shell;

/** A double-quoted word whose closing quote is missing at EOF. */
typedef ShellIncompleteDouble = {

	@:tryparse
	final items: Array<ShellDoublePart>;

	final end: ShellInputEnd;

}
