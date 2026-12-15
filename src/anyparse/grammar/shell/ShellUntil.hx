package anyparse.grammar.shell;

/**
 * A condition loop that executes its body while the condition fails.
 */
typedef ShellUntil = { final keyword: ShellUntilKeyword; final loop: ShellConditionLoop; }
