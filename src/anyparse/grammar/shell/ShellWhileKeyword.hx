package anyparse.grammar.shell;

/**
 * Opens a loop whose condition must succeed to execute the body.
 */
@:re("w(?:\\\\\\r?\\n)*h(?:\\\\\\r?\\n)*i(?:\\\\\\r?\\n)*l(?:\\\\\\r?\\n)*e(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))")
@:rawString abstract ShellWhileKeyword(String) from String to String {}
