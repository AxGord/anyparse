package anyparse.grammar.markdown;

/** The opening marker of a fence of exactly three backticks. */
@:re('`{3}(?=[^`\\r\\n]*'
	+ anyparse.grammar.markdown.MdLineEnd
	+ ')') @:rawString abstract MdBacktick3Marker(String) from String to String {}
