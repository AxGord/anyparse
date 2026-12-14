package anyparse.grammar.shell;

/** Layout following command syntax drains pending bodies at its first physical newline. */
enum ShellCommandLayout {
	WithBreak(layout: ShellDrainedLayout);
	Inline(raw: ShellLayout);
}
