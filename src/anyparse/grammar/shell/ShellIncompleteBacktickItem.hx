package anyparse.grammar.shell;

/** An unfinished backtick substitution stops before an unescaped closing backtick. */
typedef ShellIncompleteBacktickItem = { final boundary: ShellBacktickBodyBoundary; final part: ShellBacktickPart; }
