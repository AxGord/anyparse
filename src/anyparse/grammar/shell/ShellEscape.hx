package anyparse.grammar.shell;

/**
 * A backslash outside quotes binds the following character into the same word.
 */
@:re('\\\\(?:[\\s\\S]|$)') @:rawString abstract ShellEscape(String) from String to String {}
