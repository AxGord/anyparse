package anyparse.grammar.shell;

/** Direction is part of the spelling of a process substitution. */
enum ShellProcess {

	@:lead('<(')
	@:trail(')')
	@:recoverEof
	Input(items: Array<ShellCommandPart>);

	@:lead('>(')
	@:trail(')')
	@:recoverEof
	Output(items: Array<ShellCommandPart>);

}
