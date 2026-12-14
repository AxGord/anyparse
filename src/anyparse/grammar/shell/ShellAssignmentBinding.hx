package anyparse.grammar.shell;

/**
 * The name and assignment operator occupy the start of one shell word.
 */
@:re('[A-Za-z_](?:[A-Za-z0-9_]|\\\\\\r?\\n)*(?:\\+(?:\\\\\\r?\\n)*)?=') @:rawString
abstract ShellAssignmentBinding(String) from String to String {}
