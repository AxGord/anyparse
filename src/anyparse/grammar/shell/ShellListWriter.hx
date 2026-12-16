package anyparse.grammar.shell;

/** The one answer to "how is a parsed shell list written with its original spelling". */
@:build(anyparse.macro.Build.buildWriter(
	anyparse.grammar.shell.ShellList, anyparse.format.WriteOptions,
	{ entries: [anyparse.grammar.shell.ShellListWord, anyparse.grammar.shell.ShellCommand] }
))
@:nullSafety(Strict) final class ShellListWriter {}
