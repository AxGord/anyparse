package anyparse.grammar.markdown;

/** A line that closes a fence of three tildes: at least as many, and nothing else. */
@:re(' {0,3}~{3,}[ \\t]*(?:\\r\\n?|\\n|(?![\\s\\S]))') @:rawString abstract MdTilde3Close(String) from String to String {}
