package dev;

/** The one answer to "which co-authors does a commit message name": every line of it, a co-author's told from the rest. */
@:peg @:schema(anyparse.grammar.markdown.MarkdownFormat) typedef CommitMessage = { final lines: Array<CommitMessageLine>; }
