package anyparse.grammar.shell;

/**
 * A double-quoted word only gives backslash special meaning before the shell's double-quote escape characters.
 */
@:re("\\\\(?:[$`\"\\\\\\n]|\\r\\n)") @:rawString abstract ShellDoubleEscape(String) from String to String {}
