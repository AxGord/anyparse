package anyparse.grammar.shell;

/**
 * Closes a case command after its arms.
 */
@:re("e(?:\\\\\\r?\\n)*s(?:\\\\\\r?\\n)*a(?:\\\\\\r?\\n)*c(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellEsacKeyword(String) from String to String {}
