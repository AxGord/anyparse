package anyparse.grammar.shell;

/** Escaped backticks inside a legacy substitution are distinct from its closing delimiter. */
enum ShellBacktickPart {

	@:lead('\\`')
	@:trail('\\`')
	NestedBacktick(items: Array<ShellBacktickPart>);

	Quoted(quote: ShellQuote);
	Expanded(expansion: ShellExpansion);
	Process(process: ShellProcess);
	Escaped(text: ShellBacktickEscape);
	Text(text: ShellBacktickText);

}
