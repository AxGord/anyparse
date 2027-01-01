package anyparse.grammar.haxe.cond;

/**
 * The raw text of a conditional region, from its condition through its `#end`, that leaves no `if` open: in every branch
 * each `if` outside a bracket pair has its `else`, so an `else` written behind the region belongs to an `if` in front of it.
 * Text the pieces do not decide is no match, which a reader of the answer takes for an open `if`.
 *
 * Declared for its extent only, as `HxPpCond` is: `HxCondPairedIfRegionScan` is generated from it.
 */
@:peg typedef HxCondPairedIfRegion = {

	var blank: HxPpCondBlank;
	var condition: HxPpCond;
	var parts: Array<HxCondPairedIfPart>;

	@:trail('#end')
	var branches: Array<HxCondPairedIfBranch>;

}
