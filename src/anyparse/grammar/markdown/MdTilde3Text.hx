package anyparse.grammar.markdown;

/** Everything up to the line that closes a fence of three tildes, or to the end of the document when none does. */
@:re('(?='
	+ anyparse.grammar.markdown.MdTilde3Close
	+ ')|[\\s\\S]*?(?:\\r\\n?|\\n)(?='
	+ anyparse.grammar.markdown.MdTilde3Close
	+ ')|[\\s\\S]*')
@:rawString abstract MdTilde3Text(String) from String to String {}
