package anyparse.grammar.shell;

/** The closing token can follow a word, while brackets inside a word belong to the word. */
@:re('(?!'
	+ anyparse.grammar.shell.ShellConditionalClose
	+ ')') @:rawString abstract ShellConditionalWordBoundary(String) from String to String {}
