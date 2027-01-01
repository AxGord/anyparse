package anyparse.grammar.haxe.cond;

/** A further branch of a region whose every `if` has its `else`. */
@:peg typedef HxCondPairedIfBranch = { var directive: HxCondFragmentDirective; var parts: Array<HxCondPairedIfPart>; }
