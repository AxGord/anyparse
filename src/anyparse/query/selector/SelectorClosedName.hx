package anyparse.query.selector;

/**
 * A quoted value with its suffix classified for diagnostics.
 */
@:peg @:raw typedef SelectorClosedName = { final name: SelectorQuotedValue; final suffix: SelectorQuotedSuffix; };
