package anyparse.grammar.shell;

/**
 * Words after the command name are arguments even when they have assignment spelling.
 */
typedef ShellInvocation = {

	final name: ShellCommandWord;
	final afterName: ShellHorizontal;

	@:tryparse
	final arguments: Array<ShellCommandArgument>;

}
