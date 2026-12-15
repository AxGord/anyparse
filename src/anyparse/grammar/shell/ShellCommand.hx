package anyparse.grammar.shell;

/** A pipeline stage can be a simple command or a compound command with redirects. */
enum ShellCommand {
	Compound(command: ShellCompoundCommand);
	Function(definition: ShellFunction);
	Simple(stage: ShellSimpleStage);
}
