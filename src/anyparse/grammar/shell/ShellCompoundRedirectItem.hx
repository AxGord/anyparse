package anyparse.grammar.shell;

/** A compound-command suffix permits ordinary redirects and deferred heredocs. */
enum ShellCompoundRedirectItem {
	Redirected(redirection: ShellRedirection);
	Heredoc(declaration: ShellHeredoc);
}
