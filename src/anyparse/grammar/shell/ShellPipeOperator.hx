package anyparse.grammar.shell;

/**
 * A single pipe or a pipe followed by an ampersand joins commands within a pipeline.
 */
@:re('\\|(?:(?:\\\\\\r?\\n)*&|(?!(?:\\\\\\r?\\n)*\\|))') @:rawString abstract ShellPipeOperator(String) from String to String {}
