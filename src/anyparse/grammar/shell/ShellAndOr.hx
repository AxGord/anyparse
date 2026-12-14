package anyparse.grammar.shell;

/** Conditional operators chain whole pipelines at the same precedence. */
typedef ShellAndOr = {

	final first: ShellPipeline;

	@:tryparse
	final rest: Array<ShellConditionalLink>;

}
