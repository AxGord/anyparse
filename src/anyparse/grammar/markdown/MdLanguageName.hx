package anyparse.grammar.markdown;

/** The first word of an info string; empty when the fence names no language. */
@:re('[^ \\t\\r\\n]*') @:rawString abstract MdLanguageName(String) from String to String {}
