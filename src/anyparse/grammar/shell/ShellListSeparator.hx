package anyparse.grammar.shell;

/**
 * Sequential, background, and newline separators end list entries.
 */
enum ShellListSeparator {

	@:lit(';')
	Sequential;

	Background(token: ShellBackgroundOperator);
	Newline(lineBreak: ShellLineBreak);

}
