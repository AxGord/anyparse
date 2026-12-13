package anyparse.grammar.shell;

/** A non-empty sequence of adjacent word parts. Whitespace belongs to the surrounding command. */
@:peg @:schema(anyparse.grammar.shell.ShellWordFormat) @:spanCapture typedef ShellWord = {

	final first: ShellWordPart;

	@:tryparse
	final rest: Array<ShellWordPart>;

}
