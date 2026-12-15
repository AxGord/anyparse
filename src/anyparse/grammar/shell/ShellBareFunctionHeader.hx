package anyparse.grammar.shell;

/**
 * An unprefixed definition needs an empty parameter list after its command name.
 */
typedef ShellBareFunctionHeader = {
	final boundary: ShellCommandNameBoundary;
	final name: ShellCommandWord;
	final parens: ShellFunctionParens;
}
