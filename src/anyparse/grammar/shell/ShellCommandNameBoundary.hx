package anyparse.grammar.shell;

/** Standalone braces are reserved at the start of a command, before any prefixes. */
@:re('(?![{}](?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))') @:rawString
abstract ShellCommandNameBoundary(String) from String to String {}
