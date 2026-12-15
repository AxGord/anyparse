package anyparse.grammar.shell;

/** The opening arithmetic-for delimiter preserves physical continuations between its parentheses. */
@:re('\\((?:\\\\\\r?\\n)*\\(') @:rawString abstract ShellArithmeticForOpen(String) from String to String {}
