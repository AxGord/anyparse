package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellListSeparator;

/**
 * A nonempty list may end with a separator followed by layout at the document level.
 */
typedef ShellListBody = {

	final first: ShellAndOr;

	@:tryparse
	final rest: Array<ShellListLink>;

	@:optional
	@:absentOn('#', ')', '|', '&&')
	@:absentOnEof
	final end: Null<ShellListSeparator>;

}
