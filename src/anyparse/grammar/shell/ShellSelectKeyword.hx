package anyparse.grammar.shell;

/**
 * Opens a select command before its word-loop header.
 */
@:re("s(?:\\\\\\r?\\n)*e(?:\\\\\\r?\\n)*l(?:\\\\\\r?\\n)*e(?:\\\\\\r?\\n)*c(?:\\\\\\r?\\n)*t(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))")
@:rawString abstract ShellSelectKeyword(String) from String to String {}
