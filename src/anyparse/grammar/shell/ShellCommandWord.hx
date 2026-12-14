package anyparse.grammar.shell;

/** At a token boundary an unquoted hash starts a comment. */
@:peg @:schema(anyparse.grammar.shell.ShellWordFormat)
typedef ShellCommandWord = { final boundary: ShellWordBoundary; final word: ShellListWord; }
