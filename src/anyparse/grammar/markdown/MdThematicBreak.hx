package anyparse.grammar.markdown;

/** A line of three or more `-`, `*` or `_` of one kind, blanks allowed between them. */
@:re(' {0,3}(?:-[ \\t]*-[ \\t]*-[- \\t]*|\\*[ \\t]*\\*[ \\t]*\\*[* \\t]*|_[ \\t]*_[ \\t]*_[_ \\t]*)(?:\\r\\n?|\\n|(?![\\s\\S]))')
@:rawString abstract MdThematicBreak(String) from String to String {}
