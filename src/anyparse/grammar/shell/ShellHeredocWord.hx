package anyparse.grammar.shell;

/** The same generated word rule supplies delimiter spelling to both list readers. */
@:scan('anyparse.grammar.shell.ShellHeredocWordParser.endAt') @:rawString abstract ShellHeredocWord(String) from String to String {}
