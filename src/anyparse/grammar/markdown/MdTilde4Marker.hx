package anyparse.grammar.markdown;

/** The opening marker of a fence of exactly four tildes. */
@:re('~{4}(?!~)') @:rawString abstract MdTilde4Marker(String) from String to String {}
