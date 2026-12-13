package anyparse.grammar.shell;

/** The braced parameter interior retains operators and replacement text in source order. */
enum ShellParameterPart {
	Quoted(quote: ShellQuote);
	Expanded(expansion: ShellExpansion);
	Process(process: ShellProcess);
	Escaped(text: ShellEscape);
	Text(text: ShellParameterText);
}
