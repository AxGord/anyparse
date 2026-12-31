package anyparse.grammar.haxe.cond;

/** One piece of a single-quoted string: `$$` first, so the brace after an escaped dollar opens nothing. */
@:peg enum HxCondFragmentTemplatePiece {

	@:lit('$$')
	EscapedDollar;

	@:lead('$')
	Interpolated(block: HxCondFragmentBlock);

	@:lit('$')
	Dollar;

	Text(text: HxCondFragmentTemplateText);

}
