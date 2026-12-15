package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellForForm;

/** The one answer to "which header forms does a shell for command accept". */
typedef ShellFor = { final keyword: ShellForKeyword; final form: ShellForForm; }
