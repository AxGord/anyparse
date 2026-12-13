package anyparse.grammar.shell;

/** Expansions available in both an unquoted word and a double-quoted word. */
enum ShellExpansion {

	@:lead("$((")
	@:trail('))')
	@:recoverEof
	Arithmetic(items: Array<ShellCommandPart>);

	@:lead("$(")
	@:trail(')')
	@:recoverEof
	Command(items: Array<ShellCommandPart>);

	@:lead("${")
	@:trail('}')
	@:recoverEof
	BracedParameter(items: Array<ShellParameterPart>);

	@:lead('`')
	@:trail('`')
	@:recoverEof
	Backtick(items: Array<ShellBacktickPart>);

	Parameter(text: ShellSimpleParameter);

}
