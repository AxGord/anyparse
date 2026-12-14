package anyparse.grammar.shell;

/** Pipelines bind before lists. The standalone bang applies to the whole pipeline. */
typedef ShellPipeline = {

	final negation: ShellPipelineNegation;
	final first: ShellSimpleCommand;

	@:tryparse
	final rest: Array<ShellPipeLink>;

}
