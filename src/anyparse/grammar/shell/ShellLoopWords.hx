package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellLoopHeaderSeparator;

/**
 * An explicit word list, including an empty list when no words follow the in keyword.
 */
typedef ShellLoopWords = {

	final beforeIn: ShellCommandLayout;
	final keyword: ShellInKeyword;
	final afterIn: ShellHorizontal;

	@:tryparse
	final words: Array<ShellSpacedWord>;

	final end: ShellLoopHeaderSeparator;
	final trailing: ShellCommandLayout;

}
