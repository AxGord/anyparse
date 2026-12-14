package anyparse.grammar.shell;

/**
 * A command argument can be a word or a redirection. Its position preserves interleaving.
 */
enum ShellArgumentItem {
	Redirected(redirection: ShellRedirection);
	Heredoc(declaration: ShellHeredoc);
	Word(word: ShellCommandWord);
}
