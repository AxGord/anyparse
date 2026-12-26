package anyparse.grammar.markdown;

/** Generated Tolerant reader: the span of every block, and of the language and the body of a fence. */
@:build(anyparse.macro.Build.buildParser(anyparse.grammar.markdown.MdDocument, { spans: true }))
@:nullSafety(Strict) class MarkdownSpanParser {}
