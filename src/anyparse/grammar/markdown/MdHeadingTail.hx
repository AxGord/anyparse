package anyparse.grammar.markdown;

/** What follows the text of an ATX heading: the optional closing `#` run and the end of the line. */
@:re('[ \\t]*#*[ \\t]*' + anyparse.grammar.markdown.MdLineEnd) @:rawString abstract MdHeadingTail(String) from String to String {}
