package dev;

/** A line of a commit message: a co-author it names, or any other. */
@:peg @:schema(anyparse.grammar.markdown.MarkdownFormat) enum CommitMessageLine {
	CoAuthor(line: CommitCoAuthor);
	Text(line: WholeLine);
}
