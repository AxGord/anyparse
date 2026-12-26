package anyparse.grammar.markdown;

/** A line that closes a fence of three backticks: at least as many, and nothing else. */
@:re(' {0,3}`{3,}[ \\t]*(?:\\r\\n?|\\n|(?![\\s\\S]))') @:rawString abstract MdBacktick3Close(String) from String to String {}
