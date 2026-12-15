package anyparse.grammar.shell;

/**
 * A word or arithmetic iteration can enclose its body with do and done or with braces.
 */
enum ShellLoopBody {
	Do(body: ShellDoGroup);
	Braced(body: ShellGroup);
}
