package anyparse.grammar.haxe.cond;

/** The directive that opens the next branch of a region. */
@:peg enum HxCondFragmentDirective {

	@:lead('#elseif')
	ElseIf(blank: HxPpCondBlank, condition: HxPpCond);

	@:lit('#else')
	Else;

}
