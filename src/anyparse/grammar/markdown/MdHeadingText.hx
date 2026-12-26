package anyparse.grammar.markdown;

/** The text of an ATX heading, without the closing `#` run and the blanks around it; empty when the line holds no more than that run. */
@:re('(?=#+[ \\t]*'
	+ anyparse.grammar.markdown.MdLineEnd
	+ ')|[^\\r\\n]*?(?=(?:[ \\t]+#+)?[ \\t]*'
	+ anyparse.grammar.markdown.MdLineEnd
	+ ')')
@:rawString abstract MdHeadingText(String) from String to String {}
