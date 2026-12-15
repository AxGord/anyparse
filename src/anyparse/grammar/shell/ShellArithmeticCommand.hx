package anyparse.grammar.shell;

/** The one answer to "how does a standalone shell arithmetic command delimit its expression". */
typedef ShellArithmeticCommand = {

	final open: ShellArithmeticForOpen;

	@:tryparse
	final expression: Array<ShellCommandPart>;

	final close: ShellArithmeticClose;

}
