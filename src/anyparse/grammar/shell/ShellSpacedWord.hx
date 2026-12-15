package anyparse.grammar.shell;

/** A shell word with its following horizontal layout, independent of command arguments and redirections. */
typedef ShellSpacedWord = { final word: ShellCommandWord; final after: ShellHorizontal; }
