package anyparse.query.selector;

/** A path step carries the combinator that precedes its segment. */
@:peg @:raw enum SelectorStep {

	@:lead('>>')
	Descendant(part: SelectorPart);

	@:lead('>')
	Child(part: SelectorPart);

}
