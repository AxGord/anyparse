package anyparse.grammar.markdown;

/** The one answer to "how is a parsed Markdown document written back byte for byte". */
@:build(anyparse.macro.Build.buildWriter(anyparse.grammar.markdown.MdDocument, anyparse.format.WriteOptions))
@:nullSafety(Strict) final class MarkdownWriter {}
