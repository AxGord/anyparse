package anyparse.grammar.shell;

/** A CRLF continuation must match before the ordinary backslash escape can consume its CR. */
enum ShellCommandWordPart {

	@:lit('\\\r\n')
	ContinuedLine;

	Incomplete(value: ShellIncompleteWord);
	Part(value: ShellWordPart);

}
