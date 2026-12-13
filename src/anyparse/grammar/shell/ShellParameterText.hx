package anyparse.grammar.shell;

/**
 * Braced parameter text retains the operator and its operands up to an expansion, quote, or closing brace.
 */
@:re("(?:[^}\"'`\\\\$<>]|[<>](?!\\()|\\$(?![A-Za-z0-9_@*#?$!{'(-])|\\\\(?=$))+") @:rawString
abstract ShellParameterText(String) from String to String {}
