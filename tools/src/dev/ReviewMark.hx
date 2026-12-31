package dev;

/** The rest of a mark's line after its name. */
@:peg @:schema(anyparse.grammar.markdown.MarkdownFormat) typedef ReviewMark = { final word: ReviewWord; final end: ReviewMarkEnd; }
