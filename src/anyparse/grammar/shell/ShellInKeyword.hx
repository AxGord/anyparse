package anyparse.grammar.shell;

/**
 * Introduces the words of a loop or the arms of a case command.
 */
@:re("i(?:\\\\\\r?\\n)*n(?=(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))") @:rawString
abstract ShellInKeyword(String) from String to String {}
