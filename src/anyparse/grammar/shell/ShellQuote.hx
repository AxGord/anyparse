package anyparse.grammar.shell;

/** Quoting forms whose interiors have distinct lexical rules. */
enum ShellQuote {

	@:lead("'")
	@:trail("'")
	@:recoverEof
	Single(items: Array<ShellSingleText>);

	@:lead('\"')
	@:trail('\"')
	@:recoverEof
	Double(items: Array<ShellDoublePart>);

	@:lead("$'")
	@:trail("'")
	@:recoverEof
	AnsiC(items: Array<ShellAnsiPart>);

}
