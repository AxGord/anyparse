package anyparse.grammar.shell;

/**
 * The fallback body and the closing keyword of an if command.
 */
typedef ShellElse = { final keyword: ShellElseKeyword; final body: ShellControlList; final close: ShellFiKeyword; }
