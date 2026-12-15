package anyparse.grammar.shell;

/** The one answer to "which delimiters and list termination enclose a shell command block". */
enum ShellBlock {

	@:lead('(')
	@:trail(')')
	Subshell(body: ShellSubshell);

	Group(body: ShellGroup);
	If(command: ShellIf);
	For(command: ShellFor);
	While(command: ShellWhile);
	Until(command: ShellUntil);
	Case(command: ShellCase);
	Select(command: ShellSelect);

}
