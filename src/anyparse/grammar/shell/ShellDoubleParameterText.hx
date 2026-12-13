package anyparse.grammar.shell;

/** Literal operand text ends at a brace, quote, escape or nested expansion. */
@:re("(?:[^}\"`\\\\$]|\\\\(?![$`\"\\\\\\n}])|\\$(?![A-Za-z0-9_@*#?$!{(-]))+") @:rawString
abstract ShellDoubleParameterText(String) from String to String {}
