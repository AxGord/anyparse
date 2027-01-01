package anyparse.grammar.haxe.cond;

/** The word that opens an `if`. */
@:re('if\\b') abstract HxCondIfWord(String) from String to String {}
