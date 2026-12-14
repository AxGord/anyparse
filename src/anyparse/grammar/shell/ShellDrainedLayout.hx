package anyparse.grammar.shell;

/** The first physical line break after horizontal layout starts the queued bodies. */
typedef ShellDrainedLayout = { final horizontal: ShellHorizontal; final lineBreak: ShellLineBreak; final rest: ShellLayout; }
