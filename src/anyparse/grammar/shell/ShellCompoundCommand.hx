package anyparse.grammar.shell;

/** Redirects apply to the entire compound command. */
typedef ShellCompoundCommand = {

	final block: ShellBlock;
	final after: ShellHorizontal;

	@:tryparse
	final redirects: Array<ShellCompoundRedirect>;

}
