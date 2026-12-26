package anyparse.grammar.markdown;

/** Everything up to the line that closes a fence of four backticks, or to the end of the document when none does. */
@:re('(?='
	+ anyparse.grammar.markdown.MdBacktick4Close
	+ ')|[\\s\\S]*?(?:\\r\\n?|\\n)(?='
	+ anyparse.grammar.markdown.MdBacktick4Close
	+ ')|[\\s\\S]*')
@:rawString abstract MdBacktick4Text(String) from String to String {}
