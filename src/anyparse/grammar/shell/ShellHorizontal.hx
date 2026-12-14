package anyparse.grammar.shell;

/**
 * Horizontal layout can cross an escaped line break within a command.
 */
@:re('(?:[ \\t]+|\\\\\\r?\\n)*') @:rawString abstract ShellHorizontal(String) from String to String {}
