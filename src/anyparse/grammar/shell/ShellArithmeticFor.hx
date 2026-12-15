package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellArithmeticPart;
import anyparse.grammar.shell.ShellLoopBody;
import anyparse.grammar.shell.ShellLoopHeaderEnd;

/** The one answer to "how does arithmetic for separate its initializer, condition and update". */
typedef ShellArithmeticFor = {

	final leading: ShellHorizontal;
	final open: ShellArithmeticForOpen;

	@:trail(';')
	@:tryparse
	final initializer: Array<ShellArithmeticPart>;

	@:trail(';')
	@:tryparse
	final condition: Array<ShellArithmeticPart>;

	@:trail('))')
	@:tryparse
	final update: Array<ShellArithmeticPart>;

	final end: ShellLoopHeaderEnd;
	final body: ShellLoopBody;

}
