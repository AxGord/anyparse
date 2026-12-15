package anyparse.grammar.shell;

/** Peeks for a backtick substitution body item before the closing delimiter. */
@:re('(?!`)') @:rawString abstract ShellBacktickBodyBoundary(String) from String to String {}
