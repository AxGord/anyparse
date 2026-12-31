package anyparse.grammar.haxe.cond;

/** A single-quoted string in a region's raw text: a quote inside an interpolated block does not close it. */
@:peg typedef HxCondFragmentTemplate = {

	@:lead("'")
	@:trail("'")
	var pieces: Array<HxCondFragmentTemplatePiece>;

}
