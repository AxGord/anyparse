package anyparse.grammar.shell;

/**
 * A legacy substitution carries its text up to the next quote, expansion, or closing backtick.
 */
@:re("(?:[^\"'`\\\\$<>]|[<>](?!\\()|\\\\(?![$`\\\\\\n])|\\$(?![A-Za-z0-9_@*#?$!{'(-]))+") @:rawString
abstract ShellBacktickText(String) from String to String {}
