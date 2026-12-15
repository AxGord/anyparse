package anyparse.grammar.shell;

/**
 * The end of an if command, with an optional fallback branch.
 */
enum ShellIfTail {
	Else(clause: ShellElse);
	Fi(keyword: ShellFiKeyword);
}
