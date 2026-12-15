package anyparse.grammar.shell;

/**
 * The separators permitted between an iteration header and the body of a loop.
 */
enum ShellLoopHeaderSeparator {

	@:lit(';')
	Semicolon;

	Newline(lineBreak: ShellLineBreak);

}
