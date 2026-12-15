package anyparse.grammar.shell;

/**
 * A conditional branch following the initial if branch.
 */
typedef ShellElif = { final keyword: ShellElifKeyword; final branch: ShellIfBranch; }
