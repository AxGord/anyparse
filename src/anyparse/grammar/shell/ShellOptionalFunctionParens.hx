package anyparse.grammar.shell;

/** A parenthesis on the header line starts the empty argument-list token. */
@:re('(?:'
	+ anyparse.grammar.shell.ShellFunctionParens
	+ '|(?!'
	+ anyparse.grammar.shell.ShellHorizontal
	+ '\\())') @:rawString abstract ShellOptionalFunctionParens(String) from String to String {}
