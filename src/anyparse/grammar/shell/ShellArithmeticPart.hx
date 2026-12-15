package anyparse.grammar.shell;

/**
 * Nested parentheses and expansions own their internal delimiters within an arithmetic clause.
 */
enum ShellArithmeticPart {

	@:lead('(')
	@:trail(')')
	Parenthesized(items: Array<ShellCommandPart>);

	Quoted(quote: ShellQuote);
	Expanded(expansion: ShellExpansion);
	Escaped(text: ShellEscape);
	Text(text: ShellArithmeticText);

}
