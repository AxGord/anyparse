package anyparse.grammar.shell;

/**
 * A lone ampersand ends a list entry. Conditional and redirection operators have their own rules.
 */
@:re('&(?!(?:\\\\\\r?\\n)*[&>])') @:rawString abstract ShellBackgroundOperator(String) from String to String {}
