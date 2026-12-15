package anyparse.grammar.shell;

/** The one answer to "what encloses a shell loop body after its header". */
typedef ShellDoGroup = { final keyword: ShellDoKeyword; final body: ShellControlList; final close: ShellDoneKeyword; }
