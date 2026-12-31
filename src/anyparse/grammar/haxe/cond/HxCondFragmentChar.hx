package anyparse.grammar.haxe.cond;

/** One character of a region's raw text that opens no word, no string and no brace group, and closes none. */
@:re('(?!/\\*)[^A-Za-z_"\'{}]') abstract HxCondFragmentChar(String) from String to String {}
