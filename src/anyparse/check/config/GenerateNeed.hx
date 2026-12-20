package anyparse.check.config;

/**
 * A prerequisite of a declarative `generate`: the program and arguments `run` start with no shell, and an exit status
 * other than 0 means the machine lacks `what` — the configuration is then skipped, never generated.
 */
@:peg typedef GenerateNeed = { var what: String; var run: Array<String>; }
