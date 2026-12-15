package anyparse.grammar.shell;

/** A simple pipeline stage checks for reserved braces before reading any prefixes. */
typedef ShellSimpleStage = { final boundary: ShellCommandNameBoundary; final command: ShellSimpleCommand; }
