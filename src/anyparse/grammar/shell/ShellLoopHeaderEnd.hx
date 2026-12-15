package anyparse.grammar.shell;

/**
 * Spacing and any separator before a loop body.
 */
enum ShellLoopHeaderEnd {
	Separated(layout: ShellSeparatedLoopHeader);
	Unseparated(layout: ShellCommandLayout);
}
