package anyparse.grammar.shell;

/**
 * An assignment and a redirection can occupy the same prefix position.
 */
enum ShellPrefixItem {
	Redirected(redirection: ShellRedirection);
	Assigned(assignment: ShellAssignment);
}
