package anyparse.grammar.haxe.cond;

/** A region inside a bracket pair, from its condition: every branch closes the brackets it opens and no other. */
@:peg typedef HxCondFragmentGroupRegion = {

	var blank: HxPpCondBlank;
	var condition: HxPpCond;
	var items: Array<HxCondFragmentGroupItem>;

	@:trail('#end')
	var branches: Array<HxCondFragmentGroupBranch>;

}
