package anyparse.query.selector;

/**
 * An unquoted segment split at its first colon, with whitespace allowed in the kind.
 */
@:peg @:raw typedef SelectorColonPart = { final kind: SelectorColonKind; final name: SelectorName; };
