package anyparse.grammar.shell;

/**
 * The generated spanned reader retains incomplete delimited parts at EOF.
 */
@:build(anyparse.macro.Build.buildParser(anyparse.grammar.shell.ShellWord, { spans: true }))
@:nullSafety(Strict) class ShellWordSpanParser {}
