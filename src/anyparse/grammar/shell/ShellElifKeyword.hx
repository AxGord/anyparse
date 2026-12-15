package anyparse.grammar.shell;

/**
 * Opens a subsequent conditional branch and retains its keyword spelling.
 */
@:re("e(?:\\\\\\r?\\n)*l(?:\\\\\\r?\\n)*i(?:\\\\\\r?\\n)*f(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellElifKeyword(String) from String to String {}
