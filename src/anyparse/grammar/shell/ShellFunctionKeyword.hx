package anyparse.grammar.shell;

/**
 * The function keyword is reserved at a complete word boundary.
 */
@:re("f(?:\\\\\\r?\\n)*u(?:\\\\\\r?\\n)*n(?:\\\\\\r?\\n)*c(?:\\\\\\r?\\n)*t(?:\\\\\\r?\\n)*i(?:\\\\\\r?\\n)*o(?:\\\\\\r?\\n)*n(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))")
@:rawString abstract ShellFunctionKeyword(String) from String to String {}
