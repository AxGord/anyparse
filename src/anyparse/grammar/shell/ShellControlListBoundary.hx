package anyparse.grammar.shell;

/** A case arm operator ends the command list without consuming a sequential separator. */
@:re('(?='
	+ anyparse.grammar.shell.ShellCaseTerminator
	+ ')') @:rawString abstract ShellControlListBoundary(String) from String to String {}
