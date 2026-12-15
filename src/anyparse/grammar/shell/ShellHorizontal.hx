package anyparse.grammar.shell;

/**
 * Horizontal layout can cross an escaped line break within a command.
 * Each repetition consumes one blank or continuation so a following literal cannot retry equivalent partitions.
 */
@:re('(?:[ \\t]|\\r(?!\\n)|\\\\\\r?\\n)*') @:rawString abstract ShellHorizontal(String) from String to String {}
