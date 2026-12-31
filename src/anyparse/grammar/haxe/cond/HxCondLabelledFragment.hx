package anyparse.grammar.haxe.cond;

/**
 * The raw text of a conditional region that holds a switch arm's label outside every brace: the condition, whatever
 * stands before the label, the label's word. A label inside braces belongs to a switch nested in the fragment, so a
 * dangling `else` holding a whole switch is no match.
 *
 * Declared for its extent only, as `HxPpCond` is: `HxCondLabelledFragmentScan` is generated from it.
 */
@:peg typedef HxCondLabelledFragment = {
	var blank: HxPpCondBlank;
	var condition: HxPpCond;
	var before: Array<HxCondFragmentItem>;
	var label: HxCondLabelWord;
}
