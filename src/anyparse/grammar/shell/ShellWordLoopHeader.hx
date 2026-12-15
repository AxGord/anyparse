package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellLoopHeaderEnd;

/**
 * The word sources of an iteration header. An omitted word list uses the positional parameters.
 */
enum ShellWordLoopHeader {
	Explicit(words: ShellLoopWords);
	Implicit(end: ShellLoopHeaderEnd);
}
