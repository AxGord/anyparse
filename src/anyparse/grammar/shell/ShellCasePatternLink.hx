package anyparse.grammar.shell;

/**
 * The pipe, spacing and following pattern of a case alternative.
 */
typedef ShellCasePatternLink = {

	@:lead('|')
	final leading: ShellHorizontal;

	final next: ShellSpacedWord;

}
