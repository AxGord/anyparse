package anyparse.grammar.shell;

/**
 * A condition loop that executes its body while the condition succeeds.
 */
typedef ShellWhile = { final keyword: ShellWhileKeyword; final loop: ShellConditionLoop; }
