package anyparse.grammar.shell;

/**
 * Opens either form of a for loop.
 */
@:re("f(?:\\\\\\r?\\n)*o(?:\\\\\\r?\\n)*r(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellForKeyword(String) from String to String {}
