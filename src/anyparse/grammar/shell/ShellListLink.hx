package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellListSeparator;

/**
 * A separator and its following layout connect successive entries at list precedence.
 */
typedef ShellListLink = { final separator: ShellListSeparator; final after: ShellCommandLayout; final next: ShellAndOr; }
