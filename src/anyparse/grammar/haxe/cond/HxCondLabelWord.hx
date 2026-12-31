package anyparse.grammar.haxe.cond;

/** The word that opens a switch arm's label. */
@:re('(?:case|default)\\b') abstract HxCondLabelWord(String) from String to String {}
