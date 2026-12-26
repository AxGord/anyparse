package anyparse.grammar.markdown;

/** The opening marker of a fence of exactly three tildes. */
@:re('~{3}(?!~)') @:rawString abstract MdTilde3Marker(String) from String to String {}
