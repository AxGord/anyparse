package anyparse.grammar.haxe.cond;

/**
 * One piece of raw region text that leaves no `if` open; a nested region counts only when every branch of it does too. A
 * bracket of no pair is passed over, which can only read an `if` that bracket closes as open.
 */
@:peg enum HxCondPairedIfItem {

	@:lead('#if')
	Region(region: HxCondPairedIfRegion);

	If(pair: HxCondPairedIf);
	Group(group: HxCondFragmentGroup);
	Text(text: HxCondFragmentText);
	Word(word: HxCondNonIfWord);
	Bracket(text: HxCondFragmentBracket);
	Other(text: HxCondFragmentPlainChar);

}
