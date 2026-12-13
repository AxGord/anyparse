package anyparse.grammar.shell;

/**
 * A legacy substitution recognizes backslash escapes for dollar, backtick, backslash, and newline.
 */
@:re("\\\\[$`\\\\\\n]") @:rawString abstract ShellBacktickEscape(String) from String to String {}
