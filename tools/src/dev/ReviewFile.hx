package dev;

/** The one answer to "what does the review of a slice say in marks": every line of it, prose or mark. */
@:peg @:schema(anyparse.grammar.markdown.MarkdownFormat) typedef ReviewFile = { final lines: Array<ReviewLine>; }
