package anyparse.grammar.shell;

/** Reserved words delimit control lists only where a new command can begin. */
@:re('(?!'
	+ anyparse.grammar.shell.ShellConditionalOpen
	+ '|'
	+ anyparse.grammar.shell.ShellFunctionKeyword
	+ "|(?:[{}]|i(?:\\\\\\r?\\n)*f|t(?:\\\\\\r?\\n)*h(?:\\\\\\r?\\n)*e(?:\\\\\\r?\\n)*n|e(?:\\\\\\r?\\n)*l(?:\\\\\\r?\\n)*i(?:\\\\\\r?\\n)*f|e(?:\\\\\\r?\\n)*l(?:\\\\\\r?\\n)*s(?:\\\\\\r?\\n)*e|f(?:\\\\\\r?\\n)*i|w(?:\\\\\\r?\\n)*h(?:\\\\\\r?\\n)*i(?:\\\\\\r?\\n)*l(?:\\\\\\r?\\n)*e|u(?:\\\\\\r?\\n)*n(?:\\\\\\r?\\n)*t(?:\\\\\\r?\\n)*i(?:\\\\\\r?\\n)*l|d(?:\\\\\\r?\\n)*o|d(?:\\\\\\r?\\n)*o(?:\\\\\\r?\\n)*n(?:\\\\\\r?\\n)*e|f(?:\\\\\\r?\\n)*o(?:\\\\\\r?\\n)*r|i(?:\\\\\\r?\\n)*n|c(?:\\\\\\r?\\n)*a(?:\\\\\\r?\\n)*s(?:\\\\\\r?\\n)*e|e(?:\\\\\\r?\\n)*s(?:\\\\\\r?\\n)*a(?:\\\\\\r?\\n)*c|s(?:\\\\\\r?\\n)*e(?:\\\\\\r?\\n)*l(?:\\\\\\r?\\n)*e(?:\\\\\\r?\\n)*c(?:\\\\\\r?\\n)*t)(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))")
@:rawString abstract ShellCommandNameBoundary(String) from String to String {}
