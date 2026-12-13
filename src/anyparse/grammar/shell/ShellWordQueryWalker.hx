package anyparse.grammar.shell;

/**
 * The query projection follows the shell word grammar's spanned nodes.
 */
@:build(anyparse.macro.Build.buildQueryWalker(anyparse.grammar.shell.ShellWord, anyparse.grammar.shell.ShellWordSpanParser))
@:nullSafety(Strict) class ShellWordQueryWalker {}
