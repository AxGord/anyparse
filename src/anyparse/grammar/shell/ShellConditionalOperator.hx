package anyparse.grammar.shell;

/**
 * Both conditional operators may straddle an escaped line break.
 */
@:re('(?:&(?:\\\\\\r?\\n)*&|\\|(?:\\\\\\r?\\n)*\\|)') @:rawString abstract ShellConditionalOperator(String) from String to String {}
