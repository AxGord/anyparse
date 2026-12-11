package anyparse.query.selector;

/** Quoted names commit at the opener. Otherwise the first colon takes precedence over whitespace. */
@:peg @:raw enum SelectorPart {
	Quoted(part: SelectorQuotedPart);
	Colon(part: SelectorColonPart);
	MissingKind(segment: SelectorMissingKind);
	MissingName(segment: SelectorMissingName);
	Named(part: SelectorNamedPart);
	Bare(kind: SelectorPlainKind);
	Empty(space: SelectorBoundary);
}
