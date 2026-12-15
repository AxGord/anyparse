package anyparse.grammar.shell;

/**
 * The generated query projection of the shell list grammar.
 */
@:build(anyparse.macro.Build.buildQueryWalker(anyparse.grammar.shell.ShellList, anyparse.grammar.shell.ShellListSpanParser))
@:nullSafety(Strict) class ShellListQueryWalker {}
