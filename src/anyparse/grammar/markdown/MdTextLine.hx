package anyparse.grammar.markdown;

/** A line of a paragraph: any line that starts no other block, so that the blocks between them take every line. */
@:re('(?!'
	+ anyparse.grammar.markdown.MdBlankLine
	+ '|'
	+ anyparse.grammar.markdown.MdIndent
	+ anyparse.grammar.markdown.MdHeadingMarker
	+ '|'
	+ anyparse.grammar.markdown.MdFenceOpener
	+ '|'
	+ anyparse.grammar.markdown.MdThematicBreak
	+ ')[^\\r\\n]+'
	+ anyparse.grammar.markdown.MdLineEnd)
@:rawString abstract MdTextLine(String) from String to String {}
