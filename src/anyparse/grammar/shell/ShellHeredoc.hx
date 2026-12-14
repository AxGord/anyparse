package anyparse.grammar.shell;

/** The one answer to "where is a shell heredoc declared". */
@:defer('anyparse.grammar.shell.ShellHeredocDelimiter.project') typedef ShellHeredoc = {
	final descriptor: ShellRedirectDescriptor;
	final token: ShellHeredocOperator;
	final beforeTarget: ShellHorizontal;
	final target: ShellHeredocWord;
}
