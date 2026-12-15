package anyparse.grammar.shell;

/**
 * The layout following a conditional token is retained in expression order.
 */
typedef ShellConditionalElement = { final token: ShellConditionalToken; final after: ShellLayout; }
