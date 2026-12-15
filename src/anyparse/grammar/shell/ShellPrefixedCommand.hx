package anyparse.grammar.shell;

/**
 * Once a prefix is present, the invocation can be omitted.
 */
typedef ShellPrefixedCommand = {

	final first: ShellCommandPrefix;

	@:tryparse
	final prefixes: Array<ShellCommandPrefix>;

	@:optional
	@:absentOn('#', '\r', '\n', ';', '|', '&', ')')
	@:absentOnEof
	final invocation: Null<ShellInvocation>;

}
