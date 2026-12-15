package anyparse.grammar.shell;

/**
 * A function header uses a bare name with parentheses or the function keyword.
 */
enum ShellFunctionHeader {
	Keyword(header: ShellKeywordFunctionHeader);
	Bare(header: ShellBareFunctionHeader);
}
