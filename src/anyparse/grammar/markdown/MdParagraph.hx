package anyparse.grammar.markdown;

/** A run of text lines kept as written. It also holds what the grammar does not type: lists, quotes, tables, HTML, setext headings. */
@:peg @:spanCapture typedef MdParagraph = {

	final first: MdTextLine;

	@:tryparse
	final rest: Array<MdTextLine>;

	final underline: MdSetextUnderline;

}
