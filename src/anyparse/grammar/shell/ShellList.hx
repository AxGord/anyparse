package anyparse.grammar.shell;

/** The one answer to "how do shell simple commands form a list of pipelines". */
@:peg @:schema(anyparse.grammar.shell.ShellWordFormat) @:spanCapture typedef ShellList = {

	final leading: ShellLayout;

	@:optional
	@:absentOnEof
	final body: Null<ShellListBody>;

	final trailing: ShellCommandLayout;

}
