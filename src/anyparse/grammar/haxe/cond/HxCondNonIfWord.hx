package anyparse.grammar.haxe.cond;

/** Any word of a region's raw text but the two of an `if`. */
@:re('(?!(?:if|else)\\b)[A-Za-z_][A-Za-z0-9_]*') abstract HxCondNonIfWord(String) from String to String {}
