package anyparse.grammar.shell;

/** The lexical interior of a parenthesized substitution. Word separators are preserved as text. */
enum ShellCommandPart {

	@:lead('(')
	@:trail(')')
	@:recoverEof
	Parenthesized(items: Array<ShellCommandPart>);

	Quoted(quote: ShellQuote);
	Expanded(expansion: ShellExpansion);
	Process(process: ShellProcess);
	Escaped(text: ShellEscape);
	Text(text: ShellCommandText);

}
