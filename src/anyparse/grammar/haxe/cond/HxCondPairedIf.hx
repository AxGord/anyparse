package anyparse.grammar.haxe.cond;

/** An `if` of a region's raw text with the `else` that pairs with it; what stands behind the `else` is no part of it. */
@:peg typedef HxCondPairedIf = { var opener: HxCondIfWord; var items: Array<HxCondPairedIfItem>; var closer: HxCondElseWord; }
