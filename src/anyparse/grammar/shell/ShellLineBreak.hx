package anyparse.grammar.shell;

/**
 * The comment at the end of a command line travels with its terminating line break.
 */
@:re('(?:#[^\\n]*)?\\r?\\n') @:rawString abstract ShellLineBreak(String) from String to String {}
