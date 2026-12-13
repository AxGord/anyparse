package anyparse.grammar.shell;

/**
 * The generated fast reader for a complete standalone shell word.
 */
@:build(anyparse.macro.Build.buildParser(anyparse.grammar.shell.ShellWord))
@:nullSafety(Strict) class ShellWordParser {}
