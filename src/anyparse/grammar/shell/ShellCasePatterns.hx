package anyparse.grammar.shell;

/**
 * The nonempty list of alternatives before a case arm's closing parenthesis.
 */
typedef ShellCasePatterns = {

	final first: ShellSpacedWord;

	@:tryparse
	final rest: Array<ShellCasePatternLink>;

}
