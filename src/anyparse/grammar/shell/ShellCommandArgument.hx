package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellArgumentItem;

/**
 * Each argument retains the horizontal layout immediately after it.
 */
typedef ShellCommandArgument = { final item: ShellArgumentItem; final after: ShellHorizontal; }
