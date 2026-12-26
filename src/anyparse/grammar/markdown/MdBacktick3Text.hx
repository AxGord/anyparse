package anyparse.grammar.markdown;

/** Everything up to the line that closes a fence of three backticks, or to the end of the document when none does. */
@:re('(?='
	+ anyparse.grammar.markdown.MdBacktick3Close
	+ ')|[\\s\\S]*?(?:\\r\\n?|\\n)(?='
	+ anyparse.grammar.markdown.MdBacktick3Close
	+ ')|[\\s\\S]*')
@:rawString abstract MdBacktick3Text(String) from String to String {}
