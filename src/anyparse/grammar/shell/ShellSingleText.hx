package anyparse.grammar.shell;

/**
 * Everything between single quotes is literal up to the closing quote.
 */
@:re("[^']+") @:rawString abstract ShellSingleText(String) from String to String {}
