package anyparse.grammar.markdown;

/** A line of nothing but spaces and tabs; the last one may lack its line break, and then it is not empty. */
@:re('[ \\t]*(?:\\r\\n?|\\n)|[ \\t]+(?![\\s\\S])') @:rawString abstract MdBlankLine(String) from String to String {}
