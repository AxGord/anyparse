package anyparse.grammar.shell;

/** A misplaced operator and the list that follows it at the document level. */
typedef ShellListFragment = {

	final token: ShellListFragmentOperator;
	final after: ShellCommandLayout;

	@:optional
	@:absentOn('|', ';', '&&', '()')
	@:absentOnEof
	final next: Null<ShellListBody>;

	final trailing: ShellCommandLayout;

}
