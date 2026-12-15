package anyparse.grammar.shell;

/** The end of an unfinished input, with no closing delimiter to emit. */
@:re('(?![\\s\\S])') @:rawString abstract ShellInputEnd(String) from String to String {}
