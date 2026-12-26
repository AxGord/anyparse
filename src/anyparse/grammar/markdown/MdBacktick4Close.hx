package anyparse.grammar.markdown;

/** A line that closes a fence of four backticks: at least as many, and nothing else. */
@:re(' {0,3}`{4,}[ \\t]*(?:\\r\\n?|\\n|(?![\\s\\S]))') @:rawString abstract MdBacktick4Close(String) from String to String {}
