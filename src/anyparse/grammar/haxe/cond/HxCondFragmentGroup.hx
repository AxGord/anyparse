package anyparse.grammar.haxe.cond;

/**
 * A bracket pair of a region's raw text that opens and closes in every configuration: an `if` in it ends with the closing
 * bracket.
 */
@:peg enum HxCondFragmentGroup {

	@:lead('{')
	@:trail('}')
	Braces(items: Array<HxCondFragmentGroupItem>);

	@:lead('(')
	@:trail(')')
	Parens(items: Array<HxCondFragmentGroupItem>);

	@:lead('[')
	@:trail(']')
	Brackets(items: Array<HxCondFragmentGroupItem>);

}
