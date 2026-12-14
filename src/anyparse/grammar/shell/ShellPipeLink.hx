package anyparse.grammar.shell;

/**
 * Line breaks and comments after a pipe are retained before its right-hand command.
 */
typedef ShellPipeLink = { final token: ShellPipeOperator; final after: ShellCommandLayout; final next: ShellSimpleCommand; }
