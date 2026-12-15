package anyparse.grammar.shell;

/**
 * The closing parentheses of an arithmetic command are adjacent.
 */
@:re('\\)\\)') @:rawString abstract ShellArithmeticClose(String) from String to String {}
