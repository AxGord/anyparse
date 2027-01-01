package anyparse.grammar.haxe.cond;

/** One character of a region's raw text that opens no word, no text, no bracket and no directive, and closes no bracket. */
@:re('(?!/\\*)[^A-Za-z_"\'{}()\\[\\]#]') abstract HxCondFragmentPlainChar(String) from String to String {}
