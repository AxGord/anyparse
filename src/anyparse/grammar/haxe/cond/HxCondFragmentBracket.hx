package anyparse.grammar.haxe.cond;

/** One bracket of a region's raw text, either side of a pair. */
@:re('[{}()\\[\\]]') abstract HxCondFragmentBracket(String) from String to String {}
