package anyparse.grammar.shell;

/** Braces delimit the operand while the enclosing double quote keeps apostrophes literal. */
enum ShellDoubleParameterPart {

	DefaultParameter(parameter: ShellDoubleParameter);
	Expanded(expansion: ShellExpansion);

	@:lead('"')
	@:trail('"')
	@:recoverEof
	Double(items: Array<ShellDoublePart>);

	@:lit('\\}')
	EscapedBrace;

	Escaped(text: ShellDoubleEscape);
	Text(text: ShellDoubleParameterText);

}
