package anyparse.grammar.shell;

/**
 * Opens a loop whose condition must fail to execute the body.
 */
@:re("u(?:\\\\\\r?\\n)*n(?:\\\\\\r?\\n)*t(?:\\\\\\r?\\n)*i(?:\\\\\\r?\\n)*l(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))")
@:rawString abstract ShellUntilKeyword(String) from String to String {}
