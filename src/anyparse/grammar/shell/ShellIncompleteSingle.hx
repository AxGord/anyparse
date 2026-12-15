package anyparse.grammar.shell;

/** A single-quoted word whose closing quote is missing at EOF. */
typedef ShellIncompleteSingle = {

	@:tryparse
	final items: Array<ShellSingleText>;

	final end: ShellInputEnd;

}
