package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellCaseArmContents;

/**
 * One set of case patterns and the optional commands selected by those patterns.
 */
typedef ShellCaseArm = {

	final open: ShellCasePatternStart;
	final afterOpen: ShellHorizontal;

	@:trail(')')
	final patterns: ShellCasePatterns;

	final leading: ShellCommandLayout;
	final contents: ShellCaseArmContents;

}
