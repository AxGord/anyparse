package anyparse.grammar.shell;

/**
 * A bang negates the pipeline when followed by a token boundary. Empty spelling records its absence.
 */
@:re('(?:!(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$)))?') @:rawString
abstract ShellBangOperator(String) from String to String {}
