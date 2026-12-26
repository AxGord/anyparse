package anyparse.grammar.markdown;

/** The opening marker of a fence of exactly four backticks. */
@:re('`{4}(?=[^`\\r\\n]*'
	+ anyparse.grammar.markdown.MdLineEnd
	+ ')') @:rawString abstract MdBacktick4Marker(String) from String to String {}
