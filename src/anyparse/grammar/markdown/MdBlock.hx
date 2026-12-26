package anyparse.grammar.markdown;

/** The one answer to "what are the line-based blocks of a Markdown document". */
enum MdBlock {
	Blank(line: MdBlankLine);
	Heading(heading: MdHeading);
	Fence(fence: MdFence);
	LongFence(text: MdLongFence);
	Break(line: MdThematicBreak);
	Paragraph(paragraph: MdParagraph);
}
