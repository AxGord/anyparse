package anyparse.grammar.shell;

/**
 * Whitespace and comments after the pipeline bang belong to its prefix.
 */
typedef ShellPipelineNegation = { final token: ShellBangOperator; final after: ShellCommandLayout; }
