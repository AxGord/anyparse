package anyparse.grammar.haxe.cond;

/** Any word of a region's raw text but the two that open a switch arm's label. */
@:re('(?!(?:case|default)\\b)[A-Za-z_][A-Za-z0-9_]*') abstract HxCondFragmentWord(String) from String to String {}
