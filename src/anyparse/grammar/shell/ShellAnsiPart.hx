package anyparse.grammar.shell;

/** ANSI-C escapes retain their spelling for the writer. */
enum ShellAnsiPart {
	Escaped(text: ShellAnsiEscape);
	Text(text: ShellAnsiText);
}
