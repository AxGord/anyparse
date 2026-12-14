package anyparse.grammar.shell;

/** The operator keeps continuations so the declaration can be written verbatim. */
@:re('<(?:\\\\\\r?\\n)*<(?:(?:\\\\\\r?\\n)*-|(?!(?:\\\\\\r?\\n)*<))') @:rawString
abstract ShellHeredocOperator(String) from String to String {}
