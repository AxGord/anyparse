package anyparse.grammar.shell;

/** A brace group ends its list with a separator before the closing reserved word. */
typedef ShellGroup = {

	@:lead('{')
	final open: ShellBraceBoundary;

	final leading: ShellCommandLayout;
	final first: ShellAndOr;

	@:tryparse
	final rest: Array<ShellListLink>;

	final end: ShellListSeparator;
	final trailing: ShellCommandLayout;

	@:lead('}')
	final close: ShellBraceBoundary;

}
