package anyparse.grammar.shell;

/** A brace is reserved only when the rest of the token is empty after line continuations. */
@:re('(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))') @:rawString abstract ShellBraceBoundary(String) from String to String {}
