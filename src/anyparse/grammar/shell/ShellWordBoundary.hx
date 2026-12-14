package anyparse.grammar.shell;

/**
 * A zero-width guard keeps a leading unquoted hash available to the comment rule.
 */
@:re('(?!#)') @:rawString abstract ShellWordBoundary(String) from String to String {}
