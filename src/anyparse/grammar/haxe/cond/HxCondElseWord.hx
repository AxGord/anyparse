package anyparse.grammar.haxe.cond;

/** The word that opens an `else`. */
@:re('else\\b') abstract HxCondElseWord(String) from String to String {}
