package anyparse.grammar.shell;

/**
 * Separates a condition from its branch body and retains the keyword spelling.
 */
@:re("t(?:\\\\\\r?\\n)*h(?:\\\\\\r?\\n)*e(?:\\\\\\r?\\n)*n(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellThenKeyword(String) from String to String {}
