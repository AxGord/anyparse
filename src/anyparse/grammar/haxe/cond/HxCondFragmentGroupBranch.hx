package anyparse.grammar.haxe.cond;

/** A further branch of a region inside a bracket pair. */
@:peg typedef HxCondFragmentGroupBranch = { var directive: HxCondFragmentDirective; var items: Array<HxCondFragmentGroupItem>; }
