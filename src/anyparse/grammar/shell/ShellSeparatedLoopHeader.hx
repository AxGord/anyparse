package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellLoopHeaderSeparator;

/**
 * A loop header separator with the surrounding layout kept for writing.
 */
typedef ShellSeparatedLoopHeader = {
	final before: ShellHorizontal;
	final separator: ShellLoopHeaderSeparator;
	final after: ShellCommandLayout;
}
