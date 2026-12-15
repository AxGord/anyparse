package anyparse.grammar.shell;

/**
 * A case arm operator followed by layout before the next arm or closing keyword.
 */
typedef ShellCaseTermination = { final token: ShellCaseTerminator; final trailing: ShellCommandLayout; }
