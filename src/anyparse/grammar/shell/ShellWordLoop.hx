package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellWordLoopHeader;

/** The one answer to "how do for and select bind a variable and choose their words". */
typedef ShellWordLoop = {
	final leading: ShellHorizontal;
	final variable: ShellLoopVariable;
	final header: ShellWordLoopHeader;
	final body: ShellLoopBody;
}
