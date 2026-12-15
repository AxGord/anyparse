package anyparse.grammar.shell;

/**
 * Conditional words retain their structure and conditional punctuation retains its spelling.
 */
enum ShellConditionalToken {
	Symbol(text: ShellConditionalSymbol);
	Word(word: ShellConditionalWord);
}
