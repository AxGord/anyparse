package anyparse.grammar.shell;

/**
 * Opens a conditional command and preserves escaped line breaks within the keyword.
 */
@:re("i(?:\\\\\\r?\\n)*f(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellIfKeyword(String) from String to String {}
