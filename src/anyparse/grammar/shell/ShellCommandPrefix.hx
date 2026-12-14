package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellPrefixItem;

/**
 * A prefix retains its following horizontal layout before the next prefix or the command name.
 */
typedef ShellCommandPrefix = { final item: ShellPrefixItem; final after: ShellHorizontal; }
