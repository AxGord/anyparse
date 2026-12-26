package anyparse.grammar.markdown;

/** The closing line of a fenced block. The body stops only before a line that closes its own fence, so the length is not asked again. */
@:re(' {0,3}(?:`{3,}|~{3,})[ \\t]*'
	+ anyparse.grammar.markdown.MdLineEnd) @:rawString abstract MdFenceClose(String) from String to String {}
