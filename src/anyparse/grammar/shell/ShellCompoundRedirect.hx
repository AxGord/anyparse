package anyparse.grammar.shell;

/** A redirect retains its following layout before another redirect or a list operator. */
typedef ShellCompoundRedirect = { final item: ShellCompoundRedirectItem; final after: ShellHorizontal; }
