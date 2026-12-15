package anyparse.grammar.shell;

/**
 * Opens the command list of a loop body.
 */
@:re("d(?:\\\\\\r?\\n)*o(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellDoKeyword(String) from String to String {}
