package anyparse.grammar.shell;

/**
 * Conditional punctuation stays inside the expression because it cannot split the surrounding command into stages.
 */
@:re('&&|\\|\\||[()|&]|[<>](?!\\()') @:rawString abstract ShellConditionalSymbol(String) from String to String {}
