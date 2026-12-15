package anyparse.grammar.shell;

/**
 * Opening brackets introduce a conditional command only at a shell word boundary.
 */
@:re("\\[(?:\\\\\\r?\\n)*\\[(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellConditionalOpen(String) from String to String {}
