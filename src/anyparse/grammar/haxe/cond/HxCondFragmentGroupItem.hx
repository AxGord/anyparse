package anyparse.grammar.haxe.cond;

import anyparse.grammar.haxe.lit.HxWordLit;

/** One piece inside a bracket pair. A bracket of no pair is none, so a pair that only one configuration closes is no pair. */
@:peg enum HxCondFragmentGroupItem {

	@:lead('#if')
	Region(region: HxCondFragmentGroupRegion);

	Group(group: HxCondFragmentGroup);
	Text(text: HxCondFragmentText);
	Word(word: HxWordLit);
	Other(text: HxCondFragmentPlainChar);

}
