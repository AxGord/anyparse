package anyparse.grammar.shell;

/**
 * A closing double bracket ends at a shell word boundary.
 */
@:re("\\](?:\\\\\\r?\\n)*\\](?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellConditionalClose(String) from String to String {}
