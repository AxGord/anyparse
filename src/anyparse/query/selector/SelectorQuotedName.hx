package anyparse.query.selector;

/** Error alternatives let the caller report the first malformed segment in path order. */
@:peg @:raw enum SelectorQuotedName {
	Closed(value: SelectorClosedName);
	Unterminated(rest: SelectorRemainder);
}
