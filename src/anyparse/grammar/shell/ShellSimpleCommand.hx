package anyparse.grammar.shell;

/** Assignments and redirections can precede an invocation or form a command by themselves. */
enum ShellSimpleCommand {
	Prefixed(command: ShellPrefixedCommand);
	Invoked(invocation: ShellInvocation);
}
