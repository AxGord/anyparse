package anyparse.grammar.markdown;

/** The one answer to "how is a Markdown document read into blocks": they adjoin, and every byte belongs to one of them. */
@:peg @:schema(anyparse.grammar.markdown.MarkdownFormat) @:spanCapture typedef MdDocument = { final blocks: Array<MdBlock>; }
