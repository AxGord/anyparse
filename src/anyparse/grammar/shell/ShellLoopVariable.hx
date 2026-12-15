package anyparse.grammar.shell;

/**
 * The name bound by word iteration, retaining escaped line breaks in the source spelling.
 */
@:re("[A-Za-z_](?:[A-Za-z0-9_]|\\\\\\r?\\n)*(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellLoopVariable(String) from String to String {}
