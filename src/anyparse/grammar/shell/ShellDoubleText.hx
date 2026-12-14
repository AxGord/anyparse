package anyparse.grammar.shell;

/**
 * Double-quoted text retains whitespace and backslashes before ordinary characters.
 */
@:re("(?:[^\"`\\\\$]|\\\\(?![$`\"\\\\\\n]|\\r\\n)|\\$(?![A-Za-z0-9_@*#?$!{(-]))+") @:rawString
abstract ShellDoubleText(String) from String to String {}
