package anyparse.grammar.shell;

/** An ANSI-C escape retains its full spelling, including any numeric payload. */
@:re("\\\\(?:[0-7]{1,3}|x[0-9A-Fa-f]{1,2}|u[0-9A-Fa-f]{1,4}|U[0-9A-Fa-f]{1,8}|c[\\s\\S]|[\\s\\S]|$)") @:rawString
abstract ShellAnsiEscape(String) from String to String {}
