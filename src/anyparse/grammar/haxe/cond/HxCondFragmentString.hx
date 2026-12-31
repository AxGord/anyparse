package anyparse.grammar.haxe.cond;

/** A double-quoted string in a region's raw text; unlike a condition's operand it may span lines. */
@:re('"(?:[^"\\\\]|\\\\[\\s\\S])*"') abstract HxCondFragmentString(String) from String to String {}
