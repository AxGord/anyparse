package anyparse.grammar.shell;

/**
 * The select keyword followed by the shared word-loop header and command list.
 */
typedef ShellSelect = { final keyword: ShellSelectKeyword; final loop: ShellWordLoop; }
