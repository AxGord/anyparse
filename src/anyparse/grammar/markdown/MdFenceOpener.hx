package anyparse.grammar.markdown;

/** The start of a fenced code block of any length; the info string of a backtick fence holds no backtick. */
@:re(' {0,3}(?:`{3,}[^`\\r\\n]*(?:\\r\\n?|\\n|(?![\\s\\S]))|~{3,})') @:rawString abstract MdFenceOpener(String) from String to String {}
