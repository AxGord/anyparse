package anyparse.grammar.haxe.cond;

/** A balanced brace group of a region's raw text; the labels in it are a nested switch's. */
@:peg typedef HxCondFragmentBlock = {

	@:lead('{')
	@:trail('}')
	var items: Array<HxCondFragmentBlockItem>;

}
