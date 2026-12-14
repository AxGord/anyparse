package anyparse.grammar.shell;

/**
 * Line breaks and comments after a conditional operator precede its right-hand pipeline.
 */
typedef ShellConditionalLink = { final token: ShellConditionalOperator; final after: ShellCommandLayout; final next: ShellPipeline; }
