package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellCaseArmEnd;

/**
 * The command list in a populated case arm and the arm's ending.
 */
typedef ShellCaseCommands = { final body: ShellControlListBody; final trailing: ShellCommandLayout; final end: ShellCaseArmEnd; }
