package anyparse.grammar.shell;

/**
 * A control list ends at a separator or at the boundary of its enclosing clause.
 */
enum ShellControlListEnd {
	AtClauseKeyword(boundary: ShellControlKeyword);
	AtCaseTerminator(boundary: ShellControlListBoundary);
	Separated(separator: ShellListSeparator);
}
