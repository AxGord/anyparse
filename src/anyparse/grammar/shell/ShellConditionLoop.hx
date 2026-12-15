package anyparse.grammar.shell;

/** The one answer to "how do while and until attach a shell condition to their do group". */
typedef ShellConditionLoop = { final condition: ShellControlList; final body: ShellDoGroup; }
