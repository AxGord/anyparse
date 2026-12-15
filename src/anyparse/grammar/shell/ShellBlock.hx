package anyparse.grammar.shell;

/** The one answer to "which delimiters and list termination enclose a shell command block". */
enum ShellBlock {

	@:lead('(')
	@:trail(')')
	Subshell(body: ShellSubshell);

	Group(body: ShellGroup);

}
