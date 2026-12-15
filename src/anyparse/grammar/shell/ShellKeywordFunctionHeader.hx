package anyparse.grammar.shell;

/**
 * The function keyword permits the empty parameter list to be omitted.
 */
typedef ShellKeywordFunctionHeader = {
	final keyword: ShellFunctionKeyword;
	final after: ShellHorizontal;
	final name: ShellCommandWord;
	final parens: ShellOptionalFunctionParens;
}
