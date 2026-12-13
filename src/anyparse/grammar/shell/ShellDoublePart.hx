package anyparse.grammar.shell;

/** A double-quoted interior enables expansions and a restricted set of backslash escapes. */
enum ShellDoublePart {
	DefaultParameter(parameter: ShellDoubleParameter);
	Expanded(expansion: ShellExpansion);
	Escaped(text: ShellDoubleEscape);
	Text(text: ShellDoubleText);
}
