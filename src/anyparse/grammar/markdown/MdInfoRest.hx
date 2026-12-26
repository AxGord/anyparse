package anyparse.grammar.markdown;

/** What follows the language on the opening line of a fence, with the end of the line. */
@:re('[^\\r\\n]*' + anyparse.grammar.markdown.MdLineEnd) @:rawString abstract MdInfoRest(String) from String to String {}
