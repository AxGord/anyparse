package anyparse.query.selector;

/**
 * A quoted segment commits once the kind and opening quote have matched.
 */
@:peg @:raw typedef SelectorQuotedPart = { final kind: SelectorQuotedKind; final name: SelectorQuotedName; };
