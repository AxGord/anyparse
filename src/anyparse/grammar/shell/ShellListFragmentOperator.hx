package anyparse.grammar.shell;

/** Tokens that can occur without a command in an unfinished command list. */
enum ShellListFragmentOperator {

	Conditional(token: ShellConditionalOperator);
	Pipe(token: ShellPipeOperator);
	Separator(token: ShellListSeparator);

	@:lead('(')
	@:trail(')')
	EmptySubshell(layout: ShellLayout);

}
