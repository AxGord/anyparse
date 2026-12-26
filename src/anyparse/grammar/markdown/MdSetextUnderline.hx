package anyparse.grammar.markdown;

/**
 * The unbroken run of three or more `-` right under a paragraph, which underlines it and is no thematic break; empty when
 * there is none. A shorter run opens no block, so it stays a text line of the paragraph.
 */
@:re('(?: {0,3}-{3,}[ \\t]*(?:\\r\\n?|\\n|(?![\\s\\S])))?') @:rawString abstract MdSetextUnderline(String) from String to String {}
