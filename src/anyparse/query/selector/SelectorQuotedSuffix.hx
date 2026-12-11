package anyparse.query.selector;

/** A closing quote may be followed only by selector whitespace and a combinator or EOF. */
@:peg @:raw enum SelectorQuotedSuffix {
	Boundary(space: SelectorBoundary);
	Unexpected(junk: SelectorJunk);
}
