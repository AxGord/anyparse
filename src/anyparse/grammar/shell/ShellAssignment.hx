package anyparse.grammar.shell;

/**
 * The binding includes the equals sign. An empty value has no word parts.
 */
typedef ShellAssignment = {

	final binding: ShellAssignmentBinding;

	@:tryparse
	final value: Array<ShellCommandWordPart>;

}
