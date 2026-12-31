package anyparse.grammar.haxe.cond;

/** A line comment in a region's raw text, up to the line break: a word or a quote in it means nothing. */
@:re('//[^\\r\\n]*') abstract HxCondFragmentLineComment(String) from String to String {}
