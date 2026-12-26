package anyparse.grammar.markdown;

/** Everything up to the line that closes a fence of four tildes, or to the end of the document when none does. */
@:re('(?='
	+ anyparse.grammar.markdown.MdTilde4Close
	+ ')|[\\s\\S]*?(?:\\r\\n?|\\n)(?='
	+ anyparse.grammar.markdown.MdTilde4Close
	+ ')|[\\s\\S]*')
@:rawString abstract MdTilde4Text(String) from String to String {}
