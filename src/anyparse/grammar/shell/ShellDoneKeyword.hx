package anyparse.grammar.shell;

/**
 * Closes the command list of a loop body.
 */
@:re("d(?:\\\\\\r?\\n)*o(?:\\\\\\r?\\n)*n(?:\\\\\\r?\\n)*e(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellDoneKeyword(String) from String to String {}
