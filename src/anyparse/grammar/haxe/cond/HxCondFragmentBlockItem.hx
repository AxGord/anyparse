package anyparse.grammar.haxe.cond;

/** One piece of a brace group: what may stand outside one, or a nested switch's label. */
@:peg enum HxCondFragmentBlockItem {
	Item(item: HxCondFragmentItem);
	Label(word: HxCondLabelWord);
}
