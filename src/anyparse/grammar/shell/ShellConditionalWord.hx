package anyparse.grammar.shell;

/**
 * Brackets inside a word remain word text once the start has been distinguished from the closing token.
 */
typedef ShellConditionalWord = { final boundary: ShellConditionalWordBoundary; final word: ShellListWord; }
