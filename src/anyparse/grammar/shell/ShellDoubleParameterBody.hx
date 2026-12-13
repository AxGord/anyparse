package anyparse.grammar.shell;

/** The closer is recoverable after a double-quoted value operand. */
enum ShellDoubleParameterBody {

	@:lead('{')
	@:trail('}')
	@:recoverEof
	BracedParameter(items: Array<ShellDoubleParameterPart>);

}
