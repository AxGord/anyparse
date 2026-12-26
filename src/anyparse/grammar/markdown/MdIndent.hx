package anyparse.grammar.markdown;

/** The indent a block opener may have; one more column makes the line indented text. */
@:re(' {0,3}') @:rawString abstract MdIndent(String) from String to String {}
