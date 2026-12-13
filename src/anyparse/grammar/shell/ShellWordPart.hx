package anyparse.grammar.shell;

/** The one answer to "what are the adjacent parts of a shell word". */
enum ShellWordPart {
	Quoted(quote: ShellQuote);
	Expanded(expansion: ShellExpansion);
	Process(process: ShellProcess);
	Escaped(text: ShellEscape);
	Unquoted(text: ShellBareText);
}
