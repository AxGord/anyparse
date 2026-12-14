package anyparse.grammar.shell;

/** At a token boundary an unquoted hash starts a comment. */
typedef ShellCommandWord = { final boundary: ShellWordBoundary; final word: ShellListWord; }
