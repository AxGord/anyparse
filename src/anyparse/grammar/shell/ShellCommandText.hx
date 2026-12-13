package anyparse.grammar.shell;

/**
 * Substitution body text retains separators and ends before quotes, expansions, or parentheses.
 */
@:re("(?:[^()\"'`\\\\$<>]|[<>](?!\\()|\\$(?![A-Za-z0-9_@*#?$!{'(-])|\\\\(?=$))+") @:rawString
abstract ShellCommandText(String) from String to String {}
