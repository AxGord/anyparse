package anyparse.grammar.markdown;

/** The end of a line, `\r\n`, `\n` or a lone `\r`, or the end of the document. */
@:re('(?:\\r\\n?|\\n|(?![\\s\\S]))') @:rawString abstract MdLineEnd(String) from String to String {}
