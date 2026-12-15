package anyparse.grammar.shell;

/** The one answer to "how does a shell function definition bind a compound command body". */
typedef ShellFunction = { final header: ShellFunctionHeader; final layout: ShellCommandLayout; final body: ShellCompoundCommand; }
