package anyparse.grammar.shell;

/**
 * An ANSI-C quote keeps literal runs separate from escapes and the closing quote.
 */
@:re("[^'\\\\]+") @:rawString abstract ShellAnsiText(String) from String to String {}
