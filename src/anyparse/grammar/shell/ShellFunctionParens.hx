package anyparse.grammar.shell;

/**
 * The empty parameter list retains horizontal layout before and between its delimiters.
 * The keyword form embeds this pattern, so it must be a literal.
 */
@:re('(?:[ \\t]|\\\\\\r?\\n)*\\((?:[ \\t]|\\\\\\r?\\n)*\\)') @:rawString abstract ShellFunctionParens(String) from String to String {}
