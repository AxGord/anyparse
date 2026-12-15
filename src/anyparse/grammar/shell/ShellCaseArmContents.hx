package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellCaseArmEnd;

/**
 * An arm may execute a nested list or end immediately after its patterns.
 */
enum ShellCaseArmContents {
	Commands(commands: ShellCaseCommands);
	Empty(end: ShellCaseArmEnd);
}
