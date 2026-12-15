package anyparse.grammar.shell;

/** The one answer to "how does a shell double bracket command retain its expression and closing token". */
typedef ShellConditionalCommand = {

	final open: ShellConditionalOpen;
	final leading: ShellLayout;
	final first: ShellConditionalElement;

	@:tryparse
	final rest: Array<ShellConditionalElement>;

	final close: ShellConditionalClose;

}
