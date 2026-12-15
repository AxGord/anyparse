package anyparse.grammar.shell;

/**
 * A condition and the command list executed when it succeeds.
 */
typedef ShellIfBranch = { final condition: ShellControlList; final thenKeyword: ShellThenKeyword; final body: ShellControlList; }
