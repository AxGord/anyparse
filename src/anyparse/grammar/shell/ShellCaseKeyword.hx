package anyparse.grammar.shell;

/**
 * Opens a case command before its subject word.
 */
@:re("c(?:\\\\\\r?\\n)*a(?:\\\\\\r?\\n)*s(?:\\\\\\r?\\n)*e(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellCaseKeyword(String) from String to String {}
