package anyparse.grammar.shell;

/** A subshell can close as soon as its final command is complete. */
typedef ShellSubshell = { final leading: ShellCommandLayout; final body: ShellListBody; final trailing: ShellCommandLayout; }
