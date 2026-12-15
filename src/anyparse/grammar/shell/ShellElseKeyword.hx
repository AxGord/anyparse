package anyparse.grammar.shell;

/**
 * Opens the fallback branch and retains its keyword spelling.
 */
@:re("e(?:\\\\\\r?\\n)*l(?:\\\\\\r?\\n)*s(?:\\\\\\r?\\n)*e(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellElseKeyword(String) from String to String {}
