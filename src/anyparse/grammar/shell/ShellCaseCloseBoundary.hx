package anyparse.grammar.shell;

/**
 * Lookahead for the closing keyword when the final arm omits an arm operator.
 */
@:re('(?=' + anyparse.grammar.shell.ShellEsacKeyword + ')') @:rawString abstract ShellCaseCloseBoundary(String) from String to String {}
