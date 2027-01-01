package anyparse.grammar.haxe.cond;

/** One piece of a region's branch: what leaves no `if` open, or the `else` of an `if` that stands in front of the region. */
@:peg enum HxCondPairedIfPart {
	Item(item: HxCondPairedIfItem);
	Else(word: HxCondElseWord);
}
