package anyparse.grammar.shell;

/** Writes each part of a shell word with its original spelling. */
@:build(anyparse.macro.Build.buildWriter(
	anyparse.grammar.shell.ShellWord, anyparse.format.WriteOptions,
	{ entries: [anyparse.grammar.shell.ShellWordPart, anyparse.grammar.shell.ShellDoublePart] }
))
@:nullSafety(Strict) final class ShellWordWriter {}
