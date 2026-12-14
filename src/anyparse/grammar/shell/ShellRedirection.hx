package anyparse.grammar.shell;

/** The descriptor must touch a redirection operator, while the target may have intervening space. */
typedef ShellRedirection = {
	final descriptor: ShellRedirectDescriptor;
	final token: ShellRedirectOperator;
	final beforeTarget: ShellHorizontal;
	final target: ShellCommandWord;
}
