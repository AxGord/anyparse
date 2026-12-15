package anyparse.grammar.shell;

/**
 * Closes a conditional command and retains its keyword spelling.
 */
@:re("f(?:\\\\\\r?\\n)*i(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellFiKeyword(String) from String to String {}
