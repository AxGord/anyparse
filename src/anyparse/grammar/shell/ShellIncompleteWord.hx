package anyparse.grammar.shell;

/** An unfinished word part stores only the bytes present in the input. */
enum ShellIncompleteWord {

	@:lead("'")
	@:recoverEof("'")
	Single(body: ShellIncompleteSingle);

	@:lead('\"')
	@:recoverEof('\"')
	Double(body: ShellIncompleteDouble);

	@:lead('`')
	@:recoverEof('`')
	Backtick(body: ShellIncompleteBacktick);

	@:lead("$(")
	@:recoverEof(')')
	Command(body: ShellIncompleteCommand);

}
