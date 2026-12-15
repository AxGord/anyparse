package anyparse.grammar.shell;

/** A pipeline stage may end on a loop keyword after a stray pipe. */
enum ShellPipeStage {
	Command(command: ShellCommand);
	DetachedLoopEnd(keyword: ShellDoneKeyword);
}
