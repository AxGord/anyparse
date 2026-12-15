package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellControlListEnd;

/**
 * The nonempty sequence within a control clause, with its ending kept distinct from links.
 */
typedef ShellControlListBody = {

	final first: ShellAndOr;

	@:tryparse
	final rest: Array<ShellListLink>;

	final end: ShellControlListEnd;

}
