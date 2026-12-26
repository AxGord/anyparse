package anyparse.grammar.markdown;

/** The spaces and tabs between two parts of one line. */
@:re('[ \\t]*') @:rawString abstract MdGap(String) from String to String {}
