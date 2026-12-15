package anyparse.grammar.shell;

/** The one answer to "how does a shell control clause end its nested command list". */
typedef ShellControlList = { final leading: ShellCommandLayout; final body: ShellControlListBody; final trailing: ShellCommandLayout; }
